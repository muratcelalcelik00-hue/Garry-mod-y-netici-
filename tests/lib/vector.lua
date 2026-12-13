-- GMod Vector ve Angle taklidi (sadece eklentinin ve sahte dunyanin kullandigi kadari)
local V = {}

local sqrt, atan2, deg, rad, cos, sin = math.sqrt, math.atan2 or math.atan, math.deg, math.rad, math.cos, math.sin

local VecMeta = {}
VecMeta.__index = VecMeta
local AngMeta = {}
AngMeta.__index = AngMeta

local function Vector(x, y, z)
	if type(x) == "table" and getmetatable(x) == VecMeta then return setmetatable({x = x.x, y = x.y, z = x.z}, VecMeta) end
	return setmetatable({x = x or 0, y = y or 0, z = z or 0}, VecMeta)
end
V.Vector = Vector
V.VecMeta = VecMeta

local function isvec(v) return type(v) == "table" and getmetatable(v) == VecMeta end
V.isvector = isvec

VecMeta.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VecMeta.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
VecMeta.__mul = function(a, b)
	if type(a) == "number" then return Vector(b.x * a, b.y * a, b.z * a) end
	if type(b) == "number" then return Vector(a.x * b, a.y * b, a.z * b) end
	return Vector(a.x * b.x, a.y * b.y, a.z * b.z)
end
VecMeta.__div = function(a, b)
	if type(b) == "number" then return Vector(a.x / b, a.y / b, a.z / b) end
	return Vector(a.x / b.x, a.y / b.y, a.z / b.z)
end
VecMeta.__unm = function(a) return Vector(-a.x, -a.y, -a.z) end
VecMeta.__eq = function(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
VecMeta.__tostring = function(a) return string.format("%.4f %.4f %.4f", a.x, a.y, a.z) end

function VecMeta:Length() return sqrt(self.x * self.x + self.y * self.y + self.z * self.z) end
function VecMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function VecMeta:Length2D() return sqrt(self.x * self.x + self.y * self.y) end
function VecMeta:Length2DSqr() return self.x * self.x + self.y * self.y end
function VecMeta:Distance(o) local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z return sqrt(dx * dx + dy * dy + dz * dz) end
function VecMeta:DistToSqr(o) local dx, dy, dz = self.x - o.x, self.y - o.y, self.z - o.z return dx * dx + dy * dy + dz * dz end
function VecMeta:Distance2D(o) local dx, dy = self.x - o.x, self.y - o.y return sqrt(dx * dx + dy * dy) end
function VecMeta:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function VecMeta:Cross(o) return Vector(self.y * o.z - self.z * o.y, self.z * o.x - self.x * o.z, self.x * o.y - self.y * o.x) end
function VecMeta:GetNormalized()
	local l = self:Length()
	if l == 0 then return Vector(0, 0, 0) end
	return Vector(self.x / l, self.y / l, self.z / l)
end
VecMeta.GetNormal = VecMeta.GetNormalized
function VecMeta:Normalize()
	local l = self:Length()
	if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end
end
function VecMeta:IsZero() return self.x == 0 and self.y == 0 and self.z == 0 end
function VecMeta:Add(o) self.x, self.y, self.z = self.x + o.x, self.y + o.y, self.z + o.z end
function VecMeta:Sub(o) self.x, self.y, self.z = self.x - o.x, self.y - o.y, self.z - o.z end
function VecMeta:Mul(s) self.x, self.y, self.z = self.x * s, self.y * s, self.z * s end
function VecMeta:Set(o) self.x, self.y, self.z = o.x, o.y, o.z end
function VecMeta:Unpack() return self.x, self.y, self.z end
function VecMeta:ToTable() return {self.x, self.y, self.z} end
function VecMeta:Angle()
	local yaw = deg(atan2(self.y, self.x))
	local l2 = sqrt(self.x * self.x + self.y * self.y)
	local pitch = -deg(atan2(self.z, l2))
	return V.Angle(pitch, yaw, 0)
end

-- Angle -------------------------------------------------------------------------------------------
local ANG_KEYS = {pitch = "p", yaw = "y", roll = "r", [1] = "p", [2] = "y", [3] = "r"}
AngMeta.__index = function(t, k)
	local m = rawget(AngMeta, k)
	if m then return m end
	local a = ANG_KEYS[k]
	if a then return rawget(t, a) end
end
local function Angle(p, y, r)
	if type(p) == "table" then return setmetatable({p = p.p, y = p.y, r = p.r}, AngMeta) end
	return setmetatable({p = p or 0, y = y or 0, r = r or 0}, AngMeta)
end
V.Angle = Angle
V.AngMeta = AngMeta
AngMeta.__tostring = function(a) return string.format("%.3f %.3f %.3f", a.p, a.y, a.r) end
AngMeta.__eq = function(a, b) return a.p == b.p and a.y == b.y and a.r == b.r end
function AngMeta:Forward()
	local cp, sp = cos(rad(self.p)), sin(rad(self.p))
	local cy, sy = cos(rad(self.y)), sin(rad(self.y))
	return Vector(cp * cy, cp * sy, -sp)
end

return V
