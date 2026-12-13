--[[
	Yukleyici: GMod Lua kaynagini standart Lua 5.1 / 5.2+ / LuaJIT'in anlayacagi hale getirir.
	Eklenti dosyasina dokunmaz; dosyayi okur, bellekte donusturur, verilen ortamda (env) calistirir.

	Donusumler (yalnizca kod icinde; string ve yorumlara dokunulmaz):
	  !=  -> ~=        !  -> not        &&  -> and        ||  -> or
	  //  -> --        /* ... */ -> --[==[ ... ]==]
	  continue -> dongu govdesi "repeat ... until true" icine alinir, continue -> "do __c = 1 break end"
	Satir sayisi korunur: hata mesajlarindaki satir numaralari gercek dosyayla ayni kalir.
]]
local L = {}

local KEYWORDS = {
	["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true, ["elseif"] = true, ["end"] = true,
	["false"] = true, ["for"] = true, ["function"] = true, ["if"] = true, ["in"] = true, ["local"] = true,
	["nil"] = true, ["not"] = true, ["or"] = true, ["repeat"] = true, ["return"] = true, ["then"] = true,
	["true"] = true, ["until"] = true, ["while"] = true, ["goto"] = false,
}

-- Kaynagi parcalara ayirir: {kind = "trivia"|"name"|"string"|"number"|"op", text = ...}
local function tokenize(src)
	local toks = {}
	local i, n = 1, #src
	local function push(kind, text) toks[#toks + 1] = {kind = kind, text = text} end
	while i <= n do
		local c = src:sub(i, i)
		local c2 = src:sub(i, i + 1)
		if c:match("%s") then
			local j = src:find("[^%s]", i) or n + 1
			push("trivia", src:sub(i, j - 1))
			i = j
		elseif c2 == "--" then
			local lvl = src:match("^%[(=*)%[", i + 2)
			if lvl then
				local close = "]" .. lvl .. "]"
				local j = src:find(close, i + 4 + #lvl, true)
				j = j and (j + #close - 1) or n
				push("trivia", src:sub(i, j))
				i = j + 1
			else
				local j = src:find("\n", i, true) or n + 1
				push("trivia", src:sub(i, j - 1))
				i = j
			end
		elseif c2 == "//" then
			local j = src:find("\n", i, true) or n + 1
			push("trivia", "--" .. src:sub(i + 2, j - 1))
			i = j
		elseif c2 == "/*" then
			local j = src:find("*/", i + 2, true)
			local body = src:sub(i + 2, (j or n + 1) - 1)
			local lvl = "=="
			while body:find("]" .. lvl .. "]", 1, true) do lvl = lvl .. "=" end
			push("trivia", "--[" .. lvl .. "[" .. body .. "]" .. lvl .. "]")
			i = j and (j + 2) or n + 1
		elseif c == "[" and src:match("^%[=*%[", i) then
			local lvl = src:match("^%[(=*)%[", i)
			local close = "]" .. lvl .. "]"
			local j = src:find(close, i + 2 + #lvl, true)
			j = j and (j + #close - 1) or n
			push("string", src:sub(i, j))
			i = j + 1
		elseif c == '"' or c == "'" then
			local j = i + 1
			while j <= n do
				local d = src:sub(j, j)
				if d == "\\" then j = j + 2
				elseif d == c then break
				elseif d == "\n" then break
				else j = j + 1 end
			end
			push("string", src:sub(i, j))
			i = j + 1
		elseif c:match("[%a_]") then
			local j = src:find("[^%w_]", i) or n + 1
			push("name", src:sub(i, j - 1))
			i = j
		elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
			local j = i
			if src:match("^0[xX]", i) then
				j = (src:find("[^%x]", i + 2) or n + 1)
			else
				while j <= n do
					local d = src:sub(j, j)
					if d:match("[%d%.]") then j = j + 1
					elseif d:match("[eE]") then
						j = j + 1
						if src:sub(j, j):match("[%+%-]") then j = j + 1 end
					else break end
				end
			end
			push("number", src:sub(i, j - 1))
			i = j
		else
			local three = src:sub(i, i + 2)
			if three == "..." then push("op", three) i = i + 3
			elseif c2 == "!=" then push("op", "~=") i = i + 2
			elseif c2 == "&&" then push("op", " and ") i = i + 2
			elseif c2 == "||" then push("op", " or ") i = i + 2
			elseif c == "!" then push("op", " not ") i = i + 1
			elseif c2 == "==" or c2 == "~=" or c2 == "<=" or c2 == ">=" or c2 == ".." or c2 == "::" then push("op", c2) i = i + 2
			else push("op", c) i = i + 1 end
		end
	end
	return toks
end

-- continue donusumu: blok yigini tutarak hangi donguye ait oldugunu bulur
function L.transform(src, chunkname)
	local toks = tokenize(src)
	local stack = {}
	local pendingLoop = {} -- yigin derinligi -> true (for/while basligi, siradaki "do" donguye ait)
	local loopId = 0
	local before, after, replace = {}, {}, {}
	local function prevSignificant(i)
		for k = i - 1, 1, -1 do if toks[k].kind ~= "trivia" then return toks[k] end end
	end
	for i, t in ipairs(toks) do
		if t.kind == "name" then
			local prev = prevSignificant(i)
			local isField = prev and prev.kind == "op" and (prev.text == "." or prev.text == ":")
			local w = t.text
			if isField then
				-- alan adi, anahtar kelime degil
			elseif w == "function" or w == "if" then
				stack[#stack + 1] = {kind = w}
			elseif w == "for" or w == "while" then
				pendingLoop[#stack] = true
			elseif w == "do" then
				if pendingLoop[#stack] then
					pendingLoop[#stack] = nil
					stack[#stack + 1] = {kind = "loop", doIndex = i}
				else
					stack[#stack + 1] = {kind = "do"}
				end
			elseif w == "repeat" then
				stack[#stack + 1] = {kind = "repeat"}
			elseif w == "until" then
				stack[#stack] = nil
			elseif w == "end" then
				local b = stack[#stack]
				stack[#stack] = nil
				if b and b.kind == "loop" and b.cont then
					after[b.doIndex] = " local " .. b.cont .. " = 0 repeat "
					before[i] = " " .. b.cont .. " = 1 until true if " .. b.cont .. " == 0 then break end "
				end
			elseif w == "continue" then
				local loop
				for k = #stack, 1, -1 do
					local b = stack[k]
					if b.kind == "loop" then loop = b break end
					if b.kind == "function" then break end
					if b.kind == "repeat" then
						error((chunkname or "?") .. ": repeat icinde continue desteklenmiyor")
					end
				end
				if not loop then error((chunkname or "?") .. ": dongu disinda continue") end
				if not loop.cont then loopId = loopId + 1 loop.cont = "__bmszs_c" .. loopId end
				replace[i] = {loop = loop}
			end
		end
	end
	if #stack > 0 then error((chunkname or "?") .. ": kapanmamis blok (" .. stack[#stack].kind .. ")") end
	local out = {}
	for i, t in ipairs(toks) do
		if before[i] then out[#out + 1] = before[i] end
		if replace[i] then
			out[#out + 1] = " do " .. replace[i].loop.cont .. " = 1 break end "
		else
			out[#out + 1] = t.text
		end
		if after[i] then out[#out + 1] = after[i] end
	end
	return table.concat(out)
end

local cache = {}

function L.readFile(path)
	local f, err = io.open(path, "rb")
	if not f then error("dosya acilamadi: " .. path .. " (" .. tostring(err) .. ")") end
	local s = f:read("*a")
	f:close()
	return s
end

-- dosyayi donusturup env ortaminda derler (calistirmaz)
function L.compile(path, env)
	local src = cache[path]
	if not src then
		src = L.transform(L.readFile(path), path)
		cache[path] = src
	end
	local name = "@" .. path
	local fn, err
	if setfenv and loadstring then
		fn, err = loadstring(src, name)
		if fn then setfenv(fn, env) end
	else
		fn, err = load(src, name, "t", env)
	end
	if not fn then error("derleme hatasi: " .. tostring(err)) end
	return fn
end

L.tokenize = tokenize
return L
