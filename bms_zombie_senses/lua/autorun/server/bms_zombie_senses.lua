--[[
	BMS Zombi Duyulari
	Black Mesa SNPCs (DrVrej, VJ Base) zombileri icin ek davranislar:
	 - Silah sesi ve patlamalar uzaktaki zombileri ceker
	 - Ciglik / aci / olum sesleri zombileri ceker
	 - Kosan duyulur, comelen duyulmaz
	 - Acik el feneri uzaktan fark edilir
	 - Firlatilan, carpan, kirilan esyalar ve kapi sesleri zombileri ceker
	 - Yaralilar kan izi birakir, zombiler izi koklayarak takip eder
	 - Yuruyen zombinin pesine yakindaki bosta zombiler takilir
	 - Zombi kaybettigi avi son gordugu yerde arar, kapali kapinin onunde bekler
	 - Salgin yoneticisi: sessizken tek tuk, gurultuden sonra dalga halinde zombi
	Asil Black Mesa eklentisinin dosyalarina dokunmaz.
]]
if not SERVER then return end

local CV = {}
for _, n in ipairs({"enable", "allzombies", "hearing", "gunfire", "screams", "footsteps", "flashlight", "props",
	"blood", "swarm", "memory", "director", "director_max", "director_trickle", "debug"}) do
	CV[n] = GetConVar("bmszs_" .. n)
end
local function On(n) return CV.enable:GetBool() and CV[n]:GetBool() end

local CurTime, IsValid, Vector, math_random, math_Rand = CurTime, IsValid, Vector, math.random, math.Rand
local vecUp = Vector(0, 0, 1)

-- Zombies we control: ent -> state table
local Zombies = {}
-- Other NPCs (for running footsteps)
local Others = {}

---------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------
local function HasClass(ent, cls)
	local t = ent.VJ_NPC_Class
	if not istable(t) then return false end
	for _, v in ipairs(t) do if v == cls then return true end end
	return false
end

local function IsOurZombie(ent)
	if not (IsValid(ent) and ent:IsNPC() and ent.IsVJBaseSNPC) then return false end
	if not HasClass(ent, "CLASS_ZOMBIE") then return false end
	if CV.allzombies:GetBool() then return true end
	return string.StartWith(ent:GetClass(), "npc_vj_bms_")
end

local function Debug(fmt, ...)
	if not CV.debug:GetBool() then return end
	print("[BMS Zombi Duyulari] " .. string.format(fmt, ...))
end

local function DebugSphere(pos, radius, col)
	if not CV.debug:GetBool() then return end
	debugoverlay.Sphere(pos, 16, 3, col, true)
	debugoverlay.Sphere(pos, radius, 1.5, Color(col.r, col.g, col.b, 8), true)
end

-- A zombie that is free to react: alive, no enemy, not controlled, not following, not mid-attack
local function Free(z)
	if not IsValid(z) or z.Dead or z.VJ_Controlled or z.IsFollowing then return false end
	if IsValid(z:GetEnemy()) then return false end
	if z:IsBusy("Activities") then return false end
	return true
end

---------------------------------------------------------------------------------------------------
-- Trace budget: the whole addon (both files) does at most TRACE_CAP traces in one server frame.
-- Long searches run as jobs (coroutines) that wait for the next frame when the budget is spent;
-- anything else gets nil back and must treat it safely (not seen = no, clear spot = no, ...).
---------------------------------------------------------------------------------------------------
local TRACE_CAP = 50
local traceT, traceN = -1, 0
local Jobs = setmetatable({}, {__mode = "k"})
local JobList = {}
local noYield = false

local function TraceLeft()
	local now = CurTime()
	if now ~= traceT then traceT, traceN = now, 0 end
	return TRACE_CAP - traceN
end

local function InJob()
	local co = coroutine.running()
	return co ~= nil and Jobs[co] == true and not noYield
end

local function Trace(tr, hull)
	if TraceLeft() <= 0 then
		if not InJob() then return nil end
		repeat coroutine.yield() until TraceLeft() > 0
	end
	traceN = traceN + 1
	if hull then return util.TraceHull(tr) end
	return util.TraceLine(tr)
end

-- a job waits until n traces fit in the current frame
local function WaitBudget(n)
	n = math.min(n, TRACE_CAP)
	if not InJob() then return TraceLeft() >= n end
	while TraceLeft() < n do coroutine.yield() end
	return true
end

-- run fn without ever waiting for the next frame (for checks that must happen in the same frame as their result)
local function NoYield(fn, ...)
	local old = noYield
	noYield = true
	local a, b, c = fn(...)
	noYield = old
	return a, b, c
end

local function ResumeJob(j)
	local ok, err = coroutine.resume(j.co)
	if not ok then
		j.dead = true
		ErrorNoHalt("[BMS Zombi Duyulari] " .. tostring(err) .. "\n")
	elseif coroutine.status(j.co) == "dead" then
		j.dead = true
	end
end

local function StartJob(fn)
	local j = {co = coroutine.create(fn), born = CurTime()}
	Jobs[j.co] = true
	ResumeJob(j)
	if not j.dead then JobList[#JobList + 1] = j end
	return j
end

hook.Add("Think", "BMSZS_Jobs", function()
	if #JobList == 0 then return end
	local now = CurTime()
	local keep = {}
	for _, j in ipairs(JobList) do
		if not j.dead and now - j.born > 15 then j.dead = true end -- never let a search hang around
		if not j.dead then ResumeJob(j) end
		if not j.dead then keep[#keep + 1] = j end
	end
	JobList = keep
end)

local function Ground(pos)
	local tr = Trace({start = pos + vecUp * 32, endpos = pos - vecUp * 256, mask = MASK_NPCSOLID_BRUSHONLY})
	if not tr then return pos end -- no budget left this frame: keep the point as it is
	return tr.Hit and tr.HitPos or pos
end

local function Scatter(pos, amount)
	local a = math_Rand(0, math.pi * 2)
	local r = math_Rand(amount * 0.3, amount)
	return Ground(pos + Vector(math.cos(a) * r, math.sin(a) * r, 0))
end

-- A zombie that only guesses (looking around, tagging along behind another zombie) moves one
-- short leg at a time toward where it guesses: never a long beeline it could not know about.
local GUESS_STEP = 380
local function Step(from, to, maxd)
	maxd = maxd or GUESS_STEP
	local d = to - from
	local len = d:Length()
	if len <= maxd then return to end
	return Ground(from + d * (maxd / len))
end

-- Order a zombie to walk to a position
local function GoTo(z, pos, run)
	if not IsValid(z) or z.Dead then return end
	z:SetLastPosition(pos)
	z:SCHEDULE_GOTO_POSITION(run and "TASK_RUN_PATH" or "TASK_WALK_PATH", function(schedule)
		schedule.ResetOnFail = true
	end)
	local t = CurTime()
	z.NextIdleTime = t + 3
	z.NextInvestigationMove = t + 3
	z.NextWanderTime = t + 3
end

local function Moan(z, chance)
	if math_random(1, chance or 2) ~= 1 then return end
	if z.PlaySoundSystem then z:PlaySoundSystem("Alert") end
end

local KIND_PRIORITY = {drift = 1, swarm = 1, scent = 2, step = 3, light = 4, prop = 4, scream = 5, gun = 6, boom = 7, director = 8}

-- Sends a zombie toward a point and remembers why
local function Send(z, st, pos, kind, scatter)
	st.mode = "travel"
	st.kind = kind
	st.goal = scatter and Scatter(pos, scatter) or pos
	st.started = CurTime()
	st.lastMove = CurTime()
	st.lastPos = z:GetPos()
	GoTo(z, st.goal, kind == "director")
end

local NearbyFollow -- forward

---------------------------------------------------------------------------------------------------
-- Noise: the core of everything. pos = where, radius = how far it carries
---------------------------------------------------------------------------------------------------
local Director = {intensity = 0, lastLoudPos = nil, lastLoudTime = 0}

local function Noise(pos, radius, kind, source)
	if not CV.enable:GetBool() then return end
	radius = radius * math.max(0.1, CV.hearing:GetFloat())
	local prio = KIND_PRIORITY[kind] or 3
	DebugSphere(pos, radius, Color(255, 120, 0))
	local now = CurTime()
	local count = 0
	for z, st in pairs(Zombies) do
		if not IsValid(z) then Zombies[z] = nil continue end
		if z == source or not Free(z) then continue end
		local zp = z:GetPos()
		local d = zp:Distance(pos)
		if d > radius then continue end
		-- already going somewhere more important and recently?
		if st.mode == "travel" and (KIND_PRIORITY[st.kind] or 0) > prio and now - st.started < 20 then continue end
		if st.mode == "travel" and st.goal and st.goal:DistToSqr(pos) < 160 * 160 and now - st.started < 6 then continue end
		count = count + 1
		-- walls muffle sound: if there is no straight line, it carries only 60%
		-- (checked when the zombie reacts, spread over the next second, not all in this frame)
		local muffled = d > radius * 0.6
		local function React()
			if not IsValid(z) or not Free(z) then return end
			if muffled then
				local tr = Trace({start = z:EyePos(), endpos = pos + vecUp * 24, mask = MASK_SOLID_BRUSHONLY})
				if not tr then timer.Simple(0, React) return end -- no budget left this frame: next frame
				if tr.Hit then return end
			end
			Moan(z, 3)
			Send(z, st, pos, kind, math.Clamp(d * 0.1, 60, 220))
			if On("swarm") then NearbyFollow(z, st.goal) end
		end
		timer.Simple(math_Rand(0.1, 0.9), React)
	end
	if count > 0 then Debug("%s sesi (%d birim): %d zombi geliyor", kind, math.floor(radius), count) end
	-- feed the outbreak director
	if kind == "gun" then Director.intensity = Director.intensity + 1.5
	elseif kind == "boom" then Director.intensity = Director.intensity + 8
	elseif kind == "scream" then Director.intensity = Director.intensity + 2 end
	if prio >= 5 then Director.lastLoudPos = pos Director.lastLoudTime = now end
	if BMSZS and BMSZS.OnNoise then BMSZS.OnNoise(pos, radius, kind, source) end
end

---------------------------------------------------------------------------------------------------
-- 21: Swarm following. Idle zombies near a moving zombie tag along
---------------------------------------------------------------------------------------------------
NearbyFollow = function(leader, goal, range, chance)
	range = range or 450
	for z, st in pairs(Zombies) do
		if z == leader or not IsValid(z) or not Free(z) then continue end
		if st.mode == "travel" or st.mode == "memory" or st.mode == "door" then continue end
		if z:GetPos():DistToSqr(leader:GetPos()) > range * range then continue end
		if math_random(1, chance or 4) == 1 then continue end -- not every single one
		timer.Simple(math_Rand(0.6, 1.8), function()
			if not IsValid(z) or not Free(z) or st.mode == "travel" then return end
			Moan(z, 4)
			-- it only sees the leader walk off: it follows one leg in that direction
			Send(z, st, Step(z:GetPos(), Scatter(goal, 260)), "swarm")
		end)
	end
end

---------------------------------------------------------------------------------------------------
-- 9: Gunfire and explosions
---------------------------------------------------------------------------------------------------
local lastShot = {}
local function Silenced(ent)
	local cls = ent:GetClass()
	if cls == "npc_vj_bms_assassin" then return true end
	local wep = (ent.GetActiveWeapon and ent:GetActiveWeapon()) or ent
	if IsValid(wep) then
		local wc = wep:GetClass():lower()
		if wc:find("silenc") or wc:find("suppress") or wc:find("_sd") then return true end
	end
	return false
end

hook.Add("EntityFireBullets", "BMSZS_Gunfire", function(ent, data)
	if not On("gunfire") or not IsValid(ent) then return end
	local shooter = ent
	if not (ent:IsPlayer() or ent:IsNPC()) and IsValid(ent:GetOwner()) then shooter = ent:GetOwner() end
	if IsOurZombie(shooter) then return end
	local now = CurTime()
	if (lastShot[shooter] or 0) > now then return end
	lastShot[shooter] = now + 0.6
	local silent = Silenced(shooter)
	Noise(shooter:GetPos(), silent and 220 or 3000, silent and "step" or "gun", shooter)
end)

local lastBoom = {t = 0, pos = Vector()}
local function Boom(pos, radius)
	local now = CurTime()
	if now - lastBoom.t < 0.4 and lastBoom.pos:DistToSqr(pos) < 300 * 300 then return end
	lastBoom.t = now
	lastBoom.pos = pos
	Noise(pos, radius, "boom")
end

hook.Add("PostEntityTakeDamage", "BMSZS_Damage", function(target, dmg, took)
	if not CV.enable:GetBool() then return end
	if On("gunfire") and dmg:IsExplosionDamage() then
		local p = dmg:GetDamagePosition()
		if p == vector_origin then p = target:GetPos() end
		Boom(p, 5000)
	end
end)

---------------------------------------------------------------------------------------------------
-- 15: Screams (VJ speech uses CreateSound, so we wrap the NPC's sound function)
---------------------------------------------------------------------------------------------------
local SCREAM_SETS = {Alert = 1000, Pain = 800, Death = 1000, CallForHelp = 1200, AllyDeath = 1000, BecomeEnemyToPlayer = 900}
local SCIENTISTS = {npc_vj_bms_scientist = true, npc_vj_bms_scientistf = true}

local function WrapScreams(ent)
	if ent.BMSZS_Wrapped or not ent.PlaySoundSystem then return end
	ent.BMSZS_Wrapped = true
	local orig = ent.PlaySoundSystem
	ent.PlaySoundSystem = function(self, sdSet, ...)
		local before = self.CurrentSpeechSound
		local r = orig(self, sdSet, ...)
		local radius = SCREAM_SETS[sdSet]
		local now = CurTime()
		if radius and On("screams") and (self.BMSZS_NextScream or 0) < now and (self.CurrentSpeechSound ~= before or sdSet == "Death" or sdSet == "Pain") then
			self.BMSZS_NextScream = now + 1.5
			if SCIENTISTS[self:GetClass()] and sdSet == "Alert" then radius = 1700 end -- terrified scientist
			Noise(self:GetPos(), radius, "scream", self)
		end
		return r
	end
end

hook.Add("PlayerHurt", "BMSZS_PlayerHurt", function(ply, attacker, hp, taken)
	if On("screams") and taken >= 8 then Noise(ply:GetPos(), 700, "scream", ply) end
end)

---------------------------------------------------------------------------------------------------
-- 16: Footsteps: sprinting carries far, walking is quiet, crouching/slow-walk is silent
---------------------------------------------------------------------------------------------------
local lastStep = {}
hook.Add("PlayerFootstep", "BMSZS_Footstep", function(ply, pos, foot, sound, volume)
	if not On("footsteps") then return end
	if ply:Crouching() or (ply:KeyDown(IN_WALK) and not ply:IsSprinting()) then return end
	local now = CurTime()
	if (lastStep[ply] or 0) > now then return end
	lastStep[ply] = now + 0.45
	local speed = ply:GetVelocity():Length2D()
	local radius = (speed > 250 and 900) or (speed > 150 and 380) or 0
	if radius > 0 then Noise(pos, radius, "step", ply) end
end)

---------------------------------------------------------------------------------------------------
-- 18 / 19: Thrown, falling, breaking objects and doors
---------------------------------------------------------------------------------------------------
local PROP_CLASSES = {prop_physics = true, prop_physics_multiplayer = true, prop_physics_respawnable = true,
	func_physbox = true, prop_door_rotating = true, func_door = true, func_door_rotating = true,
	func_breakable = true, func_breakable_surf = true, func_movelinear = true}
local lastPropNoise = {}

hook.Add("EntityEmitSound", "BMSZS_Sounds", function(data)
	if not On("props") then return end
	local ent = data.Entity
	if not IsValid(ent) or not PROP_CLASSES[ent:GetClass()] then return end
	local level = (data.SoundLevel or 75) * (data.Volume or 1)
	if level < 70 then return end
	local now = CurTime()
	if (lastPropNoise[ent] or 0) > now then return end
	lastPropNoise[ent] = now + 0.7
	local pos = ent:GetPos()
	timer.Simple(0, function() Noise(pos, math.Clamp((level - 55) * 30, 300, 1600), "prop", ent) end)
end)

hook.Add("PropBreak", "BMSZS_PropBreak", function(attacker, prop)
	if On("props") and IsValid(prop) then Noise(prop:GetPos(), 1100, "prop", prop) end
end)

hook.Add("EntityTakeDamage", "BMSZS_Glass", function(target, dmg)
	if On("props") and IsValid(target) and target:GetClass() == "func_breakable_surf" then
		local now = CurTime()
		if (lastPropNoise[target] or 0) > now then return end
		lastPropNoise[target] = now + 1
		Noise(dmg:GetDamagePosition(), 1000, "prop", target)
	end
end)

---------------------------------------------------------------------------------------------------
-- 20: Blood trails
---------------------------------------------------------------------------------------------------
local Bleeders = {}   -- ent -> {untilT, lastDrop}
local Scent = {}      -- {pos, t}
local SCENT_LIFE = 60

hook.Add("PostEntityTakeDamage", "BMSZS_Bleed", function(target, dmg, took)
	if not took or not On("blood") or not IsValid(target) then return end
	if not (target:IsPlayer() or target:IsNPC()) then return end
	if IsOurZombie(target) then return end
	if target.GetBloodColor and target:GetBloodColor() ~= BLOOD_COLOR_RED then return end
	if dmg:GetDamage() < 3 then return end
	local b = Bleeders[target] or {lastDrop = target:GetPos(), untilT = 0}
	b.untilT = math.max(b.untilT, CurTime() + 20 + dmg:GetDamage() * 0.5)
	Bleeders[target] = b
end)

local function DropScent(ent, b)
	local pos = Ground(ent:GetPos())
	if pos:DistToSqr(b.lastDrop) < 70 * 70 then return end
	b.lastDrop = pos
	Scent[#Scent + 1] = {pos = pos, t = CurTime()}
	util.Decal("Blood", pos + vecUp * 8, pos - vecUp * 40, ent)
	if #Scent > 400 then table.remove(Scent, 1) end
end

local function TickBlood()
	local now = CurTime()
	for ent, b in pairs(Bleeders) do
		if not IsValid(ent) or now > b.untilT or (ent:Health() <= 0) then
			Bleeders[ent] = nil
		elseif ent:Health() < ent:GetMaxHealth() * 0.6 or now < b.untilT then
			DropScent(ent, b)
		end
	end
	while Scent[1] and now - Scent[1].t > SCENT_LIFE do table.remove(Scent, 1) end
end

-- freshest scent point near the zombie that is newer than the one it already followed
local function FindScent(z, st)
	local zp = z:GetPos()
	local best, bestT = nil, st.scentT or 0
	for i = #Scent, 1, -1 do
		local s = Scent[i]
		if s.t <= bestT then break end
		if s.pos:DistToSqr(zp) < 520 * 520 then
			best = s
			break
		end
	end
	return best
end

---------------------------------------------------------------------------------------------------
-- 17: Flashlights
---------------------------------------------------------------------------------------------------
local function TickFlashlights()
	if not On("flashlight") then return end
	local range = 1800 * math.max(0.1, CV.hearing:GetFloat())
	for _, ply in ipairs(player.GetAll()) do
		if not ply:Alive() or not ply:FlashlightIsOn() then continue end
		local eye = ply:EyePos()
		local aim = ply:GetAimVector()
		for z, st in pairs(Zombies) do
			if not IsValid(z) or not Free(z) then continue end
			if (st.lightCD or 0) > CurTime() then continue end
			local zp = z:EyePos()
			local d = zp:Distance(eye)
			if d > range then continue end
			local toZ = (zp - eye):GetNormalized()
			-- the beam pointing at it is seen from far away, the glow from up close
			if aim:Dot(toZ) < 0.75 and d > 650 then continue end
			local tr = Trace({start = zp, endpos = eye, mask = MASK_OPAQUE, filter = {z, ply}})
			if not tr or tr.Hit then continue end -- no budget: looked at next time
			st.lightCD = CurTime() + 6
			Moan(z, 2)
			Send(z, st, ply:GetPos(), "light", 120)
			if On("swarm") then NearbyFollow(z, st.goal) end
			Debug("%s el fenerini gordu", z:GetClass())
		end
	end
end

---------------------------------------------------------------------------------------------------
-- 16 (NPCs): running NPCs are heard too
---------------------------------------------------------------------------------------------------
local function TickRunners()
	if not On("footsteps") then return end
	local now = CurTime()
	for npc in pairs(Others) do
		if not IsValid(npc) then Others[npc] = nil continue end
		if npc:Health() <= 0 or (npc.NextStepNoise or 0) > now then continue end
		if npc:GetVelocity():Length2D() > 170 then
			npc.NextStepNoise = now + 1.2
			Noise(npc:GetPos(), 500, "step", npc)
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Per-zombie behaviour: travelling, searching, memory (22), door waiting, scent following (20)
---------------------------------------------------------------------------------------------------
local DOOR_CLASSES = {prop_door_rotating = true, func_door = true, func_door_rotating = true}

local function NearDoor(pos)
	for _, e in ipairs(ents.FindInSphere(pos, 170)) do
		if DOOR_CLASSES[e:GetClass()] then return e end
	end
end

local function StartSearch(z, st, center, duration)
	st.mode = "search"
	st.center = center
	st.searchUntil = CurTime() + duration
	st.nextPoint = 0
end

local function TickZombie(z, st, now)
	-- 22: remember the enemy while it is visible
	local ene = z:GetEnemy()
	if IsValid(ene) then
		st.mode = nil
		st.prey = ene
		if z.EnemyData and z.EnemyData.Visible then st.preyPos = ene:GetPos() st.preyTime = now end
		return
	end
	-- lost the enemy just now?
	if st.prey then
		local prey = st.prey
		st.prey = nil
		if On("memory") and IsValid(prey) and prey:Health() > 0 and st.preyPos and now - (st.preyTime or 0) < 30 then
			st.mode = "memory"
			st.goal = st.preyPos
			st.started = now
			st.lastMove = now
			st.lastPos = z:GetPos()
			Debug("%s avini kaybetti, son gordugu yere gidiyor", z:GetClass())
			timer.Simple(0.2, function() if IsValid(z) and Free(z) and not z:IsMoving() then GoTo(z, st.goal) end end)
			return
		end
	end
	if z.Dead or z.VJ_Controlled or z.IsFollowing then return end

	local mode = st.mode
	if mode == "travel" or mode == "memory" then
		local zp = z:GetPos()
		if zp:DistToSqr(st.lastPos) > 20 * 20 then st.lastMove = now st.lastPos = zp end
		local arrived = zp:DistToSqr(st.goal) < 110 * 110
		local stuck = now - st.lastMove > 4
		local timeout = now - st.started > 70
		-- blocked (closed door?): the director may let it pound the door down instead of giving up
		if stuck and not arrived and BMSZS and BMSZS.OnStuck and BMSZS.OnStuck(z, st) then
			st.lastMove = now
			st.started = now
			return
		end
		if arrived or stuck or timeout then
			if mode == "memory" then
				local door = NearDoor(st.goal)
				if door then
					st.mode = "door"
					st.door = door
					st.doorUntil = now + 30
					st.nextMoan = now + 1
					Debug("%s kapinin onunde bekliyor", z:GetClass())
				else
					StartSearch(z, st, st.goal, 25)
				end
			elseif st.kind == "scent" then
				st.mode = nil -- look for the next drop of blood next tick
			else
				StartSearch(z, st, st.goal, math_Rand(10, 18))
			end
		else
			z.NextIdleTime = now + 2
			z.NextWanderTime = now + 2
			z.NextInvestigationMove = now + 2
			if not z:IsMoving() and not z:IsBusy() and now - st.lastMove > 1.5 then GoTo(z, st.goal) end
			-- 21: idle zombies it walks past tag along
			if On("swarm") and (KIND_PRIORITY[st.kind] or 0) >= 3 and now > (st.nextPull or 0) then
				st.nextPull = now + 2
				NearbyFollow(z, st.goal, 380, 2)
			end
		end
	elseif mode == "search" then
		if now > st.searchUntil then st.mode = nil return end
		z.NextIdleTime = now + 2
		z.NextWanderTime = now + 2
		if now > st.nextPoint and not z:IsMoving() then
			st.nextPoint = now + math_Rand(3, 6)
			GoTo(z, Step(z:GetPos(), Scatter(st.center, 380)))
			Moan(z, 6)
		end
	elseif mode == "door" then
		if now > st.doorUntil or not IsValid(st.door) then st.mode = nil return end
		z.NextIdleTime = now + 2
		z.NextWanderTime = now + 2
		if not z:IsMoving() then
			z:SetLastPosition(st.door:WorldSpaceCenter())
			z:SCHEDULE_FACE("TASK_FACE_LASTPOSITION")
		end
		if now > st.nextMoan then
			st.nextMoan = now + math_Rand(3, 7)
			Moan(z, 1)
		end
	else
		-- idle: 20 follow a blood trail if one passes by
		if On("blood") and #Scent > 0 and (st.nextScent or 0) < now and Free(z) then
			st.nextScent = now + 2
			local s = FindScent(z, st)
			if s then
				st.scentT = s.t
				st.mode = "travel"
				st.kind = "scent"
				st.goal = s.pos
				st.started = now
				st.lastMove = now
				st.lastPos = z:GetPos()
				GoTo(z, s.pos)
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- 30: Outbreak director
---------------------------------------------------------------------------------------------------
local ZOMBIE_POOL = {
	{"npc_vj_bms_zscientist", 30}, {"npc_vj_bms_zscientist_nc", 8},
	{"npc_vj_bms_zsecurity", 20}, {"npc_vj_bms_zsecurity_nc", 6},
	{"npc_vj_bms_zhecu", 12}, {"npc_vj_bms_zhecu_nc", 4},
	{"npc_vj_bms_zscientistto", 6}, {"npc_vj_bms_zsecurityto", 4}, {"npc_vj_bms_zhecuto", 3},
}

local function PickZombieClass()
	local total = 0
	local pool = {}
	for _, e in ipairs(ZOMBIE_POOL) do
		if scripted_ents.GetStored(e[1]) then pool[#pool + 1] = e total = total + e[2] end
	end
	if total == 0 then return nil end
	local r = math_Rand(0, total)
	for _, e in ipairs(pool) do
		r = r - e[2]
		if r <= 0 then return e[1] end
	end
	return pool[#pool][1]
end

local DirectorZombies = {}

local function DirectorCount()
	local n = 0
	for z in pairs(DirectorZombies) do
		if IsValid(z) and z:Health() > 0 then n = n + 1 else DirectorZombies[z] = nil end
	end
	return n
end

-- Can any living player see any part of a zombie standing here? The whole body counts, not only its
-- middle: the centre line and both edges of the body as seen from each player's eye.
-- Out of trace budget = counted as seen (nothing appears).
local SEE_CENTER = {8, 40, 72}
local SEE_EDGE = {12, 68}
-- the four sides of the body at waist height: between the centre and the edges, so a narrow gap
-- (a door seen at a slant) that shows only part of the body is not missed
local SEE_SIDES = {Vector(14, 0, 36), Vector(-14, 0, 36), Vector(0, 14, 36), Vector(0, -14, 36)}
local SEE_PER_PLAYER = #SEE_CENTER + #SEE_SIDES + #SEE_EDGE * 2
-- Is there an open line from this player's eye to any part of a body standing at pos
-- (feet, waist, head, and both sides)? No budget left counts as open.
local function OpenLine(ply, pos)
	local eye = ply:EyePos()
	for _, h in ipairs(SEE_CENTER) do
		local tr = Trace({start = eye, endpos = pos + vecUp * h, mask = MASK_OPAQUE, filter = ply})
		if not tr or not tr.Hit then return true end
	end
	for _, o in ipairs(SEE_SIDES) do
		local tr = Trace({start = eye, endpos = pos + o, mask = MASK_OPAQUE, filter = ply})
		if not tr or not tr.Hit then return true end
	end
	local side = Vector(eye.y - pos.y, pos.x - eye.x, 0)
	if side:LengthSqr() > 1 then
		side:Normalize()
		side = side * 20
		for _, h in ipairs(SEE_EDGE) do
			for _, sgn in ipairs({1, -1}) do
				local tr = Trace({start = eye, endpos = pos + side * sgn + vecUp * h, mask = MASK_OPAQUE, filter = ply})
				if not tr or not tr.Hit then return true end
			end
		end
	end
	return false
end

local function SeenByAnyPlayer(pos)
	for _, ply in ipairs(player.GetAll()) do
		if not ply:Alive() then continue end
		if ply:GetPos():Distance(pos) < 700 then return true end
		if ply:EyePos():Distance(pos) < 12000 and OpenLine(ply, pos) then return true end
	end
	return false
end

local HULL_MIN, HULL_MAX = Vector(-16, -16, 0), Vector(16, 16, 72)
local function ClearSpot(pos)
	if bit.band(util.PointContents(pos + vecUp * 10), CONTENTS_WATER) ~= 0 then return false end
	local tr = Trace({start = pos + vecUp * 4, endpos = pos + vecUp * 6, mins = HULL_MIN, maxs = HULL_MAX, mask = MASK_NPCSOLID}, true)
	if not tr then return false end -- no budget: not known to be clear
	return not tr.StartSolid and not tr.Hit
end

-- A hidden spot 900-2200 units from a player, preferably on the navmesh
local function FindSpawnSpot()
	local plys = {}
	for _, p in ipairs(player.GetAll()) do if p:Alive() then plys[#plys + 1] = p end end
	if #plys == 0 then return nil end
	for _ = 1, 25 do
		local p = plys[math_random(#plys)]
		local origin = p:GetPos()
		local cand
		if navmesh.IsLoaded() then
			local areas = navmesh.Find(origin, 2200, 400, 400)
			if #areas > 0 then
				local a = areas[math_random(#areas)]
				if not a:IsUnderwater() then cand = a:GetRandomPoint() end
			end
		else
			-- no navmesh: walk a crooked path of 3 legs so the end is usually around a corner
			local pos = origin + vecUp * 36
			local ang = math_Rand(0, math.pi * 2)
			for leg = 1, 3 do
				local dir = Vector(math.cos(ang), math.sin(ang), 0)
				local tr = Trace({start = pos, endpos = pos + dir * math_Rand(400, 900), mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 36), mask = MASK_NPCSOLID_BRUSHONLY}, true)
				if not tr then break end
				pos = tr.HitPos - dir * 24
				ang = ang + math_Rand(math.pi / 3, math.pi * 2 / 3) * (math_random(2) == 1 and 1 or -1)
			end
			cand = Ground(pos)
		end
		if cand then
			local d = cand:Distance(origin)
			if d > 900 and d < 2600 and ClearSpot(cand) and not SeenByAnyPlayer(cand) then return cand, p end
		end
	end
	return nil
end

local function DirectorSpawn(goalPos)
	local pos, ply = FindSpawnSpot()
	if not pos then return false end
	local cls = PickZombieClass()
	if not cls then return false end
	local z = ents.Create(cls)
	if not IsValid(z) then return false end
	local face = ((ply:GetPos() - pos):Angle()).y
	z:SetPos(pos)
	z:SetAngles(Angle(0, face, 0))
	z:Spawn()
	z:Activate()
	DirectorZombies[z] = CurTime()
	timer.Simple(0.5, function()
		if not IsValid(z) then return end
		local st = Zombies[z]
		if st and goalPos and Free(z) then Send(z, st, goalPos, "director", 300) end
	end)
	Debug("Salgin yoneticisi %s dogurdu", cls)
	return true
end

Director.phase = "calm"
Director.nextTrickle = CurTime() + 60
Director.relaxUntil = 0

local function TickDirector()
	if BMSZS and BMSZS.D3 then return end -- Yonetici 3.0 yuklu: yonetim tamamen onda (acik da olsa kapali da olsa)
	local now = CurTime()
	Director.intensity = math.max(0, Director.intensity - 0.5)
	if not On("director") then return end
	if #player.GetAll() == 0 then return end
	local maxZ = math.max(0, CV.director_max:GetInt())
	local alive = DirectorCount()

	-- remove forgotten director zombies far from everyone
	for z, born in pairs(DirectorZombies) do
		if IsValid(z) and now - born > 90 and not IsValid(z:GetEnemy()) then
			local far = true
			for _, p in ipairs(player.GetAll()) do if p:GetPos():DistToSqr(z:GetPos()) < 4500 * 4500 then far = false break end end
			if far then z:Remove() DirectorZombies[z] = nil end
		end
	end

	if Director.phase == "wave" then
		if Director.toSpawn > 0 and now > Director.nextSpawn and alive < maxZ then
			local goal = (Director.lastLoudPos and now - Director.lastLoudTime < 30) and Director.lastLoudPos or nil
			if not goal then local ps = player.GetAll() goal = ps[math_random(#ps)]:GetPos() end
			if DirectorSpawn(goal) then Director.toSpawn = Director.toSpawn - 1 end
			Director.nextSpawn = now + math_Rand(0.8, 2.5)
		end
		if Director.toSpawn <= 0 or alive >= maxZ or now > Director.waveEnd then
			Director.phase = "relax"
			Director.relaxUntil = now + math_Rand(90, 150)
			Director.intensity = 0
			Debug("Dalga bitti, sakin donem")
		end
		return
	end

	if Director.phase == "relax" then
		if now > Director.relaxUntil then Director.phase = "calm" end
		return
	end

	-- calm
	if Director.intensity >= 30 and alive < maxZ then
		Director.phase = "wave"
		Director.toSpawn = math.min(maxZ - alive, 4 + math.floor(Director.intensity / 15))
		Director.nextSpawn = now
		Director.waveEnd = now + 25
		Debug("DALGA: %d zombi geliyor (siddet %.0f)", Director.toSpawn, Director.intensity)
		return
	end
	if CV.director_trickle:GetBool() and now > Director.nextTrickle and alive < math.max(1, math.floor(maxZ / 3)) then
		Director.nextTrickle = now + math_Rand(40, 80)
		DirectorSpawn(nil)
	end
end

hook.Add("OnNPCKilled", "BMSZS_Kills", function(npc, attacker)
	if IsOurZombie(npc) then Director.intensity = Director.intensity + 1 else Director.intensity = Director.intensity + 3 end
end)

---------------------------------------------------------------------------------------------------
-- Registration and main loop
---------------------------------------------------------------------------------------------------
local function Register(ent)
	if not IsValid(ent) then return end
	if IsOurZombie(ent) then
		Zombies[ent] = Zombies[ent] or {}
	elseif ent:IsNPC() then
		Others[ent] = true
		if ent.IsVJBaseSNPC then WrapScreams(ent) end
	end
end

hook.Add("OnEntityCreated", "BMSZS_Register", function(ent)
	timer.Simple(0.1, function() Register(ent) end)
end)

hook.Add("EntityRemoved", "BMSZS_Unregister", function(ent)
	Zombies[ent] = nil
	Others[ent] = nil
	Bleeders[ent] = nil
	lastShot[ent] = nil
	lastPropNoise[ent] = nil
	lastStep[ent] = nil
end)

hook.Add("InitPostEntity", "BMSZS_Init", function()
	for _, e in ipairs(ents.GetAll()) do Register(e) end
end)
for _, e in ipairs(ents.GetAll()) do Register(e) end -- lua refresh

cvars.AddChangeCallback("bmszs_allzombies", function()
	Zombies = {}
	for _, e in ipairs(ents.GetAll()) do Register(e) end
end, "BMSZS")

local tick = 0
timer.Create("BMSZS_Think", 0.5, 0, function()
	if not CV.enable:GetBool() then return end
	local now = CurTime()
	tick = tick + 1
	for z, st in pairs(Zombies) do
		if not IsValid(z) then Zombies[z] = nil
		elseif z:Health() > 0 then TickZombie(z, st, now) end
	end
	TickFlashlights()
	TickRunners()
	if tick % 3 == 0 and On("blood") then TickBlood() end
	if tick % 2 == 0 then TickDirector() end
end)

-- Shared API for Yonetici 3.0 (bms_zombie_senses_director3.lua)
BMSZS = BMSZS or {}
BMSZS.Noise = Noise
BMSZS.GetZombies = function() return Zombies end
BMSZS.Free = Free
BMSZS.Send = Send
BMSZS.GoTo = GoTo
BMSZS.Ground = Ground
BMSZS.Scatter = Scatter
BMSZS.ClearSpot = ClearSpot
BMSZS.SeenByAnyPlayer = SeenByAnyPlayer
BMSZS.PickZombieClass = PickZombieClass
BMSZS.IsOurZombie = IsOurZombie
BMSZS.Debug = Debug
BMSZS.Trace = Trace
BMSZS.TraceLeft = TraceLeft
BMSZS.OpenLine = OpenLine
BMSZS.SEE_PER_PLAYER = SEE_PER_PLAYER
BMSZS.WaitBudget = WaitBudget
BMSZS.NoYield = NoYield
BMSZS.StartJob = StartJob
BMSZS.TRACE_CAP = TRACE_CAP

print("[BMS Zombi Duyulari] yuklendi")
