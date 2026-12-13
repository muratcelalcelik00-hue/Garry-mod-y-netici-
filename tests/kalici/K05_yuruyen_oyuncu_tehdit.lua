--[[
	K05. Oyuncunun kendi yurumesi tehdit sayilmaz (bulunan hata: git-gel stresi sisiriyordu)
	Hata: "zombi bana geliyor mu" olcusu aradaki mesafenin kisalmasina bakiyordu; duran bir zombiye dogru
	yuruyen oyuncu "uzerine gelen zombi" gibi sayiliyordu. Ileri geri yurumek stresi sahte yere
	yukseltiyor, zirveyi erkene cekip dinlenme kazandiriyordu (test 4).
	Kurulum: koridorda sirti donuk, hareketsiz bir zombi; oyuncu 2000 birim geriden sessizce (yavas yurume)
	ona dogru 450 birime kadar yurur.
	Gecme: yuruyus boyunca tehdit (threat) hic 0.15'i asmaz; zombi yerinden oynamamis olmali (kurulum).
]]
local T = {id = "K05", name = "Yuruyen oyuncu tehdit"}

function T.run(S)
	local r = S.result(T.name)
	local B, V, MAP = S.B, S.V, S.MAP
	local cr = MAP.rects[MAP.corridor]
	local cy = (cr.y0 + cr.y1) / 2
	local zx = 2600
	local goal = V.Vector(zx - 450, cy, 0)
	local maxThreat, moved = 0, 0
	for g = 1, 5 do
		local bot = function(G, ply, dt) return {moveTo = goal, walk = true, yaw = 0} end
		local G, P = S.newGame{seed = 12300 + g, mapZombies = 0, conv = {bmszs_director = 0},
			players = {{x = zx - 2000, y = cy, bot = bot}}}
		local ply = P[1]
		local z = G:placeZombie(zx, cy, 0)
		z.NextWanderTime = G.now + 1000
		z.NextIdleTime = G.now + 1000
		local start = z:GetPos()
		G:run(25, function(G)
			z.NextWanderTime = G.now + 100
			z.NextIdleTime = G.now + 100
			local p = S.prof(G, ply)
			if p and p.threat then maxThreat = math.max(maxThreat, p.threat) end
		end)
		moved = math.max(moved, z:GetPos():Distance(start))
		if ply._pos:Distance(goal) > 60 then r.fail("kurulum: oyuncu zombiye yaklasamadi") end
		G:finish()
		S.collectErrors(r, G, "oyun " .. g)
	end
	r.note(string.format("en yuksek tehdit %.3f, zombinin yer degistirmesi %.0f", maxThreat, moved))
	if moved > 10 then r.fail("kurulum: zombi yerinden oynadi") end
	if maxThreat > 0.15 then r.fail(string.format("duran zombiye yurumek tehdit sayildi: %.3f > 0.15", maxThreat)) end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
