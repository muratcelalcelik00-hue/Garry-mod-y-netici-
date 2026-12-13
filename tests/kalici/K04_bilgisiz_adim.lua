--[[
	K04. Bilgisiz emirler kisa adimdir (bulunan hata: "her seyi bilen zombi")
	Hata: hicbir sey gormemis/duymamis zombiler tek emirde cok uzaga gonderilebiliyordu: ulasamadigi
	bir arama merkezinin 380 birim cevresine, ya da sesi duyan bir zombinin pesinden sesin yanina.
	Boylece gizlenen oyuncunun yanina dogru 400+ birimlik "bilgili" adimlar cikiyordu (test 7).
	Kurulum (koridorda, oyuncu uzakta):
	  a) zombi arama kipinde, arama merkezi 2500 birim otede (ulasamadigi bir yer).
	  b) A zombisi 1500 birim otedeki bir silah sesini duyar; 350 birim arkasindaki B duymaz, A'nin pesine takilir.
	Gecme: (a) aramadaki her emir zombinin o anki yerinden <= 400 birim;
	       (b) B'nin her emri <= 400 birim ve B en az bir kez pesine takilmis.
]]
local T = {id = "K04", name = "Bilgisiz adim"}

function T.run(S)
	local r = S.result(T.name)
	local B, V, MAP = S.B, S.V, S.MAP
	local cr = MAP.rects[MAP.corridor]
	local cy = (cr.y0 + cr.y1) / 2
	local far = B.room("4_0")
	local maxSearch, maxFollow, follows, searchOrders = 0, 0, 0, 0
	for g = 1, 10 do
		local G = S.newGame{seed = 12200 + g, mapZombies = 0, conv = {bmszs_director = 0},
			players = {{x = far.x, y = far.y, bot = function() return {yaw = 0} end}}}
		local Z = G.env.BMSZS
		-- a) arama
		local zs = G:placeZombie(600, cy, 0)
		G:run(0.5)
		local st = Z.GetZombies()[zs]
		st.mode = "search"
		st.center = V.Vector(3100, cy, 0)
		st.searchUntil = G.now + 25
		st.nextPoint = 0
		-- b) pesine takilma
		local a = G:placeZombie(2000, cy, 0)
		local b = G:placeZombie(1650, cy, 0)
		G.orderObservers[#G.orderObservers + 1] = function(rec)
			local step = rec.goal:Distance(rec.from)
			if rec.ent == zs and st.mode == "search" then
				searchOrders = searchOrders + 1
				maxSearch = math.max(maxSearch, step)
			elseif rec.ent == b then
				follows = follows + 1
				maxFollow = math.max(maxFollow, step)
			end
		end
		G:run(0.5)
		Z.Noise(V.Vector(3500, cy, 0), 1600, "gun")
		G:run(25)
		G:finish()
		S.collectErrors(r, G, "oyun " .. g)
	end
	r.note(string.format("arama: %d emir, en uzun adim %.0f; pesine takilma: %d emir, en uzun adim %.0f", searchOrders, maxSearch, follows, maxFollow))
	if searchOrders == 0 then r.fail("kurulum: arama emri yok") end
	if follows == 0 then r.fail("kurulum: pesine takilan zombi yok") end
	if maxSearch > 400 then r.fail(string.format("arama tek emirde %.0f birim gonderdi (sinir 400)", maxSearch)) end
	if maxFollow > 400 then r.fail(string.format("pesine takilan zombi tek emirde %.0f birim gonderildi (sinir 400)", maxFollow)) end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
