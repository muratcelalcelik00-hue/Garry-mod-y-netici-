--[[
	9. Kenar durumlari
	Hic oyuncu yokken, herkes oluyken, zombi siniri doluyken ve navmesh yokken Lua hatasi 0.
	Yonetici kilitlenmiyor; sinir dolup bosalinca suruler yeniden gelmeye basliyor.

	Kurulum: 30 oyun navmesh'li, 30 oyun navmesh'siz. Her oyun ayni sirayla:
	  A  0-60 sn    sunucuda hic oyuncu yok (haritada 6 zombi)
	  B  60-120 sn  bir oyuncu baglanir, dolasir, ates eder
	  C  120-200 sn oyuncu olur ve yeniden dogmaz (herkes olu)
	  D  200 sn-    oyuncu yeniden dogar (olumsuz: hasar almaz), ates etmez; sinir 3'e, zorluk Kabus'a
	                cekilir. Yoneticinin yasayan zombisi 3'e ulasinca 20 sn beklenir, sonra hepsi oldurulur
	                (sinir bosalir). Bosaldiktan sonraki 180 saniyede en az 2 yeni zombi dogmali.
	Kilitlenme: tek bir hook/zamanlayici cagrisinda 20 milyon komut siniri asilirsa Lua hatasi sayilir.
	Gecme: toplam Lua hatasi 0, her oyunda sinir dolmus ve bosaldiktan sonra en az 2 zombi dogmus olmali.
]]
local T = {id = "09", name = "Kenar durumlari"}

function T.run(S)
	local r = S.result(T.name)
	local B = S.B
	local errs, kilit = 0, 0
	local neverFull, noReturn, totalSpawns = 0, 0, 0
	local phaseErr = {A = 0, B = 0, C = 0, D = 0}
	for _, nav in ipairs({true, false}) do
		for g = 1, S.GAMES do
			local G = S.newGame{seed = 9000 + g + (nav and 0 or 500), nav = nav, mapZombies = 6, players = {}}
			local function errCount() return #G.errors end
			local e0 = errCount()
			G:run(60)
			phaseErr.A = phaseErr.A + errCount() - e0
			-- B: bir oyuncu baglanir
			e0 = errCount()
			local start = B.room("0_0")
			local ply = G:addPlayer({x = start.x, y = start.y, respawn = false, bot = B.patrol{points = B.tourPoints("0_0"), accuracy = 0.5}})
			G:run(60)
			phaseErr.B = phaseErr.B + errCount() - e0
			-- C: herkes olu
			e0 = errCount()
			if ply._alive then G:killPlayer(ply, S.W.NULL) end
			G:run(80)
			phaseErr.C = phaseErr.C + errCount() - e0
			-- D: sinir dolar, bosalir
			e0 = errCount()
			G:respawnPlayer(ply)
			ply._bot = B.patrol{points = B.tourPoints("2_2"), shoot = false}
			G:setConVar("bmszs_director_max", 3)
			G:setConVar("bmszs_director_mode", 4)
			-- olumsuzluk: dunya hasari oyuncuya uygulamaz (GMod'daki god mode gibi)
			local realDamage = G.damage
			G.damage = function(self, target, ...) if target == ply then return end return realDamage(self, target, ...) end
			local full = false
			local waited = 0
			while waited < 300 do
				G:run(1)
				waited = waited + 1
				if #G:addonZombies() >= 3 then full = true break end
			end
			if not full then
				neverFull = neverFull + 1
			else
				G:run(20)
				for _, z in ipairs(G:addonZombies()) do realDamage(G, z, 10000, ply, S.W.C.DMG_BULLET) end
				G:run(0.2)
				local emptied = G.now
				G:run(180)
				local after = 0
				for _, s in ipairs(G.stats.spawns) do if s.t > emptied then after = after + 1 end end
				if after < 2 then noReturn = noReturn + 1 end
			end
			phaseErr.D = phaseErr.D + errCount() - e0
			totalSpawns = totalSpawns + #G.stats.spawns
			G:finish()
			for _, e in ipairs(G.errors) do if e.msg:find("KILITLENME") then kilit = kilit + 1 end end
			errs = errs + #G.errors
			S.collectErrors(r, G, (nav and "navmesh'li" or "navmesh'siz") .. " oyun " .. g)
		end
	end
	local n = S.GAMES * 2
	r.note(string.format("%d oyun (%d navmesh'li, %d navmesh'siz); Lua hatasi %d (oyuncu yok %d, oyuncu var %d, herkes olu %d, sinir %d), kilitlenme %d",
		n, S.GAMES, S.GAMES, errs, phaseErr.A, phaseErr.B, phaseErr.C, phaseErr.D, kilit))
	r.note(string.format("yonetici toplam %d zombi dogurdu; sinir hic dolmayan oyun %d, bosaldiktan sonra 180 sn'de 2 zombi gelmeyen oyun %d", totalSpawns, neverFull, noReturn))
	if errs > 0 then r.fail(errs .. " Lua hatasi (sinir 0)") end
	if kilit > 0 then r.fail(kilit .. " kilitlenme") end
	if neverFull > 0 then r.fail(neverFull .. " oyunda yonetici 300 sn'de 3 zombilik siniri bile dolduramadi") end
	if noReturn > 0 then r.fail(noReturn .. " oyunda sinir bosaldiktan sonra suruler yeniden gelmedi") end
	return r
end

return T
