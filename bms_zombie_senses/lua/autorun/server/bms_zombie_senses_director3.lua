--[[
	Yonetici 3.0 (BMS Zombi Duyulari icin salgin yoneticisi)
	Left 4 Dead 2 yoneticisinin zayifliklarina karsi:
	 1. Oyuncuyu taniyor: can, mermi, isabet, aldigi hasar, panik, geri kacma, kamp, kor nokta, beceri
	 2. Planli gerilim egrisi: yukselis > zirve > inis > sakinlik; fazla gerginse yeni zombi gelmez,
	    oyuncuyu hic bulamamis zombiler ilgisini kaybedip dagilir; fazla rahatsa kor noktadan zombi gelir
	 3. Zorluk modlari hasari degil gerilimin yuksekligini ve sikligini degistirir
	 4. Her haritada oynarken: kapali kapiyi zombiler yumruklayip acar, patlamadan sonra elektrik kesilir
	 5. Haritaya ozel hafiza: ise yarayan dogma yerleri, kamp yerleri, bakis aliskanligi, son kullanilan numaralar
	 6. Uyarilar: dalga gelmeden once zombiler gercekten bulunduklari yerden inler, kesintiden once isik titrer;
	    gozunun onunde, dibinde ya da az once gectigin yerde zombi dogmaz
	 Hile yok: zombilerin kulagi degismez, bos yerden ses ya da esya gelmez, kapi kendi kendine kapanmaz,
	 yeni gelen zombi oyuncunun nerede oldugunu bilmez; esyalar oldurulen zombilerin uzerinden duser.
]]
if not SERVER then return end

util.AddNetworkString("bmszs_lights")


local CV = {}
for _, n in ipairs({"enable", "director", "director_max", "director_mode", "director_items", "director_mapchanges",
	"director_learn", "debug"}) do
	CV[n] = GetConVar("bmszs_" .. n)
end

local CurTime, IsValid, Vector, math_random, math_Rand, math_Clamp = CurTime, IsValid, Vector, math.random, math.Rand, math.Clamp
local vecUp = Vector(0, 0, 1)

local function Dbg(fmt, ...)
	if CV.debug:GetBool() then print("[Yonetici 3.0] " .. string.format(fmt, ...)) end
end

-- Zorluk modlari: gerilimin ne kadar yukselecegi, zirvenin suresi, sakinligin uzunlugu, dalga buyuklugu
local MODES = {
	[1] = {name = "Kolay", peak = 42, build = {90, 150}, hold = {6, 10}, calm = {45, 70}, wave = 3, spawnEvery = 14, protect = 0.4},
	[2] = {name = "Normal", peak = 62, build = {70, 120}, hold = {10, 18}, calm = {30, 45}, wave = 5, spawnEvery = 10, protect = 0.3},
	[3] = {name = "Zor", peak = 78, build = {55, 95}, hold = {14, 24}, calm = {20, 35}, wave = 7, spawnEvery = 7, protect = 0.22},
	[4] = {name = "Kabus", peak = 92, build = {40, 75}, hold = {18, 30}, calm = {15, 25}, wave = 9, spawnEvery = 5, protect = 0.15},
}
local function Mode() return MODES[math_Clamp(CV.director_mode:GetInt(), 1, 4)] end

local function Active()
	return CV.enable:GetBool() and CV.director:GetBool() and BMSZS ~= nil and BMSZS.Noise ~= nil
end

---------------------------------------------------------------------------------------------------
-- 5: Hafiza (harita ve oyuncu)
---------------------------------------------------------------------------------------------------
local Mem = {spots = {}, camps = {}, look = {0, 0, 0, 0, 0, 0, 0, 0}, events = {}}
local PlayerMem = {}

local function SpotKey(v) return math.floor(v.x / 64) .. "_" .. math.floor(v.y / 64) .. "_" .. math.floor(v.z / 64) end

local function MapFile() return "bmszs/" .. string.lower(game.GetMap()) .. ".json" end

-- a saved file may be old, hand-edited or damaged: take only what makes sense, never crash
local function Num(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi end

local function LoadMemory()
	if not CV.director_learn:GetBool() then return end
	local ok, err = pcall(function()
		local s = file.Read(MapFile(), "DATA")
		local t = s and s ~= "" and util.JSONToTable(s)
		if istable(t) then
			Mem.spots = {}
			if istable(t.spots) then
				for _, v in pairs(t.spots) do
					if istable(v) and Num(v.x, -65536, 65536) and Num(v.y, -65536, 65536) and Num(v.z, -65536, 65536) then
						local e = {x = v.x, y = v.y, z = v.z, score = Num(v.score, -1000, 1000) and v.score or 0, uses = Num(v.uses, 0, 1e6) and v.uses or 0}
						Mem.spots[SpotKey(Vector(e.x, e.y, e.z))] = e
					end
				end
			end
			Mem.camps = {}
			if istable(t.camps) then
				for k, v in pairs(t.camps) do if isstring(k) and Num(v, 0, 1e7) then Mem.camps[k] = v end end
			end
			local look = {0, 0, 0, 0, 0, 0, 0, 0}
			if istable(t.look) then
				for i = 1, 8 do if Num(t.look[i], 0, 1e7) then look[i] = t.look[i] end end
			end
			Mem.look = look
			Mem.events = {}
			if istable(t.events) then
				for k, v in pairs(t.events) do if isstring(k) and Num(v, 0, 1e9) then Mem.events[k] = v end end
			end
		end
		local p = file.Read("bmszs/players.json", "DATA")
		local pt = p and p ~= "" and util.JSONToTable(p)
		PlayerMem = {}
		if istable(pt) then
			for id, v in pairs(pt) do
				if isstring(id) and istable(v) and Num(v.skill, 0, 100) then PlayerMem[id] = {skill = v.skill} end
			end
		end
	end)
	if not ok then
		print("[Yonetici 3.0] hafiza dosyasi okunamadi, sifirdan basliyor: " .. tostring(err))
		Mem.spots, Mem.camps, Mem.look, Mem.events, PlayerMem = {}, {}, {0, 0, 0, 0, 0, 0, 0, 0}, {}, {}
	end
end

local SaveMemoryInner
local function SaveMemory()
	if not CV.director_learn:GetBool() then return end
	local ok, err = pcall(SaveMemoryInner)
	if not ok then print("[Yonetici 3.0] hafiza kaydedilemedi: " .. tostring(err)) end
end
SaveMemoryInner = function()
	file.CreateDir("bmszs")
	-- keep the file small: the 60 best spots
	local keys = {}
	for k in pairs(Mem.spots) do keys[#keys + 1] = k end
	if #keys > 60 then
		table.sort(keys, function(a, b) return (Mem.spots[a].score or 0) > (Mem.spots[b].score or 0) end)
		for i = 61, #keys do Mem.spots[keys[i]] = nil end
	end
	file.Write(MapFile(), util.TableToJSON(Mem))
	file.Write("bmszs/players.json", util.TableToJSON(PlayerMem))
end

local function CellKey(pos)
	return math.floor(pos.x / 512) .. ":" .. math.floor(pos.y / 512) .. ":" .. math.floor(pos.z / 256)
end

---------------------------------------------------------------------------------------------------
-- 1: Oyuncu profili
---------------------------------------------------------------------------------------------------
local Prof = {} -- ply -> profile

local function GetProf(ply)
	local p = Prof[ply]
	if p then return p end
	-- a letter in front: GMod's JSON turns number-like keys into numbers and would lose the SteamID64
	local id = "p" .. tostring(ply.SteamID64 and ply:SteamID64() or "sp")
	p = {
		id = id, stress = 0, rawStress = 0, recentDmg = 0, shots = 0, hits = 0, kills = 0, dmgTaken = 0,
		skill = (PlayerMem[id] and PlayerMem[id].skill) or 50,
		panic = 0, threat = 0, cornered = 0, sprayShots = 0, sprayHits = 0,
		trail = {}, camping = false, look = {0, 0, 0, 0, 0, 0, 0, 0}, ammo = 1, hp = 1, near = 0,
		speedAvg = 0,
	}
	Prof[ply] = p
	return p
end

local function Sector(yaw) return (math.floor(((yaw % 360) + 22.5) / 45) % 8) + 1 end
local function SectorYaw(s) return (s - 1) * 45 end

local function AmmoFraction(ply)
	local wep = ply:GetActiveWeapon()
	if not IsValid(wep) then return 1 end
	local maxClip = wep:GetMaxClip1()
	if not maxClip or maxClip <= 0 then return 1 end -- melee or no ammo
	local clip = math.max(0, wep:Clip1())
	local reserve = ply:GetAmmoCount(wep:GetPrimaryAmmoType())
	return math_Clamp((clip + reserve) / (maxClip * 4), 0, 1)
end

-- Only shots aimed at a zombie say anything about aim or panic. Bullets into a wall with nothing in
-- front of the gun are not misses: otherwise wasting ammo on a wall would make the director go easy.
local function AimedAtZombie(ply, data)
	if not BMSZS.GetZombies then return false end
	local src = (data and data.Src) or ply:EyePos()
	local dir = (data and data.Dir) or ply:GetAimVector()
	for z in pairs(BMSZS.GetZombies()) do
		if IsValid(z) and z:Health() > 0 then
			local to = z:WorldSpaceCenter() - src
			local d = to:Length()
			if d > 1 and d < 3000 and dir:Dot(to) / d > 0.97 then return true end
		end
	end
	return false
end

hook.Add("EntityFireBullets", "BMSZS3_Shots", function(ent, data)
	if IsValid(ent) and ent:IsPlayer() and AimedAtZombie(ent, data) then
		local p = GetProf(ent)
		p.shots = p.shots + 1
		p.sprayShots = p.sprayShots + 1
	end
end)

hook.Add("PostEntityTakeDamage", "BMSZS3_Hits", function(target, dmg, took)
	if not took or not IsValid(target) then return end
	local att = dmg:GetAttacker()
	if IsValid(att) and att:IsPlayer() and BMSZS.GetZombies and BMSZS.GetZombies()[target] then -- hits on zombies only
		local p = GetProf(att)
		p.hits = p.hits + 1
		p.sprayHits = p.sprayHits + 1
	end
	if target:IsPlayer() then
		local p = GetProf(target)
		p.recentDmg = p.recentDmg + dmg:GetDamage()
		p.dmgTaken = p.dmgTaken + dmg:GetDamage()
		-- 5: a director spot whose zombie reached a player was a good spot
		if IsValid(att) and att.BMSZS3_Spot then
			local s = Mem.spots[att.BMSZS3_Spot]
			if s and not att.BMSZS3_Scored then s.score = (s.score or 0) + 1 att.BMSZS3_Scored = true end
		end
	end
end)

-- a player died: the director backs off for a long while and remembers that this player struggles
hook.Add("PlayerDeath", "BMSZS3_Death", function(ply)
	if not IsValid(ply) then return end
	local p = GetProf(ply)
	-- Respawning is free: only a death after a minute in good health makes the director back off.
	-- Dying again and again while keeping health low on purpose buys no new rest and no easier peaks.
	if p.deathRestUsed then return end
	p.deathRestUsed = true
	p.diedRecently = (p.diedRecently or 0) + 1
	-- deaths close together are one defeat
	if CurTime() - (p.lastDeath or -999) > 20 then
		p.defeats = p.defeats or {}
		p.defeats[#p.defeats + 1] = CurTime()
	end
	p.lastDeath = CurTime()
	p.skill = p.skill * 0.85
	-- the trail is kept: the places he saw before dying are still known to be empty
end)

hook.Add("OnNPCKilled", "BMSZS3_Kills", function(npc, attacker)
	if IsValid(attacker) and attacker:IsPlayer() then GetProf(attacker).kills = GetProf(attacker).kills + 1 end
	if IsValid(npc) and npc.BMSZS3_Spot and not npc.BMSZS3_Scored then
		local s = Mem.spots[npc.BMSZS3_Spot]
		if s then s.score = (s.score or 0) - 0.2 end
	end
end)

local function UpdateProfile(ply, dt)
	local p = GetProf(ply)
	local now = CurTime()
	p.hp = math_Clamp(ply:Health() / math.max(1, ply:GetMaxHealth()), 0, 1)
	-- Low health is a reason to go easy only for a while. Whoever stays below 40% for more than 150 s
	-- (on purpose or not) is treated like a healthy player again; dying and respawning does not reset it.
	if p.hp < 0.4 then p.lowTime = (p.lowTime or 0) + dt else p.lowTime = math.max(0, (p.lowTime or 0) - dt * 0.25) end
	p.chronic = p.lowTime > 150
	-- the one rest for being nearly dead is given again only after a minute in good health
	if p.hp >= 0.6 then p.okTime = (p.okTime or 0) + dt else p.okTime = 0 end
	if p.okTime > 60 then p.reliefUsed = nil p.deathRestUsed = nil end
	p.ammo = AmmoFraction(ply)
	p.recentDmg = p.recentDmg * math.exp(-dt / 12) -- fades over ~12 s

	-- Only things the player cannot fake for free count as danger:
	-- zombies really closing in, zombies on several sides, health, damage, ammo and bullets wasted.
	-- Camera movement and walking backwards are ignored: anyone can do those without being in trouble.
	local pos = ply:GetPos()
	local near, threat = 0, 0
	local sides = {}
	-- "is it coming at me?" is judged by the zombie's own steps toward the player between two looks
	-- (NPC velocity is not reliable in GMod), or by the zombie having this player as its enemy.
	-- The player's own walking does not count: walking up to a zombie that stands still is not a threat
	-- coming at him, and walking back and forth must not fake one.
	p.zpos = p.zpos or setmetatable({}, {__mode = "k"})
	for z in pairs(BMSZS.GetZombies()) do
		if IsValid(z) and z:Health() > 0 then
			local zp = z:GetPos()
			local d = zp:Distance(pos)
			local prev = p.zpos[z]
			p.zpos[z] = zp
			if d < 1500 then
				local toMe = (pos - zp):GetNormalized()
				local closing = (prev and (zp - prev):Dot(toMe) > 15 * dt) or z:GetVelocity():Dot(toMe) > 20 or (IsValid(z:GetEnemy()) and z:GetEnemy() == ply)
				local w = (d < 150 and 1) or (d < 400 and 0.6) or (d < 700 and 0.3) or 0.08
				if not closing and d > 150 then w = w * 0.3 end -- a zombie that is not coming is not a threat yet
				threat = threat + w
				if d < 700 then near = near + 1 elseif d < 1500 then near = near + 0.4 end
				if d < 500 then sides[Sector(math.deg(math.atan2(zp.y - pos.y, zp.x - pos.x)))] = true end
			end
		end
	end
	p.near = near
	p.threat = threat
	local nSides = 0
	for _ in pairs(sides) do nSides = nSides + 1 end
	p.cornered = math_Clamp((nSides - 2) / 3, 0, 1) -- zombies from 3+ directions at once

	-- panic = spraying: many bullets, few hits, while zombies are close (it costs ammo, so it is real)
	local decay = math.exp(-dt / 5)
	p.sprayShots, p.sprayHits = p.sprayShots * decay, p.sprayHits * decay
	if threat >= 0.6 and p.sprayShots >= 6 then
		local miss = 1 - math_Clamp(p.sprayHits / p.sprayShots, 0, 1)
		p.panic = math_Clamp((miss - 0.6) / 0.4, 0, 1)
	else
		p.panic = math.max(0, p.panic - dt * 0.2)
	end

	local vel = ply:GetVelocity()
	local yaw = ply:EyeAngles().y

	-- movement: rushing or camping (distance moved in the last 60 s)
	p.speedAvg = p.speedAvg * 0.9 + vel:Length2D() * 0.1
	table.insert(p.trail, {t = now, pos = pos})
	while p.trail[1] and now - p.trail[1].t > 60 do table.remove(p.trail, 1) end
	local maxd = 0
	for _, tp in ipairs(p.trail) do maxd = math.max(maxd, tp.pos:Distance(pos)) end
	p.camping = (#p.trail > 0 and now - p.trail[1].t > 50 and maxd < 350)
	if p.camping and CV.director_learn:GetBool() then
		local k = CellKey(pos)
		Mem.camps[k] = (Mem.camps[k] or 0) + dt
	end

	-- where does the player look? (blind spot = least watched direction)
	local s = Sector(yaw)
	for i = 1, 8 do p.look[i] = p.look[i] * 0.995 end
	p.look[s] = p.look[s] + dt
	Mem.look[s] = (Mem.look[s] or 0) + dt * 0.1

	-- stress 0..100: only what is happening right now. Health is a state, not an event: without
	-- regeneration a hurt player would otherwise stay "stressed" forever (and reach every peak early,
	-- earning rest without a fight). Being hit is already counted by recentDmg.
	local raw = 30 * math.min(1, p.recentDmg / 40) + 30 * math.min(1, threat / 3)
		+ 10 * p.panic + 10 * p.cornered + 6 * (1 - p.ammo) + ((BMSZS.LightsOut and 2) or 0)
	p.rawStress = raw
	p.stress = p.stress + (raw - p.stress) * math.min(1, dt * 0.8)
end

-- slow skill estimate (every 10 s), remembered between sessions
local function UpdateSkill(ply)
	local p = GetProf(ply)
	local acc = p.shots > 3 and math_Clamp(p.hits / p.shots, 0, 1) or 0.4
	local kpm = p.kills * 6 -- kills in last 10 s -> per minute
	local dpm = p.dmgTaken * 6
	local inst = 40 * acc + 30 * math.min(1, kpm / 6) + 30 * (1 - math.min(1, dpm / 80))
	if (p.diedRecently or 0) > 0 then inst = 0 p.diedRecently = 0 end -- dying is the clearest sign of struggling
	if p.shots > 0 or p.kills > 0 or p.dmgTaken > 0 then p.skill = p.skill * 0.9 + inst * 0.1 end
	p.shots, p.hits, p.kills, p.dmgTaken = p.shots * 0.5, p.hits * 0.5, 0, 0
	PlayerMem[p.id] = {skill = math.floor(p.skill + 0.5)}
end

-- danger right now: hit recently, or zombies really closing in
local function InDanger(p) return (p.recentDmg or 0) > 4 or (p.threat or 0) > 0.6 end

-- Someone close to dying and in trouble gets ONE rest (at most 25 s). Keeping health low on purpose
-- does not buy another one: it comes back only after a minute in good health.
local function NeedsProtect(p, M, now)
	local need = (p.hp < M.protect and InDanger(p)) or (p.hp < M.protect + 0.2 and p.stress > 55)
	if not need or p.chronic then return false end
	if p.reliefUsed then return now < (p.reliefUntil or 0) end
	p.reliefUsed = true
	p.reliefUntil = now + 25
	return true
end

local function BlindSector(p)
	local best, bv = 1, math.huge
	for i = 1, 8 do
		local v = p.look[i] + (Mem.look[i] or 0) * 0.05
		if v < bv then best, bv = i, v end
	end
	return best
end

---------------------------------------------------------------------------------------------------
-- Yardimcilar
---------------------------------------------------------------------------------------------------
local MOANS = {"vj_bms_zombies/moan1.wav", "vj_bms_zombies/moan2.wav", "vj_bms_zombies/moan3.wav", "vj_bms_zombies/moan4.wav", "vj_bms_zombies/moan5.wav",
	"vj_bms_zombies/alert1.wav", "vj_bms_zombies/alert2.wav", "vj_bms_zombies/alert3.wav"}

-- a zombie that really is there makes the sound (never a sound from an empty spot)
local function Voice(z, snd, level)
	if not IsValid(z) or z:Health() <= 0 then return end
	sound.Play(snd or MOANS[math_random(#MOANS)], z:GetPos() + vecUp * 50, level or 90, math_random(88, 104), 1)
end

local function YawDir(yaw)
	local r = math.rad(yaw)
	return Vector(math.cos(r), math.sin(r), 0)
end

-- Places the player saw in the last minute are known to be empty: nothing may appear there.
-- (closer than 600 to his path, or in plain view from any point of it)
-- Cheap distance pass first; then one look from each place he stood (points 40 apart), so a
-- player standing still costs one trace, not sixty.
-- each search for a spawn spot may spend only so many looks; when they run out, spots count as seen
-- (no new zombie this time) instead of a hitch on a slow machine
local lookBudget = 0
local function NearPath(pos, radius)
	local now = CurTime()
	local r2 = (radius or 600) ^ 2
	for ply, p in pairs(Prof) do
		if IsValid(ply) then
			for i = #p.trail, 1, -1 do
				local tp = p.trail[i]
				if now - tp.t > 60 then break end
				if tp.pos:DistToSqr(pos) < r2 then return true end
			end
		end
	end
	return false
end

local function SeenFromPath(pos)
	local now = CurTime()
	local target = pos + vecUp * 40
	-- each place is looked from once, however often he walked over it: walking back and forth over
	-- the same few metres must not use up the looks and make every spot count as seen
	local looked = {}
	for ply, p in pairs(Prof) do
		if IsValid(ply) then
			for i = #p.trail, 1, -1 do
				local tp = p.trail[i]
				if now - tp.t > 60 then break end
				local cell = math.floor(tp.pos.x / 40) .. " " .. math.floor(tp.pos.y / 40) .. " " .. math.floor(tp.pos.z / 64)
				if not looked[cell] then
					looked[cell] = true
					if tp.pos:DistToSqr(pos) < 2200 * 2200 then
						if lookBudget <= 0 then return true end
						lookBudget = lookBudget - 1
						local tr = BMSZS.Trace({start = tp.pos + vecUp * 64, endpos = target, mask = MASK_OPAQUE})
						if not tr or not tr.Hit then return true end
					end
				end
			end
		end
	end
	return false
end

local function NearRecentPath(pos) return NearPath(pos) or SeenFromPath(pos) end

-- with a navmesh, the spot must be connected to the player's area (no zombies in sealed rooms)
local function Connected(a, b)
	if not navmesh.IsLoaded() or not navmesh.GetNavArea then return true end
	local A = navmesh.GetNavArea(a, 200)
	local B = navmesh.GetNavArea(b, 200)
	if not A or not B then return true end
	if A == B then return true end
	local seen, queue, head = {[A] = true}, {A}, 1
	while head <= #queue and head < 800 do
		local cur = queue[head]
		head = head + 1
		for _, n in ipairs(cur:GetAdjacentAreas()) do
			if n == B then return true end
			if not seen[n] then seen[n] = true queue[#queue + 1] = n end
		end
	end
	return head >= 800 -- searched too far to tell: allow
end

local function GoodSpot(v, ply, minD, maxD)
	local d = v:Distance(ply:GetPos())
	-- cheapest checks first, the ones that need many looks last
	return d > minD and d < maxD and not NearPath(v) and BMSZS.ClearSpot(v) and not BMSZS.SeenByAnyPlayer(v)
		and not SeenFromPath(v) and Connected(v, ply:GetPos())
end

---------------------------------------------------------------------------------------------------
-- Dogma yeri: gorunmeyen, uzak, az once gecilmemis, oyuncuya yolu olan
---------------------------------------------------------------------------------------------------
local function FindSpotNear(ply, preferYaw, minD, maxD)
	local origin = ply:GetPos()
	lookBudget = 120
	-- 5: try a remembered good spot first (not the same one twice in a row)
	if math_random(1, 3) == 1 then
		local good = {}
		for k, s in pairs(Mem.spots) do if (s.score or 0) > 0 and k ~= Mem.lastSpot then good[#good + 1] = k end end
		for _ = 1, math.min(5, #good) do
			local k = good[math_random(#good)]
			local s = Mem.spots[k]
			local v = Vector(s.x, s.y, s.z)
			-- a remembered spot must still be on the wanted side
			local okSide = true
			if preferYaw then
				local a = math.deg(math.atan2(v.y - origin.y, v.x - origin.x))
				okSide = math.abs(math.AngleDifference(a, preferYaw)) < 70
			end
			if okSide and GoodSpot(v, ply, minD, maxD) then Mem.lastSpot = k return v, k end
		end
	end
	for attempt = 1, 14 do
		local yaw = preferYaw and (preferYaw + math_Rand(-55, 55)) or math_Rand(0, 360)
		if attempt > 9 then yaw = math_Rand(0, 360) end -- give up on the direction
		local cand
		if navmesh.IsLoaded() then
			local areas = navmesh.Find(origin + YawDir(yaw) * ((minD + maxD) / 2), (maxD - minD) / 2 + 200, 400, 400)
			if #areas > 0 then
				local a = areas[math_random(#areas)]
				if not a:IsUnderwater() then cand = a:GetRandomPoint() end
			end
		else
			-- no navmesh: walk a crooked path along the floor from the player, like a zombie would come
			local pos = origin + vecUp * 36
			local ang = yaw
			for leg = 1, 3 do
				local dir = YawDir(ang)
				local tr = BMSZS.Trace({start = pos, endpos = pos + dir * math_Rand(minD / 3, maxD / 2.2),
					mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 36), mask = MASK_NPCSOLID_BRUSHONLY}, true)
				if not tr or tr.StartSolid then break end -- wedged against a wall: stop here, never step through it
				local back = math.min(24, tr.HitPos:Distance(pos))
				pos = tr.HitPos - dir * back
				ang = ang + math_Rand(50, 110) * (math_random(2) == 1 and 1 or -1)
			end
			cand = BMSZS.Ground(pos)
		end
		if cand and GoodSpot(cand, ply, minD, maxD) then
			local key
			if CV.director_learn:GetBool() then
				key = SpotKey(cand)
				Mem.spots[key] = Mem.spots[key] or {x = math.floor(cand.x), y = math.floor(cand.y), z = math.floor(cand.z), score = 0}
			end
			return cand, key
		end
	end
	return nil
end

-- Open ground (a field, a big hall): nothing nearby is ever out of sight, so a zombie may appear far
-- away instead, 3500+ units off and behind everyone's back. It was never in anyone's view.
local FarSpots = setmetatable({}, {__mode = "k"})

local function OutOfEveryView(pos)
	for _, ply in ipairs(player.GetAll()) do
		if ply:Alive() then
			local d = ply:GetPos():Distance(pos)
			if d < 700 then return false end
			local eye = ply:EyePos()
			-- the sides count too: a shoulder sticking out past a corner is seen
			if BMSZS.OpenLine(ply, pos) then
				if d < 3200 then return false end
				local to = math.deg(math.atan2(pos.y - eye.y, pos.x - eye.x))
				if math.abs(math.AngleDifference(to, ply:EyeAngles().y)) < 80 then return false end
			end
		end
	end
	return true
end

local function FindSpotFar(ply)
	local origin = ply:GetPos()
	for _ = 1, 10 do
		local yaw = ply:EyeAngles().y + 180 + math_Rand(-60, 60)
		local want = origin + YawDir(yaw) * math_Rand(3500, 5500)
		local cand
		if navmesh.IsLoaded() then
			local areas = navmesh.Find(want, 600, 400, 400)
			if #areas > 0 then
				local a = areas[math_random(#areas)]
				if not a:IsUnderwater() then cand = a:GetRandomPoint() end
			end
		else
			cand = BMSZS.Ground(want)
		end
		-- far away and also nowhere near where he walked in the last minute (he saw that ground empty)
		if cand and not NearPath(cand, 1600) and BMSZS.ClearSpot(cand) and OutOfEveryView(cand) and Connected(cand, origin) then
			FarSpots[cand] = true
			return cand, nil
		end
	end
	return nil
end

local openFails = 0
local function FindSpot(ply, preferYaw, minD, maxD)
	local pos, key = FindSpotNear(ply, preferYaw, minD, maxD)
	if pos then openFails = 0 return pos, key end
	openFails = openFails + 1
	if openFails >= 2 then return FindSpotFar(ply) end
	return nil
end

local D = {phase = "calm", phaseEnd = 0, target = 10, peakTarget = 60, buildStart = 0, buildDur = 90,
	nextAction = 0, nextRelief = 0, lastAction = nil, used = {}, belowSince = nil, waveCD = 0, outageCD = 0,
	itemCD = 0, campCD = 0, eliteCD = 0, lastBoomT = -999, lastBoomPos = nil}
BMSZS = BMSZS or {}
BMSZS.D3 = D

local DZombies = {} -- director spawned zombies

-- A slot freed by a death stays taken for a few seconds: "kill the last one and a new one appears at once"
-- would show the player there is a counter behind the horde.
local SLOT_HOLD = 3
local Held = {} -- times director zombies died

local function DirectorCount()
	local now, n = CurTime(), 0
	for z in pairs(DZombies) do
		if IsValid(z) and z:Health() > 0 then n = n + 1 else DZombies[z] = nil Held[#Held + 1] = now end
	end
	for i = #Held, 1, -1 do
		if now - Held[i] < SLOT_HOLD then n = n + 1 else table.remove(Held, i) end
	end
	return n
end

local function EliteClass()
	local npcs = list.Get("NPC") or {}
	local found = {}
	for cls in pairs(npcs) do
		local l = string.lower(cls)
		if l:find("hev") and (l:find("zom") or l:find("_z")) then found[#found + 1] = cls end
	end
	return found[math_random(math.max(1, #found))]
end

-- Where a zombie that never saw the player heads. Only what this zombie itself could know:
-- a fight it could actually have heard from where it stands (remembered for 20 s), otherwise it
-- just shambles around where it is. The players' positions are never used.
local function RoamGoal(z)
	local now = CurTime()
	if not IsValid(z) then return nil end
	local zp = z:GetPos()
	if D.loudPos and now - (D.loudT or 0) < 20 and zp:Distance(D.loudPos) < (D.loudRadius or 0) * 0.8 then
		return D.loudPos, 350
	end
	local a = math_Rand(0, 360)
	return zp + YawDir(a) * math_Rand(120, 280), 60 -- at most 340 units: a shamble, not a beeline
end

local function SpawnAt(pos, key, ply, cls)
	-- spawns scheduled earlier are cancelled once the curve turns down or someone needs help
	if not Active() then return nil end -- switched off meanwhile: planned spawns are dropped
	if D.phase == "release" or D.phase == "calm" or D.protect then return nil end
	if DirectorCount() >= CV.director_max:GetInt() then return nil end -- never above the limit, whatever was planned
	-- The view may have changed since the spot was picked: look again, in the very frame of the spawn.
	-- Wait until the whole look fits in this frame's trace budget; if it still runs out, it counts as seen.
	BMSZS.WaitBudget(#player.GetAll() * BMSZS.SEE_PER_PLAYER + 3)
	if DirectorCount() >= CV.director_max:GetInt() then return nil end -- filled up while waiting
	local seen
	if FarSpots[pos] then seen = not BMSZS.NoYield(OutOfEveryView, pos)
	else seen = BMSZS.NoYield(BMSZS.SeenByAnyPlayer, pos) end
	if seen then return nil end
	cls = cls or BMSZS.PickZombieClass()
	if not cls then return nil end
	local z = ents.Create(cls)
	if not IsValid(z) then return nil end
	z:SetPos(pos)
	z:SetAngles(Angle(0, math_Rand(0, 360), 0))
	z:Spawn()
	z:Activate()
	z.BMSZS3_Spot = key
	DZombies[z] = CurTime()
	if key and Mem.spots[key] then Mem.spots[key].uses = (Mem.spots[key].uses or 0) + 1 end
	return z
end

-- order a zombie (only if it is free) to walk/run somewhere, slightly scattered
-- (goals come from RoamGoal: what the zombie heard, or its own surroundings)
-- a plan never outlives a full limit: once it is full, the rest of the plan is dropped
-- (it must not wait for a free slot and fill it the moment a zombie dies)
local function Full() return DirectorCount() >= CV.director_max:GetInt() end
-- an action plans for the free slots there are when it starts, never for slots freed while it runs
local function FreeSlots() return math.max(0, CV.director_max:GetInt() - DirectorCount()) end

local function Order(z, goal, kind, scatter)
	if not IsValid(z) or not goal then return end
	local st = BMSZS.GetZombies()[z]
	if not st or not BMSZS.Free(z) then return end
	local g = scatter and BMSZS.Scatter(goal, scatter) or goal
	BMSZS.Send(z, st, g, kind)
end

---------------------------------------------------------------------------------------------------
-- 4: Kapilar ve elektrik (sadece gercek bir sebep varken)
---------------------------------------------------------------------------------------------------
local DOORS = {prop_door_rotating = true, func_door = true, func_door_rotating = true}

local function DoorClosed(d)
	local ok, v = pcall(function()
		if d:GetClass() == "prop_door_rotating" then return d:GetInternalVariable("m_eDoorState") == 0 end
		return d:GetInternalVariable("m_toggle_state") == 1
	end)
	return ok and v == true
end

local function DoorLocked(d)
	local ok, v = pcall(function() return d:GetInternalVariable("m_bLocked") end)
	return ok and v == true
end

local function ClosedDoorsNear(pos, radius)
	local out = {}
	for _, e in ipairs(ents.FindInSphere(pos, radius)) do
		if DOORS[e:GetClass()] and DoorClosed(e) and not DoorLocked(e) then out[#out + 1] = e end
	end
	return out
end

-- A closed door with zombies on the other side: they walk up to it, pound on it, and push it open.
local Breaches = {}
local function TickBreaches(now)
	for i = #Breaches, 1, -1 do
		local b = Breaches[i]
		local door = b.door
		if not IsValid(door) or not DoorClosed(door) or now > b.untilT then
			table.remove(Breaches, i)
		else
			local at
			for _, z in ipairs(b.zombies) do
				if IsValid(z) and z:Health() > 0 and z:GetPos():Distance(b.front) < 80 then at = z break end
			end
			if at and now > b.nextPound then
				b.nextPound = now + math_Rand(1.0, 1.6)
				b.pounds = b.pounds + 1
				sound.Play("vj_bms_zombies/pound_door1.wav", door:WorldSpaceCenter(), 85, math_random(90, 110), 1)
				if at.PlaySoundSystem and math_random(1, 2) == 1 then at:PlaySoundSystem("Alert") end
				if b.pounds >= b.need then
					door:Fire("Open")
					Dbg("zombiler kapiyi zorlayip acti")
					table.remove(Breaches, i)
				end
			elseif not at then
				for _, z in ipairs(b.zombies) do
					if IsValid(z) and z:Health() > 0 and not IsValid(z:GetEnemy()) and not z:IsMoving() then BMSZS.GoTo(z, b.front) end
				end
			end
		end
	end
end

-- Any zombie that is going somewhere for a reason (heard a fight, chasing a memory, sent by the director)
-- and gets stuck at a closed door pounds on it until it gives, like zombies do.
BMSZS.OnStuck = function(z, st)
	if not Active() or not CV.director_mapchanges:GetBool() then return false end
	-- only with a real reason: a remembered prey, a noise worth it, or sent toward a fight; a wanderer just turns back
	if st.mode ~= "memory" and (st.kind == "drift" or st.kind == "swarm" or st.kind == "scent") then return false end
	local doors = ClosedDoorsNear(z:GetPos(), 220)
	local door = doors[1]
	if not door then return false end
	for _, b in ipairs(Breaches) do
		if b.door == door then
			for _, zz in ipairs(b.zombies) do if zz == z then return true end end
			b.zombies[#b.zombies + 1] = z
			return true
		end
	end
	-- the middle of the door (a rotating door's origin is its hinge), on the zombie's side, on the floor
	local dc = door:WorldSpaceCenter()
	local front = BMSZS.Ground(dc + (Vector(z:GetPos().x, z:GetPos().y, dc.z) - dc):GetNormalized() * 45)
	Breaches[#Breaches + 1] = {door = door, zombies = {z}, front = front, pounds = 0, need = math_random(3, 6), nextPound = 0, untilT = CurTime() + 60}
	BMSZS.GoTo(z, front)
	Dbg("yolu kapali kapiya takilan zombi kapiyi zorluyor")
	return true
end

local function SendLights()
	net.Start("bmszs_lights")
	net.Broadcast()
end

local function Outage(seconds)
	if BMSZS.LightsOut then return false end
	BMSZS.LightsOut = true
	-- flicker first, like failing power
	local seq = {"m", "c", "m", "b", "k", "b", "h", "b"}
	for i, st in ipairs(seq) do
		timer.Simple(i * 0.35, function() engine.LightStyle(0, st) SendLights() end)
	end
	-- emergency power comes back, flickering
	timer.Simple(#seq * 0.35 + seconds, function()
		for i, st in ipairs({"e", "b", "i", "m"}) do
			timer.Simple(i * 0.4, function() engine.LightStyle(0, st) SendLights() end)
		end
		timer.Simple(2, function() BMSZS.LightsOut = false end)
	end)
	return true
end

BMSZS.OnNoise = function(pos, radius, kind, source)
	if kind == "boom" then D.lastBoomT = CurTime() D.lastBoomPos = pos end
	if kind == "boom" or kind == "gun" or kind == "scream" then D.loudPos = pos D.loudT = CurTime() D.loudRadius = radius end
end

---------------------------------------------------------------------------------------------------
-- Eylemler
---------------------------------------------------------------------------------------------------
local function UsedRecently(name, window)
	local n = 0
	local now = CurTime()
	for _, u in ipairs(D.used) do if u.name == name and now - u.t < (window or 300) then n = n + 1 end end
	return n
end

local function MarkUsed(name)
	D.used[#D.used + 1] = {name = name, t = CurTime()}
	if #D.used > 60 then table.remove(D.used, 1) end
	D.lastAction = name
	Mem.events[name] = (Mem.events[name] or 0) + 1
end

-- "can a player see this zombie?" asked about the same zombie many times a second: remember it 1.5 s
local function ZombieSeen(z)
	local now = CurTime()
	if z.BMSZS3_SeenT and now - z.BMSZS3_SeenT < 1.5 then return z.BMSZS3_Seen end
	z.BMSZS3_SeenT = now
	z.BMSZS3_Seen = BMSZS.SeenByAnyPlayer(z:GetPos())
	return z.BMSZS3_Seen
end

-- free zombies that could have heard the last loud fight (within 20 s, inside 80% of its range)
local function Hearers()
	local out = {}
	if not D.loudPos or CurTime() - (D.loudT or 0) > 20 then return out end
	local r = (D.loudRadius or 0) * 0.8
	for z in pairs(BMSZS.GetZombies()) do
		if IsValid(z) and z:Health() > 0 and BMSZS.Free(z) and z:GetPos():Distance(D.loudPos) < r then out[#out + 1] = z end
	end
	return out
end

-- a newly placed zombie starts shambling around where it is (or toward a fight it heard).
-- legs > 1: it keeps shambling, one short leg after another, until something real (a noise, a scent,
-- a player in sight) takes over. It still knows nothing: every leg is chosen by RoamGoal.
local function Wander(z, kind, delay, legs)
	timer.Simple(delay or math_Rand(1, 4), function()
		if not IsValid(z) or z:Health() <= 0 or IsValid(z:GetEnemy()) then return end
		local st = BMSZS.GetZombies()[z]
		if legs and st and st.mode == "travel" and st.kind ~= "drift" then return end -- following something it noticed
		local g, sc = RoamGoal(z)
		if g then Order(z, g, kind or "drift", sc) end
		if legs and legs > 1 then Wander(z, kind, math_Rand(7, 11), legs - 1) end
	end)
end

local A = {} -- pressure actions (each runs as a job: long searches are spread over several frames)

-- Zombies that heard the last fight and are standing idle go and look (only what they really heard)
A.drift = {
	can = function(ply, p) return #Hearers() >= 2 end,
	weight = function() return 3 end,
	run = function(ply, p)
		local list = Hearers()
		local n = math.min(#list, math_random(2, 4))
		for i = 1, n do local goal, sc = RoamGoal(list[i]) if goal then Order(list[i], goal, "drift", sc) end end
		Dbg("dolasma: kavgayi duyan %d zombi bakmaya gidiyor", n)
		return n > 0
	end,
}

-- A few zombies appear out of sight, on the side the player watches least, and wander where they are
A.spawn = {
	can = function(ply, p) return DirectorCount() < CV.director_max:GetInt() end,
	weight = function() return 3 end,
	run = function(ply, p)
		local yaw = SectorYaw(BlindSector(p))
		local n = math.min(math_random(1, 2 + (p.skill > 65 and 1 or 0)), FreeSlots())
		local made = 0
		for _ = 1, n do
			if not IsValid(ply) or Full() then break end
			local pos, key = FindSpot(ply, yaw, 900, 2000)
			local z = pos and SpawnAt(pos, key, ply)
			if z then made = made + 1 Wander(z) end
		end
		Dbg("dogurma: %d zombi kor noktada, gorunmeden", made)
		return made > 0
	end,
}

-- Zombies standing in the way, further along the path the player is running
A.ambush = {
	can = function(ply, p) return p.speedAvg > 90 and DirectorCount() < CV.director_max:GetInt() end,
	weight = function(ply, p) return p.speedAvg > 160 and 3 or 1.5 end,
	run = function(ply, p)
		local v = ply:GetVelocity()
		local yaw = math.deg(math.atan2(v.y, v.x))
		local made = 0
		for _ = 1, math.min(math_random(2, 3), FreeSlots()) do
			if not IsValid(ply) or Full() then break end
			local pos, key = FindSpot(ply, yaw, 1000, 1800)
			if pos and SpawnAt(pos, key, ply) then made = made + 1 end
		end
		Dbg("pusu: yolun ilerisinde %d zombi bekliyor", made)
		return made > 0
	end,
}

-- A horde: they appear far away together, moan (you hear where they are), then set off together
A.wave = {
	can = function(ply, p) return CurTime() > D.waveCD and DirectorCount() < CV.director_max:GetInt() - 1 end,
	weight = function(ply, p)
		local prog = (CurTime() - D.buildStart) / math.max(1, D.buildDur)
		return (D.phase == "peak" or prog > 0.6) and 3 or 0.5
	end,
	run = function(ply, p)
		local M = Mode()
		local count = math.min(CV.director_max:GetInt() - DirectorCount(), M.wave + math.floor((p.skill - 50) / 15))
		if count < 2 then return false end
		local yaw = (math_random(1, 2) == 1) and SectorYaw(BlindSector(p)) or (ply:EyeAngles().y + 180)
		local first, key = FindSpot(ply, yaw, 1300, 2600)
		if not first then return false end
		local group = {}
		local z = SpawnAt(first, key, ply)
		if not z then return false end
		group[1] = z
		D.waveCD = CurTime() + 90
		-- the rest gather around the first one, out of sight
		local far = FarSpots[first]
		for _ = 2, count do
			if Full() then break end
			lookBudget = 60
			for _ = 1, 4 do
				local c = BMSZS.Ground(first + YawDir(math_Rand(0, 360)) * math_Rand(60, 260))
				local tr = BMSZS.Trace({start = first + vecUp * 30, endpos = c + vecUp * 30, mask = MASK_NPCSOLID_BRUSHONLY})
				if tr and tr.Fraction > 0.99 and not NearPath(c, far and 1600 or 600) and BMSZS.ClearSpot(c)
					and (far and OutOfEveryView(c) or not far and not BMSZS.SeenByAnyPlayer(c) and not SeenFromPath(c)) then
					if far then FarSpots[c] = true end
					local zz = SpawnAt(c, nil, ply)
					if zz then group[#group + 1] = zz end
					break
				end
			end
		end
		-- they moan from where they really are, a few seconds before they set off
		for i = 1, 4 do
			timer.Simple(math_Rand(1.6, 3.4), function() if group[i] then Voice(group[i]) end end)
		end
		timer.Simple(5, function()
			local g, sc = RoamGoal(group[1])
			if not g then return end
			for _, zz in ipairs(group) do Order(zz, g, "director", sc) end
		end)
		Dbg("DALGA: %d zombi toplaniyor, once inliyorlar, 5 saniye sonra yola cikiyorlar", #group)
		return true
	end,
}

-- Power fails only after a real explosion nearby (damaged wiring), never out of nowhere
A.outage = {
	can = function(ply, p)
		return CV.director_mapchanges:GetBool() and CurTime() > D.outageCD and not BMSZS.LightsOut and p.stress < 60
			and CurTime() - D.lastBoomT < 25 and D.lastBoomPos and D.lastBoomPos:Distance(ply:GetPos()) < 2500
	end,
	weight = function() return 2 end,
	run = function(ply, p)
		if not Outage(math_Rand(40, 80)) then return false end
		D.outageCD = CurTime() + 300
		Dbg("patlamadan sonra elektrik kesildi")
		return true
	end,
}

-- Camper: zombies appear around him on different sides (behind, left, right), never all at one door
A.campbreak = {
	can = function(ply, p) return p.camping and p.stress < 60 and CurTime() > D.campCD and DirectorCount() < CV.director_max:GetInt() end,
	weight = function() return 5 end,
	run = function(ply, p)
		local back = ply:EyeAngles().y + 180
		local sides = {0, 90, -90, 180}
		local group = {}
		local want = math.min(math_random(2, 4), FreeSlots())
		-- every side is tried until enough have come: one blocked side must not leave them all at one door
		for i = 1, #sides do
			if not IsValid(ply) or #group >= want or Full() then break end
			local pos, key = FindSpot(ply, back + sides[i], 650, 1100) -- close enough to hear him, still unseen
			local z = pos and SpawnAt(pos, key, ply)
			if z then group[#group + 1] = z Wander(z, nil, nil, 8) end
		end
		if #group == 0 then return false end
		D.campCD = CurTime() + 75
		Dbg("kamp kirici: %d zombi farkli yonlerde", #group)
		return true
	end,
}

-- A rare leader (HEV zombie and the like), only at the peak
A.elite = {
	can = function(ply, p) return D.phase == "peak" and CurTime() > D.eliteCD and EliteClass() ~= nil and DirectorCount() < CV.director_max:GetInt() end,
	weight = function(ply, p) return p.skill > 55 and 1 or 0.3 end,
	run = function(ply, p)
		local pos, key = FindSpot(ply, SectorYaw(BlindSector(p)), 1100, 2000)
		local z = pos and SpawnAt(pos, key, ply, EliteClass())
		if not z then return false end
		timer.Simple(0.5, function() Voice(z) end)
		Wander(z, "director", 3)
		D.eliteCD = CurTime() + 600
		Dbg("lider zombi")
		return true
	end,
}

-- Relief ----------------------------------------------------------------------------------------
local R = {}

-- Zombies sent by the director that never found the player lose interest and wander off.
-- Zombies that saw him keep coming: nothing is taken away from a real fight.
R.disperse = function(ply)
	local pos = ply:GetPos()
	local n = 0
	for z in pairs(DZombies) do
		if IsValid(z) and z:Health() > 0 and BMSZS.Free(z) and not z.BMSZS3_SawPlayer then
			local zp = z:GetPos()
			if zp:Distance(pos) > 900 and not ZombieSeen(z) then
				-- it never saw him, so it cannot know which way is "away": it just shambles off
				local g, sc = RoamGoal(z)
				Order(z, g, "drift", sc)
				n = n + 1
			end
		end
	end
	if n > 0 then Dbg("rahatlama: gormedigi oyuncuyu arayan %d zombi ilgisini kaybetti", n) end
	return n > 0
end

-- Supplies come from the dead: a zombie guard or soldier the player kills may drop what it carried
local DROPS = {
	zsecurity = {"item_healthkit", "item_ammo_pistol"},
	zhecu = {"item_healthkit", "item_ammo_smg1", "item_ammo_ar2"},
	zscientist = {"item_healthkit"},
}
local AMMO_ITEMS = {SMG1 = "item_ammo_smg1", Buckshot = "item_box_buckshot", Pistol = "item_ammo_pistol",
	AR2 = "item_ammo_ar2", ["357"] = "item_ammo_357", XBowBolt = "item_ammo_crossbow"}

hook.Add("OnNPCKilled", "BMSZS3_Drops", function(npc, attacker)
	if not Active() or not CV.director_items:GetBool() then return end
	if not IsValid(npc) or not IsValid(attacker) or not attacker:IsPlayer() then return end
	if not BMSZS.GetZombies()[npc] and not DZombies[npc] then return end
	local now = CurTime()
	if now < D.itemCD then return end
	local p = GetProf(attacker)
	local needHp, needAmmo = p.hp < 0.5, p.ammo < 0.3
	if not needHp and not needAmmo then return end
	local cls = string.lower(npc:GetClass())
	local table_
	for k, v in pairs(DROPS) do if cls:find(k) then table_ = v break end end
	if not table_ or math_random() > 0.6 then return end
	local item
	if needHp and table_[1] == "item_healthkit" and (not needAmmo or p.hp < p.ammo) then
		item = "item_healthkit"
	elseif needAmmo and #table_ > 1 then
		local wep = attacker:GetActiveWeapon()
		local want = IsValid(wep) and AMMO_ITEMS[game.GetAmmoName(wep:GetPrimaryAmmoType()) or ""]
		item = table.HasValue and table.HasValue(table_, want) and want or table_[math_random(2, #table_)]
	end
	if not item then return end
	local pos = npc:GetPos() + vecUp * 12
	D.itemCD = now + 90
	timer.Simple(0.4, function()
		local it = ents.Create(item)
		if not IsValid(it) then return end
		it:SetPos(pos)
		it:Spawn()
		Dbg("olu zombiden %s dustu", item)
	end)
end)

---------------------------------------------------------------------------------------------------
-- 2 / 3: Gerilim egrisi ve karar verme
---------------------------------------------------------------------------------------------------
-- while someone is badly hurt only small things happen: no hordes, no leaders, no camp breaking
local HEAVY = {wave = true, elite = true, campbreak = true}

local function ChoosePressure(ply, p)
	local options, total = {}, 0
	for name, a in pairs(A) do
		if name ~= D.lastAction and not (D.hurt and HEAVY[name]) and a.can(ply, p) then
			-- 5: novelty: recently used tricks lose weight fast
			local w = a.weight(ply, p) * (0.35 ^ UsedRecently(name, 300))
			if w > 0.01 then options[#options + 1] = {name, w} total = total + w end
		end
	end
	if total <= 0 then
		-- only the last trick is possible: allow it once more, never three times in a row
		local prev = D.used[#D.used - 1]
		if D.lastAction and A[D.lastAction] and not (D.hurt and HEAVY[D.lastAction]) and A[D.lastAction].can(ply, p) and not (prev and prev.name == D.lastAction) then
			return D.lastAction
		end
		return nil
	end
	local r = math_Rand(0, total)
	for _, o in ipairs(options) do
		r = r - o[2]
		if r <= 0 then return o[1] end
	end
	return options[#options][1]
end

-- An action runs as a job: its searches wait for the next frame instead of piling up in one.
-- Only one action at a time.
local function RunAction(name, ply, p)
	if D.job and not D.job.dead then return false end
	D.job = BMSZS.StartJob(function()
		local ok = A[name].run(ply, p)
		if ok ~= false then MarkUsed(name) end
	end)
	return true
end

local function SetPhase(ph, now)
	D.phase = ph
	Dbg("asama: %s", ph)
	local M = Mode()
	if ph == "build" then
		D.buildStart = now
		D.buildDur = math_Rand(M.build[1], M.build[2])
	elseif ph == "peak" then
		D.phaseEnd = now + math_Rand(M.hold[1], M.hold[2])
	elseif ph == "calm" then
		-- harder peaks earn longer rest
		local f = 0.7 + 0.6 * math_Clamp((D.peakReached or 50) / 100, 0, 1)
		D.phaseEnd = now + math_Rand(M.calm[1], M.calm[2]) * f
		D.peakReached = 0
	end
end

local function Decide(now)
	local plys = {}
	for _, ply in ipairs(player.GetAll()) do if ply:Alive() then plys[#plys + 1] = ply end end
	if #plys == 0 then return end
	local M = Mode()

	-- safety looks at the most stressed player, pressure goes to the calmest one
	local hot, cold = plys[1], plys[1]
	for _, ply in ipairs(plys) do
		if GetProf(ply).stress > GetProf(hot).stress then hot = ply end
		if GetProf(ply).stress < GetProf(cold).stress then cold = ply end
	end
	local S = GetProf(hot).stress
	local pc = GetProf(cold)
	local skill = pc.skill
	D.peakReached = math.max(D.peakReached or 0, S)

	-- someone died less than 45 s ago: no pressure, then a calm (respawning is free: a long rest per death would be
	-- a rest anyone can buy by jumping off a ledge)
	local recentDeath = false
	for _, ply in ipairs(plys) do
		local lp = GetProf(ply).lastDeath
		if lp and CurTime() - lp < 45 then recentDeath = true end
	end
	if recentDeath and (D.phase == "build" or D.phase == "peak") then SetPhase("release", now) D.belowSince = nil end

	-- phase machine
	if D.phase == "calm" then
		D.target = 10
		if now > D.phaseEnd and S < 35 and not recentDeath then
			-- every defeat in the last 10 minutes lowers the next peak: the director learns it was too much
			local lost = 0
			for _, ply in ipairs(plys) do
				for _, t in ipairs(GetProf(ply).defeats or {}) do if now - t < 600 then lost = lost + 1 end end
			end
			D.peakTarget = math_Clamp(M.peak + (skill - 50) * 0.4 - 9 * lost, 20, 100)
			SetPhase("build", now)
		end
	elseif D.phase == "build" then
		local prog = math_Clamp((now - D.buildStart) / D.buildDur, 0, 1)
		D.target = 10 + (D.peakTarget - 10) * prog
		if S >= D.peakTarget * 0.9 then SetPhase("peak", now)
		elseif now - D.buildStart > D.buildDur * 1.6 then
			-- too flat: force a big moment instead of drifting forever
			if D.lastAction ~= "wave" and not D.hurt and A.wave.can(cold, pc) then RunAction("wave", cold, pc) end
			SetPhase("peak", now)
		end
	elseif D.phase == "peak" then
		D.target = D.peakTarget
		if now > D.phaseEnd then SetPhase("release", now) D.belowSince = nil end
	elseif D.phase == "release" then
		D.target = 10
		if S < D.peakTarget * 0.45 then
			D.belowSince = D.belowSince or now
			if now - D.belowSince > 5 then SetPhase("calm", now) end
		else
			D.belowSince = nil
		end
	end

	-- Someone is close to dying AND in danger right now: never push, only help.
	-- Low health alone is not enough: there is no regeneration, so a hurt player in a quiet place
	-- would otherwise get a dead, empty world forever. Instead the curve stays lower while he is hurt.
	local protect, minHp = false, 1
	for _, ply in ipairs(plys) do
		local pp = GetProf(ply)
		if not pp.chronic then minHp = math.min(minHp, pp.hp) end
		if NeedsProtect(pp, M, now) then protect = true end
	end
	D.protect = protect
	D.hurt = minHp < 0.4
	local hurtScale = math_Clamp(0.4 + minHp, 0.5, 1)
	local err = D.target * hurtScale - S

	-- relief: in release, or when well above the curve, or when someone is about to die.
	-- Nothing magic: no new zombies, and director zombies that never found the player wander off.
	if (D.phase == "release" or err < -18 or protect) and now > D.nextRelief then
		R.disperse(hot)
		D.nextRelief = now + 8
	end

	-- pressure: only while building or at the peak, never while protecting someone
	if (D.phase == "build" or D.phase == "peak") and err > 12 and not protect and not recentDeath and now > D.nextAction
		and not (D.job and not D.job.dead) then
		local name = ChoosePressure(cold, pc)
		if name then RunAction(name, cold, pc) end
		-- the further below the curve, the sooner the next move
		local wait = M.spawnEvery * math_Clamp(1.4 - err / 60, 0.5, 1.4)
		D.nextAction = now + wait
	end
end

---------------------------------------------------------------------------------------------------
-- Ana dongu
---------------------------------------------------------------------------------------------------
-- forgotten, far away director zombies are removed so the cap is not wasted
local function Cleanup(now)
	for z, born in pairs(DZombies) do
		if not IsValid(z) or z:Health() <= 0 then DZombies[z] = nil Held[#Held + 1] = now
		elseif now - born > 60 and not IsValid(z:GetEnemy()) then
			local far = true
			for _, ply in ipairs(player.GetAll()) do
				if ply:GetPos():Distance(z:GetPos()) < 4500 then far = false break end
			end
			-- one that never found anyone in a minute (blocked somewhere, lost) also goes if nobody is near:
			-- otherwise a quiet player could fill the limit with lost zombies and freeze the director
			if not far and now - born > 60 and not z.BMSZS3_SawPlayer and BMSZS.Free(z) then
				far = true
				for _, ply in ipairs(player.GetAll()) do
					if ply:GetPos():Distance(z:GetPos()) < 1500 then far = false break end
				end
			end
			if far and not BMSZS.SeenByAnyPlayer(z:GetPos()) then z:Remove() DZombies[z] = nil end
		end
	end
end

D.phaseEnd = CurTime() + 30 -- first half minute is quiet
local lastProf = CurTime()
local tickN = 0
timer.Create("BMSZS3_Think", 0.5, 0, function()
	BMSZS.Director3 = Active()
	if not BMSZS.Noise then return end
	local now = CurTime()
	local dt = math.max(0.05, now - lastProf)
	lastProf = now
	-- the player is watched even while the director is switched off, so that when it is switched
	-- back on it still knows where he walked and looked (and does not spawn in places he just saw)
	local lowHp = false
	for _, ply in ipairs(player.GetAll()) do
		if ply:Alive() then
			UpdateProfile(ply, dt)
			local pp = GetProf(ply)
			if NeedsProtect(pp, Mode(), now) then lowHp = true end
		end
	end
	if not BMSZS.Director3 then return end
	tickN = tickN + 1
	if lowHp then D.protect = true end -- checked every half second, not only when deciding
	for ply in pairs(Prof) do if not IsValid(ply) then Prof[ply] = nil end end
	TickBreaches(now)
	for z in pairs(DZombies) do
		if IsValid(z) and IsValid(z:GetEnemy()) and z:GetEnemy():IsPlayer() then z.BMSZS3_SawPlayer = true end
	end
	if tickN % 2 == 0 then Decide(now) end
	if tickN % 20 == 0 then for _, ply in ipairs(player.GetAll()) do UpdateSkill(ply) end end
	if tickN % 10 == 0 and CV.debug:GetBool() then
		local ply = player.GetAll()[1]
		if IsValid(ply) then
			local p = GetProf(ply)
			Dbg("%s | asama %s hedef %.0f gerginlik %.0f beceri %.0f | can %.0f%% mermi %.0f%% tehdit %.1f sarilma %.1f bos ates %.2f kamp %s",
				Mode().name, D.phase, D.target, p.stress, p.skill, p.hp * 100, p.ammo * 100, p.threat, p.cornered, p.panic, tostring(p.camping))
		end
	end
	if tickN % 40 == 0 then Cleanup(now) end
	if tickN % 240 == 0 then SaveMemory() end
end)

hook.Add("InitPostEntity", "BMSZS3_Load", LoadMemory)
hook.Add("ShutDown", "BMSZS3_Save", function()
	SaveMemory()
	if BMSZS.LightsOut then engine.LightStyle(0, "m") end
end)
LoadMemory()

-- Disaridan okunabilsin (test ve hata ayiklama)
BMSZS.D3Prof = Prof
BMSZS.D3Mem = Mem
BMSZS.D3Actions = A
BMSZS.D3Relief = R
BMSZS.D3Zombies = DZombies
-- for the regression tests: "was this place in view from where he walked?" with a given look budget;
-- returns the answer and the looks left
BMSZS.D3Count = DirectorCount -- for tests: director zombies plus slots still held after a death
BMSZS.D3SeenFromPath = function(pos, budget)
	lookBudget = budget or 60
	local seen = SeenFromPath(pos)
	return seen, lookBudget
end
BMSZS.D3PlayerMem = function() return PlayerMem end
BMSZS.D3Save = SaveMemory
BMSZS.D3Load = LoadMemory

print("[Yonetici 3.0] yuklendi")
