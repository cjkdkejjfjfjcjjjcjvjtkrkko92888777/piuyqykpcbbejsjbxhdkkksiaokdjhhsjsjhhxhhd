-- Kẻ Canh Rỗng: thân đá xám tro xếp tầng, đầu là vòng đá vỡ, giữa có đốm lửa mờ
-- v2: đi theo pathfinding khi không thấy player, không đi xuyên tường,
--     cúi người khi phải chui qua chỗ thấp, bám theo độ cao mặt đất thật
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")
local DebrisService = game:GetService("Debris")
local PathfindingService = game:GetService("PathfindingService")

local HEIGHT = 15        -- chiều cao (stud)
local CLIMB_TIME = 11    -- thời gian trồi lên
local WALK_SPEED = 11
local S = HEIGHT / 22

-- Điều hướng và cúi
local CROUCH_TOP = 6.8                                  -- đầu thấp nhất khi cúi hết cỡ (stud)
local LOOK_AHEAD = 10                                   -- nhìn trước bao xa để thấy tường / trần thấp (stud)
local LADDER = {CROUCH_TOP, 8.5, 10, 11.5, 13, HEIGHT}  -- các mức trần dùng để dò
local CHASE_START = 12                                  -- cách player xa hơn mức này thì đi tiếp
local CHASE_STOP = 9                                    -- cách player gần hơn mức này (và đang thấy) thì dừng
local SENSE_INTERVAL = 0.1                              -- dò môi trường mỗi 0.1 giây
local PATH_REFRESH = 0.8                                -- tính lại đường đi sau mỗi bao lâu (giây)
local TURN_RATE = 2.5
local PATH_PARAMS = {AgentRadius = 2, AgentHeight = CROUCH_TOP, AgentCanJump = false}
local DOWN_TIME = 0.8                                   -- thời gian cúi xuống hết cỡ
local UP_TIME = 1.0                                     -- thời gian đứng lên lại
local CROUCH_LEAN = 1.1                                 -- độ gập thân về trước (rad)
local CROUCH_DROP = 4.5                                 -- hạ hông (đơn vị rig)
local CROUCH_FWD = 1.5                                  -- dồn trọng lượng về trước (đơn vị rig)

local rng = Random.new()
local player = Players.LocalPlayer
local V3 = Vector3.new
local function R(a, b) return rng:NextNumber(a, b) end

---------------- TÌM PHÒNG + FLOOR ----------------
local room = workspace.CurrentRooms:FindFirstChild(tostring(RS.GameData.LatestRoom.Value))
local parts = room and room:FindFirstChild("Parts")
if not parts then return warn("Không tìm thấy phòng/Parts") end

local floors = {}
for _, p in ipairs(parts:GetChildren()) do
	if p:IsA("BasePart") and p.Name == "Floor" then table.insert(floors, p) end
end
if #floors == 0 then return warn("Không có Floor") end
local floor = floors[rng:NextInteger(1, #floors)]

local cfl, s0 = floor.CFrame, floor.Size
local function extent(a)
	return (math.abs(cfl.RightVector[a]) * s0.X + math.abs(cfl.UpVector[a]) * s0.Y + math.abs(cfl.LookVector[a]) * s0.Z) / 2
end
local topY = floor.Position.Y + extent("Y")
local mx, mz = math.max(extent("X") - 6, 0), math.max(extent("Z") - 6, 0)
local ground = V3(floor.Position.X + R(-mx, mx), topY, floor.Position.Z + R(-mz, mz))

local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
local look = hrp and V3(hrp.Position.X, topY, hrp.Position.Z) or ground - Vector3.zAxis
if (look - ground).Magnitude < 0.1 then look = ground - Vector3.zAxis end
local base = CFrame.lookAt(ground, look)
local groundY = ground.Y -- độ cao mặt đất thật dưới quái, cập nhật mỗi frame (không còn cố định)

---------------- DỰNG MODEL ----------------
for _, n in ipairs({"HollowWatcher", "HollowFX"}) do
	local o = workspace:FindFirstChild(n)
	if o then o:Destroy() end
end
local model = Instance.new("Model")
model.Name = "HollowWatcher"
local fx = Instance.new("Folder")
fx.Name = "HollowFX"

local function newPart(props, parent)
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery = true, false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	for k, v in pairs(props) do p[k] = v end
	p.Parent = parent
	return p
end

local rig = {}
local function stone()
	local g = rng:NextInteger(72, 112)
	return Color3.fromRGB(g, g, g - 6)
end
local function add(fn, props)
	props = props or {}
	props.Color = props.Color or stone()
	props.Material = props.Material or Enum.Material.Slate
	local e = {part = newPart(props, model), fn = fn}
	table.insert(rig, e)
	return e
end

-- đoạn chi gồm nhiều phiến rời nhau
local function limb(a, b, w, count)
	for i = 1, count do
		local t = (i - 0.5) / count
		local k, twist = R(0.8, 1.25), R(-0.5, 0.5)
		add(function(J)
			local d = J[b] - J[a]
			local pos = J[a] + d * t
			return CFrame.lookAt(pos, pos + d) * CFrame.Angles(0, 0, twist),
				V3(w * k * S, w * 0.7 * S, d.Magnitude / count * 0.82)
		end)
	end
end

-- thân: các phiến ngang xếp tầng, rộng dần lên ngực
for i = 1, 9 do
	local t = (i - 1) / 8
	local yaw, roll = R(-0.25, 0.25), R(-0.12, 0.12)
	add(function(J)
		local pos = J.P:Lerp(J.C, t)
		-- xoay dần từ hông lên ngực để thân vặn mượt
		return CFrame.new(pos) * J.rotLow:Lerp(J.rot, t) * CFrame.Angles(0, yaw, roll),
			V3(1.4 + 2.6 * t, 0.42, 0.9 + 0.8 * t) * S
	end)
end
limb("C", "N", 0.7, 3)

-- đầu: vòng đá hở một đoạn
local halo = {}
for i = 0, 13 do
	if i ~= 2 and i ~= 3 then
		local a = i / 14 * math.pi * 2
		local len, depth = R(0.85, 1.1), R(0.5, 1)
		local e = add(function(J)
			return J.head * CFrame.new(math.cos(a) * 1.9 * S, math.sin(a) * 1.9 * S, 0) * CFrame.Angles(0, 0, a),
				V3(0.6, len, depth) * S
		end)
		if i % 2 == 0 then table.insert(halo, e) end
	end
end
local glow = 1
local ember = add(function(J) return J.head, V3(0.65, 0.65, 0.65) * S * glow end,
	{Shape = Enum.PartType.Ball, Color = Color3.fromRGB(105, 160, 145), Material = Enum.Material.Neon, Transparency = 0.45})

for _, side in ipairs({"L", "R"}) do
	limb("C", side .. "S", 0.6, 2)
	limb(side .. "S", side .. "E", 0.85, 5)
	limb(side .. "E", side .. "W", 0.65, 6)
	limb("P", side .. "H", 0.7, 1)
	limb(side .. "H", side .. "K", 1.05, 5)
	limb(side .. "K", side .. "F", 0.8, 5)
	for i = 1, 3 do -- ngón tay: 2 đốt, có khớp giữa để co duỗi
		limb(side .. "W", side .. "M" .. i, 0.28, 1)
		limb(side .. "M" .. i, side .. "T" .. i, 0.28, 1)
	end
end

local base_transparency = {}
for _, e in ipairs(rig) do base_transparency[e] = e.part.Transparency end

---------------- ÂM THANH ----------------
local SFX = {step = 0}

-- {ID, âm lượng, tầm nghe (stud)}
SFX.list = {
	-- môi trường / di chuyển
	Ambient     = {"89164013674929", 0.6, 80},   -- tiếng nền, lặp
	Rumble      = {"90660729223700", 1,   150},  -- bắt đầu trồi lên
	Emerge      = {"9125869138", 1,   150},  -- đá vỡ khi trồi
	Roar        = {"140520408524334", 1.5, 250},  -- gầm khi đứng thẳng
	Footstep    = {"82708037443413", 0.8, 100},
	Twitch      = {"125303503328475", 0.5, 60},   -- giật đầu
	Crouch      = {"125303503328475", 0.7, 70},
	-- Stone Grasp
	GraspRaise  = {"123796710194563", 0.8, 90},
	GraspCock   = {"123796710194563", 0.8, 90},
	GraspSwing  = {"140527314975641", 1,   100},
	GraspMiss   = {"120212342534790", 1,   100},
	Grab        = {"133331985238497", 1,   100},
	Lift        = {"125303503328475", 0.8, 90},
	CoffinForm  = {"", 1,   100},
	Crush       = {"", 1,   100},
	-- Seismic Slam
	SlamRaise   = {"", 1,   120},
	SlamSwing   = {"140527314975641", 1,   120},
	SlamImpact  = {"107480513009908", 2,   250},
	-- Shattered Halo
	HaloDetach  = {"7158347304", 1,   100},
	HaloShoot   = {"12222065", 0.8, 120},
	-- Burial Zone
	BurialMark  = {"", 1,   120},
	BurialYank  = {"", 1,   120},
	Spikes      = {"112627943804905", 1.5, 180},
	-- Relentless Advance
	AdvanceReady = {"", 1,  120},
	ChargeStart = {"90789171931196", 1.5, 180},
	ChargeStep  = {"82708037443413", 1,   150},
	Brake       = {"7918847904", 1,   120},
	WallHit     = {"120212342534790", 1.5, 200},
	-- Ember Burst
	BurstCharge = {"113313795928049", 1.2, 150},
	BurstExplode = {"139810215781954", 2,  250},
	-- Hollow Stomp
	StompRaise  = {"", 1,   120},
	StompImpact = {"117599116339619", 2,   220},
	-- nạn nhân
	PlayerHit   = {"96359585058783", 1,   60},
	PlayerKill  = {"", 1.5, 80},
		SinkStart    = {"90660729223700", 1,   150},  -- bắt đầu chìm
	Sinking      = {"125303503328475", 1,  120},  -- đá nghiến khi chìm
	SinkGone     = {"9125869138", 1.2, 150},      -- đất khép lại
	EmergeWarn   = {"90660729223700", 1.5, 200},  -- đất rung báo trước
	FastRise     = {"9125869138", 1.5, 200},      -- phá đất vọt lên
	EmergeImpact = {"117599116339619", 2, 220},   -- chạm đất, đứng thẳng
	EmergeRoar   = {"140520408524334", 1.5, 250}, -- gầm
}

-- pos = nil thì phát từ đốm lửa (đi theo quái)
function SFX.play(name, pos, looped)
	local d = SFX.list[name]
	local id = d and tostring(d[1]):match("%d+")
	if not id or id == "0" then return end
	local holder = ember.part
	if pos then
		holder = newPart({Size = V3(0.2, 0.2, 0.2), Transparency = 1, CFrame = CFrame.new(pos)}, fx)
		DebrisService:AddItem(holder, 15)
	end
	local snd = Instance.new("Sound")
	snd.Name = name
	snd.SoundId = "rbxassetid://" .. id
	snd.Volume = d[2]
	snd.RollOffMaxDistance = d[3]
	snd.RollOffMinDistance = 10
	snd.RollOffMode = Enum.RollOffMode.InverseTapered
	snd.Looped = looped == true
	if name == "Footstep" or name == "ChargeStep" or name == "HaloShoot" then
		snd.PlaybackSpeed = R(0.9, 1.1)
	end
	snd.Parent = holder
	snd:Play()
	if not looped then
		snd.Ended:Connect(function() snd:Destroy() end)
		DebrisService:AddItem(snd, 15)
	end
end

local function at(x, z)
	return function() return base * (V3(x, 0, z) * S) end
end
local function atSpot(a) return a.spot end

-- {thời điểm trong chiêu, tên sound, vị trí (tùy chọn)}
SFX.cues = {
	grasp   = {{0, "GraspRaise"}, {2, "GraspCock"}, {2.6, "GraspSwing"}, {3, "GraspMiss"}},
	execute = {{0, "Grab"}, {0.4, "Lift"}, {2.8, "CoffinForm"}, {4.3, "Crush"}},
	slam    = {{0.8, "SlamRaise"}, {2.3, "SlamSwing"}, {2.5, "SlamImpact", at(0, -7)}},
	halo    = {{0, "HaloDetach"}},
	burial  = {{0, "BurialMark", atSpot}, {1.45, "BurialYank"}, {1.6, "Spikes", atSpot}},
	advance = {{0, "AdvanceReady"}, {1.5, "ChargeStart"}, {3.2, "Brake"}},
	burst   = {{0, "BurstCharge"}, {2.2, "BurstExplode"}},
	stomp   = {{0.5, "StompRaise"}, {2.48, "StompImpact", at(2, -4)}},
}

function SFX.update(a)
	if a.cueKind ~= a.kind then a.cueKind, a.cueI = a.kind, 1 end
	local list = SFX.cues[a.kind]
	while list[a.cueI] and a.t >= list[a.cueI][1] do
		local c = list[a.cueI]
		SFX.play(c[2], c[3] and c[3](a))
		a.cueI += 1
	end
end

---------------- HÀM CHUYỂN ĐỘNG ----------------
local function clamp01(a, b, x) return math.clamp((x - a) / (b - a), 0, 1) end
local function smooth(a, b, x)
	local t = clamp01(a, b, x)
	return t * t * (3 - 2 * t)
end
-- mượt hơn smooth: không giật ở đầu và cuối
local function q(a, b, x)
	local t = clamp01(a, b, x)
	return t * t * t * (t * (t * 6 - 15) + 10)
end
-- tăng tốc dần (đòn đánh)
local function accel(a, b, x, n) return clamp01(a, b, x) ^ (n or 3) end
-- rung dội tắt dần sau va chạm
local function recoil(t, t0, freq, decay)
	if t < t0 then return 0 end
	return math.exp(-decay * (t - t0)) * math.sin(freq * (t - t0))
end
-- đường cong Bezier: tay chân đi theo cung, không đi thẳng
local function bez(a, b, c, u) return a:Lerp(b, u):Lerp(b:Lerp(c, u), u) end
local function lerp(a, b, u) return a + (b - a) * u end
-- khoảng cách và hướng trên mặt phẳng ngang (bỏ trục Y)
local function flatDist(a, b) return ((a - b) * V3(1, 0, 1)).Magnitude end
local function flatUnit(v)
	local f = v * V3(1, 0, 1)
	if f.Magnitude < 0.05 then return nil end
	return f.Unit
end
-- tiến v về goal: lên với tốc độ 1/rise, xuống với tốc độ 1/fall (đơn vị: giây cho cả quãng)
local function approach(v, goal, rise, fall, dt)
	if goal > v then return math.min(goal, v + dt / rise) end
	return math.max(goal, v - dt / fall)
end

---------------- GIẢI XƯƠNG ----------------
local function ik(root, goal, a, b, pole)
	local diff = goal - root
	local dir = diff.Unit
	local k = math.max(1, diff.Magnitude / ((a + b) * 0.99))
	a, b = a * k, b * k
	local d = math.clamp(diff.Magnitude, math.abs(a - b) + 0.05, a + b - 0.01)
	pole = (pole - dir * pole:Dot(dir)).Unit
	local c = math.clamp((a * a + d * d - b * b) / (2 * a * d), -1, 1)
	return root + (dir * c + pole * math.sqrt(1 - c * c)) * a
end

local function solve(s)
	local J = {}
	-- fwd: dịch thân về trước/sau (đơn vị rig), dùng khi cúi dồn trọng lượng
	local pelvis = CFrame.new(s.sway or 0, s.y + 10, s.fwd or 0) * CFrame.Angles(-s.lean, 0, s.roll or 0)
	local low = pelvis * CFrame.new(0, -10, 0)
	local tf = pelvis * CFrame.Angles(0, s.twist or 0, 0) * CFrame.new(0, -10, 0) -- twist > 0: vai phải đưa ra trước
	local function world(v) return base * (v * S) end
	local P, C, N, H = low * V3(0, 10, 0), tf * V3(0, 15.5, 0), tf * V3(0, 17.6, -0.3), tf * V3(0, 19.8, -0.5)
	J.P, J.C, J.N = world(P), world(C), world(N)
	J.rot = base.Rotation * tf.Rotation
	J.rotLow = base.Rotation * low.Rotation
	J.head = CFrame.new(world(H)) * J.rot * s.headRot

	for _, side in ipairs({"L", "R"}) do
		local x = side == "L" and -1 or 1
		local shoulder = tf * V3(2.3 * x, 15.3, 0)
		local hand = s.hands[side]
		J[side .. "S"] = world(shoulder)
		J[side .. "E"] = world(ik(shoulder, hand, 5.5, 6, V3(x, 0.2, 0.7)))
		J[side .. "W"] = world(hand)
		local open = s.open and s.open[side] or 0
		local point = (s.point and s.point[side] or V3(0, -1, -0.2)).Unit
		local palm = (s.palm and s.palm[side] or V3(-x * 0.4, 0.2, 1)).Unit
		for n = 1, 3 do
			local i = n - 2
			local curl = s.curl and s.curl[side][n] or 0
			local len = 1.8 - math.abs(i) * 0.3
			local spread = V3(i * (0.55 + open * 1.1) * (1 - 0.5 * curl), 0, 0)
			local mid = hand + point:Lerp(palm, curl * 0.45).Unit * (len / 2) + spread / 2
			local tip = mid + point:Lerp(palm - point * 0.6, curl).Unit * (len / 2) + spread / 2
			J[side .. "M" .. n] = world(mid)
			J[side .. "T" .. n] = world(tip)
		end
		local hip = low * V3(1.1 * x, 9.8, 0)
		local foot = s.feet[side]
		J[side .. "H"] = world(hip)
		J[side .. "K"] = world(ik(hip, foot, 5.1, 5.1, V3(x * 0.15, 0, -1)))
		J[side .. "F"] = world(foot)
	end
	return J
end

local function render(J, dt)
	for _, e in ipairs(rig) do
		local cf, size = e.fn(J)
		e.home = cf
		local final = e.override or cf
		if e.blend then -- mảnh halo bay về mượt khi chiêu bị ngắt
			e.blend.t += dt or 0
			local k = q(0, 0.6, e.blend.t)
			final = e.blend.from:Lerp(cf, k)
			if k >= 1 then e.blend = nil end
		end
		e.part.CFrame, e.part.Size, e.part.Transparency = final, size, base_transparency[e]
	end
end

---------------- TRỒI LÊN ----------------
local function climbState(p, t)
	local rise = smooth(0.2, 0.45, p) * 0.45 + smooth(0.55, 0.85, p) * 0.55
	local shake = math.sin(t * 33) * 0.08 * math.sin(math.pi * rise)
	local s = {y = -23 * (1 - rise) + shake, lean = 0.6 * (1 - smooth(0.6, 1, p)),
		headRot = CFrame.Angles(-0.7 * (1 - smooth(0.82, 0.97, p)), 0, 0), feet = {}, hands = {}}
	for _, side in ipairs({"L", "R"}) do
		local x = side == "L" and -1 or 1
		local start = side == "L" and 0.03 or 0.12
		local under, grip = V3(3 * x, -12, -3), V3(5 * x, 2, -5)
		local hand = under:Lerp(V3(5 * x, 6, -4), smooth(start, start + 0.08, p))
		hand = hand:Lerp(grip, smooth(start + 0.08, start + 0.13, p))
		s.hands[side] = hand:Lerp(V3(3.5 * x, 6 + s.y, -0.5), smooth(0.72, 0.92, p))
		s.feet[side] = V3(1.4 * x, 0.3 + s.y, 0)
	end
	return s
end

---------------- ĐIỀU HƯỚNG + CÚI ----------------
local nav = {mode = "path", waypoints = nil, wp = 2, goal = nil, lastCompute = -1e9,
	computing = false, seenT = 0, unseenT = 0, senseT = 0, moveDir = nil}
local sense = {seen = false, blocked = false, need = 0} -- kết quả dò gần nhất
local crouch = {k = 0, target = 0, clearT = 0}          -- k: 0 = đứng, 1 = cúi hết cỡ

-- tham số raycast: bỏ qua chính quái và nhân vật player
local function rayParams(ch)
	local ex = {model, fx}
	if ch then table.insert(ex, ch) end
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = ex
	p.RespectCanCollide = true
	return p
end

-- tìm mặt sàn thật tại (x, z): tia từ fromY đi xuống
local function floorBelow(x, z, fromY, ch)
	local hit = workspace:Raycast(V3(x, fromY, z), V3(0, -40, 0), rayParams(ch))
	return hit and hit.Position.Y or nil
end

-- vị trí vai (cùng hệ tọa độ với s.hands) để đặt tay khi cúi
local function shoulderOf(s, x)
	local pelvis = CFrame.new(s.sway or 0, s.y + 10, s.fwd or 0) * CFrame.Angles(-s.lean, 0, s.roll or 0)
	local tf = pelvis * CFrame.Angles(0, s.twist or 0, 0) * CFrame.new(0, -10, 0)
	return tf * V3(2.3 * x, 15.3, 0)
end

-- tư thế cúi với k từ 0 (đứng) đến 1 (cúi hết cỡ)
-- mỗi bộ phận có ngưỡng riêng: khi cúi xuống thì đầu -> thân -> hông/gối đi trước,
-- khi đứng lên thì chân duỗi trước, thân rồi đến đầu
local function applyCrouch(s, k)
	local head = q(0, 0.7, k)
	local torso = q(0.05, 0.85, k)
	local weight = q(0.2, 0.9, k)
	local hips = q(0.25, 1, k)
	local arms = q(0.3, 1, k)

	s.lean += CROUCH_LEAN * torso
	s.fwd = (s.fwd or 0) - CROUCH_FWD * weight
	s.y -= CROUCH_DROP * hips
	s.headRot = s.headRot * CFrame.Angles(-0.2 * head, 0, 0) -- cụp đầu xuống
	for _, side in ipairs({"L", "R"}) do
		local x = side == "L" and -1 or 1
		local tuck = shoulderOf(s, x) + V3(1.2 * x, -5, 2.5) -- tay thu sát người, hơi ra sau
		s.hands[side] = s.hands[side]:Lerp(tuck, arms)
	end
end

-- quét một hộp (rộng 2.2, cao tới độ cao top) từ tâm quái về phía dir, dài LOOK_AHEAD
local function probe(dir, top, p)
	local h = top - 0.5
	local center = V3(base.Position.X, groundY + 0.5 + h / 2, base.Position.Z)
	return workspace:Blockcast(CFrame.new(center), V3(2.2, h, 2.2), dir * LOOK_AHEAD, p)
end

-- tỉ lệ cúi cần thiết để chui qua trần có độ cao an toàn safeTop (0..1)
local function needFor(safeTop)
	if not safeTop or safeTop >= HEIGHT then return 0 end
	return math.clamp((HEIGHT - (safeTop - 0.8)) / (HEIGHT - CROUCH_TOP), 0, 1)
end

local function senseWorld(ch, root)
	local p = rayParams(ch)

	-- thấy player: không có vật nào chắn từ đầu quái tới player
	local seen = false
	if root then
		local from = base.Position + V3(0, HEIGHT * 0.4, 0)
		local to = root.Position + V3(0, 1, 0)
		seen = workspace:Raycast(from, to - from, p) == nil
	end

	-- phía trước: tường (không chui được) hay trần thấp (phải cúi)
	local dir = nav.moveDir or base.LookVector
	local blocked, safe = false, nil
	for i, top in ipairs(LADDER) do
		if probe(dir, top, p) then
			if i == 1 then blocked = true else safe = LADDER[i - 1] end
			break
		end
	end

	-- ngay trên đầu: trần thấp thì cũng phải cúi
	local above = workspace:Raycast(V3(base.Position.X, groundY + 1, base.Position.Z), V3(0, HEIGHT + 2, 0), p)
	if above then
		safe = math.min(safe or math.huge, above.Position.Y - groundY)
	end

	sense.seen, sense.blocked, sense.need = seen, blocked, needFor(safe)
end

-- tính đường đi nền: không chặn luồng chính
local function requestPath(from, to)
	nav.computing = true
	nav.lastCompute = os.clock()
	nav.goal = to
	task.spawn(function()
		local path = PathfindingService:CreatePath(PATH_PARAMS)
		local ok = pcall(function() path:ComputeAsync(from, to) end)
				if ok and path.Status == Enum.PathStatus.Success then
			nav.waypoints = path:GetWaypoints()
			nav.wp = 2
			nav.failSince = nil
		else
			nav.waypoints = nil
			nav.failSince = nav.failSince or os.clock()
		end
		nav.computing = false
	end)
end

-- điểm đường đi tiếp theo (bỏ các điểm đã qua)
local function pathPoint()
	local wps = nav.waypoints
	if not wps then return nil end
	while nav.wp <= #wps and flatDist(wps[nav.wp].Position, base.Position) < 2.5 do
		nav.wp += 1
	end
	local wp = wps[nav.wp]
	return wp and wp.Position or nil
end

---------------- IDLE + ĐI BỘ ----------------
local clock, walk, walking = 0, 0, false
local twitch, twitchLeft, nextTwitch = CFrame.identity, 0, 2
local twitchNow = CFrame.identity
local attack, nearTime, cooldown, quake = nil, 0, 3, 0
local lastPose, fade = nil, nil
local combat -- định nghĩa ở phần CHIẾN ĐẤU
local TURN = {grasp = 2, slam = 1.8, halo = 4, burial = 1.2, advance = 1.1, burst = 1, stomp = 1}

-- trộn tư thế cũ sang tư thế mới để không bao giờ bị giật
local function mixPose(a, b, k)
	local out = {
		y = lerp(a.y, b.y, k), lean = lerp(a.lean, b.lean, k), twist = lerp(a.twist or 0, b.twist or 0, k),
		roll = lerp(a.roll or 0, b.roll or 0, k), sway = lerp(a.sway or 0, b.sway or 0, k),
		fwd = lerp(a.fwd or 0, b.fwd or 0, k),
		headRot = a.headRot:Lerp(b.headRot, k),
		hands = {}, feet = {}, point = {}, palm = {}, open = {}, curl = {},
	}
	for _, side in ipairs({"L", "R"}) do
		for _, key in ipairs({"hands", "feet", "point", "palm"}) do
			out[key][side] = a[key][side]:Lerp(b[key][side], k)
		end
		out.open[side] = lerp(a.open[side], b.open[side], k)
		out.curl[side] = {}
		for n = 1, 3 do out.curl[side][n] = lerp(a.curl[side][n], b.curl[side][n], k) end
	end
	return out
end

local function liveState(dt)
	clock += dt
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local target = root and root.Position
	local now = os.clock()

	-- 1) Dò môi trường (10 lần/giây): thấy player không, phía trước có tường hay trần thấp không
	nav.senseT += dt
	if nav.senseT >= SENSE_INTERVAL then
		nav.senseT = 0
		senseWorld(ch, root)
	end
	if sense.seen then
		nav.seenT += dt
		nav.unseenT = 0
	else
		nav.unseenT += dt
		nav.seenT = 0
	end

	-- 2) Đi hay đứng: lại gần player thì dừng (chỉ khi đang thấy), mất dấu thì đi tiếp
	local dist = target and flatDist(target, base.Position) or math.huge
	if attack then
		walking = false
	elseif walking then
		if dist < CHASE_STOP and sense.seen then walking = false end
	elseif dist > CHASE_START or not sense.seen then
		walking = true
	end

	-- 3) Cách đi: thấy và đường thẳng thông thì đi thẳng; không thì pathfinding.
	-- Có trễ để không đổi qua lại liên tục ở góc tường.
	if nav.mode == "direct" then
		if sense.blocked or nav.unseenT > 0.5 then nav.mode = "path" end
	elseif sense.seen and not sense.blocked and nav.seenT > 0.3 then
		nav.mode = "direct"
	end

	local moveDir = nil
	if target and not attack then
		if nav.mode == "direct" then
			moveDir = flatUnit(target - base.Position)
		else
			local stale = nav.goal == nil or (flatDist(target, nav.goal) > 4 and now - nav.lastCompute > PATH_REFRESH)
			local needPath = nav.waypoints == nil or nav.wp > #nav.waypoints or stale
			if needPath and not nav.computing and now - nav.lastCompute > 0.25 then
				requestPath(base.Position, target)
			end
			local wp = pathPoint()
			if wp then
				moveDir = flatUnit(wp - base.Position)
			elseif nav.waypoints == nil and not nav.computing and not sense.blocked then
				moveDir = flatUnit(target - base.Position) -- không có đường: đi thẳng nếu không bị chắn
			end
		end
	end
	nav.moveDir = moveDir or nav.moveDir

	-- 4) Cúi: thấy trần thấp phía trước hoặc ngay trên đầu thì cúi; qua hẳn rồi mới đứng lại
	if attack then
		crouch.target = 0
		elseif sense.need > 0 then
		if crouch.target == 0 then SFX.play("Crouch") end
		crouch.target = sense.need
		crouch.clearT = 0
	else
		crouch.clearT += dt
		if crouch.clearT > 0.3 then crouch.target = 0 end
	end
	crouch.k = approach(crouch.k, crouch.target, DOWN_TIME, UP_TIME, dt)

	-- 5) Quay mặt, bước đi (chậm hơn khi đang cúi), bám theo mặt đất thật
	local canTurn = not attack or attack.t < (TURN[attack.kind] or 0)
	if moveDir and canTurn then
		base = base:Lerp(CFrame.lookAt(base.Position, base.Position + moveDir), math.min(dt * TURN_RATE, 1))
	end
	local walkGoal = (walking and moveDir and canTurn) and (1 - 0.45 * crouch.k) or 0
	walk = walk + math.clamp(walkGoal - walk, -1.5 * dt, 1.5 * dt)

	local pos = base.Position
	if walk > 0 then
		pos += base.LookVector * (WALK_SPEED * S * walk * dt)
	end
	local gy = floorBelow(pos.X, pos.Z, groundY + 5, ch)
	if gy then
		groundY += (gy - groundY) * math.min(dt * 10, 1)
	end
	base = base.Rotation + V3(pos.X, groundY, pos.Z)

	-- 6) Dáng đi (giữ như cũ)
	nextTwitch -= dt
	twitchLeft -= dt
	if nextTwitch <= 0 then
		twitch = CFrame.Angles(R(-0.3, 0.3), R(-0.45, 0.45), R(-0.7, 0.7))
		twitchLeft, nextTwitch = R(0.2, 0.7), R(2, 5)
				if not attack then SFX.play("Twitch") end
	end
	local twitchGoal = (twitchLeft > 0 and not attack) and twitch or CFrame.identity
	twitchNow = twitchNow:Lerp(twitchGoal, math.min(dt * 14, 1))

	local period = 1.6 -- sải 4 stud, khớp với tốc độ để chân không trượt
	local stride = WALK_SPEED * period / 2
	local cycle = clock / period * math.pi * 2
	local breath = math.sin(clock * 0.9)
	local step = math.max(0, math.cos(cycle * 2)) ^ 2 -- nhún nặng khi đặt chân
	
		local n = math.floor(clock / period * 2)
	if n ~= SFX.step then
		SFX.step = n
		if walk > 0.3 and not attack then SFX.play("Footstep") end
	end

	local s = {
		y = breath * 0.15 - walk * (0.3 + 0.35 * step),
		lean = walk * 0.12 + 0.02 * math.sin(clock * 0.9 - 0.8),
		twist = walk * 0.09 * math.cos(cycle),
		roll = walk * 0.035 * math.sin(cycle),
		sway = -walk * 0.45 * math.sin(cycle) + 0.12 * math.sin(clock * 0.37),
		headRot = twitchNow, feet = {}, hands = {}, point = {}, palm = {}, open = {}, curl = {},
	}
	for _, side in ipairs({"L", "R"}) do
		local x = side == "L" and -1 or 1
		local u = (clock / period + (x == 1 and 0.5 or 0)) % 1
		local z, lift
		if u < 0.5 then
			z, lift = stride * (u * 2 - 0.5), 0
		else
			local k = (u - 0.5) * 2
			z, lift = stride * (0.5 - k), math.sin(math.pi * k) * 1.8
		end
		s.feet[side] = V3(1.4 * x, 0.3 + lift * walk, z * walk)
		-- tay trễ nhịp hơn thân (chuyển động phụ)
		local lag = math.sin(clock * 0.9 - 1.3 + x * 0.6)
		s.hands[side] = V3(3.5 * x + 0.15 * lag, 6 + 0.25 * lag - walk * 0.3, -0.5 - z * walk * 0.7)
		s.point[side] = V3(0, -1, -0.2)
		s.palm[side] = V3(-x * 0.4, 0.2, 1)
		s.open[side] = 0
		s.curl[side] = {}
		for n = 1, 3 do s.curl[side][n] = 0.12 + 0.08 * math.sin(clock * 1.3 + n * 0.9 + x) end
	end

	combat(dt, s)
	if crouch.k > 0.001 then applyCrouch(s, crouch.k) end
	if fade then
		fade.t += dt
		s = mixPose(fade.from, s, q(0, 0.7, fade.t))
		if fade.t >= 0.7 then fade = nil end
	end
	lastPose = s
	return s
end

---------------- DEBRIS ----------------
local debris = {}
local function burst(count, origin)
	local o = origin or base.Position
	for _ = 1, count do
		local size = V3(R(0.3, 1.4), R(0.2, 0.6), R(0.3, 1.2))
		local ang = R(0, math.pi * 2)
		local dir = V3(math.cos(ang), 0, math.sin(ang))
		local p = newPart({Size = size, Color = floor.Color, Material = floor.Material,
			CFrame = CFrame.new(o + V3(0, 0.3, 0) + dir * R(1, 5) * S)}, fx)
		table.insert(debris, {part = p, pos = p.Position, rest = o.Y + size.Y / 2,
			vel = dir * R(3, 10) + V3(0, R(12, 30), 0), rot = R(-6, 6), angle = 0, life = 6})
	end
end

local function updateDebris(dt)
	for i = #debris, 1, -1 do
		local d = debris[i]
		d.life -= dt
		if d.life <= 0 then
			d.part:Destroy()
			table.remove(debris, i)
		elseif not d.done then
			d.vel -= V3(0, 90 * dt, 0)
			d.pos += d.vel * dt
			d.angle += d.rot * dt
			if d.pos.Y <= d.rest and d.vel.Y < 0 then
				d.pos, d.done = V3(d.pos.X, d.rest, d.pos.Z), true
				d.part.CFrame = CFrame.new(d.pos) * CFrame.Angles(0, d.angle, 0)
			else
				d.part.CFrame = CFrame.new(d.pos) * CFrame.Angles(d.angle, d.angle * 0.7, 0)
			end
		end
	end
end

---------------- CHIẾN ĐẤU ----------------
local CALM, ANGRY = Color3.fromRGB(105, 160, 145), Color3.fromRGB(190, 60, 40)
local BRIGHT = Color3.fromRGB(175, 255, 230)
local held, props = nil, {}

-- tầm tính bằng stud, cd = hồi chiêu (giây)
local SKILLS = {
	grasp = {min = 6, max = 12, cd = 14},
	slam = {min = 0, max = 16, cd = 11},
	halo = {min = 14, max = 60, cd = 9},
	burial = {min = 9, max = 60, cd = 10},
	advance = {min = 18, max = 60, cd = 13},
	burst = {min = 0, max = 10, cd = 15},
	stomp = {min = 0, max = 8, cd = 9},
}
local ready, lastKind = {}, nil
local WAVE_RADIUS = 14 -- bán kính sóng của Hollow Stomp

local function ease(a, b, x) return smooth(a, b, x) end

local function prop(t, parent)
	local p = newPart(t, parent or model)
	table.insert(props, p)
	return p
end

-- vòng tròn trên mặt sàn tại pos (pos.Y là độ cao sàn tại chỗ đó)
local function disc(pos, radius, tr, color)
	return prop({Shape = Enum.PartType.Cylinder, Size = V3(0.15, radius * 2, radius * 2), Color = color or ANGRY,
		Material = Enum.Material.Neon, Transparency = tr,
		CFrame = CFrame.new(V3(pos.X, pos.Y + 0.1, pos.Z)) * CFrame.Angles(0, 0, math.pi / 2)})
end

-- hiệu ứng tan dần thay vì biến mất đột ngột
local function clearProps()
	for _, p in ipairs(props) do
		TweenService:Create(p, TweenInfo.new(0.35), {Transparency = 1}):Play()
		DebrisService:AddItem(p, 0.4)
	end
	table.clear(props)
end

local function endAttack()
	if held then held.Anchored = false end
	clearProps()
	if attack and attack.cc then attack.cc:Destroy() end
	for _, e in ipairs(halo) do
		if e.override then e.blend = {from = e.part.CFrame, t = 0} end
		e.override = nil
		e.part.Material = Enum.Material.Slate
	end
	if lastPose then fade = {from = lastPose, t = 0} end
	held, attack, glow, cooldown = nil, nil, 1, 2
	ember.part.Color = CALM
end

local function kill(hum)
	if held then held.Anchored = false end
	hum.Health = 0
		SFX.play("PlayerKill")
end

local function hurt(hum, root, damage, from, push, up)
	hum:TakeDamage(damage)
		SFX.play("PlayerHit", root.Position)
	if push then
		local d = (root.Position - from) * V3(1, 0, 1)
		d = d.Magnitude > 0.1 and d.Unit or base.LookVector
		root.AssemblyLinearVelocity = d * push + V3(0, up or 30, 0)
	end
end

-- sóng tròn lan ra, chỉ trúng một lần; nhảy qua được
local function wave(center, maxR, speed, dt, hum, root, onHit)
	if not attack.wave then
		attack.wave, attack.radius = disc(center, 0.5, 0.4), 0
	end
	local before = attack.radius
	attack.radius = math.min(before + speed * dt, maxR)
	attack.wave.Size = V3(0.6, attack.radius * 2, attack.radius * 2)
	attack.wave.Transparency = 0.4 + 0.6 * attack.radius / maxR
	local d = flatDist(root.Position, center)
	if not attack.hit and d >= before - 1.5 and d <= attack.radius and hum.FloorMaterial ~= Enum.Material.Air then
		attack.hit = true
		onHit()
	end
end

local function distortion()
	local blur = Instance.new("BlurEffect")
	blur.Size, blur.Parent = 18, Lighting
	local tint = Instance.new("ColorCorrectionEffect")
	tint.TintColor, tint.Contrast, tint.Parent = BRIGHT, 0.4, Lighting
	TweenService:Create(blur, TweenInfo.new(0.7), {Size = 0}):Play()
	TweenService:Create(tint, TweenInfo.new(0.7), {TintColor = Color3.new(1, 1, 1), Contrast = 0}):Play()
	DebrisService:AddItem(blur, 0.8)
	DebrisService:AddItem(tint, 0.8)
end

local function choose(dist)
	local list, now = {}, os.clock()
	for name, k in pairs(SKILLS) do
		if dist >= k.min and dist <= k.max and now >= (ready[name] or 0) then table.insert(list, name) end
	end
	if #list > 1 then
		local i = table.find(list, lastKind)
		if i then table.remove(list, i) end
	end
	return #list > 0 and list[rng:NextInteger(1, #list)] or nil
end

local function setCurl(s, side, a, b, c)
	s.curl[side] = {a, b or a, c or b or a}
end

local ANIM = {}

---------------- 1. STONE GRASP ----------------
function ANIM.grasp(c)
	local t, s, root = c.t, c.s, c.root
	local rest, restL = s.hands.R, s.hands.L
	local raise = q(0, 1.8, t)        -- giơ tay chậm
	local cock = q(2, 2.55, t)        -- kéo tay ra sau lấy đà
	local reach = accel(2.6, 3, t)    -- vồ đột ngột
	local back = q(3.8, 5.3, t)
	glow = 1 + 0.8 * raise * (1 - back)
	ember.part.Color = CALM:Lerp(ANGRY, raise * (1 - back))

	if t >= 2 and not attack.lock then
		-- khóa mục tiêu tại đây: né ra là tay vồ hụt
		local l = base:PointToObjectSpace(root.Position) / S
		local flat = V3(l.X, 0, l.Z)
		if flat.Magnitude > 17 then flat = flat.Unit * 17 end
		attack.lock = V3(flat.X, l.Y, flat.Z)
	end

	local high, cocked = V3(4, 23, -2), V3(6, 21.5, 4)
	local hand = bez(rest, V3(10, 11, -2), high, raise)
	-- run giật nhẹ, không tự nhiên
	hand += V3(math.noise(t * 7, 1), math.noise(t * 7, 2), 0) * 0.7 * raise * (1 - cock)
	hand = hand:Lerp(cocked, cock)
	if attack.lock then
		hand = bez(hand, V3(4, 20, -11), attack.lock, reach)
		hand += V3(0, math.abs(recoil(t, 3, 17, 6)) * 1.5, 0)
	end
	s.hands.R = bez(hand, V3(7, 5, -8), rest, back)
	-- tay trái đối trọng
	local counter = cock * (1 - back)
	s.hands.L = bez(restL, V3(-6, 6, 1), V3(-7, 9, 4), counter)

	local twist = lerp(lerp(-0.2 * raise, -0.45, cock), 0.45, reach)
	s.twist = lerp(twist, s.twist, back)
	s.y += -3 * reach * (1 - back) + 0.5 * cock * (1 - reach)
	s.lean += 0.7 * reach * (1 - back) - 0.18 * cock * (1 - reach) + 0.05 * recoil(t, 3, 12, 4)
	s.roll += -0.08 * raise * (1 - back)

	-- ngón tay co lại rồi bung từng ngón
	local fold = q(0, 0.5, t)
	local clench = 1 - back
	for n = 1, 3 do
		local open = q(0.55 + n * 0.3, 1.1 + n * 0.3, t)
		local grab = q(2.93 + n * 0.025, 3.08 + n * 0.025, t)
		local v = lerp(0.12, 0.9, fold) * (1 - open)
		s.curl.R[n] = lerp(s.curl.R[n], lerp(v, 0.85, grab), clench)
	end
	s.open.R = q(0.9, 1.8, t) * (1 - q(2.93, 3.1, t))
	s.point.R = s.point.R:Lerp(V3(0, -0.35, -1), raise * (1 - back))
	s.palm.R = s.palm.R:Lerp(V3(0, -1, 0.35), raise * (1 - back))
	s.headRot = s.headRot:Lerp(CFrame.Angles(-0.5, 0, 0.18), raise * (1 - back))

	if t >= 3 and not attack.checked then
		attack.checked = true
		quake = 0.4
		if c.alive and (base * (attack.lock * S) - root.Position).Magnitude < 3.2 then
			attack.kind, attack.t = "execute", 0
			attack.grab = root.CFrame
			held, root.Anchored = root, true
		end
	elseif t > 5.3 then
		endAttack()
	end
end

-- Phán Xét: giữ, nhấc lên ngang mặt, đá khép thành quan tài
function ANIM.execute(c)
	local t, s = c.t, c.s
	local rest, restL = s.hands.R, s.hands.L
	local lift = q(0.4, 2.8, t)
	local back = q(5, 6.5, t)
	local crush = accel(4.3, 4.8, t, 2)
	local open = q(4.82, 5.15, t) -- buông tay có kiểm soát

	s.y += -3 * (1 - lift) - 0.6 * recoil(t, 4.8, 13, 4)
	s.lean += 0.7 * (1 - lift) + (0.1 * lift - 0.18 * crush + 0.3 * open) * (1 - back)
	s.twist = lerp(0.45 * (1 - lift), s.twist, back)

	local hand = bez(attack.lock, V3(5, 7, -10), V3(1, 17, -7), lift)
	local strain = lift * (1 - open)
	hand += V3(math.noise(t * 9, 3), math.noise(t * 9, 4), 0) * (0.25 + 0.6 * crush) * strain
	hand = hand:Lerp(V3(5, 9, -5), accel(4.85, 5.4, t, 2)) -- tay rơi nặng
	s.hands.R = bez(hand, V3(6, 7, -4), rest, back)
	s.hands.L = bez(V3(-7, 9, 4):Lerp(restL, lift), V3(-6, 13, -5), restL, crush * (1 - back))

	for n = 1, 3 do
		local grip = lerp(0.85, 1, crush)
		local letGo = q(4.82 + n * 0.07, 5.05 + n * 0.07, t)
		s.curl.R[n] = lerp(lerp(grip, 0, letGo), s.curl.R[n], back)
	end
	s.open.R = 0.3 * open * (1 - back)
	s.point.R = V3(0, -0.4, -1):Lerp(s.point.R, back)
	s.palm.R = V3(0, -1, 0.35):Lerp(s.palm.R, back)
	-- đầu nghiêng từ từ quan sát nạn nhân
	s.headRot = s.headRot:Lerp(CFrame.Angles(-0.3, 0, 0.5 * q(2.4, 3.8, t)), q(0, 0.6, t) * (1 - back))
	glow = 1.8 + 1.2 * ease(2.8, 4.6, t) * (1 - back)
	ember.part.Color = ANGRY:Lerp(CALM, back)

	if held then
		local goal = CFrame.lookAt(base * (hand * S), base * (V3(0, hand.Y, 0) * S))
		held.CFrame = attack.grab:Lerp(goal, q(0, 0.3, t))
		if t > 2.8 and #props == 0 then
			for i = 1, 12 do
				table.insert(props, newPart({Size = V3(1.6, 2.6, 0.5), Color = stone(),
					Material = Enum.Material.Slate, Transparency = 1}, model))
			end
		end
		local radius = 7 - 6 * accel(2.8, 4.6, t, 2)
		for i, p in ipairs(props) do
			local a = i / 6 * math.pi + t
			local pos = held.Position + V3(math.cos(a) * radius, i > 6 and 1.3 or -1.3, math.sin(a) * radius)
			p.CFrame = CFrame.lookAt(pos, V3(held.Position.X, pos.Y, held.Position.Z))
			p.Transparency = 1 - q(2.8 + i * 0.05, 3.1 + i * 0.05, t)
		end
	end
	if t > 4.8 and not attack.killed then
		attack.killed, quake = true, 1
		kill(c.hum)
		held = nil
		clearProps()
	elseif t > 6.5 then
		endAttack()
	end
end

---------------- 2. SEISMIC SLAM ----------------
function ANIM.slam(c)
	local t, s = c.t, c.s
	local center = base * (V3(0, 0, -7) * S)
	if not attack.warn then attack.warn = disc(center, 18, 0.88) end
	local load = q(0, 0.8, t)          -- hạ người, kéo tay ra sau
	local up = q(0.8, 1.85, t)         -- vung lên quá đầu
	local down = accel(2.3, 2.5, t)    -- đập xuống
	local back = q(3.6, 4.8, t)
	local hit = recoil(t, 2.5, 15, 4.5)
	local tremble = math.sin(t * 38) * 0.12 * up * (1 - down)

	for side, hand in pairs({L = c.restL, R = c.rest}) do
		local x = side == "L" and -1 or 1
		local pose = bez(hand, V3(6 * x, 7, 5), V3(5 * x, 9, 7), load)
		pose = bez(pose, V3(10 * x, 18, 5), V3(3.5 * x, 24 + q(1.85, 2.3, t), 1), up)
		pose = bez(pose, V3(3.5 * x, 20, -11), V3(3 * x, 0.5, -10), down)
		pose += V3(tremble, math.abs(hit) * 1.6, 0)
		s.hands[side] = bez(pose, V3(5 * x, 3, -7), hand, back)
		local tense = up * (1 - back)
		setCurl(s, side, lerp(s.curl[side][1], 0.75, tense))
		s.point[side] = s.point[side]:Lerp(V3(0, -0.5, -1), down * (1 - back))
	end
	s.y += -2.2 * load * (1 - up) + 0.9 * up * (1 - down) - 4 * down * (1 - back) - math.abs(hit) * 0.9
	s.lean += 0.45 * load * (1 - up) - 0.25 * up * (1 - down) + 0.85 * down * (1 - back) - hit * 0.14
	s.headRot = s.headRot:Lerp(CFrame.Angles(lerp(0.35, -0.55, down), 0, 0), up * (1 - back))
	ember.part.Color = CALM:Lerp(ANGRY, up * (1 - back))
	glow = 1 + 0.6 * up * (1 - back)

	if t >= 2.5 then
		if not attack.wave then
			attack.warn.Transparency = 1
			quake = 1.6
			burst(24, center)
		end
		wave(center, 18, 28, c.dt, c.hum, c.root, function() hurt(c.hum, c.root, 40, center, 60, 40) end)
	end
	if t > 4.8 then endAttack() end
end

---------------- 3. SHATTERED HALO ----------------
function ANIM.halo(c)
	local t, s, root = c.t, c.s, c.root
	local w = q(0, 1.5, t)
	local back = q(4.3, 5.5, t)
	ember.part.Color = CALM:Lerp(ANGRY, w * (1 - back))
	glow = 1 + 0.7 * w * (1 - back)
	attack.shots = attack.shots or {}
	
	attack.spin = attack.spin or {}

	local kickL, kickR, done = 0, 0, true
	for i, e in ipairs(halo) do
		local launch = 1.7 + i * 0.35
		local age = t - launch
		if age >= 0 then
			local jab = math.exp(-9 * age) * math.sin(math.min(age * 9, math.pi))
			if i % 2 == 0 then kickR += jab * 2.2 else kickL += jab * 2.2 end
		end
		if not e.home then continue end
		local spin = attack.spin[i]
		if not spin then
			spin = V3(R(-3, 3), R(-3, 3), R(2, 6) * (i % 2 == 0 and 1 or -1))
			attack.spin[i] = spin
		end
		local a = i / #halo * math.pi * 2 + t * 2
		local orbit = base * (V3(math.cos(a) * 5, 20 + math.sin(a) * 4, -2) * S)
		local tumble = CFrame.Angles(t * spin.X, t * spin.Y, a)
		local cf
		if age < 0 then
			done = false
			local sep = q((i - 1) * 0.14, (i - 1) * 0.14 + 0.7, t) -- tách từng mảnh
			if sep > 0 then
				local pos = bez(e.home.Position, e.home.Position:Lerp(orbit, 0.3) + V3(0, 2.5 * S, 0), orbit, sep)
				-- giật lùi ngay trước khi phóng
				local pull = math.sin(math.pi * clamp01(-0.25, 0, age))
				pos += (orbit - root.Position).Unit * pull * 1.6 * S
				cf = CFrame.new(pos) * e.home.Rotation:Lerp(tumble, sep)
			end
		else
			local shot = attack.shots[i]
			if not shot then
				shot = {pos = orbit, dir = (root.Position - orbit).Unit, t = 0}
				attack.shots[i] = shot
								SFX.play("HaloShoot", orbit)
			end
			shot.t += c.dt
			if shot.t < 1 then
				done = false
				local nextPos = shot.pos + shot.dir * 55 * c.dt
				local seg = nextPos - shot.pos
				local k = math.clamp((root.Position - shot.pos):Dot(seg) / math.max(seg:Dot(seg), 1e-6), 0, 1)
				if not shot.hit and (shot.pos + seg * k - root.Position).Magnitude < 2.5 then
					shot.hit = true
					hurt(c.hum, root, 12)
				end
				shot.pos = nextPos
				cf = CFrame.lookAt(shot.pos, shot.pos + shot.dir) * CFrame.Angles(0, 0, shot.t * spin.Z * 4)
				shot.rot = cf.Rotation
			elseif shot.t < 1.8 then
				done = false
				local k = q(1, 1.8, shot.t)
				local pos = bez(shot.pos, shot.pos:Lerp(e.home.Position, 0.5) + V3(0, 6 * S, 0), e.home.Position, k)
				cf = CFrame.new(pos) * (shot.rot or tumble):Lerp(e.home.Rotation, k)
			end
		end
		e.override = cf
		e.part.Material = cf and Enum.Material.Neon or Enum.Material.Slate
	end

	local lw = q(0, 1.2, t) * (1 - back)
	local rw = q(0.35, 1.55, t) * (1 - back)
	s.hands.L = bez(c.restL, V3(-10, 9, -1), V3(-7, 14, -3), lw):Lerp(V3(-4, 15, -10), math.min(kickL, 1) * lw)
	s.hands.R = bez(c.rest, V3(10, 9, -1), V3(7, 14, -3), rw):Lerp(V3(4, 15, -10), math.min(kickR, 1) * rw)
	s.twist += 0.22 * (kickR - kickL)
	s.lean += -0.14 * w * (1 - back) + 0.07 * (kickL + kickR)
	s.y += 0.5 * w * (1 - back)
	for side, weight in pairs({L = lw, R = rw}) do
		s.open[side] = 0.8 * weight
		s.point[side] = s.point[side]:Lerp(V3(0, 0.3, -1), weight)
		s.palm[side] = s.palm[side]:Lerp(V3(0, 1, 0.2), weight)
	end
	s.headRot = s.headRot:Lerp(CFrame.Angles(0.25 - 0.3 * math.min(kickL + kickR, 1), 0, 0), w * (1 - back))
	if done and t > 5.5 then endAttack() end
end

---------------- 4. BURIAL ZONE ----------------
function ANIM.burial(c)
	local t, s, root = c.t, c.s, c.root
	if not attack.spot then
		-- vòng và cột gai nằm đúng trên mặt sàn tại chỗ player đang đứng
		local fy = floorBelow(root.Position.X, root.Position.Z, root.Position.Y + 3, c.ch) or groundY
		attack.spot = V3(root.Position.X, fy, root.Position.Z)
		attack.warn = disc(attack.spot, 6, 0.8)
		attack.ring = disc(attack.spot, 11, 0.9, BRIGHT)
	end
	local spot = attack.spot
	local aim = q(0, 0.65, t)      -- giơ tay ngắm
	local mark = q(0.65, 1.25, t)  -- chỉ vào vị trí
	local yank = accel(1.45, 1.62, t, 2) -- giật tay lên
	local back = q(2.8, 4.2, t)
	local w = aim * (1 - back)

	local l = base:PointToObjectSpace(spot) / S
	local shoulder = V3(-2.3, 15, 0)
	local dir = (l - shoulder).Unit
	local hand = bez(c.restL, V3(-9, 12, -2), V3(-5, 19, -4), aim)
	hand = hand:Lerp(shoulder + dir * 10, mark)
	hand = bez(hand, V3(-4, 12, -10), V3(-3, 19, -6), yank)
	s.hands.L = bez(hand, V3(-7, 11, -5), c.restL, back)
	s.hands.R = c.rest:Lerp(V3(5.5, 8, 3), mark * (1 - back))

	local fist = q(1.35, 1.55, t)
	setCurl(s, "L", lerp(s.curl.L[1], fist * 0.95, w), lerp(s.curl.L[2], fist, w), lerp(s.curl.L[3], fist * 0.9, w))
	s.open.L = 0.9 * w * (1 - fist)
	s.point.L = s.point.L:Lerp(dir, w)
	s.palm.L = s.palm.L:Lerp(V3(0, -1, 0), w)
	s.twist += -0.3 * mark * (1 - back)
	s.lean += (0.3 * mark * (1 - yank) - 0.15 * yank) * (1 - back)
	s.y += (-1.6 * mark * (1 - yank) + 0.4 * yank) * (1 - back) - 0.6 * math.abs(recoil(t, 1.62, 11, 4))
	s.headRot = s.headRot:Lerp(CFrame.Angles(lerp(-0.45, -0.1, yank), 0, -0.15), w)
	ember.part.Color = CALM:Lerp(ANGRY, w)
	glow = 1 + 0.6 * w

	-- vòng ngắm khép dần vào mục tiêu
	local size = 2 * lerp(11, 6, q(0, 1.55, t))
	attack.ring.Size = V3(0.1, size, size)
	attack.ring.Transparency = t < 1.6 and 0.92 - 0.2 * aim or 1

	if t < 1.6 then
		attack.warn.Transparency = 0.6 + 0.3 * math.sin(t * 18)
	else
		if not attack.spikes then
			attack.spikes, quake = {}, 0.9
			attack.warn.Transparency = 0.9
			burst(14, spot)
			for i = 1, 14 do
				local a, r = i * 2.4, 5 * math.sqrt(i / 14)
				local h = R(5, 10)
				local p = prop({Size = V3(R(1, 2), h, R(1, 2)), Color = stone(), Material = Enum.Material.Slate,
					CFrame = CFrame.new(spot - V3(0, h + 1, 0))})
				table.insert(attack.spikes, {p = p, h = h, delay = r / 5 * 0.18, -- trồi từ tâm ra ngoài
					pos = spot + V3(math.cos(a) * r, 0, math.sin(a) * r),
					cf = CFrame.new(spot + V3(math.cos(a) * r, 0, math.sin(a) * r)) * CFrame.Angles(R(-0.25, 0.25), a, R(-0.25, 0.25))})
			end
		end
		for i, k in ipairs(attack.spikes) do
			local start = 1.6 + k.delay
			if t >= start and not k.out then
				k.out = true
				if i % 3 == 0 then burst(1, k.pos) end
				quake = math.max(quake, 0.5)
			end
			local rise = accel(start, start + 0.14, t, 2) * (1 - accel(3 + k.delay, 3.9 + k.delay, t, 2))
			local bounce = recoil(t, start + 0.14, 24, 9) * 0.12
			k.p.CFrame = k.cf * CFrame.new(0, -k.h / 2 - 1 + (k.h + 1) * (rise + bounce), 0)
		end
		if not attack.hit and t < 3 and flatDist(root.Position, spot) <= 6 and root.Position.Y - spot.Y < 9 then
			attack.hit = true
			hurt(c.hum, root, 35, spot, 20, 55)
		end
	end
	if t > 4.2 then endAttack() end
end

---------------- 5. RELENTLESS ADVANCE ----------------
function ANIM.advance(c)
	local t, s, root = c.t, c.s, c.root
	local prep = q(0, 1.1, t)
	local coil = q(1.1, 1.5, t)
	local go = q(1.5, 1.85, t)
	if t >= 1.1 and not attack.lane then
		attack.lane = prop({Size = V3(6, 0.15, 36), Color = ANGRY, Material = Enum.Material.Neon,
			Transparency = 0.8, CFrame = base * CFrame.new(0, 0.1, -18)})
	end

	local speed = 0
	if t >= 1.5 then
		if attack.lane then attack.lane.Transparency = 1 end
		speed = attack.stopped and 0 or 24 * (1 - ease(2.9, 4, t))
		local step = base.LookVector * speed * c.dt
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = {model, fx, c.ch}
		params.RespectCanCollide = true
		if speed > 0 and workspace:Raycast(base.Position + V3(0, 3, 0), step + base.LookVector * 2, params) then
			attack.stopped, attack.stopAt = true, t
			speed, quake = 0, 0.8
						SFX.play("WallHit")
		else
			base += step
			attack.run = (attack.run or 0) + speed * c.dt / S
		end
		if not attack.hit and speed > 8 and flatDist(root.Position, base.Position) < 4.5 then
			attack.hit = true
			hurt(c.hum, root, 30, base.Position, 90, 45)
			quake = 1
		end
	end

	local stopAt = attack.stopAt or 3.2
	local brake = q(stopAt, stopAt + 0.35, t)
	local back = q(stopAt + 0.55, 4.6, t)
	local run = go * (1 - brake)
	-- pha chân tính theo quãng đường thực nên bàn chân bám đất
	local stride = 9
	local phase = (attack.run or 0) / (stride * 2)
	local beat = phase * math.pi * 2
		local stepN = math.floor((attack.run or 0) / stride)
	if stepN > (attack.stepN or 0) then
		attack.stepN = stepN
		SFX.play("ChargeStep")
	end

	for side, x in pairs({L = -1, R = 1}) do
		local u = (phase + (x == 1 and 0.5 or 0)) % 1
		local z, lift
		if u < 0.5 then
			z, lift = stride * (u * 2 - 0.5), 0
		else
			local k = (u - 0.5) * 2
			z, lift = stride * (0.5 - q(0, 1, k)), math.sin(math.pi * k) * 3
		end
		local idle = s.feet[side]
		local set = V3(1.8 * x, 0.3, x == 1 and 3.5 or -2) -- chân phải lùi lấy đà
		local setLift = math.sin(math.pi * clamp01(0, 0.8, t)) * (x == 1 and 1.5 or 0.8)
		local foot = idle:Lerp(set, prep) + V3(0, setLift, 0)
		foot = foot:Lerp(V3(1.4 * x, 0.3 + lift * math.clamp(speed / 16, 0, 1), z), go)
		local plant = V3(1.8 * x, 0.3, x == 1 and 3 or -4) -- chân trước chống phanh
		foot = foot:Lerp(plant, brake)
		s.feet[side] = foot:Lerp(idle, back) + V3(0, math.sin(math.pi * back) * 1.2, 0)

		local hand = x == 1 and c.rest or c.restL
		local lag = x == 1 and q(0.1, 1.1, t) or q(0.3, 1.3, t)
		local trail = V3(5.5 * x, 9, 6)
		local pose = bez(hand, V3(7 * x, 6, 3), trail, lag)
		pose += V3(0, math.sin(beat * 2 - 1) * 1.2, math.sin(beat + x * 1.6) * 2) * run
		pose = bez(pose, V3(8 * x, 10, -2), V3(5 * x, 9, -8), brake) -- tay văng tới theo quán tính
		s.hands[side] = bez(pose, V3(6 * x, 5, -3), hand, back)
		setCurl(s, side, lerp(s.curl[side][1], 0.8, lag * (1 - back)))
		s.point[side] = s.point[side]:Lerp(V3(0, -0.6, 1), lag * (1 - brake))
	end

	local wobble = recoil(t, stopAt + 0.15, 9, 2.8)
	local lurch = recoil(t, 1.5, 9, 4)
	local active = 1 - back
	s.y += (-1.4 * prep - 1.2 * coil * (1 - go) - 1.1 * go - 1.4 * brake) * active - math.abs(math.cos(beat)) * 0.7 * run
	s.lean += (0.45 * prep + 0.2 * coil + 0.25 * go + 0.15 * lurch) * active - brake * 1.05 * active + wobble * 0.18 * active
	s.twist += (math.cos(beat) * 0.18 * run - 0.2 * prep * (1 - go)) * active
	s.roll += (math.sin(beat) * 0.09 + math.noise(t * 4, 7) * 0.12) * run
	s.sway += -math.sin(beat) * 0.5 * run
	s.headRot = s.headRot:Lerp(CFrame.Angles(0.55 - 0.7 * brake, 0, -s.roll), prep * active)
	ember.part.Color = CALM:Lerp(ANGRY, prep * active)
	glow = 1 + 0.6 * prep * active
	if t > 4.6 then endAttack() end
end

---------------- 6. EMBER BURST ----------------
function ANIM.burst(c)
	local t, s = c.t, c.s
	local center = base * (V3(0, 14, 0) * S)
	if not attack.warn then
		attack.warn = disc(base.Position, 14, 0.9, BRIGHT)
		attack.cc = Instance.new("ColorCorrectionEffect")
		attack.cc.Parent = Lighting
	end
	local charge = q(0, 2.1, t)
	local out = accel(2.08, 2.2, t, 2) -- bung đúng lúc nổ
	local back = q(2.9, 4.2, t)
	local tense = charge * (1 - out)
	local shake = tense * tense
	local hit = recoil(t, 2.2, 13, 3.5)

	glow = 1 + 4 * charge * charge * (1 - ease(2.2, 2.6, t)) + math.sin(t * t * 9) * 0.4 * shake
	ember.part.Color = CALM:Lerp(BRIGHT, charge * (1 - back))
	attack.cc.TintColor = Color3.new(1, 1, 1):Lerp(BRIGHT, shake * 0.6)
	attack.cc.Contrast = 0.2 * shake + 0.05 * math.sin(t * 40) * shake

	for side, x in pairs({L = -1, R = 1}) do
		local hand = x == 1 and c.rest or c.restL
		local pose = bez(hand, V3(10 * x, 11, -4), V3(1.8 * x, 13.5, -3.5), charge) -- ôm ngọn lửa vào ngực
		pose += V3(math.noise(t * 17, x * 3), math.noise(t * 17, x * 5), 0) * 1.1 * shake
		pose = bez(pose, V3(9 * x, 13, -6), V3(11 * x, 17, 2), out)
		pose += V3(0, hit * 1.5, 0)
		s.hands[side] = bez(pose, V3(8 * x, 8, 0), hand, back)
		local w = charge * (1 - back)
		setCurl(s, side, lerp(s.curl[side][1], lerp(0.95, 0, out), w))
		s.open[side] = out * (1 - back)
		s.point[side] = s.point[side]:Lerp(V3(x * out, -0.3, -1 + out), w)
	end

	local jitter = math.sin(t * 47) * 0.09 * shake
	s.y += -2.2 * tense + 0.9 * out * (1 - back) - 2 * q(2.6, 3.1, t) * (1 - back) + jitter
	s.lean += (0.4 * tense - 0.4 * out + 0.55 * q(2.6, 3.2, t)) * (1 - back) - 0.12 * hit
	s.twist += math.sin(t * 29) * 0.05 * shake
	local headX = lerp(-0.5, 0.65, out) - 1 * q(2.55, 3.2, t)
	s.headRot = s.headRot:Lerp(CFrame.Angles(headX, jitter, jitter), charge * (1 - back))

	if t < 2.2 then
		attack.warn.Transparency = 0.9 - 0.3 * charge
		quake = math.max(quake, 0.35 * shake)
	else
		if not attack.orb then
			attack.warn.Transparency = 1
			attack.orb = prop({Shape = Enum.PartType.Ball, Color = BRIGHT, Material = Enum.Material.ForceField,
				CFrame = CFrame.new(center)})
			quake = 1.4
			distortion()
			burst(12, base.Position)
			if flatDist(c.root.Position, base.Position) <= 14 then
				hurt(c.hum, c.root, 45, base.Position, 70, 35)
			end
		end
		local k = ease(2.2, 2.55, t)
		attack.orb.Size = V3(1, 1, 1) * math.max(1, 28 * k)
		attack.orb.Transparency = ease(2.4, 2.9, t)
	end
	if t > 4.2 then endAttack() end
end

---------------- HOLLOW STOMP ----------------
function ANIM.stomp(c)
	local t, s = c.t, c.s
	local spot = V3(2, 0.3, -4)
	local impact = base * (V3(spot.X, 0, spot.Z) * S)
	if not attack.warn then attack.warn = disc(impact, WAVE_RADIUS, 0.88) end
	local shift = q(0, 0.8, t)
	local up = q(0.5, 1.8, t)
	local down = math.clamp((t - 2.3) / 0.18, 0, 1)
	local back = q(3.6, 4.7, t)
	local hit = recoil(t, 2.48, 14, 4.5)

	local idle = s.feet.R
	local foot = bez(idle, V3(3.5, 5, 1), V3(2.5, 7.5, -3), up):Lerp(spot, down * down)
	s.feet.R = bez(foot, V3(2.5, 2.5, -3), idle, back)
	s.sway += (-1.5 * shift * (1 - down) + 0.9 * down) * (1 - back)
	s.roll += (0.14 * up * (1 - down) - 0.05 * down) * (1 - back) + math.sin(t * 8) * 0.025 * up * (1 - down)
	s.y += (-1 * shift * (1 - up) - 2 * down) * (1 - back) - math.abs(hit) * 0.8
	s.lean += (-0.18 * up * (1 - down) + 0.3 * down) * (1 - back) - hit * 0.1
	for side, x in pairs({L = -1, R = 1}) do
		local hand = x == 1 and c.rest or c.restL
		local pose = hand:Lerp(V3(9 * x, 13, 1), up)
		pose = pose:Lerp(V3(6 * x, 5, 3), down * down)
		s.hands[side] = pose:Lerp(hand, back)
		setCurl(s, side, lerp(s.curl[side][1], 0.8, up * (1 - back)))
	end
	s.headRot = s.headRot:Lerp(CFrame.Angles(-0.45, 0, 0), up * (1 - back))
	ember.part.Color = CALM:Lerp(ANGRY, up * (1 - back))

	if down >= 1 then
		if not attack.wave then
			attack.warn.Transparency = 1
			attack.wave, attack.radius, quake = disc(impact, 0.5, 0.45), 0, 1.4
			burst(14, impact)
		end
		local before = attack.radius
		attack.radius = math.min(before + 22 * c.dt, WAVE_RADIUS)
		attack.wave.Size = V3(0.6, attack.radius * 2, attack.radius * 2)
		attack.wave.Transparency = 0.45 + 0.55 * attack.radius / WAVE_RADIUS
		local d = ((c.root.Position - impact) * V3(1, 0, 1)).Magnitude
		if not attack.killed and d > before and d <= attack.radius and c.hum.FloorMaterial ~= Enum.Material.Air then
			attack.killed = true
			kill(c.hum)
		end
	end
	if t > 4.8 then endAttack() end
end

function combat(dt, s)
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local alive = root and hum and hum.Health > 0

	if not attack then
		cooldown -= dt
		-- không tung đòn khi đang cúi (tránh đè lên tư thế cúi)
		if cooldown <= 0 and alive and crouch.k < 0.001 then
			local kind = choose(flatDist(root.Position, base.Position))
			if kind then
				attack, lastKind = {kind = kind, t = 0, char = ch}, kind
				ready[kind] = os.clock() + SKILLS[kind].cd
			end
		end
		return
	end

	-- nạn nhân chết thì vẫn diễn hết động tác; chỉ ngắt khi nhân vật bị thay
	if attack.char ~= ch or not root or not hum then return endAttack() end
	attack.t += dt
	ANIM[attack.kind]({dt = dt, t = attack.t, s = s, ch = ch, root = root, hum = hum, alive = alive,
		rest = s.hands.R, restL = s.hands.L})
			if attack then SFX.update(attack) end
end

local hole = newPart({Shape = Enum.PartType.Cylinder, Size = V3(0.05, 0.1, 0.1), Color = Color3.new(0, 0, 0),
	Material = Enum.Material.Fabric, CFrame = CFrame.new(ground + V3(0, 0.03, 0)) * CFrame.Angles(0, 0, math.pi / 2)}, fx)

---------------- CHÌM XUỐNG + TRỒI LÊN CHỖ KHÁC ----------------
local RELOC = {state = nil, t = 0, ready = 0}
RELOC.SINK = 3.2
RELOC.RISE = CLIMB_TIME / 3
local DEPTH = 25.5

function RELOC.pose(y, lean, head, handDrop)
	local s = {y = y, lean = lean, twist = 0, roll = 0, sway = 0, fwd = 0,
		headRot = CFrame.Angles(head, 0, 0), feet = {}, hands = {}, point = {}, palm = {}, open = {}, curl = {}}
	for side, x in pairs({L = -1, R = 1}) do
		s.feet[side] = V3(1.4 * x, 0.3, 0)
		s.hands[side] = V3(3.6 * x, 6 + y - (handDrop or 0), -0.8)
		s.point[side] = V3(0, -1, -0.2)
		s.palm[side] = V3(-x * 0.4, 0.2, 1)
		s.open[side] = 0
		s.curl[side] = {0.15, 0.15, 0.15}
	end
	return s
end

function RELOC.findSpot()
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local py = floorBelow(root.Position.X, root.Position.Z, root.Position.Y, ch)
	if not py then return end
	local goal = V3(root.Position.X, py, root.Position.Z)
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Exclude
	op.FilterDescendantsInstances = {model, fx, ch}
	op.RespectCanCollide = true

	for i = 1, 40 do
		local a, r = R(0, math.pi * 2), R(11, 28)
		local x, z = goal.X + math.cos(a) * r, goal.Z + math.sin(a) * r
		local y = floorBelow(x, z, root.Position.Y + 2, ch)
		if y and math.abs(y - py) < 2.5 then
			-- 25 lần đầu ưu tiên chỗ đủ cao, sau đó chấp nhận chỗ phải cúi
			local h = (i <= 25 and HEIGHT or CROUCH_TOP) - 1
			local pos = V3(x, y, z)
			if #workspace:GetPartBoundsInBox(CFrame.new(pos + V3(0, 0.6 + h / 2, 0)), V3(4, h, 4), op) == 0 then
				local path = PathfindingService:CreatePath(PATH_PARAMS)
				local ok = pcall(function() path:ComputeAsync(pos, goal) end)
				if ok and path.Status == Enum.PathStatus.Success then return pos end
			end
		end
	end
end

function RELOC.search()
	RELOC.searching, RELOC.found = true, nil
	task.spawn(function()
		local ok, spot = pcall(RELOC.findSpot)
		RELOC.found = ok and spot or nil
		RELOC.searching = false
	end)
end

-- miệng hố + bụi
function RELOC.ground(pos, size, life)
	local h = newPart({Shape = Enum.PartType.Cylinder, Size = V3(0.05, 0.1, 0.1), Color = Color3.new(0, 0, 0),
		Material = Enum.Material.Fabric,
		CFrame = CFrame.new(pos + V3(0, 0.04, 0)) * CFrame.Angles(0, 0, math.pi / 2)}, fx)
	TweenService:Create(h, TweenInfo.new(0.5), {Size = V3(0.05, size, size)}):Play()
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(floor.Color)
	dust.Size = NumberSequence.new(1.5, 4)
	dust.Transparency = NumberSequence.new(0.4, 1)
	dust.Lifetime = NumberRange.new(0.8, 1.6)
	dust.Speed = NumberRange.new(3, 8)
	dust.SpreadAngle = Vector2.new(70, 70)
	dust.EmissionDirection = Enum.NormalId.Right
	dust.Rate = 0
	dust.Parent = h
	task.delay(0.3, function() dust:Emit(35) end)
	task.delay(life, function()
		if not h.Parent then return end
		TweenService:Create(h, TweenInfo.new(0.8), {Size = V3(0.05, 0.1, 0.1), Transparency = 1}):Play()
		DebrisService:AddItem(h, 2)
	end)
end

local function setState(name) RELOC.state, RELOC.t = name, 0 end

function RELOC.update(dt)
		local now = os.clock()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local far = root ~= nil and hum ~= nil and hum.Health > 0
		and (root.Position - base.Position).Magnitude > 180

	if not RELOC.state then
		if nav.mode == "direct" then nav.failSince = nil end
		local noPath = nav.failSince and now - nav.failSince > 1.5 and now > RELOC.ready and not attack
		local tooFar = far and now > (RELOC.farReady or 0)
		if noPath or tooFar then
			if tooFar and attack then endAttack() end -- quá xa thì bỏ chiêu đang đánh
			RELOC.isFar = tooFar
			setState("search")
			RELOC.search()
		end
		return nil
	end

	if RELOC.state == "search" then
		local cancel
		if RELOC.isFar then cancel = not far else cancel = not nav.failSince end
		if cancel then
			RELOC.state = nil -- player đã lại gần hoặc đã có đường
		elseif not RELOC.searching and not attack then
			if RELOC.found and lastPose then
				RELOC.spot, RELOC.from = RELOC.found, mixPose(lastPose, lastPose, 0)
				RELOC.moaned, fade = false, nil
				setState("sink")
				RELOC.ground(base.Position, 10, RELOC.SINK + 0.8)
				SFX.play("SinkStart", base.Position)
			else
				RELOC.state = nil
				if RELOC.isFar then
					RELOC.farReady = now + 1 -- quá xa: thử lại sau 1 giây
				else
					RELOC.ready = now + 3
				end
			end
		end
		return nil -- vẫn hoạt động bình thường trong lúc tìm
	end

	RELOC.t += dt
	clock += dt

	if RELOC.state == "sink" then
		local u = math.clamp(RELOC.t / RELOC.SINK, 0, 1)
		local bend, drop = q(0, 0.35, u), q(0.2, 1, u)
		local y = -3.5 * bend - (DEPTH - 3.5) * drop
		local s = RELOC.pose(y, 0.35 * bend, -0.3 * bend)
		for _, side in ipairs({"L", "R"}) do
			s.feet[side] -= V3(0, (DEPTH - 3.5) * drop, 0)
		end
		s = mixPose(RELOC.from, s, q(0, 0.2, u))
		if u > 0.2 and not RELOC.moaned then
			RELOC.moaned = true
			SFX.play("Sinking", base.Position)
		end
		if u > 0.2 and u < 0.9 then quake = math.max(quake, 0.25) end
		if u >= 1 then
			SFX.play("SinkGone", base.Position)
			burst(10, base.Position)
			RELOC.warnAt = nil
			setState("under")
			RELOC.search() -- tìm lại vì player có thể đã đổi chỗ
		end
		lastPose = s
		return s
	end

	if RELOC.state == "under" then
		if not RELOC.warnAt and RELOC.t > 0.8 and not RELOC.searching then
			local spot = RELOC.found or RELOC.spot
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local look = root and V3(root.Position.X, spot.Y, root.Position.Z) or spot - Vector3.zAxis
			if (look - spot).Magnitude < 0.1 then look = spot - Vector3.zAxis end
			base, groundY = CFrame.lookAt(spot, look), spot.Y
			RELOC.warnAt = RELOC.t
			RELOC.ground(spot, 13, RELOC.RISE + 1.5)
			SFX.play("EmergeWarn", spot)
		end
		if RELOC.warnAt then
			quake = math.max(quake, 0.4)
			if RELOC.t > RELOC.warnAt + 0.8 then
				RELOC.hit, RELOC.roared = false, false
				setState("rise")
				burst(24, base.Position)
				SFX.play("FastRise", base.Position)
			end
		end
		local s = RELOC.pose(-DEPTH, 0.35, -0.5)
		for _, side in ipairs({"L", "R"}) do s.feet[side] -= V3(0, DEPTH, 0) end
		lastPose = s
		return s
	end

	-- trồi lên: tăng tốc mạnh, hãm ngắn, giật nhẹ khi tới nơi
	local u = math.clamp(RELOC.t / RELOC.RISE, 0, 1)
	local k, split = clamp01(0.03, 0.45, u), 0.7
	local rise = k < split and k * k / split or 1 - (1 - k) ^ 2 / (1 - split)
	local hitT = RELOC.RISE * 0.45
	local b = recoil(RELOC.t, hitT, 11, 4.5)
	local lift = -DEPTH * (1 - rise)
	local settle = q(0.55, 0.9, u)

	local s = RELOC.pose(lift - b * 1.4, 0.3 * (1 - settle) + b * 0.2,
		-0.5 * (1 - q(0.42, 0.6, u)) + 0.3 * b, 2 * math.sin(math.pi * k))
	for side, x in pairs({L = -1, R = 1}) do
		s.feet[side] += V3(0.3 * x * (1 - settle), lift, 0)
		local fling = math.max(b, 0)
		s.hands[side] += V3(x * fling * 3.5, b * 4, -fling * 2)
		s.open[side] = fling
	end

	if u < 0.45 then quake = math.max(quake, 0.6) end
	if u >= 0.45 and not RELOC.hit then
		RELOC.hit, quake = true, 1.2
		burst(16, base.Position)
		SFX.play("EmergeImpact", base.Position)
	end
	if u >= 0.55 and not RELOC.roared then
		RELOC.roared = true
		SFX.play("EmergeRoar")
	end

	if u >= 1 then
		RELOC.state, RELOC.ready = nil, now + 8
		nav.failSince, nav.waypoints, nav.goal, nav.moveDir, nav.mode = nil, nil, nil, nil, "path"
		crouch.k, crouch.target, walk, walking, cooldown = 0, 0, 0, false, 1.5
		fade = {from = s, t = 0} -- chuyển mượt sang idle
	end
	lastPose = s
	return s
end

-- mảnh halo văng ra theo quán tính
function RELOC.haloReact()
	if RELOC.state ~= "rise" then return end
	local spread = math.abs(recoil(RELOC.t, RELOC.RISE * 0.45, 9, 3.5))
	for _, e in ipairs(halo) do
		e.part.CFrame *= CFrame.new(spread * 1.1, 0, 0)
	end
end

---------------- DESPAWN (HẾT LIFETIME) ----------------
local DESPAWN = {
	LIFETIME = 60,  -- giây, tính từ lúc trồi lên xong
	TIME = 11,      -- thời gian chìm lần cuối
	LINGER = 3,     -- chờ đá vụn và hố đất tan
	DEPTH = 19,     -- độ sâu đủ để khuất hẳn (đơn vị rig)
	active = false, done = false, t = 0,
}

-- tốc độ đều, chỉ mượt ở đầu và cuối
function DESPAWN.steady(x)
	local a = 0.15
	if x < a then return x * x / (2 * a * (1 - a)) end
	if x > 1 - a then return 1 - (1 - x) ^ 2 / (2 * a * (1 - a)) end
	return (x - a / 2) / (1 - a)
end

function DESPAWN.start()
	if attack then endAttack() end -- hủy chiêu, thả player nếu đang giữ
	DESPAWN.active, DESPAWN.t = true, 0
	RELOC.state, fade = nil, nil
	walk, walking, quake = 0, false, 0
	nav.moveDir, nav.waypoints = nil, nil

	local f = mixPose(lastPose, lastPose, 0) -- chụp lại tư thế hiện tại
	DESPAWN.from = f
	-- nếu đang chìm dở thì tiếp tục từ độ sâu đó
	DESPAWN.d0 = math.max(0, 0.3 - math.min(f.feet.L.Y, f.feet.R.Y))
	DESPAWN.b0 = math.clamp((-f.y - DESPAWN.d0) / 3.5, 0, 1)

	RELOC.ground(base.Position, 11, DESPAWN.TIME + 0.5)
	SFX.play("SinkStart", base.Position)

	local amb = ember.part:FindFirstChild("Ambient")
	if amb then
		TweenService:Create(amb, TweenInfo.new(DESPAWN.TIME), {Volume = 0}):Play()
	end
	DESPAWN.glow = glow
end

function DESPAWN.pose(dt)
	DESPAWN.t += dt
	local u = math.clamp(DESPAWN.t / DESPAWN.TIME, 0, 1)
	local d0, f = DESPAWN.d0, DESPAWN.from

	local head = q(0, 0.3, u)
	local bend = lerp(DESPAWN.b0, 1, q(0.08, 0.38, u))
	local drop = DESPAWN.steady(clamp01(0.28, 1, u)) * math.max(DESPAWN.DEPTH - 3.5 - d0, 0)
	local y = -(d0 + 3.5 * bend + drop)

	local s = RELOC.pose(y, math.max(f.lean, 0.4), -0.55)
	for side, x in pairs({L = -1, R = 1}) do
		s.feet[side] -= V3(0, d0 + drop, 0)
		s.hands[side] = V3(2 * x, 11.5 + y, -4) -- tay từ từ thu về trước ngực
		s.curl[side] = {0.45, 0.55, 0.45}
	end
	s = mixPose(f, s, head) -- chuyển mượt từ tư thế đang có

	ember.part.Color = ember.part.Color:Lerp(CALM, math.min(dt, 1))
	glow = lerp(DESPAWN.glow, 0.75, q(0, 0.6, u)) + 0.08 * math.sin(DESPAWN.t * 4)

	if u > 0.28 and not DESPAWN.sound1 then
		DESPAWN.sound1 = true
		SFX.play("Sinking", base.Position)
	end
	if u > 0.62 and not DESPAWN.sound2 then
		DESPAWN.sound2 = true
		SFX.play("Sinking", base.Position)
	end

	lastPose = s
	return s
end

-- mờ dần ở cuối; đốm lửa tắt sau cùng
function DESPAWN.dissolve()
	local u = DESPAWN.t / DESPAWN.TIME
	local k, kEmber = q(0.8, 0.95, u), q(0.86, 1, u)
	for _, e in ipairs(rig) do
		local amount = e == ember and kEmber or k
		e.part.Transparency = lerp(base_transparency[e], 1, amount)
	end
end

function DESPAWN.finish()
	DESPAWN.done = true
	SFX.play("SinkGone", base.Position)
	model:Destroy()
	for _, d in ipairs(debris) do
		TweenService:Create(d.part, TweenInfo.new(DESPAWN.LINGER - 0.5), {Transparency = 1}):Play()
	end
end

---------------- CHẠY ----------------
local events = {{0.04, 14}, {0.16, 14}, {0.3, 24}, {0.62, 28}}
render(solve(climbState(0, 0)))
model.Parent, fx.Parent = workspace, workspace
SFX.play("Ambient", nil, true)
SFX.play("Rumble", ground)
local roared = false

local elapsed, nextEvent = 0, 1
local conn
conn = RunService.Heartbeat:Connect(function(dt)
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")

	-- model đã xóa do hết lifetime: chỉ chờ hiệu ứng tan hết
	if DESPAWN.done then
		DESPAWN.t += dt
		updateDebris(dt)
		if DESPAWN.t >= DESPAWN.TIME + DESPAWN.LINGER then
			conn:Disconnect()
			fx:Destroy()
		end
		return
	end

	if not model.Parent then
		endAttack()
		if hum then hum.CameraOffset = Vector3.zero end
		conn:Disconnect()
		fx:Destroy()
		return
	end

	elapsed += dt
	local p = math.clamp(elapsed / CLIMB_TIME, 0, 1)

	-- đang ở dưới đất hoặc đang trồi lên thì đợi trồi xong mới despawn
	local busy = RELOC.state == "under" or RELOC.state == "rise"
	if not DESPAWN.active and lastPose and not busy and elapsed >= CLIMB_TIME + DESPAWN.LIFETIME then
		DESPAWN.start()
	end

	local pose
	if DESPAWN.active then
		pose = DESPAWN.pose(dt)
	elseif p < 1 then
		pose = climbState(p, elapsed)
	else
		pose = RELOC.update(dt) or liveState(dt)
	end
	render(solve(pose), dt)

	if DESPAWN.active then
		DESPAWN.dissolve()
	else
		RELOC.haloReact()
	end

	if not roared and p >= 0.85 then
		roared = true
		SFX.play("Roar")
	end

	local d = 0.1 + 16 * S * smooth(0, 0.2, p)
	hole.Size = V3(0.05, d, d)

	local e = events[nextEvent]
	if e and p >= e[1] then
		nextEvent += 1
		burst(e[2])
		SFX.play("Emerge", ground)
		quake = 0.6
	end
	updateDebris(dt)

	if hum then
		quake = math.max(quake - dt * 0.6, 0)
		hum.CameraOffset = V3(R(-1, 1), R(-1, 1), 0) * quake * 0.4
	end

	if elapsed > CLIMB_TIME + 8 and hole.Parent then
		hole.Parent = nil
	end

	if DESPAWN.active and DESPAWN.t >= DESPAWN.TIME then
		DESPAWN.finish()
	end
end)
