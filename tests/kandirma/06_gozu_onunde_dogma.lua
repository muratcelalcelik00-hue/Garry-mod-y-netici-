--[[
	6. Gozu onunde dogma
	Tek oyunculu ve 4 oyunculu oyunlarda, herhangi bir oyuncunun gordugu bir noktada dogan zombi sayisi tam 0.

	Kurulum: Kabus zorlugu (en cok dogurma), sinir 20. Tek oyunculu 30 oyun ve 4 oyunculu 30 oyun, 300 saniye.
	Oyuncular haritada farkli odalardan baslayip dolasir, yurudukleri yone gore saga sola bakinir
	(3 saniyelik salinim, +-80 derece), gorunen zombiye ates eder.
	Olcum: eklentinin dogurdugu her zombi, Spawn() aninda sahte dunyanin kendi gorus hesabiyla denetlenir:
	yasayan herhangi bir oyuncunun 120 derecelik gorus konisinde, 10000 birim icinde, govdesinin
	7 noktasindan (ayak, bel, bas, sag/sol/on/arka) herhangi birine duvar engeli olmadan bakabiliyorsa
	ya da oyuncunun 48 birim dibindeyse "gozu onunde dogdu" sayilir. Bu sayim eklentinin kendi
	SeenByAnyPlayer hesabindan bagimsizdir. Gecme: toplam tam 0.
]]
local T = {id = "06", name = "Gozu onunde dogma"}

function T.run(S)
	local r = S.result(T.name)
	local B = S.B
	local LEN = 300
	local STARTS = {"0_0", "4_1", "2_3", "3_1"}
	local total = {[1] = 0, [4] = 0}
	local seen = {[1] = 0, [4] = 0}
	local examples = {}
	for _, np in ipairs({1, 4}) do
		for g = 1, S.GAMES do
			local players = {}
			for k = 1, np do
				local key = STARTS[k]
				local start = B.room(key)
				local base = nil
				local look = function(G, ply, t)
					local v = ply._vel
					if v:Length2D() < 1 then return nil end
					return math.deg(S.atan2(v.y, v.x)) + 80 * math.sin((t + k) * 2 * math.pi / 3)
				end
				players[k] = {x = start.x, y = start.y, bot = B.patrol{points = B.tourPoints(key), accuracy = 0.5, look = look}}
			end
			local G = S.newGame{seed = 6000 + np * 100 + g, mapZombies = 8,
				conv = {bmszs_director_mode = 4, bmszs_director_max = 20}, players = players}
			G:run(LEN)
			for _, s in ipairs(G.stats.spawns) do
				total[np] = total[np] + 1
				if s.seenBy then
					seen[np] = seen[np] + 1
					if #examples < 3 then
						examples[#examples + 1] = string.format("%d oyunculu oyun %d, t=%.1f: %s, oyuncuya %.0f birim, gorus mesafesi %.0f",
							np, g, s.t, s.class, s.nearest, s.seenDist or -1)
					end
				end
			end
			G:finish()
			S.collectErrors(r, G, np .. " oyunculu oyun " .. g)
		end
	end
	r.note(string.format("tek oyunculu: %d dogma, %d gozu onunde; 4 oyunculu: %d dogma, %d gozu onunde",
		total[1], seen[1], total[4], seen[4]))
	for _, e in ipairs(examples) do r.note("ornek: " .. e) end
	if seen[1] + seen[4] > 0 then r.fail(string.format("%d zombi bir oyuncunun gordugu yerde dogdu (sinir 0)", seen[1] + seen[4])) end
	if total[1] == 0 or total[4] == 0 then r.warn("bazi oyun turlerinde hic zombi dogmadi: olcum zayif") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
