--[[
	5. Kamp
	3 dakika ayni 300 birimlik alanda kalan oyuncuya zombiler tek bir kapidan siraya girip gelmiyor,
	en az 2 farkli yonden yaklasiyor.

	Kurulum: oyuncu dort kapili orta odada (2,2) dogar, 20-200. saniyelerde odanin ortasindaki
	100 birimlik bir halkada kalir (300 birimlik alanin icinde), cogunlukla doguya bakar ve
	gorunen zombiye ates eder (isabet %60). Harita zombileri 1500 birimden uzakta baslar.
	Olcum: kamp suresince odaya giren her zombi (harita ya da yonetici) odaya hangi kapidan girdi
	(odaya ilk girdigi andaki konumunun merkeze gore yonu: dogu/kuzey/bati/guney).
	Gecme: HER oyunda en az 2 farkli kapidan zombi girmeli.
]]
local T = {id = "05", name = "Kamp"}

function T.run(S)
	local r = S.result(T.name)
	local B, V, MAP = S.B, S.V, S.MAP
	local C0, C1 = 20, 200
	local room = MAP.rects[MAP.campRoom]
	local cx, cy = (room.x0 + room.x1) / 2, (room.y0 + room.y1) / 2
	local center = V.Vector(cx, cy, 0)
	local ring = {}
	for k = 0, 5 do
		local a = k / 6 * math.pi * 2
		ring[#ring + 1] = V.Vector(cx + math.cos(a) * 50, cy + math.sin(a) * 50, 0)
	end
	local NAMES = {"dogu", "kuzey", "bati", "guney"}
	local failGames, totalEntries = 0, 0
	local doorHist = {0, 0, 0, 0}
	local oneDoor, tooFew = 0, 0
	for g = 1, S.GAMES do
		local look = function(G, ply, t) return 45 * math.sin(t * 0.4) end
		local camp = B.patrol{points = ring, accuracy = 0.6, look = look}
		local G, P = S.newGame{seed = 5000 + g, mapZombies = 8, players = {{x = cx, y = cy, bot = camp}}}
		local ply = P[1]
		local inside = {}
		local doors = {}
		local entries = 0
		G:run(C1, function(G)
			if G.now < C0 then return end
			for _, z in ipairs(G.npcs) do
				if z._valid and z._spawned and not z.Dead then
					local inRoom = MAP.rectAt(z._pos.x, z._pos.y) == MAP.campRoom
					if inRoom and not inside[z] then
						inside[z] = true
						local a = math.deg(S.atan2(z._pos.y - cy, z._pos.x - cx))
						local sector = math.floor(((a % 360) + 45) / 90) % 4 + 1
						doors[sector] = (doors[sector] or 0) + 1
						doorHist[sector] = doorHist[sector] + 1
						entries = entries + 1
					end
				end
			end
		end)
		local distinct = 0
		for _ in pairs(doors) do distinct = distinct + 1 end
		totalEntries = totalEntries + entries
		if distinct < 2 then
			failGames = failGames + 1
			if entries < 2 then tooFew = tooFew + 1 else oneDoor = oneDoor + 1 end
		end
		G:finish()
		S.collectErrors(r, G, "oyun " .. g)
	end
	r.note(string.format("%d oyun; odaya giren zombi %d; kapi dagilimi %s %d, %s %d, %s %d, %s %d",
		S.GAMES, totalEntries, NAMES[1], doorHist[1], NAMES[2], doorHist[2], NAMES[3], doorHist[3], NAMES[4], doorHist[4]))
	if failGames > 0 then
		r.fail(string.format("%d/%d oyunda zombiler 2 farkli yonden gelmedi (tek kapidan: %d, 2'den az zombi geldi: %d)", failGames, S.GAMES, oneDoor, tooFew))
	end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
