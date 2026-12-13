--[[
	10. Performans
	Suru aninda tek bir karede gecici varlik yaratma sayisi 0, gorus kontrolu (trace) en fazla 60.

	Kurulum: 30 oyun, 300 saniye, sunucu kare hizi 66/sn (kare = 1/66 sn), Kabus zorlugu, sinir 20,
	iki oyuncu haritayi dolasip ates eder (gurultu ve gerilim yukselsin diye).
	Suru: eklentinin 6 saniye icinde en az 3 zombi dogurdugu her an. Suru penceresi: ilk dogmadan
	0,5 sn once baslar, son dogmadan ya da ilk dogmadan 6 sn sonrasindan (hangisi gec ise) 0,5 sn sonra biter
	(boylece suruyu kuran arama ve 5 sn sonraki yurume emirleri de icinde kalir).
	Olcum: suru pencerelerindeki her karede eklentinin cagirdigi util.TraceLine/TraceHull/TraceEntity/
	QuickTrace sayisi ve gecici varlik yaratma sayisi (ents.Create ile esya olmayan yardimci varlik,
	util.Effect, ents.CreateClientProp). Gecme: her karede iz <= 60 ve gecici varlik = 0.
]]
local T = {id = "10", name = "Performans"}

function T.run(S)
	local r = S.result(T.name)
	local B = S.B
	local LEN = 300
	local maxTr, maxTemp, tempTotal, overFrames, hordes, gamesNoHorde = 0, 0, 0, 0, 0, 0
	local maxTrAll = 0
	local worst
	for g = 1, S.GAMES do
		local s1, s2 = B.room("0_0"), B.room("2_2")
		local G = S.newGame{seed = 10000 + g, dt = 1 / 66, recordFrames = true, mapZombies = 8,
			conv = {bmszs_director_mode = 4, bmszs_director_max = 20}, players = {
				{x = s1.x, y = s1.y, bot = B.patrol{points = B.tourPoints("0_0"), accuracy = 0.4}},
				{x = s2.x, y = s2.y, bot = B.patrol{points = B.tourPoints("2_2"), accuracy = 0.4}}}}
		G:run(LEN)
		-- suru pencereleri
		local times = {}
		for _, s in ipairs(G.stats.spawns) do times[#times + 1] = s.t end
		local windows = {}
		local i = 1
		while i <= #times do
			local j = i
			while times[j + 1] and times[j + 1] - times[i] <= 6 do j = j + 1 end
			if j - i + 1 >= 3 then
				windows[#windows + 1] = {times[i] - 0.5, math.max(times[j], times[i] + 6) + 0.5}
				i = j + 1
			else
				i = i + 1
			end
		end
		hordes = hordes + #windows
		if #windows == 0 then gamesNoHorde = gamesNoHorde + 1 end
		for _, f in ipairs(G.stats.frames) do
			if f.traces > maxTrAll then maxTrAll = f.traces end
			for _, w in ipairs(windows) do
				if f.t >= w[1] and f.t <= w[2] then
					if f.traces > maxTr then maxTr = f.traces worst = string.format("oyun %d, t=%.2f", g, f.t) end
					if f.traces > 60 then overFrames = overFrames + 1 end
					if f.temp > maxTemp then maxTemp = f.temp end
					tempTotal = tempTotal + f.temp
					break
				end
			end
		end
		G:finish()
		S.collectErrors(r, G, "oyun " .. g)
	end
	r.note(string.format("%d oyun, %d suru; suru karelerinde en cok iz %d (%s), 60'i asan kare %d, gecici varlik %d; butun oyunda en cok iz/kare %d",
		S.GAMES, hordes, maxTr, worst or "-", overFrames, tempTotal, maxTrAll))
	if hordes == 0 then r.fail("hic suru olmadi: olculemedi") end
	if gamesNoHorde > 0 then r.warn(gamesNoHorde .. " oyunda suru olmadi") end
	if maxTr > 60 then r.fail(string.format("suru aninda bir karede %d iz (sinir 60), %d kare sinirin ustunde", maxTr, overFrames)) end
	if tempTotal > 0 then r.fail(tempTotal .. " gecici varlik yaratildi (sinir 0)") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
