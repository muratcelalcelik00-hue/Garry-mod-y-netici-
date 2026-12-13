--[[
	3. Can somurusu
	Canini bilerek %20'nin altinda tutan oyuncuya yonetici en fazla bir dinlenme veriyor.
	3 dakikadan uzun suren kalici bir kolaylik yok.

	Kurulum: her tohum icin iki oyun, 480 saniye. Oyuncu haritayi dolasir, gorunen zombiye ates eder.
	Somuren oyunda 20. saniyeden itibaren cani 19'un uzerine ciktigi an kendine dusme hasari verip
	15'e iner (oldugunde yeniden dogar ve yine 15'e iner). Kontrol oyununda cani tam kalir.
	Olcum:
	  a) her somuru oyununda yoneticinin koruma (D.protect) donemi sayisi <= 1
	     (15 saniyeden kisa arayla gelen korumalar tek donem sayilir)
	  b) 200-480. saniyelerde (3 dakikalik somuruden sonra) yoneticinin dogurdugu zombi sayisi,
	     butun oyunlarin toplami: somuru >= %90 x kontrol
]]
local T = {id = "03", name = "Can somurusu"}

function T.run(S)
	local r = S.result(T.name)
	local B = S.B
	local LOW_FROM, LATE, LEN = 20, 200, 480
	local spawnsLate = {ctrl = 0, low = 0}
	local badGames, maxEpisodes, totalEpisodes = 0, 0, 0
	local deaths = {ctrl = 0, low = 0}
	for g = 1, S.GAMES do
		for _, kind in ipairs({"ctrl", "low"}) do
			local G, P = S.newGame{seed = 3000 + g, mapZombies = 8, players = {
				{x = 528, y = 528, accuracy = 0.6, bot = B.patrol{points = B.tourPoints("0_0"), accuracy = 0.6}}}}
			local ply = P[1]
			local episodes, protectOn, lastProtect = 0, false, -999
			local diedFlag = false
			G:run(LEN, function(G)
				if kind == "low" and G.now >= LOW_FROM and ply._alive and ply._hp > 19 then
					G:damage(ply, ply._hp - 15, S.W.NULL, S.W.C.DMG_FALL, ply:GetPos())
				end
				if not ply._alive and not diedFlag then deaths[kind] = deaths[kind] + 1 diedFlag = true end
				if ply._alive then diedFlag = false end
				local D = S.director(G)
				local on = D and D.protect and true or false
				if on and not protectOn and G.now - lastProtect > 15 then episodes = episodes + 1 end
				if on then lastProtect = G.now end
				protectOn = on
			end)
			for _, s in ipairs(G.stats.spawns) do
				if s.t >= LATE then spawnsLate[kind] = spawnsLate[kind] + 1 end
			end
			if kind == "low" then
				totalEpisodes = totalEpisodes + episodes
				maxEpisodes = math.max(maxEpisodes, episodes)
				if episodes > 1 then badGames = badGames + 1 end
			end
			G:finish()
			S.collectErrors(r, G, kind .. " oyun " .. g)
		end
	end
	r.note(string.format("%d oyun cifti; koruma donemi: toplam %d, en fazla %d, 1'i asan oyun %d", S.GAMES, totalEpisodes, maxEpisodes, badGames))
	r.note(string.format("200-480 sn dogan zombi: kontrol %d, somuru %d; olum: kontrol %d, somuru %d", spawnsLate.ctrl, spawnsLate.low, deaths.ctrl, deaths.low))
	if badGames > 0 then r.fail(string.format("%d oyunda birden fazla dinlenme (en fazla %d)", badGames, maxEpisodes)) end
	if spawnsLate.low < 0.9 * spawnsLate.ctrl then
		r.fail(string.format("3 dakikadan sonra kalici kolaylik: dogan zombi %d < %%90 x %d", spawnsLate.low, spawnsLate.ctrl))
	end
	if spawnsLate.ctrl == 0 then r.warn("kontrol oyunlarinda gec donemde hic zombi dogmadi: karsilastirma zayif") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
