--[[
	Butun testler: lua tests/run_all.lua   (repo kok dizininden ya da baska yerden)
	Son satir: SONUC: X test, Y hata, Z uyarı
	  X = calisan test sayisi, Y = kalan (basarisiz) test sayisi, Z = uyari sayisi
	Ortam degiskenleri:
	  BMSZS_OYUN=60   test basina oyun sayisi (en az 30, azaltilamaz)
	  BMSZS_TEST=05   sadece adi/numarasi bununla baslayan testler
	  BMSZS_LOG=1     eklentinin print ciktisini stderr'e yaz
]]
local here = (arg and arg[0] or "tests/run_all.lua"):gsub("[^/\\]*$", "")
if here == "" then here = "./" end
local root = here .. "../"
package.path = here .. "lib/?.lua;" .. package.path

-- testler repo kokune gore dosya yolu kullanir
local function chdirRoot()
	local W = require("world")
	local fixed = {}
	for i, f in ipairs(W.ADDON_FILES) do
		if not f:find("^/") and not io.open(f, "r") then fixed[i] = root .. f else fixed[i] = f end
	end
	W.ADDON_FILES = fixed
end
chdirRoot()

local S = require("sim")

local TESTS = {
	"temel/00_dunya",
	"kandirma/01_kamera_sallama",
	"kandirma/02_bosa_ates",
	"kandirma/03_can_somurusu",
	"kandirma/04_git_gel",
	"kandirma/05_kamp",
	"kandirma/06_gozu_onunde_dogma",
	"kandirma/07_her_seyi_bilen_zombi",
	"kandirma/08_isinlanma",
	"kandirma/09_kenar_durumlari",
	"kandirma/10_performans",
	"temel/11_glualint",
}

-- Kalici testler: bulunan her hata buraya bir test olarak eklenir (tests/kalici/liste.lua)
do
	local ok, extra = pcall(dofile, here .. "kalici/liste.lua")
	if ok and type(extra) == "table" then
		for _, name in ipairs(extra) do table.insert(TESTS, #TESTS, "kalici/" .. name) end
	elseif not ok then
		print("uyari: tests/kalici/liste.lua okunamadi: " .. tostring(extra))
	end
end

local only = os.getenv("BMSZS_TEST")
local nTests, nFail, nWarn = 0, 0, 0
print(string.format("BMS Zombi Duyulari / Yonetici 3.0 testleri (%s, test basina %d oyun)", _VERSION, S.GAMES))
for _, path in ipairs(TESTS) do
	local id = path:match("/(%w+)_")
	if not only or path:find(only, 1, true) or id == only then
		local chunk, lerr = loadfile(here .. path .. ".lua")
		local t0 = os.clock()
		local r
		if not chunk then
			r = S.result(path)
			r.fail("test dosyasi yuklenemedi: " .. tostring(lerr))
		else
			local ok, T = pcall(chunk)
			if ok then
				local ok2, res = pcall(T.run, S)
				if ok2 and type(res) == "table" then
					r = res
					r.name = T.id .. " " .. T.name
				else
					r = S.result(T.id .. " " .. T.name)
					r.fail("test kendisi coktu: " .. tostring(res))
				end
			else
				r = S.result(path)
				r.fail("test dosyasi calismadi: " .. tostring(T))
			end
		end
		pcall(debug.sethook)
		nTests = nTests + 1
		if not r.ok then nFail = nFail + 1 end
		nWarn = nWarn + #r.warnings
		print(string.format("[%s] %s  (%.1f sn)", r.ok and "GECTI" or "KALDI", r.name, os.clock() - t0))
		for _, s in ipairs(r.info) do print("    " .. s) end
		for _, s in ipairs(r.failures) do print("    HATA: " .. s) end
		for _, s in ipairs(r.warnings) do print("    uyari: " .. s) end
		io.stdout:flush()
	end
end
print(string.format("SONUC: %d test, %d hata, %d uyarı", nTests, nFail, nWarn))
