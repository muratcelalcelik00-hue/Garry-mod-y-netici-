--[[
	K06. Olum dinlenmesi satin alinamaz (bulunan hata: dusuk canla tekrar tekrar olmek)
	Hata: her olum 90 saniye baskisizlik, sonraki zirvenin alcalmasi ve beceri dususu getiriyordu.
	Yeniden dogmak bedava oldugu icin cani dusuk tutup olen oyuncu surekli dinlenme kazaniyordu (test 3).
	Kurulum: oyuncu 30. sn'de olur, dogar, cani 15'e iner, 50. sn'de yine olur (arada saglikli bir dakika yok).
	Sonra 75 sn tam canla yasar ve 130. sn'de bir kez daha olur.
	Gecme: ikinci olum ne son olum zamanini ne yenilgi sayisini degistirir; saglikli bir dakikadan sonraki
	ucuncu olum yine sayilir (olcum calisiyor).
]]
local T = {id = "K06", name = "Olum dinlenmesi"}

function T.run(S)
	local r = S.result(T.name)
	local B, W = S.B, S.W
	local c = B.room("0_0")
	local G, P = S.newGame{seed = 12401, mapZombies = 0, conv = {bmszs_director = 0}, players = {{x = c.x, y = c.y, bot = function() return {yaw = 0} end}}}
	local ply = P[1]
	local function kill() G:damage(ply, ply._hp + 10, W.NULL, W.C.DMG_FALL, ply:GetPos()) end
	G:run(30) kill()
	local p = S.prof(G, ply)
	local first, d1 = p.lastDeath, #(p.defeats or {})
	G:run(2) G:respawnPlayer(ply) G:damage(ply, 85, W.NULL, W.C.DMG_FALL, ply:GetPos())
	G:run(18) kill()
	local second, d2 = p.lastDeath, #(p.defeats or {})
	G:run(2) G:respawnPlayer(ply)
	G:run(75) kill()
	local third, d3 = p.lastDeath, #(p.defeats or {})
	G:finish()
	S.collectErrors(r, G, "oyun")
	r.note(string.format("olumler: %.0f / %.0f / %.0f sn kaydedildi; yenilgi sayisi %d / %d / %d", first or -1, second or -1, third or -1, d1, d2, d3))
	if not first or d1 ~= 1 then r.fail("kurulum: ilk olum sayilmadi") end
	if second ~= first or d2 ~= d1 then r.fail("dusuk canla hemen tekrar olmek yeni bir dinlenme kazandirdi") end
	if not third or third == first or d3 ~= 2 then r.fail("saglikli bir dakikadan sonraki olum sayilmadi") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
