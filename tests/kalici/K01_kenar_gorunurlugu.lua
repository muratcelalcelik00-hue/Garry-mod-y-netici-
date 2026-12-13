--[[
	K01. Kenar gorunurlugu (bulunan hata: dogma yerinin yalnizca merkezine bakilmasi)
	Hata: eklenti bir noktanin gorunup gorunmedigine govdenin merkezinden ve iki uzak kenarindan bakiyordu;
	bir kapiyi egik goren oyuncu zombinin yalnizca bir yanini gorurken nokta "gorunmuyor" sayilip orada
	zombi dogabiliyordu (test 6). Uzak noktalarda (FarSpots) yanlara hic bakilmiyordu.
	Kurulum: 6 oda x 4 bakis yonu; her biri icin oyuncudan 700-3000 birim uzakta, duvar icinde olmayan
	rastgele noktalar arasindan "yalnizca kenardan gorunenler" secilir: sahte dunyanin kendi gorus
	hesabina (govdenin 7 noktasi, 120 derece koni) gore gorunen ama bel hizasindaki merkezi gorunmeyen noktalar.
	Her birinde ayni karede eklentinin SeenByAnyPlayer hesabi sorulur.
	Gecme: bu noktalardan eklentinin "gorunmuyor" dedigi sayisi tam 0 (ve kurulum icin en az 30 nokta).
]]
local T = {id = "K01", name = "Kenar gorunurlugu"}

function T.run(S)
	local r = S.result(T.name)
	local MAP, V, B = S.MAP, S.V, S.B
	local seed = 77
	local function rnd() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
	local function free(x, y)
		for _, o in ipairs({{0, 0}, {20, 0}, {-20, 0}, {0, 20}, {0, -20}}) do
			if not MAP.rectAt(x + o[1], y + o[2]) then return false end
		end
		return true
	end
	local edgeOnly, missed = 0, 0
	local examples = {}
	for gi, key in ipairs({"0_0", "2_2", "4_1", "1_3", "1_1", "3_2"}) do
		local c = B.room(key)
		for _, yaw in ipairs({0, 90, 180, 270}) do
			local G, P = S.newGame{seed = 11000 + gi * 1000 + yaw, mapZombies = 0, conv = {bmszs_director = 0},
				players = {{x = c.x + 100, y = c.y + 60, bot = function() return {yaw = yaw} end}}}
			local ply = P[1]
			G:run(0.5)
			local eye = ply:EyePos()
			for _ = 1, 4000 do
				local a, d = math.rad(yaw + (rnd() - 0.5) * 120), 700 + rnd() * 2300
				local x, y = ply._pos.x + math.cos(a) * d, ply._pos.y + math.sin(a) * d
				if free(x, y) then
					local pos = V.Vector(x, y, 0)
					if G:visibleToAnyPlayer(pos) and not G:clearLine(eye, pos + V.Vector(0, 0, 36)) then
						edgeOnly = edgeOnly + 1
						G:step() -- her bakis kendi karesinde (iz butcesi tazelenir)
						if not G.env.BMSZS.SeenByAnyPlayer(pos) then
							missed = missed + 1
							if #examples < 3 then
								examples[#examples + 1] = string.format("oda %s bakis %d: nokta (%.0f, %.0f), oyuncuya %.0f birim", key, yaw, pos.x, pos.y, pos:Distance(ply._pos))
							end
						end
					end
				end
			end
			G:finish()
			S.collectErrors(r, G, "oda " .. key .. " bakis " .. yaw)
		end
	end
	r.note(string.format("yalnizca kenardan gorunen %d nokta; eklentinin gormedigi %d", edgeOnly, missed))
	for _, e in ipairs(examples) do r.note("ornek: " .. e) end
	if edgeOnly < 30 then r.fail("kurulum: kenardan gorunen nokta cok az (" .. edgeOnly .. ")") end
	if missed > 0 then r.fail(missed .. " gorunen nokta eklentiye gorunmez geldi (sinir 0)") end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
