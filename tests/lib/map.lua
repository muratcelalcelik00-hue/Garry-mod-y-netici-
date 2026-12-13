--[[
	Sahte harita: "laboratuvar" (5120 x 5120 birim, tek kat).
	 - 32 birimlik karolar: dolu karo = duvar. Odalar ve kapilar "oyulmus" dikdortgenlerdir.
	 - 5 x 5 oda izgarasi (her oda 992 x 992), ust sirada 4064 birimlik bir koridor (192 genis) ve
	   koridorun ustunde dar odalar. Orta oda (2,2) dort kapili "kamp odasi".
	 - Gorus/iz (trace): karo izgarasinda DDA, zemin z = 0, tavan z = 256.
	 - Navmesh: her dikdortgen 128'lik alanlara bolunur; komsuluk karo sinirlarindan bulunur.
	 - Yuruyus: dikdortgenler disbukey oldugu icin oda -> kapi -> oda gecis noktalarindan yol.
	Harita sabittir ve oyunlar arasinda paylasilir (sadece okunur).
]]
local M = {}

local T = 32            -- karo boyu
local N = 160           -- karo sayisi (bir kenar)
local SIZE = T * N      -- 5120
local CEIL = 256
M.T, M.N, M.SIZE, M.CEIL = T, N, SIZE, CEIL

local floor, abs, sqrt, huge = math.floor, math.abs, math.sqrt, math.huge

---------------------------------------------------------------------------------------------------
-- Yerlesim
---------------------------------------------------------------------------------------------------
local rects = {} -- {x0, y0, x1, y1, name}  (birim, karo sinirlarina hizali)
local function carve(x0, y0, x1, y1, name)
	for _, v in ipairs({x0, y0, x1, y1}) do
		if v % T ~= 0 then error("harita: " .. name .. " karo izgarasina hizali degil (" .. v .. ")") end
	end
	rects[#rects + 1] = {x0 = x0, y0 = y0, x1 = x1, y1 = y1, name = name} return #rects end

local CELL = 1024
local roomOf = {} -- "i_j" -> rect index
for j = 0, 3 do
	for i = 0, 4 do
		local x0, y0 = i * CELL + T, j * CELL + T
		local x1 = (i == 4) and (SIZE - T) or (i + 1) * CELL
		local y1 = (j + 1) * CELL
		roomOf[i .. "_" .. j] = carve(x0, y0, x1, y1, "oda_" .. i .. "_" .. j)
	end
end
-- ust sira: koridor (hucre 0..3 boyunca) + ustunde dar odalar; hucre (4,4) tam oda
local CORR_Y0, CORR_Y1 = 4 * CELL + T, 4 * CELL + T + 192
M.corridor = carve(T, CORR_Y0, 4 * CELL, CORR_Y1, "koridor")
for i = 0, 3 do
	roomOf[i .. "_4"] = carve(i * CELL + T, CORR_Y1 + T, (i + 1) * CELL, SIZE - T, "ust_oda_" .. i)
end
roomOf["4_4"] = carve(4 * CELL + T, 4 * CELL + T, SIZE - T, SIZE - T, "oda_4_4")

-- kapilar (128 genis). Kaldirilan baglantilar haritayi biraz labirent yapar, her yer yine bagli kalir.
local REMOVED = {["H1_0"] = true, ["H3_2"] = true, ["V0_1"] = true, ["V4_0"] = true, ["H0_3"] = true, ["V3_2"] = true}
local CAMP = "2_2"
local function doorOffset(i, j, h)
	return 128 + ((i * 7 + j * 13 + (h and 3 or 5)) % 6) * 128
end
for j = 0, 3 do
	for i = 0, 3 do -- yatay komsu: (i,j)-(i+1,j), duvar x = (i+1)*1024
		if not REMOVED["H" .. i .. "_" .. j] then
			local camp = (i .. "_" .. j == CAMP) or ((i + 1) .. "_" .. j == CAMP)
			local off = camp and 448 or doorOffset(i, j, true)
			local wx = (i + 1) * CELL
			carve(wx, j * CELL + T + off, wx + T, j * CELL + T + off + 128, "kapi_H" .. i .. "_" .. j)
		end
	end
end
for j = 0, 2 do
	for i = 0, 4 do -- dikey komsu: (i,j)-(i,j+1), duvar y = (j+1)*1024
		if not REMOVED["V" .. i .. "_" .. j] then
			local camp = (i .. "_" .. j == CAMP) or (i .. "_" .. (j + 1) == CAMP)
			local off = camp and 448 or doorOffset(i, j, false)
			local wy = (j + 1) * CELL
			carve(i * CELL + T + off, wy, i * CELL + T + off + 128, wy + T, "kapi_V" .. i .. "_" .. j)
		end
	end
end
-- sira 3 odalarindan koridora kapilar (duvar y = 4096), koridordan ust odalara (duvar y = CORR_Y1)
for i = 0, 3 do
	local off = 192 + i * 128
	carve(i * CELL + T + off, 4 * CELL, i * CELL + T + off + 128, 4 * CELL + T, "kapi_K" .. i)
	if i % 2 == 0 then
		carve(i * CELL + T + 640, CORR_Y1, i * CELL + T + 640 + 128, CORR_Y1 + T, "kapi_U" .. i)
	end
end
for i = 1, 3, 2 do -- ust oda 1 ve 3: soldaki ust odaya kapi
	carve(i * CELL, CORR_Y1 + T + 288, i * CELL + T, CORR_Y1 + T + 416, "kapi_UU" .. i)
end
carve(4 * CELL, CORR_Y0 + 32, 4 * CELL + T, CORR_Y0 + 160, "kapi_KS") -- koridor sonu -> oda_4_4
carve(4 * CELL + T + 448, 4 * CELL, 4 * CELL + T + 576, 4 * CELL + T, "kapi_V4_3")
M.rects = rects
M.roomOf = roomOf
M.campRoom = roomOf[CAMP]

---------------------------------------------------------------------------------------------------
-- Karo izgarasi
---------------------------------------------------------------------------------------------------
local tileRect = {} -- karo indeksi -> dikdortgen indeksi (bos karo); nil = duvar
for ri, r in ipairs(rects) do
	for ty = r.y0 / T, r.y1 / T - 1 do
		for tx = r.x0 / T, r.x1 / T - 1 do
			tileRect[ty * N + tx] = ri
		end
	end
end
M.tileRect = tileRect

local function solidTile(tx, ty)
	if tx < 0 or ty < 0 or tx >= N or ty >= N then return true end
	return tileRect[ty * N + tx] == nil
end
M.solidTile = solidTile

function M.rectAt(x, y)
	local tx, ty = floor(x / T), floor(y / T)
	if tx < 0 or ty < 0 or tx >= N or ty >= N then return nil end
	return tileRect[ty * N + tx]
end

function M.isSolidPoint(x, y, z)
	if z and (z < 0 or z > CEIL) then return true end
	return M.rectAt(x, y) == nil
end

---------------------------------------------------------------------------------------------------
-- Iz (trace): 2B DDA + zemin/tavan duzlemleri. Donus: fraction, startSolid, normal(x,y,z)
---------------------------------------------------------------------------------------------------
function M.traceLine(sx, sy, sz, ex, ey, ez)
	if sz < 0 or sz > CEIL then return 0, true, 0, 0, 1 end
	local tx, ty = floor(sx / T), floor(sy / T)
	if solidTile(tx, ty) then return 0, true, 0, 0, 1 end
	local best, nx, ny, nz = 1, 0, 0, 0
	-- zemin ve tavan
	local dz = ez - sz
	if dz < 0 and ez < 0 then
		local t = sz / -dz
		if t < best then best, nx, ny, nz = t, 0, 0, 1 end
	elseif dz > 0 and ez > CEIL then
		local t = (CEIL - sz) / dz
		if t < best then best, nx, ny, nz = t, 0, 0, -1 end
	end
	local dx, dy = ex - sx, ey - sy
	if dx == 0 and dy == 0 then return best, false, nx, ny, nz end
	local stepX = dx > 0 and 1 or (dx < 0 and -1 or 0)
	local stepY = dy > 0 and 1 or (dy < 0 and -1 or 0)
	local tMaxX, tMaxY, tDeltaX, tDeltaY = huge, huge, huge, huge
	if stepX ~= 0 then
		local bx = (stepX > 0) and ((tx + 1) * T) or (tx * T)
		tMaxX = (bx - sx) / dx
		tDeltaX = T / abs(dx)
	end
	if stepY ~= 0 then
		local by = (stepY > 0) and ((ty + 1) * T) or (ty * T)
		tMaxY = (by - sy) / dy
		tDeltaY = T / abs(dy)
	end
	while true do
		local t, side
		if tMaxX < tMaxY then t, side = tMaxX, 0 else t, side = tMaxY, 1 end
		if t >= best then break end
		if side == 0 then tx = tx + stepX tMaxX = tMaxX + tDeltaX else ty = ty + stepY tMaxY = tMaxY + tDeltaY end
		if solidTile(tx, ty) then
			if side == 0 then return t, false, -stepX, 0, 0 end
			return t, false, 0, -stepY, 0
		end
	end
	return best, false, nx, ny, nz
end

-- kutunun (2B, yari genislik h) bir duvar karosuyla kesisip kesismedigi
local function boxSolid(x, y, h)
	local x0, x1 = floor((x - h) / T), floor((x + h - 0.001) / T)
	local y0, y1 = floor((y - h) / T), floor((y + h - 0.001) / T)
	for ty = y0, y1 do
		for tx = x0, x1 do
			if solidTile(tx, ty) then return true end
		end
	end
	return false
end
M.boxSolid = boxSolid

-- Hull izi: kutu yolu 4 birimlik adimlarla yoklanir, sonra ikiye bolerek inceltilir.
function M.traceHull(sx, sy, sz, ex, ey, ez, h, zmin, zmax)
	if sz + zmin < 0 or sz + zmax > CEIL or boxSolid(sx, sy, h) then return 0, true end
	local best = 1
	if ez + zmin < 0 and ez < sz then best = math.min(best, (sz + zmin) / (sz - ez)) end
	if ez + zmax > CEIL and ez > sz then best = math.min(best, (CEIL - sz - zmax) / (ez - sz)) end
	local len = sqrt((ex - sx) ^ 2 + (ey - sy) ^ 2)
	if len < 0.001 then return best, false end
	local steps = math.max(1, math.ceil(len / 4))
	local lastFree = 0
	for k = 1, steps do
		local t = k / steps
		if t > best then break end
		if boxSolid(sx + (ex - sx) * t, sy + (ey - sy) * t, h) then
			local lo, hi = lastFree, t
			for _ = 1, 8 do
				local mid = (lo + hi) / 2
				if boxSolid(sx + (ex - sx) * mid, sy + (ey - sy) * mid, h) then hi = mid else lo = mid end
			end
			return lo, false
		end
		lastFree = t
	end
	return best, false
end

---------------------------------------------------------------------------------------------------
-- Yuruyus yollari: dikdortgen grafi ve gecis noktalari
---------------------------------------------------------------------------------------------------
local adj = {} -- ri -> {rj -> portal {x, y}}
for i = 1, #rects do adj[i] = {} end
local function overlap(a0, a1, b0, b1) return math.max(a0, b0), math.min(a1, b1) end
for i = 1, #rects do
	local a = rects[i]
	for j = i + 1, #rects do
		local b = rects[j]
		local px, py
		if a.x1 == b.x0 or b.x1 == a.x0 then
			local lo, hi = overlap(a.y0, a.y1, b.y0, b.y1)
			if hi - lo >= 64 then px, py = (a.x1 == b.x0) and a.x1 or a.x0, (lo + hi) / 2 end
		elseif a.y1 == b.y0 or b.y1 == a.y0 then
			local lo, hi = overlap(a.x0, a.x1, b.x0, b.x1)
			if hi - lo >= 64 then px, py = (lo + hi) / 2, (a.y1 == b.y0) and a.y1 or a.y0 end
		end
		if px then
			adj[i][j] = {x = px, y = py}
			adj[j][i] = {x = px, y = py}
		end
	end
end
M.rectAdj = adj

-- her dikdortgenden digerlerine BFS: nextHop[from][to] = siradaki dikdortgen
local nextHop = {}
for s = 1, #rects do
	local nh = {[s] = s}
	local queue, head = {s}, 1
	local firstStep = {}
	while queue[head] do
		local cur = queue[head]
		head = head + 1
		for nb in pairs(adj[cur]) do
			if nh[nb] == nil then
				firstStep[nb] = (cur == s) and nb or firstStep[cur]
				nh[nb] = firstStep[nb]
				queue[#queue + 1] = nb
			end
		end
	end
	nextHop[s] = nh
end
M.nextHop = nextHop

local function clampInto(r, x, y, margin)
	margin = margin or 20
	return math.min(math.max(x, r.x0 + margin), r.x1 - margin), math.min(math.max(y, r.y0 + margin), r.y1 - margin)
end

-- bir noktayi yuruyulebilir yere oturtur (en fazla 'reach' birim). Donus: x, y, rect ya da nil
function M.snap(x, y, reach)
	local ri = M.rectAt(x, y)
	if ri then return x, y, ri end
	reach = reach or 48
	local bestD, bx, by, br = huge
	for ox = -reach, reach, 16 do
		for oy = -reach, reach, 16 do
			local r = M.rectAt(x + ox, y + oy)
			if r then
				local d = ox * ox + oy * oy
				if d < bestD then bestD, bx, by, br = d, x + ox, y + oy, r end
			end
		end
	end
	if br then
		local cx, cy = clampInto(rects[br], bx, by, 16)
		return cx, cy, br
	end
	return nil
end

-- A noktasindan B noktasina ara noktalar listesi; yol yoksa nil
function M.route(ax, ay, bx, by)
	local ra = M.rectAt(ax, ay)
	if not ra then
		local x, y, r = M.snap(ax, ay, 64)
		if not r then return nil end
		ax, ay, ra = x, y, r
	end
	local x2, y2, rb = M.snap(bx, by, 48)
	if not rb then return nil end
	local pts = {}
	local cur = ra
	local guard = 0
	while cur ~= rb do
		local nxt = nextHop[cur][rb]
		if not nxt then return nil end
		local p = adj[cur][nxt]
		pts[#pts + 1] = {x = p.x, y = p.y}
		cur = nxt
		guard = guard + 1
		if guard > 200 then return nil end
	end
	pts[#pts + 1] = {x = x2, y = y2}
	return pts
end

function M.rectCenter(ri)
	local r = rects[ri]
	return (r.x0 + r.x1) / 2, (r.y0 + r.y1) / 2
end

---------------------------------------------------------------------------------------------------
-- Navmesh alanlari
---------------------------------------------------------------------------------------------------
local AREA = 128
local areas = {}
local tileArea = {}
for ri, r in ipairs(rects) do
	local x = r.x0
	while x < r.x1 do
		local x1 = math.min(r.x1, x + AREA)
		local y = r.y0
		while y < r.y1 do
			local y1 = math.min(r.y1, y + AREA)
			local a = {id = #areas + 1, x0 = x, y0 = y, x1 = x1, y1 = y1, cx = (x + x1) / 2, cy = (y + y1) / 2, rect = ri}
			areas[#areas + 1] = a
			for ty = y / T, y1 / T - 1 do
				for tx = x / T, x1 / T - 1 do tileArea[ty * N + tx] = a.id end
			end
			y = y1
		end
		x = x1
	end
end
for _, a in ipairs(areas) do
	local set = {}
	local function look(tx, ty)
		if tx < 0 or ty < 0 or tx >= N or ty >= N then return end
		local b = tileArea[ty * N + tx]
		if b and b ~= a.id then set[b] = true end
	end
	for tx = a.x0 / T, a.x1 / T - 1 do look(tx, a.y0 / T - 1) look(tx, a.y1 / T) end
	for ty = a.y0 / T, a.y1 / T - 1 do look(a.x0 / T - 1, ty) look(a.x1 / T, ty) end
	local list = {}
	for b in pairs(set) do list[#list + 1] = b end
	table.sort(list)
	a.adj = list
end
M.areas = areas
M.tileArea = tileArea

function M.areaAt(x, y)
	local tx, ty = floor(x / T), floor(y / T)
	if tx < 0 or ty < 0 or tx >= N or ty >= N then return nil end
	local id = tileArea[ty * N + tx]
	return id and areas[id]
end

function M.nearestArea(x, y, maxDist)
	local a = M.areaAt(x, y)
	if a then return a end
	local best, bd = nil, (maxDist or 10000) ^ 2
	for _, b in ipairs(areas) do
		local qx = math.min(math.max(x, b.x0), b.x1)
		local qy = math.min(math.max(y, b.y0), b.y1)
		local d = (qx - x) ^ 2 + (qy - y) ^ 2
		if d < bd then best, bd = b, d end
	end
	return best
end

-- GMod navmesh.Find: en yakin alandan baslayip yol mesafesi 'radius' icindeki alanlar
function M.findAreas(x, y, radius)
	local start = M.nearestArea(x, y, 10000)
	if not start then return {} end
	local dist = {[start.id] = 0}
	local out = {start}
	local queue, head = {start}, 1
	while queue[head] do
		local cur = queue[head]
		head = head + 1
		local dc = dist[cur.id]
		for _, bid in ipairs(cur.adj) do
			local b = areas[bid]
			local d = dc + sqrt((b.cx - cur.cx) ^ 2 + (b.cy - cur.cy) ^ 2)
			if d <= radius and (dist[bid] == nil or d < dist[bid]) then
				if dist[bid] == nil then out[#out + 1] = b queue[#queue + 1] = b end
				dist[bid] = d
			end
		end
	end
	return out
end

return M
