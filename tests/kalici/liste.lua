--[[
	Kalici (regresyon) testleri.
	DONGU YASAGI: bulunan her hata kalici bir teste donusur. Yeni bir hata bulununca:
	  1. tests/kalici/ altina K01_kisa_ad.lua gibi bir dosya yaz (kandirma testleriyle ayni bicim:
	     {id = "K01", name = "...", run = function(S) ... return r end}). Test hatayi yeniden uretmeli.
	  2. Dosyanin adini (uzantisiz) asagidaki listeye ekle. run_all.lua onu glualint testinden once calistirir.
	Bu listeden test silinmez.
]]
return {
	"K01_kenar_gorunurlugu",
	"K02_duvara_ates_beceri",
	"K03_iz_butcesi",
	"K04_bilgisiz_adim",
	"K05_yuruyen_oyuncu_tehdit",
	"K06_olum_dinlenmesi",
	"K07_gidip_gelen_iz",
	"K08_olen_zombinin_yeri",
}
