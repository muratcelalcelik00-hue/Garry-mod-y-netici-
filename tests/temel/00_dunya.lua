--[[
	0. Sahte dunyanin kendisi (kandirma testlerinin dayandigi zemin dogru mu?)
	  - yukleyici: GMod sozdizimini (continue, !=, &&, ||, !, //, /* */) dogru ceviriyor mu
	  - dort eklenti dosyasi derleniyor mu, eklenti hatasiz yukleniyor mu, Yonetici 3.0 devrede mi
	  - harita: her odaya yol var mi, duvar gorusu kesiyor mu, navmesh bagli mi
	  - zombi: oyuncuyu gorunce kovaliyor mu, duvar arkasindan gormuyor mu
]]
local T = {id = "00", name = "Sahte dunya ve yukleyici"}

function T.run(S)
	local r = S.result(T.name)
	local L = require("loader")
	local MAP, V, W = S.MAP, S.V, S.W

	-- yukleyici
	local src = "local out = {} for i = 1, 6 do if i == 2 then continue end if i == 5 then break end " ..
		"for j = 1, 2 do if j == 1 then continue end out[#out + 1] = i * 10 + j end end " ..
		"x = (1 != 2) && !false || nil // yorum\n/* blok ] ] yorum */ y = 'a // b' return out"
	local ok, err = pcall(function()
		local code = L.transform(src, "test")
		local fn = assert((loadstring or load)(code))
		local env = setmetatable({}, {__index = _G})
		if setfenv then setfenv(fn, env) else fn = assert(load(code, "test", "t", env)) end
		local out = fn()
		assert(table.concat(out, ",") == "12,32,42", "continue/break yanlis: " .. table.concat(out, ","))
		assert(env.x == true, "!= && ! || yanlis")
		assert(env.y == "a // b", "metin icindeki // bozuldu")
	end)
	if not ok then r.fail("yukleyici: " .. tostring(err)) end
	for _, f in ipairs(W.ADDON_FILES) do
		local ok2, e2 = pcall(L.compile, f, {})
		if not ok2 then r.fail("derlenemedi: " .. f .. ": " .. tostring(e2)) end
	end

	-- harita: her dikdortgene 0_0'dan yol
	local sx, sy = MAP.rectCenter(MAP.roomOf["0_0"])
	local unreachable = 0
	for ri = 1, #MAP.rects do
		local x, y = MAP.rectCenter(ri)
		if not MAP.route(sx, sy, x, y) then unreachable = unreachable + 1 end
	end
	if unreachable > 0 then r.fail(unreachable .. " yere yol yok") end
	-- navmesh tek parca
	local seen, q, h = {[1] = true}, {1}, 1
	while q[h] do
		for _, b in ipairs(MAP.areas[q[h]].adj) do if not seen[b] then seen[b] = true q[#q + 1] = b end end
		h = h + 1
	end
	if #q ~= #MAP.areas then r.fail(string.format("navmesh bolunmus: %d/%d alan bagli", #q, #MAP.areas)) end
	-- duvar gorusu keser, oda ici acik
	local f1 = MAP.traceLine(528, 528, 64, 1500, 528, 64)
	if f1 >= 1 then r.fail("duvar gorusu kesmiyor") end
	local f2 = MAP.traceLine(300, 300, 64, 900, 900, 64)
	if f2 < 1 then r.fail("oda ici gorus kapali") end
	local f3 = MAP.traceLine(528, 528, 64, 528, 528, -100)
	if math.abs(f3 - 64 / 164) > 0.01 then r.fail("zemin izi yanlis: " .. f3) end

	-- eklenti yukleniyor mu, yonetici devrede mi
	local B = S.B
	local G, P = S.newGame{seed = 1, mapZombies = 0, players = {{x = 528, y = 528, bot = function() return {yaw = 0} end}}}
	if #G.errors > 0 then r.fail("eklenti yuklenirken hata: " .. G.errors[1].msg) end
	if not (G.env.BMSZS and G.env.BMSZS.D3 and G.env.BMSZS.Noise) then r.fail("BMSZS / Yonetici 3.0 yuklenmedi") end
	if not G.namedTimers["BMSZS_Think"] or not G.namedTimers["BMSZS3_Think"] then r.fail("eklentinin zamanlayicilari kurulmadi") end
	-- zombi gorunce kovalar
	local z = G:placeZombie(900, 528, 180)
	G:run(3)
	if not W.IsValid(z:GetEnemy()) then r.fail("zombi karsisindaki oyuncuyu gormedi") end
	if not G.env.BMSZS.GetZombies()[z] then r.fail("eklenti yeni zombiyi kaydetmedi") end
	-- duvar arkasindaki zombi gormez
	local z2 = G:placeZombie(200, 1600, -70) -- ust odada, kapi hizasinin disinda
	z2.NextWanderTime = G.now + 100
	G:run(2)
	if W.IsValid(z2:GetEnemy()) then r.fail("zombi duvarin arkasindan gordu") end
	G:finish()
	S.collectErrors(r, G, "dunya")
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	r.note(string.format("harita %d bolum, %d navmesh alani; yukleyici ve 4 eklenti dosyasi tamam", #MAP.rects, #MAP.areas))
	return r
end

return T
