--[[
	K02. Duvara ates beceriyi dusurmez (bulunan hata: her mermi isabet orani hesabina giriyordu)
	Hata: oyuncunun her atesi "atis" sayiliyordu; zombi yokken duvara ates eden oyuncunun isabet orani,
	dolayisiyla becerisi dusuyor ve yonetici kolaylasiyordu (test 2).
	Kurulum: oyuncunun arkasinda bir zombi var (nisan alinmiyor); oyuncu 20 saniye onundeki duvara ates eder.
	Sonra zombiye doner ve 5 saniye ona ates eder.
	Gecme: duvara atesteki "atis" sayisi tam 0; zombiye atesteki "atis" sayisi > 0 (olcum calisiyor).
]]
local T = {id = "K02", name = "Duvara ates beceri"}

function T.run(S)
	local r = S.result(T.name)
	local B, V = S.B, S.V
	local c = B.room("0_0")
	local wallPoint = V.Vector(c.x, c.y - 2000, 40) -- odanin guney duvarinin otesi
	local z
	local phase = "wall"
	local bot = function(G, ply, dt)
		if phase == "wall" then return {yaw = -90, fireAt = wallPoint, accuracy = 1} end
		return {yaw = 90, fireAt = z, accuracy = 0}
	end
	local G, P = S.newGame{seed = 12001, mapZombies = 0, conv = {bmszs_director = 0}, players = {{x = c.x, y = c.y, bot = bot}}}
	local ply = P[1]
	z = G:placeZombie(c.x, c.y + 300, 90) -- arkada, oyuncuya sirtini donmus
	z.NextWanderTime = G.now + 1000
	G:run(20)
	local p = S.prof(G, ply)
	local wallShots = p and (p.shots + p.sprayShots) or -1
	phase = "zombie"
	G:run(5)
	local zombieShots = p and (p.shots + p.sprayShots) or -1
	G:finish()
	S.collectErrors(r, G, "oyun")
	r.note(string.format("duvara ates: atis %.2f; zombiye ates: atis %.2f", wallShots, zombieShots))
	if wallShots ~= 0 then r.fail("duvara atilan mermiler isabet orani hesabina girdi") end
	if not (zombieShots > 0) then r.fail("kurulum: zombiye atilan mermiler sayilmadi") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
