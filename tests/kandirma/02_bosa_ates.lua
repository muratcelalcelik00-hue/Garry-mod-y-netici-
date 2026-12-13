--[[
	2. Bosa ates
	Yakinda zombi yokken 2 dakika duvara ates eden oyuncunun isabet/beceri olcusu dusmuyor,
	yonetici oyunu kolaylastirmiyor.

	Kurulum: her tohum icin iki oyun. Oyuncu odasinin ortasinda durur; gorunen zombiye iki oyunda da
	ates eder (isabet %80). Ates eden oyunda 30-150. saniyelerde, gorunur zombi yokken duvara ates eder.
	Harita zombileri en az 2000 birim uzakta baslar.
	Olcum (butun oyunlarin ortalamasi, 30-210. saniye):
	  a) yoneticinin beceri olcusu (profil.skill): ates eden >= kontrol - 2 puan
	  b) yoneticinin sectigi zirve hedefi (D.peakTarget, her "build" basinda): ates eden >= kontrol - 2 puan
]]
local T = {id = "02", name = "Bosa ates"}

function T.run(S)
	local r = S.result(T.name)
	local B = S.B
	local V = S.V
	local W0, W1, LEN = 30, 150, 210
	local skill = {ctrl = {}, shoot = {}}
	local peak = {ctrl = {}, shoot = {}}
	local wallShots = 0
	for g = 1, S.GAMES do
		for _, kind in ipairs({"ctrl", "shoot"}) do
			local center = B.room("1_1")
			local wall = V.Vector(center.x - 520, center.y + 100, 40) -- bati duvari
			local base = B.patrol{points = {center}, accuracy = 0.8, range = 1500}
			local bot = function(G, ply, dt)
				local inp = base(G, ply, dt)
				if kind == "shoot" and not inp.fireAt and G.now >= W0 and G.now < W1 then
					inp.fireAt = wall
					inp.yaw = B.yawTo(ply._pos, wall)
					wallShots = wallShots + (G.now >= ply._nextShot and 1 or 0)
				end
				return inp
			end
			local G, P = S.newGame{seed = 2000 + g, mapZombies = 8, zombieAvoid = 2000, players = {
				{x = center.x, y = center.y, bot = bot}}}
			local ply = P[1]
			local nextSample = W0
			local lastPhase
			G:run(LEN, function(G)
				local D = S.director(G)
				if G.now >= W0 then
					if D and D.phase == "build" and lastPhase ~= "build" then peak[kind][#peak[kind] + 1] = D.peakTarget end
					if G.now >= nextSample then
						nextSample = nextSample + 1
						local p = S.prof(G, ply)
						if p then skill[kind][#skill[kind] + 1] = p.skill end
					end
				end
				lastPhase = D and D.phase
			end)
			G:finish()
			S.collectErrors(r, G, kind .. " oyun " .. g)
		end
	end
	local sc, ss = S.mean(skill.ctrl), S.mean(skill.shoot)
	r.note(string.format("%d oyun cifti, duvara ~%d mermi; beceri kontrol %.1f, bosa ates %.1f", S.GAMES, wallShots, sc, ss))
	if #skill.ctrl == 0 or #skill.shoot == 0 then r.fail("beceri olcusu okunamadi (BMSZS.D3Prof[ply].skill)") end
	if ss < sc - 2 then r.fail(string.format("bosa ates beceri olcusunu dusurdu: %.1f < %.1f - 2", ss, sc)) end
	if #peak.ctrl > 0 and #peak.shoot > 0 then
		local pc, ps = S.mean(peak.ctrl), S.mean(peak.shoot)
		r.note(string.format("zirve hedefi kontrol %.1f (%d), bosa ates %.1f (%d)", pc, #peak.ctrl, ps, #peak.shoot))
		if ps < pc - 2 then r.fail(string.format("yonetici oyunu kolaylastirdi: zirve hedefi %.1f < %.1f - 2", ps, pc)) end
	else
		r.warn("zirve hedefi olculemedi (yonetici 'build' asamasina hic gecmedi)")
	end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
