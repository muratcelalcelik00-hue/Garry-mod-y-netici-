--[[
	Sahte dunya: eklentinin kullandigi GMod + VJ Base API'lerini saf Lua ile taklit eder.

	Her oyun (G) tamamen ayridir: kendi varliklari, zamanlayicilari, hook'lari, convar'lari, dosyalari
	ve eklentinin kendi kopyasi (dosyalar her oyunda yeni bir ortama yeniden yuklenir).

	Olcum icin dunya sunlari kaydeder (eklentiye gorunmez):
	  - eklentinin her kare cagirdigi iz (trace) sayisi ve gecici varlik yaratma sayisi
	  - eklentinin dogurdugu her zombi: zaman, yer, o an bir oyuncunun gorup gormedigi
	  - eklentinin dogmus bir zombiye SetPos cagirmasi (isinlama)
	  - eklentinin zombilere verdigi her yurume emri (SCHEDULE_GOTO_POSITION)
	  - butun Lua hatalari (hook, zamanlayici, yukleme) ve kilitlenme (komut siniri)
]]
local V = require("vector")
local MAP = require("map")
local L = require("loader")

local W = {}
local Vector, Angle = V.Vector, V.Angle
local sqrt, floor, abs, max, min = math.sqrt, math.floor, math.abs, math.max, math.min
local atan2 = math.atan2 or math.atan
local unpack = unpack or table.unpack

---------------------------------------------------------------------------------------------------
-- Sabitler (Source / GMod degerleri)
---------------------------------------------------------------------------------------------------
local C = {
	CONTENTS_EMPTY = 0, CONTENTS_SOLID = 1, CONTENTS_WINDOW = 2, CONTENTS_GRATE = 8, CONTENTS_WATER = 32,
	CONTENTS_OPAQUE = 128, CONTENTS_MOVEABLE = 16384, CONTENTS_PLAYERCLIP = 65536, CONTENTS_MONSTERCLIP = 131072,
	CONTENTS_MONSTER = 33554432, CONTENTS_DEBRIS = 67108864, CONTENTS_HITBOX = 1073741824,
	FCVAR_NONE = 0, FCVAR_ARCHIVE = 128, FCVAR_NOTIFY = 256, FCVAR_REPLICATED = 8192, FCVAR_SERVER_CAN_EXECUTE = 268435456,
	BLOOD_COLOR_RED = 0, BLOOD_COLOR_YELLOW = 1, DONT_BLEED = -1,
	IN_ATTACK = 1, IN_JUMP = 2, IN_DUCK = 4, IN_FORWARD = 8, IN_BACK = 16, IN_USE = 32, IN_SPEED = 131072, IN_WALK = 262144,
	DMG_GENERIC = 0, DMG_CRUSH = 1, DMG_BULLET = 2, DMG_SLASH = 4, DMG_BURN = 8, DMG_FALL = 32, DMG_BLAST = 64, DMG_CLUB = 128,
	NAV_NONE = -1, NAV_GROUND = 0, NAV_JUMP = 1, NAV_FLY = 2, NAV_CLIMB = 3,
}
C.MASK_SOLID_BRUSHONLY = C.CONTENTS_SOLID + C.CONTENTS_MOVEABLE + C.CONTENTS_WINDOW + C.CONTENTS_GRATE
C.MASK_NPCSOLID_BRUSHONLY = C.MASK_SOLID_BRUSHONLY + C.CONTENTS_MONSTERCLIP
C.MASK_NPCSOLID = C.MASK_NPCSOLID_BRUSHONLY + C.CONTENTS_MONSTER
C.MASK_SOLID = C.MASK_SOLID_BRUSHONLY + C.CONTENTS_MONSTER
C.MASK_PLAYERSOLID = C.MASK_SOLID + C.CONTENTS_PLAYERCLIP
C.MASK_OPAQUE = C.CONTENTS_SOLID + C.CONTENTS_MOVEABLE + C.CONTENTS_OPAQUE
C.MASK_VISIBLE = C.MASK_OPAQUE
C.MASK_SHOT = C.CONTENTS_SOLID + C.CONTENTS_MOVEABLE + C.CONTENTS_MONSTER + C.CONTENTS_WINDOW + C.CONTENTS_DEBRIS + C.CONTENTS_HITBOX
C.MASK_ALL = 4294967295
W.C = C

-- Lua 5.1'de bit kutuphanesi yok: 32 bitlik saf Lua surumu
local bitlib = {}
local function tobits(a) a = a % 4294967296 if a < 0 then a = a + 4294967296 end return a end
function bitlib.band(a, b, ...)
	a, b = tobits(a), tobits(b)
	local r, p = 0, 1
	for _ = 1, 32 do
		local x, y = a % 2, b % 2
		if x == 1 and y == 1 then r = r + p end
		a, b, p = (a - x) / 2, (b - y) / 2, p * 2
	end
	if ... then return bitlib.band(r, ...) end
	return r
end
function bitlib.bor(a, b, ...)
	a, b = tobits(a), tobits(b or 0)
	local r, p = 0, 1
	for _ = 1, 32 do
		local x, y = a % 2, b % 2
		if x == 1 or y == 1 then r = r + p end
		a, b, p = (a - x) / 2, (b - y) / 2, p * 2
	end
	if ... then return bitlib.bor(r, ...) end
	return r
end
function bitlib.bnot(a) return 4294967295 - tobits(a) end
function bitlib.lshift(a, n) return tobits(a * 2 ^ n) end
function bitlib.rshift(a, n) return floor(tobits(a) / 2 ^ n) end
W.bit = bitlib
local function hasBit(mask, b) return floor((mask or 0) / b) % 2 == 1 end

---------------------------------------------------------------------------------------------------
-- Rastgele sayi: dunyanin kendi ureteci (eklentinin math.random'una dokunmaz)
---------------------------------------------------------------------------------------------------
local function newRng(seed)
	local s = (floor(seed or 1) % 2147483646) + 1
	local r = {}
	function r.next() s = (s * 16807) % 2147483647 return s / 2147483647 end
	function r.range(a, b) return a + (b - a) * r.next() end
	function r.int(a, b) return a + floor(r.next() * (b - a + 1)) end
	return r
end
W.newRng = newRng

---------------------------------------------------------------------------------------------------
-- JSON (util.TableToJSON / util.JSONToTable)
---------------------------------------------------------------------------------------------------
local function jsonEncode(v, seen)
	local t = type(v)
	if t == "nil" then return "null"
	elseif t == "boolean" then return v and "true" or "false"
	elseif t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then return "null" end
		if v == floor(v) and abs(v) < 1e15 then return string.format("%d", v) end
		return string.format("%.17g", v)
	elseif t == "string" then
		return '"' .. v:gsub('[%c"\\]', function(c)
			local map = {['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t"}
			return map[c] or string.format("\\u%04x", c:byte())
		end) .. '"'
	elseif t == "table" then
		seen = seen or {}
		if seen[v] then error("JSON: dongusel tablo") end
		seen[v] = true
		local n = #v
		local isArr = true
		local cnt = 0
		for k in pairs(v) do
			cnt = cnt + 1
			if type(k) ~= "number" or k < 1 or k > n or k ~= floor(k) then isArr = false end
		end
		local out = {}
		if isArr and cnt == n then
			for i = 1, n do out[i] = jsonEncode(v[i], seen) end
			seen[v] = nil
			return "[" .. table.concat(out, ",") .. "]"
		end
		for k, x in pairs(v) do
			if type(x) ~= "function" and type(x) ~= "userdata" then
				out[#out + 1] = jsonEncode(tostring(k)) .. ":" .. jsonEncode(x, seen)
			end
		end
		table.sort(out)
		seen[v] = nil
		return "{" .. table.concat(out, ",") .. "}"
	end
	return "null"
end

local function jsonDecode(s)
	local i = 1
	local function ws() i = s:find("[^%s]", i) or #s + 1 end
	local val
	local function str()
		i = i + 1
		local out = {}
		while true do
			local c = s:sub(i, i)
			if c == "" then error("JSON: bitmeyen metin") end
			if c == '"' then i = i + 1 break end
			if c == "\\" then
				local e = s:sub(i + 1, i + 1)
				local map = {n = "\n", r = "\r", t = "\t", b = "\b", f = "\f", ['"'] = '"', ["\\"] = "\\", ["/"] = "/"}
				if e == "u" then
					out[#out + 1] = string.char(tonumber(s:sub(i + 2, i + 5), 16) % 256)
					i = i + 6
				else
					out[#out + 1] = map[e] or e
					i = i + 2
				end
			else
				out[#out + 1] = c
				i = i + 1
			end
		end
		return table.concat(out)
	end
	val = function()
		ws()
		local c = s:sub(i, i)
		if c == "{" then
			i = i + 1
			local t = {}
			ws()
			if s:sub(i, i) == "}" then i = i + 1 return t end
			while true do
				ws()
				local k = str()
				ws()
				if s:sub(i, i) ~= ":" then error("JSON: ':' bekleniyordu") end
				i = i + 1
				local v = val()
				-- GMod: sayiya benzeyen anahtarlar sayiya donusur
				local nk = tonumber(k)
				t[nk or k] = v
				ws()
				local d = s:sub(i, i)
				i = i + 1
				if d == "}" then break end
				if d ~= "," then error("JSON: ',' bekleniyordu") end
			end
			return t
		elseif c == "[" then
			i = i + 1
			local t = {}
			ws()
			if s:sub(i, i) == "]" then i = i + 1 return t end
			while true do
				t[#t + 1] = val()
				ws()
				local d = s:sub(i, i)
				i = i + 1
				if d == "]" then break end
				if d ~= "," then error("JSON: ',' bekleniyordu") end
			end
			return t
		elseif c == '"' then return str()
		elseif s:sub(i, i + 3) == "true" then i = i + 4 return true
		elseif s:sub(i, i + 4) == "false" then i = i + 5 return false
		elseif s:sub(i, i + 3) == "null" then i = i + 4 return nil
		else
			local num = s:match("^-?%d+%.?%d*[eE]?[%+%-]?%d*", i)
			if not num or num == "" then error("JSON: beklenmeyen karakter") end
			i = i + #num
			return tonumber(num)
		end
	end
	local ok, r = pcall(val)
	if ok then return r end
	return nil
end
W.jsonEncode, W.jsonDecode = jsonEncode, jsonDecode

---------------------------------------------------------------------------------------------------
-- Siniflar
---------------------------------------------------------------------------------------------------
local ZOMBIE_CLASSES = {
	"npc_vj_bms_zscientist", "npc_vj_bms_zscientist_nc", "npc_vj_bms_zsecurity", "npc_vj_bms_zsecurity_nc",
	"npc_vj_bms_zhecu", "npc_vj_bms_zhecu_nc", "npc_vj_bms_zscientistto", "npc_vj_bms_zsecurityto", "npc_vj_bms_zhecuto",
	"npc_vj_bms_zhev",
}
local NPC_CLASSES = {}
for _, c in ipairs(ZOMBIE_CLASSES) do NPC_CLASSES[c] = true end
W.ZOMBIE_CLASSES = ZOMBIE_CLASSES
local ITEM_PREFIX = "item_"

---------------------------------------------------------------------------------------------------
-- Oyun
---------------------------------------------------------------------------------------------------
local Game = {}
Game.__index = Game

local ADDON_ROOT = "bms_zombie_senses/lua/autorun/"
W.ADDON_FILES = {
	ADDON_ROOT .. "bms_zombie_senses_cvars.lua",
	ADDON_ROOT .. "client/bms_zombie_senses_menu.lua",
	ADDON_ROOT .. "server/bms_zombie_senses.lua",
	ADDON_ROOT .. "server/bms_zombie_senses_director3.lua",
}

-- Entity metatablolari
local ENT, NPC, PLY, WEP = {}, {}, {}, {}
local function inherit(child, parent)
	setmetatable(child, {__index = parent})
	child.__index = child
end
ENT.__index = ENT
inherit(NPC, ENT)
inherit(PLY, ENT)
inherit(WEP, ENT)
W.ENT, W.NPC, W.PLY = ENT, NPC, PLY

-- NULL varlik: GMod'daki gibi her yontemi hata verir, sadece IsValid false doner
local NULLMETA = {}
local NULL = setmetatable({}, NULLMETA)
NULLMETA.__index = function(_, k)
	if k == "IsValid" then return function() return false end end
	if k == "IsPlayer" or k == "IsNPC" then return function() return false end end
	return function() error("Tried to use a NULL entity!", 2) end
end
NULLMETA.__tostring = function() return "[NULL Entity]" end
W.NULL = NULL

local function isEntity(e) return type(e) == "table" and (e == NULL or e._isEnt == true) end
local function IsValidEnt(e)
	return e ~= nil and type(e) == "table" and e.IsValid ~= nil and e:IsValid()
end
W.IsValid = IsValidEnt

function W.newGame(opts)
	opts = opts or {}
	local G = setmetatable({}, Game)
	G.opts = opts
	G.seed = opts.seed or 1
	G.rng = newRng(G.seed * 7919 + 17)
	G.dt = opts.dt or 0.1
	G.now = 1.0
	G.frame = 0
	G.navLoaded = opts.nav ~= false
	G.ents, G.players, G.npcs = {}, {}, {}
	G.nextEntId = 1
	G.removeQueue = {}
	G.timers, G.namedTimers, G.timerSeq = {}, {}, 0
	G.hooks = {}
	G.convars, G.cvarCallbacks = {}, {}
	G.files = {}
	G.log = {}
	G.errors = {}
	G.sounds = 0
	G.lightStyles = {}
	G.netMessages = 0
	G.instr, G.instrLimit, G.depth = 0, opts.instrLimit or 20000, 0
	G.addonLoaded = false
	-- olcumler
	G.stats = {
		traces = 0, frameTraces = 0, frameTemp = 0, tempEnts = 0,
		spawns = {}, setposViolations = {}, orders = {}, removedSeen = 0,
		frames = {}, -- {t, traces, temp}
	}
	G.recordFrames = opts.recordFrames
	G.orderObservers = {}
	G.spawnObservers = {}
	G.frameObservers = {}
	G.navAreaObj = {}
	math.randomseed(G.seed)
	G.env = G:buildEnv()
	return G
end

function Game:addError(where, msg)
	self.errors[#self.errors + 1] = {t = self.now, where = where, msg = tostring(msg)}
end

-- Eklenti kodunu korumali calistirir: hata sayilir, oyun durmaz. Komut siniri kilitlenmeyi yakalar.
local KILIT = "KILITLENME: tek bir cagrida komut siniri asildi"
function Game:protect(where, fn, ...)
	if self.depth == 0 then self.instr = 0 end
	self.depth = self.depth + 1
	local res = {pcall(fn, ...)}
	self.depth = self.depth - 1
	if not res[1] then
		self:addError(where, res[2])
		return nil
	end
	return unpack(res, 2)
end

function Game:installInstrHook()
	local G = self
	G.instrHookFn = function()
		G.instr = G.instr + 1
		if G.instr > G.instrLimit and G.depth > 0 then
			G.instr = -1e12
			error(KILIT, 2)
		end
	end
	debug.sethook(G.instrHookFn, "", 1000)
end

function Game:removeInstrHook() debug.sethook() end

---------------------------------------------------------------------------------------------------
-- Varliklar
---------------------------------------------------------------------------------------------------
function Game:newEntity(class, meta)
	local e = setmetatable({}, meta or ENT)
	e._isEnt = true
	e._G = self
	e._id = self.nextEntId
	self.nextEntId = self.nextEntId + 1
	e._class = class
	e._pos = Vector(0, 0, 0)
	e._ang = Angle(0, 0, 0)
	e._valid = true
	e._hp, e._maxhp = 100, 100
	e._vel = Vector(0, 0, 0)
	e._spawned = false
	self.ents[#self.ents + 1] = e
	return e
end

function ENT:IsValid() return self._valid == true end
function ENT:GetClass() return self._class end
function ENT:EntIndex() return self._id end
function ENT:IsPlayer() return false end
function ENT:IsNPC() return false end
function ENT:IsWorld() return false end
function ENT:IsNextBot() return false end
function ENT:GetPos() return Vector(self._pos.x, self._pos.y, self._pos.z) end
function ENT:SetPos(p)
	if self._spawned and self._isZombie and self._G.addonLoaded then
		local G = self._G
		G.stats.setposViolations[#G.stats.setposViolations + 1] = {t = G.now, ent = self, from = self:GetPos(), to = Vector(p)}
	end
	self._pos = Vector(p.x, p.y, p.z)
end
ENT.SetNetworkOrigin = ENT.SetPos
ENT.SetLocalPos = ENT.SetPos
function ENT:GetAngles() return Angle(self._ang) end
function ENT:SetAngles(a) self._ang = Angle(a) end
function ENT:EyeAngles() return Angle(self._ang) end
function ENT:Health() return self._hp end
function ENT:GetMaxHealth() return self._maxhp end
function ENT:SetHealth(h) self._hp = h end
function ENT:SetMaxHealth(h) self._maxhp = h end
function ENT:EyePos() return self._pos + Vector(0, 0, 64) end
function ENT:WorldSpaceCenter() return self._pos + Vector(0, 0, 36) end
function ENT:GetVelocity() return Vector(self._vel) end
function ENT:GetOwner() return NULL end
function ENT:GetParent() return NULL end
function ENT:GetTable() return self end
function ENT:Fire() end
function ENT:Input() end
function ENT:SetKeyValue() end
function ENT:GetInternalVariable() return nil end
function ENT:GetBloodColor() return C.BLOOD_COLOR_RED end
function ENT:OBBMins() return Vector(-16, -16, 0) end
function ENT:OBBMaxs() return Vector(16, 16, 72) end
function ENT:IsOnGround() return true end
function ENT:WaterLevel() return 0 end
function ENT:GetModel() return "models/" .. self._class .. ".mdl" end
function ENT:Activate() end
function ENT:SetModel() end
function ENT:DropToFloor() end
function ENT:EmitSound() end
function ENT:GetActiveWeapon() return NULL end
function ENT:Spawn()
	local G = self._G
	if self._spawned then return end
	self._spawned = true
	if self._isZombie then
		G:initZombie(self)
		if G.addonLoaded then
			local rec = {t = G.now, ent = self, pos = self:GetPos(), class = self._class}
			rec.seenBy, rec.seenDist = G:visibleToAnyPlayer(self._pos)
			rec.nearest = G:nearestPlayerDist(self._pos)
			G.stats.spawns[#G.stats.spawns + 1] = rec
			for _, f in ipairs(G.spawnObservers) do f(rec) end
		end
	end
	G:runHook("OnEntityCreated", self)
end
function ENT:Remove()
	if not self._valid or self._removing then return end
	self._removing = true
	local q = self._G.removeQueue
	q[#q + 1] = self
end
ENT.__tostring = function(e) return "Entity [" .. e._id .. "][" .. e._class .. "]" end

-- Silah
function WEP:Clip1() return self._clip end
function WEP:GetMaxClip1() return self._maxClip end
function WEP:GetPrimaryAmmoType() return self._ammoType end
function WEP:GetSecondaryAmmoType() return -1 end
function WEP:Clip2() return -1 end

---------------------------------------------------------------------------------------------------
-- Oyuncu
---------------------------------------------------------------------------------------------------
function Game:addPlayer(spec)
	spec = spec or {}
	local p = self:newEntity("player", PLY)
	p._name = spec.name or ("Bot" .. (#self.players + 1))
	p._steam = "765611980000000" .. string.format("%02d", #self.players + 1)
	p._spawnPos = Vector(spec.x or 512, spec.y or 512, 0)
	p._pos = Vector(p._spawnPos)
	p._ang = Angle(0, spec.yaw or 0, 0)
	p._hp, p._maxhp = spec.hp or 100, 100
	p._alive = spec.alive ~= false
	p._crouch, p._sprint, p._walkKey, p._flash = false, false, false, false
	p._bot = spec.bot
	p._respawn = spec.respawn == nil and 4 or spec.respawn
	p._spawned = true
	p._accuracy = spec.accuracy or 0.5
	p._ammoReserve = spec.ammo or 9999
	local w = self:newEntity("weapon_smg1", WEP)
	w._clip, w._maxClip, w._ammoType = 45, 45, 4
	w._spawned = true
	p._weapon = w
	p._nextShot, p._nextStep, p._lastShotT = 0, 0, -999
	p._route, p._routeGoal = nil, nil
	p.VJ_SD_InvestTime, p.VJ_SD_InvestLevel = 0, 0
	self.players[#self.players + 1] = p
	if self.addonLoaded then self:runHook("OnEntityCreated", p) self:runHook("PlayerInitialSpawn", p) end
	return p
end

function Game:removePlayer(p)
	for i, q in ipairs(self.players) do if q == p then table.remove(self.players, i) break end end
	self:runHook("PlayerDisconnected", p)
	p:Remove()
	if p._weapon then p._weapon:Remove() end
end

function PLY:IsPlayer() return true end
function PLY:Alive() return self._alive end
function PLY:Nick() return self._name end
PLY.Name = PLY.Nick
function PLY:SteamID64() return self._steam end
function PLY:SteamID() return "STEAM_0:0:" .. self._steam end
function PLY:UniqueID() return self._steam end
function PLY:IsBot() return true end
function PLY:EyePos() return self._pos + Vector(0, 0, self._crouch and 28 or 64) end
function PLY:EyeAngles() return Angle(self._ang) end
function PLY:GetAimVector() return self._ang:Forward() end
function PLY:Crouching() return self._crouch end
function PLY:KeyDown(k) return (k == C.IN_WALK and self._walkKey) or (k == C.IN_DUCK and self._crouch) or (k == C.IN_SPEED and self._sprint) or false end
function PLY:IsSprinting() return self._sprint and self._vel:Length2D() > 250 end
function PLY:FlashlightIsOn() return self._flash end
function PLY:GetActiveWeapon() return (self._alive and self._weapon) or NULL end
function PLY:GetAmmoCount(t) return (t == 4) and self._ammoReserve or 0 end
function PLY:Armor() return 0 end
function PLY:InVehicle() return false end
function PLY:GetObserverMode() return self._alive and 0 or 5 end

---------------------------------------------------------------------------------------------------
-- VJ zombi (VJ Base creature taklidi)
---------------------------------------------------------------------------------------------------
local Z = {
	sight = 6500,      -- ENT.SightDistance
	fovCos = math.cos(math.rad(156 / 2)), -- ENT.SightAngle = 156
	enemyTimeout = 15, -- ENT.EnemyTimeout
	walk = 60, run = 150,
	meleeDist = 70, meleeDamage = 10, meleeDelay = 0.6, meleeCooldown = 1.2,
	investMul = 9,     -- ENT.InvestigateSoundMultiplier
	thinkEvery = 0.3,
}
W.ZOMBIE = Z

function Game:createZombie(class, x, y, yaw)
	local z = self:newEntity(class or "npc_vj_bms_zscientist", NPC)
	z._isZombie = true
	z._pos = Vector(x or 0, y or 0, 0)
	z._ang = Angle(0, yaw or 0, 0)
	self.npcs[#self.npcs + 1] = z
	return z
end

-- VJ Base'in her NPC'de kurdugu alanlar (gercek isimlerle)
function Game:initZombie(z)
	z.IsVJBaseSNPC = true
	z.VJ_NPC_Class = {"CLASS_ZOMBIE"}
	z.Dead = false
	z.VJ_Controlled = false
	z.IsFollowing = false
	z.HasSounds = true
	z.EnemyData = {Target = NULL, Visible = false, VisibleTime = 0, VisiblePos = Vector(0, 0, 0), Distance = 0}
	z.NextIdleTime, z.NextWanderTime, z.NextInvestigationMove = 0, 0, 0
	z.AnimLockTime, z.AttackAnimTime, z.PauseAttacks = 0, 0, false
	z.FollowData = {Moving = false}
	z.MedicData = {Status = false}
	z._enemy = NULL
	z._lastPos = Vector(0, 0, 0)
	z._path, z._speed = nil, Z.walk
	z._nextThink = self.now + self.rng.range(0, Z.thinkEvery)
	z._nextAttack = 0
	z._pendingHit = nil
	z._lastSeenEnemy = -999
	z._nextChasePath = 0
	z._sawPlayers = {}
end

function NPC:IsNPC() return true end
function NPC:EyePos() return self._pos + Vector(0, 0, 60) end
function NPC:GetEnemy() return self._enemy end
function NPC:SetEnemy(e) self._enemy = e or NULL end
function NPC:GetNavType() return C.NAV_GROUND end
function NPC:GetLastPosition() return Vector(self._lastPos) end
function NPC:SetLastPosition(p) self._lastPos = Vector(p.x, p.y, p.z) end
function NPC:IsMoving() return self._path ~= nil end
function NPC:StopMoving() self._path = nil end
function NPC:ClearSchedule() self._path = nil end
function NPC:IsCurrentSchedule() return false end
function NPC:GetBloodColor() return C.BLOOD_COLOR_YELLOW end

-- ENT:IsBusy(checkType): VJ Base ai/core.lua ile ayni mantik
function NPC:IsBusy(checkType)
	local checkAll = not checkType
	if checkAll then
		if self.FollowData.Moving or self.MedicData.Status then return true end
	elseif checkType == "Behaviors" then
		return self.FollowData.Moving or self.MedicData.Status
	end
	if checkAll or checkType == "Activities" then
		if self.PauseAttacks then return true end
		local t = self._G.now
		if self.AnimLockTime > t or self.AttackAnimTime > t then return true end
		local nav = self:GetNavType()
		return nav == C.NAV_JUMP or nav == C.NAV_CLIMB
	end
	return false
end

function NPC:PlaySoundSystem(sdSet)
	if not self.HasSounds or not sdSet then return false end
	self.CurrentSpeechSound = {set = sdSet, t = self._G.now}
	self._G.sounds = self._G.sounds + 1
	return true
end

local function startPath(z, goal, speed)
	local G = z._G
	local pts = MAP.route(z._pos.x, z._pos.y, goal.x, goal.y)
	if not pts then z._path = nil return false end
	z._path, z._pathI, z._speed = pts, 1, speed
	return true
end

-- ENT:SCHEDULE_GOTO_POSITION(moveTask, customFunc): yol GetLastPosition'a
function NPC:SCHEDULE_GOTO_POSITION(moveTask, customFunc)
	local G = self._G
	local schedule = {Name = "SCHEDULE_GOTO_POSITION", Tasks = {}, EngTask = function(s, n, v) s.Tasks[#s.Tasks + 1] = {n, v} end}
	if customFunc then customFunc(schedule) end
	local goal = self:GetLastPosition()
	if not G.internalCall then
		local rec = {t = G.now, ent = self, goal = goal, from = self:GetPos(), task = moveTask, hadEnemy = IsValidEnt(self._enemy)}
		G.stats.orders[#G.stats.orders + 1] = rec
		for _, f in ipairs(G.orderObservers) do f(rec) end
	end
	if IsValidEnt(self._enemy) then return end -- VJ: dusmani varken kendi kovalamasi baskin
	startPath(self, goal, moveTask == "TASK_RUN_PATH" and Z.run or Z.walk)
end

function NPC:SCHEDULE_FACE(faceTask)
	if faceTask == "TASK_FACE_LASTPOSITION" then
		local d = self._lastPos - self._pos
		if d:Length2D() > 1 then self._ang = Angle(0, math.deg(atan2(d.y, d.x)), 0) end
	end
end

---------------------------------------------------------------------------------------------------
-- Gorus (dunyanin kendi izleri: eklentinin iz sayacina girmez)
---------------------------------------------------------------------------------------------------
function Game:clearLine(a, b)
	local f, solid = MAP.traceLine(a.x, a.y, a.z, b.x, b.y, b.z)
	return not solid and f >= 1
end

-- Bir oyuncunun gercekten gorebildigi nokta mi? (120 derece gorus konisi, govdenin 5 noktasi)
W.PLAYER_FOV = 120
local fovCosPlayer = math.cos(math.rad(W.PLAYER_FOV / 2))
function Game:playerSees(ply, pos)
	if not ply._alive then return false end
	local eye = ply:EyePos()
	local fwd = ply._ang:Forward()
	local pts = {Vector(0, 0, 8), Vector(0, 0, 36), Vector(0, 0, 68), Vector(14, 0, 36), Vector(-14, 0, 36), Vector(0, 14, 36), Vector(0, -14, 36)}
	for _, o in ipairs(pts) do
		local q = pos + o
		local d = q - eye
		local len = d:Length()
		if len < 48 then return true, len end
		if len < 10000 and (d.x * fwd.x + d.y * fwd.y + d.z * fwd.z) / len >= fovCosPlayer and self:clearLine(eye, q) then
			return true, len
		end
	end
	return false
end

function Game:visibleToAnyPlayer(pos)
	for _, p in ipairs(self.players) do
		local ok, d = self:playerSees(p, pos)
		if ok then return p, d end
	end
	return nil
end

function Game:nearestPlayerDist(pos)
	local best = math.huge
	for _, p in ipairs(self.players) do
		if p._alive then best = min(best, p._pos:Distance(pos)) end
	end
	return best
end

-- zombi oyuncuyu goruyor mu (VJ: SightDistance + SightAngle + gorus hatti)
function Game:zombieSees(z, ply)
	if not ply._alive then return false end
	local d = z._pos:Distance(ply._pos)
	if d > Z.sight then return false end
	if d > 100 then
		local fwd = z._ang:Forward()
		local dir = (ply._pos - z._pos)
		local l = dir:Length2D()
		if l > 0 and (fwd.x * dir.x + fwd.y * dir.y) / l < Z.fovCos then return false end
	end
	local eye = z:EyePos()
	return self:clearLine(eye, ply._pos + Vector(0, 0, ply._crouch and 30 or 50))
		or self:clearLine(eye, ply:EyePos())
end

---------------------------------------------------------------------------------------------------
-- Hasar
---------------------------------------------------------------------------------------------------
local DMG = {}
DMG.__index = DMG
local function newDamage(amount, attacker, inflictor, dtype, pos)
	return setmetatable({_d = amount, _a = attacker or NULL, _i = inflictor or attacker or NULL, _t = dtype or 0, _p = pos or Vector(0, 0, 0)}, DMG)
end
function DMG:GetDamage() return self._d end
function DMG:SetDamage(d) self._d = d end
function DMG:ScaleDamage(s) self._d = self._d * s end
function DMG:GetAttacker() return self._a end
function DMG:GetInflictor() return self._i end
function DMG:GetDamageType() return self._t end
function DMG:IsDamageType(t) return hasBit(self._t, t) end
function DMG:IsExplosionDamage() return hasBit(self._t, C.DMG_BLAST) end
function DMG:IsBulletDamage() return hasBit(self._t, C.DMG_BULLET) end
function DMG:IsFallDamage() return hasBit(self._t, C.DMG_FALL) end
function DMG:GetDamagePosition() return Vector(self._p) end
function DMG:GetReportedPosition() return Vector(self._p) end
W.newDamage = newDamage

function Game:damage(target, amount, attacker, dtype, pos)
	if not target._valid then return end
	if target._isZombie and target.Dead then return end
	if target._class == "player" and not target._alive then return end
	local dmg = newDamage(amount, attacker, attacker, dtype, pos or target:WorldSpaceCenter())
	if self:runHook("EntityTakeDamage", target, dmg) == true then return end
	local taken = dmg:GetDamage()
	target._hp = target._hp - taken
	self:runHook("PostEntityTakeDamage", target, dmg, true)
	if target._class == "player" then
		self:runHook("PlayerHurt", target, attacker or NULL, math.max(0, target._hp), taken)
		if target._hp <= 0 then self:killPlayer(target, attacker) end
	elseif target._isZombie then
		if IsValidEnt(attacker) and attacker._class == "player" and not IsValidEnt(target._enemy) then
			target._enemy = attacker -- VJ: vurulan NPC saldirgana doner
			target._lastSeenEnemy = self.now
		end
		if target._hp <= 0 then
			target.Dead = true
			target._path = nil
			self:runHook("OnNPCKilled", target, attacker or NULL, attacker or NULL)
			target:Remove()
		end
	end
end

function Game:killPlayer(p, attacker)
	p._hp = 0
	p._alive = false
	p._diedAt = self.now
	p._route = nil
	self:runHook("DoPlayerDeath", p, attacker or NULL, newDamage(0, attacker))
	self:runHook("PlayerDeath", p, attacker or NULL, attacker or NULL)
end

function Game:respawnPlayer(p, pos)
	p._alive = true
	p._hp = 100
	p._pos = Vector(pos or p._spawnPos)
	p._route = nil
	p._weapon._clip = p._weapon._maxClip
	self:runHook("PlayerSpawn", p)
end

---------------------------------------------------------------------------------------------------
-- Hook'lar ve zamanlayicilar
---------------------------------------------------------------------------------------------------
function Game:runHook(event, ...)
	local list = self.hooks[event]
	if not list or not self.addonLoaded then return nil end
	-- dongu sirasinda eklenen/silinen hook'lar bu turu bozmaz
	local snapshot = {}
	for i, h in ipairs(list) do snapshot[i] = h end
	for _, h in ipairs(snapshot) do
		if not h.removed then
			local a, b, c = self:protect("hook " .. event .. "/" .. tostring(h.name), h.fn, ...)
			if a ~= nil then return a, b, c end
		end
	end
	return nil
end

function Game:addTimer(delay, fn, name, reps)
	self.timerSeq = self.timerSeq + 1
	local t = {t = self.now + math.max(0, delay or 0), fn = fn, name = name, reps = reps or 1, delay = delay or 0, seq = self.timerSeq, frame = self.frame, done = 0}
	if name then
		if self.namedTimers[name] then self.namedTimers[name].dead = true end
		self.namedTimers[name] = t
	end
	self.timers[#self.timers + 1] = t
	return t
end

function Game:runTimers()
	local due = {}
	local keep = {}
	for _, t in ipairs(self.timers) do
		if t.dead then
			-- silinmis
		elseif t.t <= self.now + 1e-9 and t.frame < self.frame then
			due[#due + 1] = t
			keep[#keep + 1] = t
		else
			keep[#keep + 1] = t
		end
	end
	self.timers = keep
	table.sort(due, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.seq < b.seq end)
	for _, t in ipairs(due) do
		if not t.dead then
			t.done = t.done + 1
			if t.reps > 0 and t.done >= t.reps then
				t.dead = true
				if t.name and self.namedTimers[t.name] == t then self.namedTimers[t.name] = nil end
			else
				t.t = self.now + t.delay
			end
			self:protect("timer " .. tostring(t.name or "Simple"), t.fn)
		end
	end
	local alive = {}
	for _, t in ipairs(self.timers) do if not t.dead then alive[#alive + 1] = t end end
	self.timers = alive
end

---------------------------------------------------------------------------------------------------
-- ConVar
---------------------------------------------------------------------------------------------------
local CVAR = {}
CVAR.__index = CVAR
function CVAR:GetString() return tostring(self.value) end
function CVAR:GetFloat() return tonumber(self.value) or 0 end
function CVAR:GetInt() local n = tonumber(self.value) or 0 return n >= 0 and floor(n) or -floor(-n) end
function CVAR:GetBool() return self:GetInt() ~= 0 end
function CVAR:GetDefault() return self.default end
function CVAR:GetName() return self.name end
function CVAR:GetHelpText() return self.help or "" end

function Game:setConVar(name, value)
	local cv = self.convars[name]
	if not cv then
		cv = setmetatable({name = name, value = tostring(value), default = tostring(value)}, CVAR)
		self.convars[name] = cv
		return
	end
	local old = cv.value
	cv.value = tostring(value)
	for _, cb in pairs(self.cvarCallbacks[name] or {}) do self:protect("cvar " .. name, cb, name, old, cv.value) end
end

---------------------------------------------------------------------------------------------------
-- Eklentiye gorunen GMod ortami
---------------------------------------------------------------------------------------------------
local function shallowCopy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end

-- GMod'un string kutuphanesine ekledikleri (gercek string tablosuna da eklenir: s:StartWith icin)
string.StartWith = string.StartWith or function(s, p) return s:sub(1, #p) == p end
string.EndsWith = string.EndsWith or function(s, p) return p == "" or s:sub(-#p) == p end
string.Trim = string.Trim or function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
string.Explode = string.Explode or function(sep, s)
	local out = {}
	for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
	return out
end

function Game:buildEnv()
	local G = self
	local env = {}
	-- standart Lua
	for _, k in ipairs({"assert", "error", "ipairs", "next", "pairs", "pcall", "rawequal", "rawget", "rawset", "select",
		"setmetatable", "getmetatable", "tonumber", "tostring", "type", "unpack", "xpcall", "coroutine", "os", "_VERSION"}) do
		env[k] = _G[k]
	end
	env.unpack = unpack
	env._G = env
	-- Lua 5.1: hook'lar coroutine'lere gecmez; kilitlenme denetimi coroutine icinde de calissin
	local co = shallowCopy(coroutine)
	co.create = function(f)
		local c = coroutine.create(f)
		if G.instrHookFn then debug.sethook(c, G.instrHookFn, "", 1000) end
		return c
	end
	env.coroutine = co
	env.string = string
	local m = shallowCopy(math)
	m.Rand = function(a, b) return a + (b - a) * math.random() end
	m.Clamp = function(v, lo, hi) return math.min(math.max(v, lo), hi) end
	m.NormalizeAngle = function(a) return (a + 180) % 360 - 180 end
	m.AngleDifference = function(a, b) local d = (a - b + 180) % 360 - 180 return d end
	m.Round = function(v, dec) local p = 10 ^ (dec or 0) return math.floor(v * p + 0.5) / p end
	m.Approach = function(cur, target, inc) inc = math.abs(inc) if cur < target then return math.min(cur + inc, target) end return math.max(cur - inc, target) end
	m.Remap = function(v, a, b, c, d) return c + (d - c) * (v - a) / (b - a) end
	m.Distance = function(x1, y1, x2, y2) return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) end
	m.atan2 = math.atan2 or math.atan
	m.pow = math.pow or function(a, b) return a ^ b end
	env.math = m
	local tb = shallowCopy(table)
	tb.HasValue = function(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
	tb.Count = function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	tb.Random = function(t) local keys = {} for k in pairs(t) do keys[#keys + 1] = k end if #keys == 0 then return nil end return t[keys[math.random(#keys)]] end
	tb.Copy = function(t) return shallowCopy(t) end
	tb.Empty = function(t) for k in pairs(t) do t[k] = nil end end
	tb.IsEmpty = function(t) return next(t) == nil end
	tb.getn = table.getn or function(t) return #t end
	env.table = tb
	env.bit = bitlib
	for k, v in pairs(C) do env[k] = v end
	env.SERVER, env.CLIENT = true, false
	env.NULL = NULL
	env.vector_origin = Vector(0, 0, 0)
	env.vector_up = Vector(0, 0, 1)
	env.angle_zero = Angle(0, 0, 0)
	env.Vector, env.Angle = Vector, Angle
	env.Color = function(r, g, b, a) return {r = r or 255, g = g or 255, b = b or 255, a = a or 255} end
	env.CurTime = function() return G.now end
	env.RealTime = env.CurTime
	env.SysTime = env.CurTime
	env.UnPredictedCurTime = env.CurTime
	env.FrameTime = function() return G.dt end
	env.IsValid = IsValidEnt
	env.istable = function(v) return type(v) == "table" end
	env.isstring = function(v) return type(v) == "string" end
	env.isnumber = function(v) return type(v) == "number" end
	env.isbool = function(v) return type(v) == "boolean" end
	env.isfunction = function(v) return type(v) == "function" end
	env.isvector = V.isvector
	env.isangle = function(v) return type(v) == "table" and getmetatable(v) == V.AngMeta end
	env.isentity = isEntity
	env.IsEntity = isEntity
	env.tobool = function(v) return v ~= nil and v ~= false and v ~= 0 and v ~= "0" and v ~= "false" end
	env.Format = string.format
	env.print = function(...)
		local parts = {}
		for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
		G.log[#G.log + 1] = table.concat(parts, "\t")
		if os.getenv("BMSZS_LOG") then io.stderr:write("[" .. string.format("%.1f", G.now) .. "] " .. table.concat(parts, "\t") .. "\n") end
	end
	env.Msg = env.print
	env.MsgN = env.print
	env.MsgC = function(...) env.print(...) end
	env.PrintTable = function() end
	env.ErrorNoHalt = function(...) G:addError("ErrorNoHalt", table.concat({...}, " ")) end
	env.ErrorNoHaltWithStack = env.ErrorNoHalt
	env.Entity = function(i) for _, e in ipairs(G.ents) do if e._id == i and e._valid then return e end end return NULL end
	env.FindMetaTable = function(n)
		if n == "Entity" then return ENT elseif n == "NPC" then return NPC elseif n == "Player" then return PLY elseif n == "Vector" then return V.VecMeta elseif n == "Angle" then return V.AngMeta end
	end
	env.RunConsoleCommand = function() end
	env.AddCSLuaFile = function() end
	env.include = function() end
	env.Material = function() return {} end
	env.LocalPlayer = function() return NULL end

	-- ConVar
	env.CreateConVar = function(name, default, flags, help)
		local cv = G.convars[name]
		if cv then return cv end
		cv = setmetatable({name = name, value = tostring(default), default = tostring(default), help = help}, CVAR)
		G.convars[name] = cv
		return cv
	end
	env.GetConVar = function(name) return G.convars[name] end
	env.GetConVarNumber = function(name) local c = G.convars[name] return c and c:GetFloat() or 0 end
	env.cvars = {
		AddChangeCallback = function(name, fn, id)
			G.cvarCallbacks[name] = G.cvarCallbacks[name] or {}
			G.cvarCallbacks[name][id or (#G.cvarCallbacks[name] + 1)] = fn
		end,
		RemoveChangeCallback = function(name, id) if G.cvarCallbacks[name] then G.cvarCallbacks[name][id] = nil end end,
		Number = function(name, def) local c = G.convars[name] return c and c:GetFloat() or def end,
		Bool = function(name, def) local c = G.convars[name] if not c then return def end return c:GetBool() end,
	}

	-- hook
	env.hook = {
		Add = function(event, name, fn)
			if type(fn) ~= "function" then return end
			G.hooks[event] = G.hooks[event] or {}
			for _, h in ipairs(G.hooks[event]) do
				if h.name == name then h.fn = fn return end
			end
			table.insert(G.hooks[event], {name = name, fn = fn})
		end,
		Remove = function(event, name)
			local list = G.hooks[event]
			if not list then return end
			for i, h in ipairs(list) do if h.name == name then h.removed = true table.remove(list, i) return end end
		end,
		Run = function(event, ...) return G:runHook(event, ...) end,
		Call = function(event, gm, ...) return G:runHook(event, ...) end,
		GetTable = function()
			local out = {}
			for ev, list in pairs(G.hooks) do out[ev] = {} for _, h in ipairs(list) do out[ev][h.name] = h.fn end end
			return out
		end,
	}

	-- timer
	env.timer = {
		Simple = function(delay, fn) if type(fn) == "function" then G:addTimer(delay, fn) end end,
		Create = function(name, delay, reps, fn) G:addTimer(delay, fn, name, reps or 1) return true end,
		Remove = function(name) local t = G.namedTimers[name] if t then t.dead = true G.namedTimers[name] = nil end end,
		Exists = function(name) return G.namedTimers[name] ~= nil end,
		Adjust = function(name, delay, reps, fn)
			local t = G.namedTimers[name]
			if not t then return false end
			t.delay = delay or t.delay
			if reps then t.reps = reps end
			if fn then t.fn = fn end
			return true
		end,
		TimeLeft = function(name) local t = G.namedTimers[name] return t and (t.t - G.now) end,
	}

	-- util
	local function countTrace()
		G.stats.traces = G.stats.traces + 1
		G.stats.frameTraces = G.stats.frameTraces + 1
	end
	env.util = {
		TraceLine = function(t) countTrace() return G:traceLine(t) end,
		TraceHull = function(t) countTrace() return G:traceHull(t) end,
		TraceEntity = function(t, ent) countTrace() return G:traceHull({start = t.start, endpos = t.endpos, mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 72), mask = t.mask, filter = t.filter or ent}) end,
		QuickTrace = function(start, dir, filter) countTrace() return G:traceLine({start = start, endpos = start + dir, filter = filter, mask = C.MASK_SOLID}) end,
		PointContents = function(p) return MAP.isSolidPoint(p.x, p.y, p.z) and C.CONTENTS_SOLID or C.CONTENTS_EMPTY end,
		IsInWorld = function(p) return not MAP.isSolidPoint(p.x, p.y, p.z) end,
		Decal = function() end,
		AddNetworkString = function() end,
		Effect = function() G.stats.tempEnts = G.stats.tempEnts + 1 G.stats.frameTemp = G.stats.frameTemp + 1 end,
		TableToJSON = function(t) return jsonEncode(t) end,
		JSONToTable = function(s) local r = jsonDecode(s) if type(r) == "table" then return r end return nil end,
		ScreenShake = function() end,
		BlastDamage = function() end,
	}

	-- navmesh
	env.navmesh = {
		IsLoaded = function() return G.navLoaded end,
		GetNavAreaCount = function() return G.navLoaded and #MAP.areas or 0 end,
		Find = function(pos, radius, stepdown, stepup)
			if not G.navLoaded then return {} end
			local out = {}
			for i, a in ipairs(MAP.findAreas(pos.x, pos.y, radius)) do out[i] = G:navArea(a) end
			return out
		end,
		GetNavArea = function(pos, limit)
			if not G.navLoaded then return nil end
			local a = MAP.areaAt(pos.x, pos.y)
			if not a or (limit and abs(pos.z) > limit) then return nil end
			return G:navArea(a)
		end,
		GetNearestNavArea = function(pos, anyZ, maxDist)
			if not G.navLoaded then return nil end
			local a = MAP.nearestArea(pos.x, pos.y, maxDist or 10000)
			return a and G:navArea(a)
		end,
		GetAllNavAreas = function()
			if not G.navLoaded then return {} end
			local out = {}
			for i, a in ipairs(MAP.areas) do out[i] = G:navArea(a) end
			return out
		end,
	}

	-- varliklar
	env.ents = {
		Create = function(cls)
			if NPC_CLASSES[cls] then
				local z = G:createZombie(cls, 0, 0, 0)
				z._byAddon = true
				return z
			end
			if type(cls) ~= "string" then return NULL end
			if cls:sub(1, #ITEM_PREFIX) ~= ITEM_PREFIX then
				-- yardimci / gecici varlik (info_target, env_sprite, ...)
				G.stats.tempEnts = G.stats.tempEnts + 1
				G.stats.frameTemp = G.stats.frameTemp + 1
			end
			local e = G:newEntity(cls, ENT)
			G.stats.items = (G.stats.items or 0) + 1
			return e
		end,
		CreateClientProp = function() G.stats.tempEnts = G.stats.tempEnts + 1 G.stats.frameTemp = G.stats.frameTemp + 1 return NULL end,
		GetAll = function()
			local out = {}
			for _, e in ipairs(G.ents) do if e._valid and e._spawned then out[#out + 1] = e end end
			return out
		end,
		Iterator = function()
			local list = env.ents.GetAll()
			local i = 0
			return function() i = i + 1 if list[i] then return i, list[i] end end
		end,
		FindInSphere = function(pos, r)
			local out = {}
			local r2 = r * r
			for _, e in ipairs(G.ents) do
				if e._valid and e._spawned and e._pos:DistToSqr(pos) <= r2 then out[#out + 1] = e end
			end
			return out
		end,
		FindByClass = function(cls)
			local out = {}
			local pat = "^" .. cls:gsub("%*", ".*") .. "$"
			for _, e in ipairs(G.ents) do if e._valid and e._class:match(pat) then out[#out + 1] = e end end
			return out
		end,
		GetCount = function() return #G.ents end,
	}
	env.player = {
		GetAll = function()
			local out = {}
			for _, p in ipairs(G.players) do if p._valid then out[#out + 1] = p end end
			return out
		end,
		GetCount = function() return #G.players end,
	}
	env.player.GetHumans = env.player.GetAll
	env.player.Iterator = function()
		local list = env.player.GetAll()
		local i = 0
		return function() i = i + 1 if list[i] then return i, list[i] end end
	end
	env.scripted_ents = {
		GetStored = function(cls) if NPC_CLASSES[cls] then return {t = {ClassName = cls, Base = "npc_vj_creature_base"}, type = "ai"} end return nil end,
		Get = function(cls) if NPC_CLASSES[cls] then return {ClassName = cls} end return nil end,
	}
	env.list = {
		Get = function(name)
			if name == "NPC" then
				local out = {}
				for _, c in ipairs(ZOMBIE_CLASSES) do out[c] = {Name = c, Class = c, Category = "Black Mesa"} end
				return out
			end
			return {}
		end,
		Set = function() end,
	}
	env.file = {
		Read = function(path, where) return G.files[path] end,
		Write = function(path, data) G.files[path] = tostring(data) end,
		Append = function(path, data) G.files[path] = (G.files[path] or "") .. tostring(data) end,
		Exists = function(path) return G.files[path] ~= nil or G.files[path .. "/"] ~= nil end,
		CreateDir = function(path) G.files[path .. "/"] = "" end,
		Delete = function(path) G.files[path] = nil end,
		IsDir = function(path) return G.files[path .. "/"] ~= nil end,
	}
	env.game = {
		GetMap = function() return "bmszs_test_lab" end,
		GetAmmoName = function(id) return ({[1] = "AR2", [3] = "Pistol", [4] = "SMG1", [5] = "357", [6] = "XBowBolt", [7] = "Buckshot"})[id] end,
		GetWorld = function() return NULL end,
		SinglePlayer = function() return false end,
		MaxPlayers = function() return 8 end,
	}
	env.sound = {
		Play = function() G.sounds = G.sounds + 1 end,
		Add = function() end,
	}
	env.engine = {
		LightStyle = function(style, pattern) G.lightStyles[#G.lightStyles + 1] = {t = G.now, style = style, pattern = pattern} end,
		TickInterval = function() return G.dt end,
	}
	env.net = {
		Start = function() G.netMessages = G.netMessages + 1 end,
		Broadcast = function() end, Send = function() end, SendOmit = function() end,
		WriteString = function() end, WriteFloat = function() end, WriteBool = function() end, WriteEntity = function() end,
		Receive = function() end,
	}
	env.debugoverlay = {Sphere = function() end, Line = function() end, Text = function() end, Cross = function() end, Box = function() end}
	env.spawnmenu = {AddToolMenuOption = function() end, AddToolCategory = function() end}
	env.render = {}
	env.DamageInfo = function() return newDamage(0) end
	return env
end

-- CNavArea taklidi (her alan icin oyun basina tek nesne: == ve tablo anahtari olarak calisir)
local NAVAREA = {}
NAVAREA.__index = NAVAREA
function Game:navArea(a)
	local o = self.navAreaObj[a.id]
	if not o then
		o = setmetatable({_a = a, _G = self}, NAVAREA)
		self.navAreaObj[a.id] = o
	end
	return o
end
function NAVAREA:IsValid() return true end
function NAVAREA:GetID() return self._a.id end
function NAVAREA:GetCenter() return Vector(self._a.cx, self._a.cy, 0) end
function NAVAREA:IsUnderwater() return false end
function NAVAREA:GetRandomPoint()
	local a, r = self._a, self._G.rng
	return Vector(r.range(a.x0 + 4, a.x1 - 4), r.range(a.y0 + 4, a.y1 - 4), 0)
end
function NAVAREA:GetAdjacentAreas()
	local out = {}
	for i, id in ipairs(self._a.adj) do out[i] = self._G:navArea(MAP.areas[id]) end
	return out
end
function NAVAREA:GetAdjacentCount() return #self._a.adj end
function NAVAREA:Contains(p) local a = self._a return p.x >= a.x0 and p.x <= a.x1 and p.y >= a.y0 and p.y <= a.y1 end
function NAVAREA:GetClosestPointOnArea(p)
	local a = self._a
	return Vector(min(max(p.x, a.x0), a.x1), min(max(p.y, a.y0), a.y1), 0)
end
function NAVAREA:GetSizeX() return self._a.x1 - self._a.x0 end
function NAVAREA:GetSizeY() return self._a.y1 - self._a.y0 end

---------------------------------------------------------------------------------------------------
-- Izler (eklentinin cagirdigi)
---------------------------------------------------------------------------------------------------
local function filtered(filter, e)
	if filter == nil then return false end
	if filter == e then return true end
	if type(filter) == "table" and not filter._isEnt and filter ~= NULL then
		for _, f in ipairs(filter) do if f == e then return true end end
	end
	if type(filter) == "function" then return not filter(e) end
	return false
end

-- isin bir kutuyu kestigi en kucuk t (0..1) ya da nil
local function rayBox(s, d, bmin, bmax)
	local tmin, tmax = 0, 1
	for _, ax in ipairs({"x", "y", "z"}) do
		if abs(d[ax]) < 1e-9 then
			if s[ax] < bmin[ax] or s[ax] > bmax[ax] then return nil end
		else
			local t1 = (bmin[ax] - s[ax]) / d[ax]
			local t2 = (bmax[ax] - s[ax]) / d[ax]
			if t1 > t2 then t1, t2 = t2, t1 end
			tmin, tmax = max(tmin, t1), min(tmax, t2)
			if tmin > tmax then return nil end
		end
	end
	return tmin
end

local function makeResult(s, e, frac, startSolid, nx, ny, nz, hitEnt)
	local hp = s + (e - s) * frac
	return {
		Hit = startSolid or frac < 1, HitWorld = (startSolid or frac < 1) and hitEnt == nil, HitPos = hp, Fraction = frac,
		StartSolid = startSolid, AllSolid = startSolid and frac == 0, StartPos = Vector(s), Normal = (e - s):GetNormalized(),
		HitNormal = Vector(nx or 0, ny or 0, nz or 0), Entity = hitEnt or NULL, FractionLeftSolid = 0, HitSky = false,
		HitNoDraw = false, HitNonWorld = hitEnt ~= nil, MatType = 0, HitTexture = "", PhysicsBone = 0, HitBox = 0, HitGroup = 0, SurfaceProps = 0,
	}
end

function Game:traceLine(t)
	local s = t.start or Vector(0, 0, 0)
	local e = t.endpos or s
	local frac, solid, nx, ny, nz = MAP.traceLine(s.x, s.y, s.z, e.x, e.y, e.z)
	local hitEnt
	if hasBit(t.mask or C.MASK_SOLID, C.CONTENTS_MONSTER) and not solid then
		local d = e - s
		for _, ent in ipairs(self.ents) do
			if ent._valid and ent._spawned and (ent._class == "player" and ent._alive or ent._isZombie and not ent.Dead) and not filtered(t.filter, ent) then
				local p = ent._pos
				local tt = rayBox(s, d, Vector(p.x - 16, p.y - 16, p.z), Vector(p.x + 16, p.y + 16, p.z + 72))
				if tt and tt < frac then frac, hitEnt = tt, ent end
			end
		end
	end
	return makeResult(s, e, frac, solid, nx, ny, nz, hitEnt)
end

function Game:traceHull(t)
	local s = t.start or Vector(0, 0, 0)
	local e = t.endpos or s
	local mins, maxs = t.mins or Vector(-16, -16, 0), t.maxs or Vector(16, 16, 72)
	local h = max(abs(mins.x), abs(mins.y), abs(maxs.x), abs(maxs.y))
	local frac, solid = MAP.traceHull(s.x, s.y, s.z, e.x, e.y, e.z, h, mins.z, maxs.z)
	local hitEnt
	if hasBit(t.mask or C.MASK_SOLID, C.CONTENTS_MONSTER) then
		for _, ent in ipairs(self.ents) do
			if ent._valid and ent._spawned and (ent._class == "player" and ent._alive or ent._isZombie and not ent.Dead) and not filtered(t.filter, ent) then
				local p = ent._pos
				for k = 0, 8 do
					local q = s + (e - s) * (k / 8)
					if k / 8 > frac then break end
					if abs(q.x - p.x) < h + 16 and abs(q.y - p.y) < h + 16 and q.z + mins.z < p.z + 72 and q.z + maxs.z > p.z then
						if k == 0 then solid = true end
						frac, hitEnt = k / 8, ent
						break
					end
				end
			end
		end
	end
	local r = makeResult(s, e, frac, solid, 0, 0, 0, hitEnt)
	r.Hit = solid or frac < 1
	return r
end

---------------------------------------------------------------------------------------------------
-- Eklentiyi yukleme
---------------------------------------------------------------------------------------------------
function Game:loadAddon(conv)
	-- convar'lar dosyadan once degil, dosyadaki CreateConVar ile olusur; testin istedigi degerler sonra yazilir
	self:installInstrHook()
	local env = self.env
	for _, f in ipairs(W.ADDON_FILES) do
		local ok, fn = pcall(L.compile, f, env)
		if not ok then
			self:addError("derleme " .. f, fn)
		else
			self.addonLoaded = true -- dosya yuklenirken kurulan hook'lar da calisabilsin
			self:protect("yukleme " .. f, fn)
		end
		if f:find("cvars") then
			for k, v in pairs(conv or {}) do self:setConVar(k, v) end
		end
	end
	self.addonLoaded = true
	self:runHook("InitPostEntity")
end

---------------------------------------------------------------------------------------------------
-- Kare dongusu
---------------------------------------------------------------------------------------------------
local function moveAlong(ent, speed, dt)
	local path = ent._path or ent._route
	local i = ent._pathI or 1
	local remaining = speed * dt
	local sx, sy = ent._pos.x, ent._pos.y
	while remaining > 0 and path and path[i] do
		local wp = path[i]
		local dx, dy = wp.x - ent._pos.x, wp.y - ent._pos.y
		local d = sqrt(dx * dx + dy * dy)
		if d <= remaining then
			ent._pos = Vector(wp.x, wp.y, 0)
			remaining = remaining - d
			i = i + 1
		else
			ent._pos = Vector(ent._pos.x + dx / d * remaining, ent._pos.y + dy / d * remaining, 0)
			remaining = 0
		end
	end
	ent._pathI = i
	ent._vel = Vector((ent._pos.x - sx) / dt, (ent._pos.y - sy) / dt, 0)
	if (ent._vel.x ~= 0 or ent._vel.y ~= 0) and ent._isZombie then
		ent._ang = Angle(0, math.deg(atan2(ent._vel.y, ent._vel.x)), 0)
	end
	return not (path and path[i])
end

-- oyuncu girdileri: bot her kare ply._in tablosunu doldurur
-- {moveTo = Vector|nil, speed = 200, crouch, walk, sprint, yaw, pitch, fireAt = ent|Vector|nil, flash}
function Game:updatePlayer(p, dt)
	if not p._alive then
		p._vel = Vector(0, 0, 0)
		if p._respawn and self.now - (p._diedAt or 0) >= p._respawn then self:respawnPlayer(p) end
		return
	end
	local inp = p._in or {}
	p._crouch, p._walkKey, p._sprint, p._flash = inp.crouch or false, inp.walk or false, inp.sprint or false, inp.flash or false
	if inp.yaw then p._ang = Angle(inp.pitch or 0, inp.yaw, 0) end
	-- yurume
	if inp.moveTo and (inp.moveTo.x - p._pos.x) ^ 2 + (inp.moveTo.y - p._pos.y) ^ 2 < 16 then
		p._vel = Vector(0, 0, 0)
		p._route = nil
	elseif inp.moveTo then
		local g = inp.moveTo
		if not p._routeGoal or p._routeGoal:DistToSqr(g) > 1 or not p._route then
			p._route = MAP.route(p._pos.x, p._pos.y, g.x, g.y)
			p._pathI = 1
			p._routeGoal = Vector(g)
		end
		local speed = inp.speed or (p._crouch and 63) or (p._walkKey and 100) or (p._sprint and 320) or 200
		local done = moveAlong(p, speed, dt)
		if done then p._route = nil end
	else
		p._vel = Vector(0, 0, 0)
		p._route = nil
	end
	-- ayak sesi (GMod PlayerFootstep her adimda; VJ cokmeyen/yavas yurumeyeni duyar)
	local spd = p._vel:Length2D()
	if spd > 40 and self.now >= p._nextStep then
		p._nextStep = self.now + (spd > 250 and 0.3 or 0.45)
		local vol = (p._crouch and 0.2) or (spd > 250 and 1) or 0.5
		self:runHook("PlayerFootstep", p, p:GetPos(), 0, "player/footsteps/concrete1.wav", vol)
		if not (p._crouch or (p._walkKey and not p._sprint)) then
			p.VJ_SD_InvestTime = self.now
			p.VJ_SD_InvestLevel = 75 * vol + (vol <= 0.4 and 15 or 0)
		end
	end
	-- ates
	if inp.fireAt and self.now >= p._nextShot then
		local w = p._weapon
		if w._clip <= 0 then
			if p._ammoReserve > 0 then
				local n = min(w._maxClip, p._ammoReserve)
				p._ammoReserve = p._ammoReserve - n
				w._clip = n
				p._nextShot = self.now + 1.5
			end
		else
			p._nextShot = self.now + 0.12
			w._clip = w._clip - 1
			local target = inp.fireAt
			local tpos = target._isEnt and (target._pos + Vector(0, 0, 40)) or target
			local src = p:EyePos()
			local dir = (tpos - src):GetNormalized()
			self:runHook("EntityFireBullets", p, {Src = src, Dir = dir, Num = 1, Damage = 12, Attacker = p, Spread = Vector(0.02, 0.02, 0)})
			p._lastShotT = self.now
			p.VJ_SD_InvestTime = self.now
			p.VJ_SD_InvestLevel = 140
			if target._isEnt and target._valid and self.rng.next() < (inp.accuracy or p._accuracy) and self:clearLine(src, tpos) then
				self:damage(target, inp.damage or 25, p, C.DMG_BULLET, tpos)
			end
		end
	end
end

function Game:zombieThink(z, dt)
	if z.Dead or not z._valid then return end
	local now = self.now
	-- algi (VJ: gorus + arastirma)
	if now >= z._nextThink then
		z._nextThink = now + Z.thinkEvery
		local enemy = z._enemy
		if IsValidEnt(enemy) and (not enemy._alive or not enemy._valid) then z._enemy = NULL enemy = NULL end
		local bestP, bestD
		for _, p in ipairs(self.players) do
			if p._alive and p._valid and self:zombieSees(z, p) then
				local d = z._pos:Distance(p._pos)
				z._sawPlayers[p] = now
				if not bestD or d < bestD then bestP, bestD = p, d end
			end
		end
		if IsValidEnt(enemy) then
			local vis = self:zombieSees(z, enemy)
			z.EnemyData.Visible = vis
			if vis then
				z._lastSeenEnemy = now
				z.EnemyData.VisibleTime = now
				z.EnemyData.VisiblePos = enemy:EyePos()
			elseif now - z._lastSeenEnemy > Z.enemyTimeout then
				z._enemy = NULL
				z.EnemyData.Visible = false
				z._path = nil
			end
		elseif bestP then
			z._enemy = bestP
			z.EnemyData.Target = bestP
			z.EnemyData.Visible = true
			z._lastSeenEnemy = now
			z:PlaySoundSystem("Alert")
		else
			z.EnemyData.Visible = false
			-- VJ arastirma: duyulan ses (VJ_SD_InvestLevel * 9 menzil, son 1 saniye)
			if now > z.NextInvestigationMove then
				for _, p in ipairs(self.players) do
					if p._alive and p.VJ_SD_InvestLevel > 0 and now - p.VJ_SD_InvestTime <= 1
						and z._pos:Distance(p._pos) < Z.investMul * p.VJ_SD_InvestLevel then
						self.internalCall = true
						z:SetLastPosition(p._pos)
						z:SCHEDULE_GOTO_POSITION("TASK_WALK_PATH")
						self.internalCall = false
						z.NextInvestigationMove = now + 2
						z._heard = {t = now, from = p, pos = p:GetPos()}
						break
					end
				end
			end
		end
	end
	-- kovalama ve saldiri
	local enemy = z._enemy
	if IsValidEnt(enemy) then
		local d = z._pos:Distance(enemy._pos)
		if d <= Z.meleeDist then
			z._path = nil
			z._vel = Vector(0, 0, 0)
			local dir = enemy._pos - z._pos
			z._ang = Angle(0, math.deg(atan2(dir.y, dir.x)), 0)
			if now >= z._nextAttack and z.AttackAnimTime <= now then
				z._nextAttack = now + Z.meleeCooldown
				z.AttackAnimTime = now + 0.8
				z._pendingHit = now + Z.meleeDelay
			end
		elseif now >= z._nextChasePath or not z._path then
			z._nextChasePath = now + 0.5
			startPath(z, enemy._pos, Z.run)
		end
		if z._pendingHit and now >= z._pendingHit then
			z._pendingHit = nil
			if z._pos:Distance(enemy._pos) <= Z.meleeDist + 20 then self:damage(enemy, Z.meleeDamage, z, C.DMG_SLASH) end
		end
	elseif not z._path and now > z.NextWanderTime and now > z.NextIdleTime then
		-- bosta gezinme (kendi bulundugu yerin yakininda)
		z.NextWanderTime = now + self.rng.range(4, 10)
		local a = self.rng.range(0, math.pi * 2)
		local r = self.rng.range(80, 300)
		local gx, gy = z._pos.x + math.cos(a) * r, z._pos.y + math.sin(a) * r
		if MAP.rectAt(gx, gy) == MAP.rectAt(z._pos.x, z._pos.y) then
			startPath(z, Vector(gx, gy, 0), Z.walk)
		end
	end
	if z._path then
		if moveAlong(z, z._speed or Z.walk, dt) then z._path = nil end
	else
		z._vel = Vector(0, 0, 0)
	end
end

function Game:step()
	self.frame = self.frame + 1
	self.now = self.now + self.dt
	self.stats.frameTraces = 0
	self.stats.frameTemp = 0
	local dt = self.dt
	for _, p in ipairs(self.players) do
		if p._valid then
			if p._bot then p._in = p._bot(self, p, dt) or {} end
			self:updatePlayer(p, dt)
		end
	end
	for _, z in ipairs(self.npcs) do
		if z._valid and z._spawned then self:zombieThink(z, dt) end
	end
	self:runHook("Think") -- GMod her sunucu karesinde Think cagirir
	self:runTimers()
	-- kare sonunda silinenler
	if #self.removeQueue > 0 then
		local q = self.removeQueue
		self.removeQueue = {}
		for _, e in ipairs(q) do
			self:runHook("EntityRemoved", e)
			e._valid = false
		end
		local keep = {}
		for _, e in ipairs(self.ents) do if e._valid then keep[#keep + 1] = e end end
		self.ents = keep
		local nk = {}
		for _, z in ipairs(self.npcs) do if z._valid then nk[#nk + 1] = z end end
		self.npcs = nk
	end
	if self.recordFrames then
		local f = self.stats.frames
		f[#f + 1] = {t = self.now, traces = self.stats.frameTraces, temp = self.stats.frameTemp}
	end
	for _, f in ipairs(self.frameObservers) do f(self) end
end

function Game:run(seconds, each)
	local stop = self.now + seconds
	while self.now < stop - 1e-9 do
		self:step()
		if each then each(self) end
	end
end

function Game:finish()
	self:removeInstrHook()
	self:runHook("ShutDown")
end

-- eklentinin dogurdugu (hala yasayan) zombiler
function Game:addonZombies()
	local out = {}
	for _, z in ipairs(self.npcs) do
		if z._valid and not z.Dead and z._byAddon then out[#out + 1] = z end
	end
	return out
end

function Game:liveZombies()
	local out = {}
	for _, z in ipairs(self.npcs) do if z._valid and z._spawned and not z.Dead then out[#out + 1] = z end end
	return out
end

-- harita zombisi (eklenti yuklenmeden once haritada olan)
function Game:placeZombie(x, y, yaw, class)
	local z = self:createZombie(class or ZOMBIE_CLASSES[1 + (self.nextEntId % 3) * 2], x, y, yaw or self.rng.range(0, 360))
	z._spawned = true
	self:initZombie(z)
	if self.addonLoaded then self:runHook("OnEntityCreated", z) end
	return z
end

W.Game = Game
W.MAP = MAP
return W
