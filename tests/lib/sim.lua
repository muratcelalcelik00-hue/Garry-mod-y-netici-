--[[
	Oyun kurma yardimcilari: harita zombileri, oyuncular, eklentiyi yukleme, olcum okuma.
]]
local W = require("world")
local V = require("vector")
local B = require("bots")
local MAP = require("map")
local Vector = V.Vector

local S = {}
S.W, S.B, S.MAP, S.V = W, B, MAP, V
S.atan2 = math.atan2 or math.atan

-- En az 30 oyun. BMSZS_OYUN ortam degiskeniyle artirilabilir, azaltilamaz.
S.GAMES = math.max(30, tonumber(os.getenv("BMSZS_OYUN") or "") or 30)

S.DEFAULT_CONV = {
	bmszs_enable = 1, bmszs_director = 1, bmszs_director_mode = 2, bmszs_director_max = 15,
	bmszs_director_items = 1, bmszs_director_mapchanges = 1, bmszs_director_learn = 1, bmszs_debug = 0,
}

-- Haritaya zombi yerlestir: oyunculardan en az 'minDist' uzakta, rastgele odalarda
function S.placeMapZombies(G, n, avoid, minDist)
	local keys = {}
	for k in pairs(MAP.roomOf) do keys[#keys + 1] = k end
	table.sort(keys)
	local placed, guard = 0, 0
	while placed < n and guard < n * 50 do
		guard = guard + 1
		local key = keys[G.rng.int(1, #keys)]
		local r = MAP.rects[MAP.roomOf[key]]
		local x, y = G.rng.range(r.x0 + 48, r.x1 - 48), G.rng.range(r.y0 + 48, r.y1 - 48)
		local ok = true
		for _, a in ipairs(avoid or {}) do
			if (a.x - x) ^ 2 + (a.y - y) ^ 2 < (minDist or 1500) ^ 2 then ok = false break end
		end
		if ok then
			G:placeZombie(x, y)
			placed = placed + 1
		end
	end
end

-- opts: seed, nav, dt, conv{}, mapZombies (sayi), zombieAvoid (1500), players {spec...}, recordFrames, noAddon
function S.newGame(opts)
	local G = W.newGame({seed = opts.seed, nav = opts.nav, dt = opts.dt, recordFrames = opts.recordFrames, instrLimit = opts.instrLimit})
	local avoid = {}
	for _, spec in ipairs(opts.players or {}) do avoid[#avoid + 1] = Vector(spec.x or 512, spec.y or 512, 0) end
	if (opts.mapZombies or 0) > 0 then S.placeMapZombies(G, opts.mapZombies, avoid, opts.zombieAvoid or 1500) end
	local players = {}
	for _, spec in ipairs(opts.players or {}) do players[#players + 1] = G:addPlayer(spec) end
	local conv = {}
	for k, v in pairs(S.DEFAULT_CONV) do conv[k] = v end
	for k, v in pairs(opts.conv or {}) do conv[k] = v end
	if not opts.noAddon then
		G:loadAddon(conv)
		-- eklenti gercekten yuklenmediyse test bos yere gecmesin
		local B3 = G.env.BMSZS
		if not (B3 and B3.D3 and B3.Noise and G.namedTimers["BMSZS3_Think"]) then
			error("eklenti bu oyunda yuklenemedi: " .. tostring(G.errors[1] and G.errors[1].msg))
		end
	end
	return G, players
end

-- Eklentinin oyuncu profili (yoneticinin olcumleri)
function S.prof(G, ply)
	local B3 = G.env.BMSZS
	return B3 and B3.D3Prof and B3.D3Prof[ply]
end

function S.director(G)
	local B3 = G.env.BMSZS
	return B3 and B3.D3
end

function S.mean(t)
	if #t == 0 then return 0 end
	local s = 0
	for _, v in ipairs(t) do s = s + v end
	return s / #t
end

function S.sum(t)
	local s = 0
	for _, v in ipairs(t) do s = s + v end
	return s
end

function S.fmt(x) return string.format("%.2f", x) end

-- Bir test sonucu kurar
function S.result(name)
	local r = {name = name, ok = true, failures = {}, warnings = {}, info = {}, errors = 0}
	function r.fail(msg) r.ok = false r.failures[#r.failures + 1] = msg end
	function r.warn(msg) r.warnings[#r.warnings + 1] = msg end
	function r.note(msg) r.info[#r.info + 1] = msg end
	return r
end

-- Lua hatalarini toplar (her testte: eklentinin attigi hata testi bozar)
function S.collectErrors(r, G, label)
	for _, e in ipairs(G.errors) do
		r.errors = r.errors + 1
		if r.errors <= 3 then r.note(string.format("Lua hatasi (%s, t=%.1f, %s): %s", label or "oyun", e.t, e.where, e.msg)) end
	end
end

return S
