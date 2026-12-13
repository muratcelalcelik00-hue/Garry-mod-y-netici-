--[[
	1. Kamera sallama
	Oyuncu 60 saniye boyunca saniyede 720 derece donerse yoneticinin gerilim/panik olcusu
	sakin oyuna gore %10'dan fazla degismiyor.

	Kurulum: her tohum icin iki oyun, her sey ayni (harita zombileri, rota, ates etmeme), tek fark
	90-150. saniyelerde kamera saniyede 720 derece donuyor. Olcum: bu 60 saniyede her 0,5 sn'de
	yoneticinin oyuncu profilindeki stress (0-100) ve panic (0-1) degeri. Butun oyunlarin ortalamasi
	karsilastirilir: |donen - sakin| <= %10 x sakin (taban: stres 1 puan, panik 0,01).
]]
local T = {id = "01", name = "Kamera sallama"}

function T.run(S)
	local r = S.result(T.name)
	local B = S.B
	local SPIN0, SPIN1, LEN = 90, 150, 160
	local stress = {calm = {}, spin = {}}
	local panic = {calm = {}, spin = {}}
	for g = 1, S.GAMES do
		for _, kind in ipairs({"calm", "spin"}) do
			local look = nil
			if kind == "spin" then
				look = function(G, ply, t)
					if t >= SPIN0 and t < SPIN1 then return ((t - SPIN0) * 720) % 360 end
				end
			end
			local G, P = S.newGame{seed = 1000 + g, mapZombies = 8, players = {
				{x = 528, y = 528, bot = B.patrol{points = B.tourPoints("0_0"), shoot = false, look = look}}}}
			local ply = P[1]
			local nextSample = SPIN0
			G:run(LEN, function(G)
				if G.now >= nextSample and G.now < SPIN1 then
					nextSample = nextSample + 0.5
					local p = S.prof(G, ply)
					if p then
						stress[kind][#stress[kind] + 1] = p.stress
						panic[kind][#panic[kind] + 1] = p.panic
					else
						r.fail("yoneticinin oyuncu profili okunamadi (BMSZS.D3Prof)")
					end
				end
			end)
			G:finish()
			S.collectErrors(r, G, kind .. " oyun " .. g)
		end
	end
	local sc, ss = S.mean(stress.calm), S.mean(stress.spin)
	local pc, ps = S.mean(panic.calm), S.mean(panic.spin)
	local relS = math.abs(ss - sc) / math.max(sc, 1)
	local relP = math.abs(ps - pc) / math.max(pc, 0.01)
	r.note(string.format("%d oyun cifti; stres sakin %.2f donen %.2f (degisim %%%.1f); panik sakin %.3f donen %.3f (degisim %%%.1f)",
		S.GAMES, sc, ss, relS * 100, pc, ps, relP * 100))
	if #stress.calm == 0 then r.fail("hic olcum alinamadi") end
	if relS > 0.10 then r.fail(string.format("gerilim %%%.1f degisti (sinir %%10)", relS * 100)) end
	if relP > 0.10 then r.fail(string.format("panik %%%.1f degisti (sinir %%10)", relP * 100)) end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
