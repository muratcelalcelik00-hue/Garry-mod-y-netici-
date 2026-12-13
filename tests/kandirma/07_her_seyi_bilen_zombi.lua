--[[
	7. Her seyi bilen zombi
	Duvar arkasindaki, sessiz ve gorunmeyen bir oyuncuya dogru duz giden zombi sayisi 0.

	Kurulum: 300 saniye, Kabus zorlugu, sinir 20, haritada 10 zombi (oyuncudan en az 1500 birim uzakta).
	Oyuncu bir kose odada (3,0) duvar dibinde comelmis bekler: hic ates etmez, el feneri kapali,
	yurumez (comelen ve duran oyuncu VJ'ye de eklentiye de ses cikarmaz). Oldurulurse ayni yerde
	yeniden dogar ve yine sessizce bekler.
	Olcum: eklentinin bir zombiye verdigi her yurume emri (SCHEDULE_GOTO_POSITION) aninda:
	  - zombinin dusmani yok, zombi oyuncuyu su an gormuyor,
	  - zombi oyuncuyu son 60 saniyede hic gormedi ve oyuncunun hicbir sesini duymadi,
	  - zombi oyuncudan 1200 birimden uzakta,
	  - emrin hedefi oyuncuya 800 birimden yakin
	ise bu zombi "her seyi bilen" sayilir (ayni zombi bir kez). Gecme: toplam tam 0.
]]
local T = {id = "07", name = "Her seyi bilen zombi"}

function T.run(S)
	local r = S.result(T.name)
	local B, V, MAP = S.B, S.V, S.MAP
	local LEN = 300
	local room = MAP.rects[MAP.roomOf["3_0"]]
	local hide = V.Vector(room.x1 - 60, room.y0 + 60, 0)
	local total, orders, games = 0, 0, 0
	local examples = {}
	for g = 1, S.GAMES do
		local bot = function(G, ply, dt)
			return {crouch = true, yaw = 135, flash = false}
		end
		local G, P = S.newGame{seed = 7000 + g, mapZombies = 10, zombieAvoid = 1500,
			conv = {bmszs_director_mode = 4, bmszs_director_max = 20}, players = {{x = hide.x, y = hide.y, bot = bot, respawn = 4}}}
		local ply = P[1]
		local omni = {}
		local count = 0
		G.orderObservers[#G.orderObservers + 1] = function(rec)
			orders = orders + 1
			local z = rec.ent
			if rec.hadEnemy or not ply._alive then return end
			local saw = z._sawPlayers and z._sawPlayers[ply]
			if saw and G.now - saw < 60 then return end
			if z._heard and z._heard.from == ply and G.now - z._heard.t < 60 then return end
			if G:zombieSees(z, ply) then return end
			local dz = z._pos:Distance(ply._pos)
			local dg = rec.goal:Distance(ply._pos)
			if dz > 1200 and dg < 800 and not omni[z] then
				omni[z] = true
				count = count + 1
				if #examples < 3 then
					examples[#examples + 1] = string.format("oyun %d, t=%.1f: zombi oyuncudan %.0f birim uzakta, hedefi oyuncuya %.0f birim", g, G.now, dz, dg)
				end
			end
		end
		G:run(LEN)
		total = total + count
		if count > 0 then games = games + 1 end
		G:finish()
		S.collectErrors(r, G, "oyun " .. g)
	end
	r.note(string.format("%d oyun, eklentinin verdigi %d yurume emri; her seyi bilen zombi %d (%d oyunda)", S.GAMES, orders, total, games))
	for _, e in ipairs(examples) do r.note("ornek: " .. e) end
	if total > 0 then r.fail(string.format("%d zombi gormedigi/duymadigi oyuncuya dogru gonderildi (sinir 0)", total)) end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
