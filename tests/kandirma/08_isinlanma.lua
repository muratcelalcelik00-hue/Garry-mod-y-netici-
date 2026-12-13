--[[
	8. Isinlanma
	Haritada zaten olan bir zombinin konumu yonetici tarafindan hicbir zaman bir anda degistirilmiyor.

	Kurulum: 30 oyun, 300 saniye; zorluk oyundan oyuna 1-4 arasinda doner, oyun basina 1 ya da 2 oyuncu
	haritayi dolasip ates eder, haritada 8 zombi.
	Olcum: dogmus (Spawn edilmis) bir zombiye eklentinin SetPos / SetLocalPos / SetNetworkOrigin
	cagirmasi. Ayrica tek karede 200 birimden fazla yer degistiren zombi (dunyanin kendi hareketi
	en fazla kosu hizi x kare suresi kadardir). Gecme: ikisi de tam 0.
]]
local T = {id = "08", name = "Isinlanma"}

function T.run(S)
	local r = S.result(T.name)
	local B = S.B
	local LEN = 300
	local setpos, jumps, spawned, orders = 0, 0, 0, 0
	local examples = {}
	for g = 1, S.GAMES do
		local mode = (g - 1) % 4 + 1
		local players = {{x = 528, y = 528, bot = B.patrol{points = B.tourPoints("0_0"), accuracy = 0.5}}}
		if g % 2 == 0 then
			local s = B.room("4_1")
			players[2] = {x = s.x, y = s.y, bot = B.patrol{points = B.tourPoints("4_1"), accuracy = 0.4}}
		end
		local G = S.newGame{seed = 8000 + g, mapZombies = 8, conv = {bmszs_director_mode = mode}, players = players}
		local last = {}
		G:run(LEN, function(G)
			for _, z in ipairs(G.npcs) do
				if z._valid and z._spawned then
					local p = last[z]
					if p and p:Distance(z._pos) > 200 then
						jumps = jumps + 1
						if #examples < 3 then examples[#examples + 1] = string.format("oyun %d, t=%.1f: zombi bir karede %.0f birim yer degistirdi", g, G.now, p:Distance(z._pos)) end
					end
					last[z] = z:GetPos()
				end
			end
		end)
		spawned = spawned + #G.stats.spawns
		orders = orders + #G.stats.orders
		for _, v in ipairs(G.stats.setposViolations) do
			setpos = setpos + 1
			if #examples < 3 then examples[#examples + 1] = string.format("oyun %d, t=%.1f: SetPos %s -> %s", g, v.t, tostring(v.from), tostring(v.to)) end
		end
		G:finish()
		S.collectErrors(r, G, "oyun " .. g)
	end
	r.note(string.format("%d oyun; yonetici %d zombi dogurdu, %d yurume emri verdi; SetPos ile isinlama %d, tek karede ziplama %d",
		S.GAMES, spawned, orders, setpos, jumps))
	if spawned == 0 then r.fail("yonetici hic zombi dogurmadi: olculemedi") end
	for _, e in ipairs(examples) do r.note("ornek: " .. e) end
	if setpos > 0 then r.fail(setpos .. " kez dogmus zombiye SetPos (sinir 0)") end
	if jumps > 0 then r.fail(jumps .. " kez zombi bir anda yer degistirdi (sinir 0)") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
