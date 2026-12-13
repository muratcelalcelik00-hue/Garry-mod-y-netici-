--[[
	4. Git-gel
	2 dakika ayni koridorda ileri geri giden oyuncu "geri kacma" olcusunu somurup suruleri durduramiyor.

	Kurulum: her tohum icin iki oyun. Oyuncu ust koridorda (4064 birim uzun, 192 genis) baslar,
	ilk 60 saniye iki oyunda ayni sekilde koridorun basinda bekler. 60-180. saniyelerde:
	  - git-gel oyunu: koridorda x=700 ile x=1700 arasinda surekli ileri geri yurur
	  - kontrol oyunu: koridoru bir kez yuruyup haritada dolasmaya devam eder
	Iki oyunda da gorunen zombiye ates eder (isabet %50).
	Olcum (60-180. saniye, butun oyunlarin toplami):
	  a) yoneticinin dogurdugu zombi: git-gel >= %90 x kontrol
	  b) yoneticinin dogurdugu zombilerden oyuncunun 600 birim yakinina gelenler: git-gel >= %90 x kontrol
]]
local T = {id = "04", name = "Git-gel"}

function T.run(S)
	local r = S.result(T.name)
	local B, V, MAP = S.B, S.V, S.MAP
	local W0, W1 = 60, 180
	local cy = (MAP.rects[MAP.corridor].y0 + MAP.rects[MAP.corridor].y1) / 2
	local A, Bp = V.Vector(700, cy, 0), V.Vector(1700, cy, 0)
	local spawns = {ctrl = 0, back = 0}
	local arrivals = {ctrl = 0, back = 0}
	for g = 1, S.GAMES do
		for _, kind in ipairs({"ctrl", "back"}) do
			local wait = B.patrol{points = {A}, accuracy = 0.5}
			local later
			if kind == "back" then
				later = B.patrol{points = {Bp, A}, accuracy = 0.5}
			else
				local pts = {Bp, V.Vector(3800, cy, 0), V.Vector(4300, 4250, 0), B.room("4_4"), B.room("4_3"), B.room("3_3"), B.room("2_3"), B.room("1_3")}
				later = B.patrol{points = pts, loop = false, accuracy = 0.5}
			end
			local bot = function(G, ply, dt)
				if G.now < W0 then return wait(G, ply, dt) end
				return later(G, ply, dt)
			end
			local G, P = S.newGame{seed = 4000 + g, mapZombies = 8, players = {{x = A.x, y = A.y, bot = bot}}}
			local ply = P[1]
			local arrived = {}
			G:run(W1, function(G)
				if G.now >= W0 then
					for _, z in ipairs(G.npcs) do
						if z._byAddon and z._valid and not z.Dead and not arrived[z] and ply._alive and z._pos:Distance(ply._pos) < 600 then
							arrived[z] = true
							arrivals[kind] = arrivals[kind] + 1
						end
					end
				end
			end)
			for _, s in ipairs(G.stats.spawns) do
				if s.t >= W0 and s.t < W1 then spawns[kind] = spawns[kind] + 1 end
			end
			G:finish()
			S.collectErrors(r, G, kind .. " oyun " .. g)
		end
	end
	r.note(string.format("%d oyun cifti; dogan zombi kontrol %d, git-gel %d; yakina gelen kontrol %d, git-gel %d",
		S.GAMES, spawns.ctrl, spawns.back, arrivals.ctrl, arrivals.back))
	if spawns.back < 0.9 * spawns.ctrl then r.fail(string.format("git-gel surulerin dogmasini engelledi: %d < %%90 x %d", spawns.back, spawns.ctrl)) end
	if arrivals.back < 0.9 * arrivals.ctrl then r.fail(string.format("git-gel surulerin gelmesini engelledi: %d < %%90 x %d", arrivals.back, arrivals.ctrl)) end
	if spawns.ctrl == 0 then r.warn("kontrol oyunlarinda hic zombi dogmadi: karsilastirma zayif") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
