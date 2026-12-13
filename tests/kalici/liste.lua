--[[
	Kalici (regresyon) testleri.
	DONGU YASAGI: bulunan her hata kalici bir teste donusur. Yeni bir hata bulununca:
	  1. tests/kalici/ altina K01_kisa_ad.lua gibi bir dosya yaz (kandirma testleriyle ayni bicim:
	     {id = "K01", name = "...", run = function(S) ... return r end}). Test hatayi yeniden uretmeli.
	  2. Dosyanin adini (uzantisiz) asagidaki listeye ekle. run_all.lua onu glualint testinden once calistirir.
	Bu listeden test silinmez.
]]
return {
}
