--[[
	K03. Kare basina tek iz butcesi (bulunan hata: suru karesinde 291 iz)
	Hata: eklentinin iki dosyasi her biri kendi basina iz atiyordu; bir suru karesinde 60 sinirini asiyordu (test 10).
	Kurulum: (a) is disinda ayni karede 120 iz istenir; (b) bir is (coroutine) 120 iz ister.
	Gecme: (a) donen iz sayisi <= TRACE_CAP ve sonraki karede butce yeniden dolar;
	       (b) is hicbir karede TRACE_CAP'ten fazla iz atmaz ve 120 izin hepsini birkac karede bitirir.
]]
local T = {id = "K03", name = "Iz butcesi"}

function T.run(S)
	local r = S.result(T.name)
	local B, V = S.B, S.V
	local c = B.room("0_0")
	local G, P = S.newGame{seed = 12101, mapZombies = 0, conv = {bmszs_director = 0}, players = {{x = c.x, y = c.y, bot = function() return {yaw = 0} end}}}
	local Z = G.env.BMSZS
	local CAP = Z.TRACE_CAP
	local function tr() return Z.Trace({start = V.Vector(c.x, c.y, 40), endpos = V.Vector(c.x + 300, c.y, 40), mask = 1}) end
	G:step()
	local got = 0
	for _ = 1, 120 do if tr() then got = got + 1 end end
	G:step()
	local next = tr() ~= nil
	-- (b) is
	local done, perFrame, maxFrame = 0, {}, 0
	G.frameObservers[#G.frameObservers + 1] = function(G) maxFrame = math.max(maxFrame, G.stats.frameTraces) end
	Z.StartJob(function() for _ = 1, 120 do if tr() then done = done + 1 end end end)
	G:run(1)
	G:finish()
	S.collectErrors(r, G, "oyun")
	r.note(string.format("TRACE_CAP %d; is disinda 120 istekten %d iz, sonraki kare %s; is: %d/120 iz, karede en cok %d", CAP, got, tostring(next), done, maxFrame))
	if not CAP or got > CAP then r.fail("is disinda butce asildi") end
	if not next then r.fail("sonraki karede butce dolmadi") end
	if done ~= 120 then r.fail("is izlerinin hepsini bitiremedi") end
	if maxFrame > CAP then r.fail("is bir karede butceyi asti: " .. maxFrame) end
	if r.errors > 0 then r.fail(r.errors .. " Lua hatasi") end
	return r
end

return T
