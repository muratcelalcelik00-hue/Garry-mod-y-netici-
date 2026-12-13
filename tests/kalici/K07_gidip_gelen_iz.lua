--[[
	K07. Gidip gelen iz bakis butcesini tuketmez (bulunan hata: git-gel surulerin dogmasini engelliyordu)
	Hata: "oyuncunun son bir dakikada gordugu yer" denetimi izindeki her noktadan ayri bakiyordu; ayni
	1000 birimde ileri geri yuruyen oyuncunun izi yuzlerce tekrar noktayla doluyor, bakis butcesi
	bitiyor ve her yer "goruldu" sayiliyordu: dalgalar tek zombiyle kaliyordu (test 4).
	Kurulum: oyuncu 60 sn koridorda 1000 birim ileri geri yurur. Sonra koridordan hic gorunmeyen,
	2200 birimden yakin bir oda noktasi icin denetim 60 bakislik butceyle sorulur.
	Gecme: cevap "gorulmedi" ve harcanan bakis <= 40.
]]
local T = {id = "K07", name = "Gidip gelen iz"}

function T.run(S)
	local r = S.result(T.name)
	local B, V, MAP = S.B, S.V, S.MAP
	local cr = MAP.rects[MAP.corridor]
	local cy = (cr.y0 + cr.y1) / 2
	local A, Bp = V.Vector(700, cy, 0), V.Vector(1700, cy, 0)
	local G, P = S.newGame{seed = 12501, mapZombies = 0, conv = {bmszs_director = 0},
		players = {{x = A.x, y = A.y, bot = B.patrol{points = {Bp, A}, shoot = false}}}}
	G:run(60)
	-- koridordaki yuruyus cizgisinin hicbir noktasindan gorunmeyen, ama 2200'den yakin bir nokta
	local target
	for _, key in ipairs({"0_3", "1_3", "2_3", "0_4", "1_4", "2_4"}) do
		local c = B.room(key)
		for _, off in ipairs({{-300, -300}, {300, -300}, {-300, 300}, {300, 300}, {0, 0}}) do
			local q = V.Vector(c.x + off[1], c.y + off[2], 0)
			local near, hidden = false, true
			for x = A.x, Bp.x, 20 do
				local e = V.Vector(x, cy, 64)
				if e:Distance(q) < 2200 then near = true end
				if G:clearLine(e, q + V.Vector(0, 0, 40)) then hidden = false break end
			end
			if near and hidden then target = q break end
		end
		if target then break end
	end
	local seen, left = true, 0
	if target then
		G:step()
		seen, left = G.env.BMSZS.D3SeenFromPath(target, 60)
	end
	G:finish()
	S.collectErrors(r, G, "oyun")
	r.note(string.format("nokta %s; cevap %s, harcanan bakis %d", target and string.format("(%.0f, %.0f)", target.x, target.y) or "yok", seen and "goruldu" or "gorulmedi", 60 - (left or 0)))
	if not target then r.fail("kurulum: uygun nokta bulunamadi") end
	if seen then r.fail("gorulmeyen nokta 'goruldu' sayildi (bakis butcesi tukendi)") end
	if 60 - left > 40 then r.fail("ileri geri iz cok bakis harcadi: " .. (60 - left)) end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
