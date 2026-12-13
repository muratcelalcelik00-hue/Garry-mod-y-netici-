--[[
	Oyuncu botlari: her kare bir girdi tablosu doner
	{moveTo, speed, crouch, walk, sprint, yaw, pitch, fireAt, accuracy, flash}
	Botlar yalnizca dunyanin kendi gorus hesabini kullanir (eklentinin iz sayacina girmez).
]]
local V = require("vector")
local MAP = require("map")
local Vector = V.Vector
local atan2 = math.atan2 or math.atan

local B = {}

function B.room(key)
	local x, y = MAP.rectCenter(MAP.roomOf[key])
	return Vector(x, y, 0)
end

function B.yawTo(from, to) return math.deg(atan2(to.y - from.y, to.x - from.x)) end

-- en yakin gorunen zombi (menzil icinde)
function B.findTarget(G, ply, range)
	local eye = ply:EyePos()
	local best, bd
	for _, z in ipairs(G.npcs) do
		if z._valid and z._spawned and not z.Dead then
			local d = z._pos:Distance(ply._pos)
			if d < range and (not bd or d < bd) and G:clearLine(eye, z._pos + Vector(0, 0, 40)) then best, bd = z, d end
		end
	end
	return best, bd
end

-- Devriye: noktalar arasinda dolasir, gorunen zombiye ates eder
-- opts: points, loop (true), shoot (true), range (900), accuracy, crouch, walk, sprint, look(G, ply, t) -> yaw|nil
function B.patrol(opts)
	local i = 1
	local target, nextScan = nil, 0
	local scanYaw = 0
	return function(G, ply, dt)
		local inp = {crouch = opts.crouch, walk = opts.walk, sprint = opts.sprint, accuracy = opts.accuracy}
		local pts = opts.points
		if pts and #pts > 0 then
			local p = pts[i]
			if p and ply._pos:Distance2D(p) < 48 then
				i = i + 1
				if i > #pts then i = (opts.loop == false) and #pts or 1 end
				p = pts[i]
			end
			inp.moveTo = p
		end
		if opts.shoot ~= false then
			if G.now >= nextScan then
				nextScan = G.now + 0.25
				target = B.findTarget(G, ply, opts.range or 900)
			end
			if target and (not target._valid or target.Dead) then target = nil end
		else
			target = nil
		end
		local yaw
		if opts.look then yaw = opts.look(G, ply, G.now) end
		if target and not opts.lookLocked then
			yaw = B.yawTo(ply._pos, target._pos)
			inp.fireAt = target
		elseif target then
			inp.fireAt = target
		end
		if not yaw then
			local v = ply._vel
			if v:Length2D() > 1 then
				yaw = math.deg(atan2(v.y, v.x))
			else
				scanYaw = scanYaw + dt * 25 -- dururken yavasca etrafa bakar
				yaw = (ply._ang.y + dt * 25)
			end
		end
		inp.yaw = yaw
		return inp
	end
end

-- Haritayi dolasan standart rota
B.TOUR = {"0_0", "0_1", "1_1", "1_2", "2_2", "2_1", "3_1", "3_0", "4_1", "4_2", "4_3", "3_3", "2_3", "1_3", "0_2"}
function B.tourPoints(startKey)
	local pts = {}
	local s = 1
	for k, key in ipairs(B.TOUR) do if key == startKey then s = k end end
	for k = 0, #B.TOUR - 1 do
		pts[#pts + 1] = B.room(B.TOUR[(s - 1 + k) % #B.TOUR + 1])
	end
	return pts
end

return B
