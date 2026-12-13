--[[
	11. glualint: butun eklenti dosyalari glualint ile denetlenir.
	Sozdizimi hatasi -> test kalir. Her lint uyarisi -> bir uyari (SONUC satirindaki uyari sayisina eklenir).
	glualint bulunamazsa test calistirilamaz: uyari verilir.
]]
local T = {id = "11", name = "glualint"}

function T.run(S)
	local r = S.result(T.name)
	local files = {}
	for _, f in ipairs(S.W.ADDON_FILES) do files[#files + 1] = "'" .. f .. "'" end
	local bin = os.getenv("GLUALINT") or "glualint"
	local h = io.popen(bin .. " --version 2>&1")
	local ver = h and h:read("*a") or ""
	if h then h:close() end
	if not ver:match("%d+%.%d+") then
		r.warn("glualint bulunamadi (kurulum: HEDEF.md); lint yapilamadi")
		return r
	end
	local p = io.popen(bin .. " lint " .. table.concat(files, " ") .. " 2>&1")
	local out = p:read("*a")
	p:close()
	local warns, errs = 0, 0
	for line in out:gmatch("[^\n]+") do
		if line:find("%[Warning%]") then
			warns = warns + 1
			r.warn("glualint: " .. line:gsub("^.-/lua/", "lua/"))
		elseif line:find("%[Error%]") or line:lower():find("parse error") or line:lower():find("unexpected") then
			errs = errs + 1
			r.fail("glualint hata: " .. line)
		end
	end
	r.note(string.format("glualint %s: %d dosya, %d uyari, %d hata", ver:match("[%d%.]+"), #files, warns, errs))
	return r
end

return T
