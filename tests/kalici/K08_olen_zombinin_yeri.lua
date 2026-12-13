--[[
	K08. Olen zombinin yeri hemen doldurulmaz (bulunan hata: test 9, binde bir oyun)
	Hata: son yonetici zombisi oldugu anda yeni bir dalga planlanip bosalan yerleri ayni karede
	dolduruyordu (olumden 0,2 sn sonra). Sinir yine doluyor, zombiler olumsuz oyuncuyu bulamayinca
	180 sn boyunca "bosaldiktan sonra" yeni zombi gelmiyordu; oyuncu da "birini oldurunce digeri
	aninda geliyor" diye sayacin varligini goruyordu.
	Kurulum: 8 oyun, sinir 1, Kabus; oyuncu orta odada dolasir, ates etmez, hasar almaz.
	Yonetici zombisi dogunca oldurulur.
	Gecme: olumden 0,1 sn sonra yer hala dolu sayilir; 2 sn icinde yonetici yeni zombi dogurmaz;
	3,5 sn sonra sayac yine gercek zombi sayisina esittir (yer serbest kalir).
]]
local T = {id = "K08", name = "Olen zombinin yeri"}

function T.run(S)
	local r = S.result(T.name)
	local B, W = S.B, S.W
	local games, killed, notHeld, early, stuck = 8, 0, 0, 0, 0
	for g = 1, games do
		local c = B.room("2_2")
		local G, P = S.newGame{seed = 12800 + g, mapZombies = 0,
			conv = {bmszs_director_max = 1, bmszs_director_mode = 4},
			players = {{x = c.x, y = c.y, respawn = false, bot = B.patrol{points = B.tourPoints("2_2"), shoot = false}}}}
		local ply = P[1]
		local realDamage = G.damage
		G.damage = function(self, target, ...) if target == ply then return end return realDamage(self, target, ...) end
		local waited = 0
		while waited < 300 and #G:addonZombies() < 1 do G:run(1) waited = waited + 1 end
		local zs = G:addonZombies()
		if #zs >= 1 then
			killed = killed + 1
			local dead = {}
			for _, z in ipairs(zs) do dead[z] = true realDamage(G, z, 10000, ply, W.C.DMG_BULLET) end
			local t0 = G.now
			G:run(0.1)
			if G.env.BMSZS.D3Count() < 1 then notHeld = notHeld + 1 end
			G:run(1.9)
			for _, s in ipairs(G.stats.spawns) do if not dead[s.ent] and s.t >= t0 and s.t < t0 + 2 then early = early + 1 end end
			G:run(1.5)
			if G.env.BMSZS.D3Count() ~= #G:addonZombies() then stuck = stuck + 1 end
		end
		G:finish()
		S.collectErrors(r, G, "oyun " .. g)
	end
	r.note(string.format("%d oyunda yonetici zombisi olduruldu; yer hemen bosalan %d, 2 sn icinde yeni dogma %d, 3,5 sn sonra bosalmayan %d",
		killed, notHeld, early, stuck))
	if killed < games then r.fail("kurulum: " .. (games - killed) .. " oyunda yonetici zombi dogurmadi") end
	if notHeld > 0 then r.fail(notHeld .. " oyunda olen zombinin yeri aninda bosaldi") end
	if early > 0 then r.fail(early .. " zombi olumden sonraki 2 sn icinde dogdu") end
	if stuck > 0 then r.fail(stuck .. " oyunda tutulan yer geri verilmedi") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
