--// THE WITNESS (client-side) | Bản đầy đủ mục 1-13
local RunService = game:GetService("RunService")

local env = (getgenv and getgenv()) or _G
if env.Witness then env.Witness.Destroy() end

--------------------------------------------------------------- CẤU HÌNH
local CFG = {
	EyeRadius = 3,
	Volume = 1, -- âm lượng tổng của hiệu ứng
	DetectRadius = 40, KeepDistance = 13, MoveSpeed = 6,
	ObserveDelay = 1.5, ContactTime = 2.5, ContactAngle = 14, ContactRange = 45,
	WarningTime = 1.5, Cooldown = 9,
	Effect = "damage", Damage = 30, BlindTime = 2, -- Effect: "damage" hoặc "blind"
	DistortRadius = 11, Lifetime = 100,
	GazeLock = { Windup = 0.9, Duration = 8, SearchTime = 4, Recover = 1, Cooldown = 12,
		StareEvery = 2.8, StareTime = 1, Volume = 0.8 },
	Stone = Color3.fromRGB(116, 113, 108), -- cùng bảng màu với The Fractured
	Teal = Color3.fromRGB(150, 222, 210),
	Sclera = Color3.fromRGB(214, 205, 192),
	Vein = Color3.fromRGB(132, 52, 52),
}
local R = CFG.EyeRadius
local rng = Random.new()

local model = Instance.new("Model")
model.Name = "TheWitness"
model.Parent = workspace

-- Mỗi nhóm lưu {part, offset} để các mục sau điều khiển độc lập.
-- Quy ước: mặt trước của mắt hướng -Z.
local rig = { eye = {}, gaze = {}, pupil = {}, ring = {}, orbit = {} }

local function newPart(class, size, color, material)
	local p = Instance.new(class)
	p.Size, p.Color, p.Material = size, color, material
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
	p.CastShadow = false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

local function add(group, part, offset)
	local item = { part = part, offset = offset }
	table.insert(rig[group], item)
	return item
end

local function ball(group, name, diameter, z, color, material)
	local p = newPart("Part", Vector3.one * diameter, color, material)
	p.Shape = Enum.PartType.Ball
	p.Name = name
	return add(group, p, CFrame.new(0, 0, z))
end

local function strip(group, a, b, width, color, material)
	local p = newPart("Part", Vector3.new(width, width, (b - a).Magnitude + width * 0.5), color, material)
	return add(group, p, CFrame.lookAt((a + b) / 2, b))
end

--------------------------------------------------------------- NHÃN CẦU
local s = R / 2.5 -- hệ số tỉ lệ
ball("eye", "Sclera", R * 2, 0, CFG.Sclera, Enum.Material.SmoothPlastic)

-- Các cầu lồng nhau chỉ ló phần chỏm, tạo mống mắt cong khít theo nhãn cầu
ball("gaze", "LimbalRing", 4.794 * s, -0.118 * s, Color3.fromRGB(38, 74, 72), Enum.Material.SmoothPlastic)
ball("gaze", "Iris", 4.178 * s, -0.471 * s, CFG.Teal, Enum.Material.SmoothPlastic)
ball("pupil", "Pupil", 2.84 * s, -1.17 * s, Color3.fromRGB(4, 6, 8), Enum.Material.SmoothPlastic)

-- Sợi mống mắt
local function irisPoint(angle, rho)
	local z = -(0.471 * s + math.sqrt((2.089 * s) ^ 2 - rho ^ 2)) - 0.008
	return Vector3.new(math.cos(angle) * rho, math.sin(angle) * rho, z)
end
for i = 1, 36 do
	local a = i / 36 * math.pi * 2 + rng:NextNumber(-0.05, 0.05)
	local r1, r3 = rng:NextNumber(0.5, 0.65) * s, rng:NextNumber(0.88, 1.06) * s
	local r2 = (r1 + r3) / 2
	local color = i % 3 == 0 and Color3.fromRGB(205, 245, 232) or Color3.fromRGB(74, 142, 136)
	local mid = irisPoint(a + rng:NextNumber(-0.04, 0.04), r2)
	strip("gaze", irisPoint(a, r1), mid, 0.025 * s, color, Enum.Material.SmoothPlastic)
	strip("gaze", mid, irisPoint(a, r3), 0.018 * s, color, Enum.Material.SmoothPlastic)
end

-- Phản quang giác mạc
local glint = newPart("Part", Vector3.one * 0.17 * s, Color3.new(1, 1, 1), Enum.Material.Neon)
glint.Shape = Enum.PartType.Ball
add("eye", glint, CFrame.new(-0.42 * s, 0.45 * s, -2.56 * s))

-- Mạch máu: đi ngoằn ngoèo trên bề mặt, từ rìa vào gần mống mắt, có rẽ nhánh
local function surface(theta, phi)
	return Vector3.new(math.sin(theta) * math.cos(phi), math.sin(theta) * math.sin(phi), -math.cos(theta)) * (R + 0.005)
end
local function vein(theta, phi, width, steps, canBranch)
	for _ = 1, steps do
		local nt = theta - rng:NextNumber(0.07, 0.13)
		local np = phi + rng:NextNumber(-0.14, 0.14)
		if nt < 0.55 then break end
		strip("eye", surface(theta, phi), surface(nt, np), width, CFG.Vein, Enum.Material.SmoothPlastic)
		if canBranch and rng:NextNumber() < 0.25 then
			vein(nt, np + rng:NextNumber(-0.25, 0.25), width * 0.6, 3, false)
		end
		theta, phi, width = nt, np, width * 0.88
	end
end
for i = 1, 11 do
	vein(rng:NextNumber(1.3, 1.6), i / 11 * math.pi * 2 + rng:NextNumber(-0.2, 0.2), 0.045 * s, 7, true)
end

--------------------------------------------------------------- VÒNG ĐÁ VỠ
local function leak(parent, rate)
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(CFG.Teal)
	e.LightEmission = 0.8
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.8, 1.6)
	e.Speed = NumberRange.new(0.2, 0.7)
	e.SpreadAngle = Vector2.new(40, 40)
	e.Rate = rate
	e.Parent = parent
end

local function stone(size)
	return newPart(rng:NextNumber() < 0.35 and "WedgePart" or "Part", size, CFG.Stone, Enum.Material.Slate)
end

local function addCrack(group, host, hostOffset)
	local size = host.Size
	local c = newPart("Part", Vector3.new(0.06, size.Y * 0.75, 0.06), CFG.Teal, Enum.Material.Neon)
	add(group, c, hostOffset * CFrame.new(0, 0, -size.Z / 2 - 0.02) * CFrame.Angles(0, 0, rng:NextNumber(-0.8, 0.8)))
	leak(c, 3)
end

-- Cung vỡ: chừa khoảng hở lớn ở góc trên phải và vài mảnh khuyết
local index = 0
for deg = 80, 370, 17 do
	index += 1
	if deg ~= 199 and deg ~= 318 then
		local a = math.rad(deg)
		local part = stone(Vector3.new(rng:NextNumber(0.6, 0.95), rng:NextNumber(0.95, 1.3), rng:NextNumber(0.5, 0.8)) * s)
		local radius = (4.1 + rng:NextNumber(-0.2, 0.2)) * s
		local offset = CFrame.new(math.cos(a) * radius, math.sin(a) * radius, rng:NextNumber(0.4, 0.9) * s)
			* CFrame.Angles(rng:NextNumber(-0.15, 0.15), rng:NextNumber(-0.2, 0.2), a + rng:NextNumber(-0.15, 0.15))
		add("ring", part, offset)
		if index % 3 == 1 then addCrack("ring", part, offset) end
	end
end

--------------------------------------------------------------- MẢNH BAY QUANH
for i = 1, 10 do
	local part = stone(Vector3.new(rng:NextNumber(0.25, 0.6), rng:NextNumber(0.25, 0.7), rng:NextNumber(0.2, 0.5)) * s)
	local item = add("orbit", part, CFrame.identity)
	item.radius = rng:NextNumber(3.3, 5.6) * s
	item.angle = i / 10 * math.pi * 2
	item.speed = rng:NextNumber(0.12, 0.4) * (i % 2 == 0 and 1 or -1)
	item.tilt = CFrame.Angles(rng:NextNumber(-0.7, 0.7), 0, rng:NextNumber(-0.5, 0.5))
	item.spin = rng:NextUnitVector() * rng:NextNumber(0.3, 1.2)
end

local light = Instance.new("PointLight")
light.Color, light.Range, light.Brightness = CFG.Teal, 14, 1.2
light.Parent = rig.gaze[2].part

--------------------------------------------------------------- MÍ MẮT (mục 5)
-- Khi mở, mí nằm khuất trong/sau nhãn cầu; khi nhắm, mí trượt ra phủ mặt trước
local lids = {}
for _, sign in ipairs({ 1, -1 }) do
	for row = 0, 5 do
		local e = math.rad(7.5 + row * 15)
		for col = -5, 5 do
			local az = math.rad(col * 18)
			local dir = Vector3.new(math.cos(e) * math.sin(az), sign * math.sin(e), -math.cos(e) * math.cos(az))
			local w = math.max(0.12, R * 1.09 * math.rad(18) * math.cos(e) * 1.2)
			local p = newPart("Part", Vector3.new(w, R * 1.09 * math.rad(15) * 1.2, 0.05),
				Color3.fromRGB(96, 90, 86), Enum.Material.Slate)
			p.Transparency = 1
			table.insert(lids, { part = p, dir = dir, sign = sign })
		end
	end
end

--------------------------------------------------------------- PHÒNG (mục 2)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local latest = ReplicatedStorage:WaitForChild("GameData"):WaitForChild("LatestRoom")
local rooms = workspace:WaitForChild("CurrentRooms")

local function abort(msg)
	warn("[Witness] " .. msg)
	model:Destroy()
end

local room, roomNumber
for _ = 1, 50 do
	roomNumber = latest.Value
	room = rooms:FindFirstChild(tostring(roomNumber))
	if room then break end
	task.wait(0.1)
end
if not room then return abort("Không tìm thấy phòng hiện tại") end
local roomParts = room:FindFirstChild("Parts") -- có thể không tồn tại
local boxCF, boxSize = room:GetBoundingBox()

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
rayParams.FilterDescendantsInstances = { room }
rayParams.RespectCanCollide = true
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include
overlap.FilterDescendantsInstances = { room }

local function alive(plr)
	local c = plr and plr.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if h and r and h.Health > 0 then return r, h end
end

local function inRoom(p, margin)
	local l = boxCF:PointToObjectSpace(p)
	local h = boxSize / 2
	return math.abs(l.X) < h.X - margin and math.abs(l.Y) < h.Y and math.abs(l.Z) < h.Z - margin
end

local function sees(from, to)
	return not workspace:Raycast(from, to - from, rayParams)
end

local myStart = alive(player)
if not myStart then return abort("Nhân vật chưa sẵn sàng") end

local refs = { boxCF.Position }
if inRoom(myStart.Position, 0) then table.insert(refs, myStart.Position) end
if roomParts then
	for _, d in ipairs(roomParts:GetDescendants()) do
		if #refs >= 12 then break end
		if d:IsA("BasePart") and d.Size.X > 8 and d.Size.Z > 8 and d.Size.Y < 2 then
			table.insert(refs, d.Position + Vector3.new(0, 4, 0))
		end
	end
end

local function findPoint(minPlayer)
	for _ = 1, 150 do
		local me = alive(player)
		if not me then return end
		local top = (boxCF * CFrame.new(rng:NextNumber(-0.45, 0.45) * boxSize.X, 0, rng:NextNumber(-0.45, 0.45) * boxSize.Z)).Position
		top = Vector3.new(top.X, me.Position.Y + 4, top.Z)
		local floor = workspace:Raycast(top, Vector3.new(0, -30, 0), rayParams)
		if floor and floor.Normal.Y > 0.8 and math.abs(floor.Position.Y - (me.Position.Y - 3)) < 6 then
			local p = floor.Position + Vector3.new(0, rng:NextNumber(5, 6.5), 0)
			if inRoom(p, 3.5) and (p - me.Position).Magnitude > minPlayer then
				local blocked = false
				for _, hit in ipairs(workspace:GetPartBoundsInBox(CFrame.new(p), Vector3.new(6, 6, 6), overlap)) do
					if hit.CanCollide then blocked = true break end
				end
				if not blocked then
					for _, ref in ipairs(refs) do
						if sees(ref, p) then return p end
					end
				end
			end
		end
	end
end

--------------------------------------------------------------- GIAO DIỆN CẢNH BÁO
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.IgnoreGuiInset = "WitnessWarning", false, true
gui.Parent = player:WaitForChild("PlayerGui")
local veil = Instance.new("Frame")
veil.Size, veil.BorderSizePixel, veil.BackgroundTransparency = UDim2.fromScale(1, 1), 0, 1
veil.BackgroundColor3, veil.Active = CFG.Teal, false
veil.Parent = gui
local label = Instance.new("TextLabel")
label.Size, label.Position = UDim2.fromScale(1, 0.08), UDim2.fromScale(0, 0.18)
label.BackgroundTransparency, label.TextScaled, label.Font = 1, true, Enum.Font.Antique
label.TextColor3, label.TextStrokeTransparency, label.Visible = CFG.Teal, 0.3, false
label.Text = "Don't look at it"
label.Parent = gui

local shell = newPart("Part", Vector3.one * R * 2.4, CFG.Teal, Enum.Material.ForceField)
shell.Shape, shell.Transparency = Enum.PartType.Ball, 1

local emitters = {}
for _, d in ipairs(model:GetDescendants()) do
	if d:IsA("ParticleEmitter") then
		d.Enabled = false
		table.insert(emitters, d)
	end
end
for _, group in pairs(rig) do
	for _, item in ipairs(group) do
		item.part.Transparency = 1
		item.color = item.part.Color
		item.dir = rng:NextUnitVector()
		item.delay = rng:NextNumber(0, 1)
	end
end

--------------------------------------------------------------- TRẠNG THÁI (mục 3)
local spawnPoint = findPoint(14) or findPoint(8)
if not spawnPoint then
	gui:Destroy()
	return abort("Phòng không đủ chỗ trống")
end

local Witness = { Config = CFG, Model = model, Rig = rig }
local lock = { phase = nil, start = 0, began = 0, nextAt = 0, blend = 0, lastSeen = Vector3.zero, stareAt = 0, stareEnd = 0 }
local state, stateStart, born = "fragments", os.clock(), os.clock()
local position, velocity = spawnPoint, Vector3.zero
local facing = CFrame.lookAt(spawnPoint, Vector3.new(myStart.Position.X, spawnPoint.Y, myStart.Position.Z)).Rotation
local gaze, gazeGoal, pupil = Vector2.zero, Vector2.zero, 0.5
local nextLook, nextDart, micro = 0, 0, Vector2.zero
local blinkStart, nextBlink = -10, os.clock() + 7
local target, targetSince, nextSearch = nil, 0, 0
local driftGoal, nextDrift = nil, os.clock() + 9
local charge, nextAttack, freezeEnd, nextFreeze, blindUntil = 0, 0, 0, 0, 0
local connection

--------------------------------------------------------------- ÂM THANH
-- Âm có sẵn trong Roblox; có thể thay bằng "rbxassetid://ID"
local sfx = {
	stone = "rbxassetid://133325104274958",
	ping = "rbxassetid://993959716",
	whoosh = "rbxassetid://138269694368715",
	wind = "rbxassetid://93035214379043",
	click = "rbxassetid://100596550652255",
	nextBeat = 0, nextCreak = 0, nextGlitch = 0, lastBlink = -10,
}

function sfx.new(name, volume, pitch, looped)
	local snd = Instance.new("Sound")
	snd.SoundId, snd.Volume, snd.PlaybackSpeed, snd.Looped = sfx[name], volume * CFG.Volume, pitch, looped
	snd.RollOffMinDistance, snd.RollOffMaxDistance = 8, 75
	snd.Parent = rig.eye[1].part
	return snd
end

function sfx.play(name, volume, pitch)
	local snd = sfx.new(name, volume, pitch * rng:NextNumber(0.93, 1.07), false)
	snd:Play()
	game:GetService("Debris"):AddItem(snd, 6)
end

sfx.states = {
	reveal = { { "ping", 0.5, 0.18 }, { "whoosh", 0.3, 0.3 } },
	assemble = { { "stone", 1, 0.35 } },
	iris = { { "ping", 0.6, 0.45 } },
	stabilize = { { "stone", 0.8, 0.25 } },
	warning = { { "ping", 1, 0.6 }, { "whoosh", 0.6, 0.25 } },
	recover = { { "ping", 0.4, 0.25 } },
	despawn = { { "ping", 0.8, 0.14 }, { "stone", 0.8, 0.22 }, { "whoosh", 0.4, 0.3 } },
}

sfx.hum = sfx.new("wind", 0, 0.2, true) -- tiếng ù nền
sfx.air = sfx.new("wind", 0, 0.6, true) -- tiếng gió khi trôi
sfx.hum:Play()
sfx.air:Play()

function sfx.update(now, alpha, tense, near, speed, blinkStart)
	sfx.hum.Volume = (0.2 + tense * 0.4 + near * 0.3) * alpha * CFG.Volume
	sfx.hum.PlaybackSpeed = 0.2 + tense * 0.2
	sfx.air.Volume = math.clamp(speed / CFG.MoveSpeed, 0, 1) * 0.35 * alpha * CFG.Volume
	if blinkStart ~= sfx.lastBlink then
		sfx.lastBlink = blinkStart
		sfx.play("click", 0.25, 0.35)
	end
	if alpha < 0.3 then return end
	if tense > 0.05 and now > sfx.nextBeat then -- nhịp tim nhanh dần khi bạn nhìn vào nó
		sfx.nextBeat = now + 0.9 - tense * 0.65
		sfx.play("stone", 0.3 + tense * 0.7, 0.2)
	end
	if near > 0.3 and now > sfx.nextGlitch then
		sfx.nextGlitch = now + rng:NextNumber(0.3, 1.1)
		sfx.play("ping", 0.25 * near, rng:NextNumber(0.15, 0.9))
	end
	if now > sfx.nextCreak then
		sfx.nextCreak = now + rng:NextNumber(2, 5)
		sfx.play("stone", 0.2, rng:NextNumber(0.5, 1.3))
	end
end

local function setState(n)
	state, stateStart = n, os.clock()
	for _, e in ipairs(sfx.states[n] or {}) do
		sfx.play(e[1], e[2], e[3])
	end
end

sfx.play("stone", 0.7, 0.6) -- mảnh đá đầu tiên xuất hiện

function Witness.Destroy()
	if connection then connection:Disconnect() connection = nil end
	model:Destroy()
	gui:Destroy()
	env.Witness = nil
end
function Witness.Despawn()
	if state ~= "despawn" then
		target, label.Visible, veil.BackgroundTransparency = nil, false, 1
		lock.phase = nil
		setState("despawn")
	end
end
env.Witness = Witness

local function smooth(x)
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Trạng thái GAZE LOCK: nil -> windup -> locked <-> search -> recover -> hồi chiêu

--------------------------------------------------------------- MỤC 6: PHÁT HIỆN
local function valid(plr)
	local r = alive(plr)
	if r and inRoom(r.Position, 0) and (r.Position - position).Magnitude < CFG.DetectRadius
		and sees(position, r.Position) then
		return r
	end
end

local function updateTarget(now)
	if lock.phase or now < nextSearch then return end
	nextSearch = now + 0.25
	local current = valid(target)
	local best, bestD = nil, math.huge
	for _, plr in ipairs(Players:GetPlayers()) do
		local r = valid(plr)
		if r and (r.Position - position).Magnitude < bestD then
			best, bestD = plr, (r.Position - position).Magnitude
		end
	end
	-- giữ mục tiêu cũ, chỉ đổi khi người khác gần hơn hẳn
	if current and not (best ~= target and now - targetSince > 3 and bestD < (current.Position - position).Magnitude * 0.6) then
		return
	end
	if best ~= target then target, targetSince, charge = best, now, 0 end
end

--------------------------------------------------------------- KHẢ NĂNG 1: GAZE LOCK
function lock.sound(id, pitch, volume)
	local snd = Instance.new("Sound")
	snd.SoundId, snd.PlaybackSpeed = "rbxasset://sounds/" .. id, pitch
	snd.Volume = (volume or 1) * CFG.GazeLock.Volume
	snd.RollOffMaxDistance = 70
	snd.Parent = rig.eye[1].part
	snd:Play()
	game:GetService("Debris"):AddItem(snd, 6)
end

function lock.set(phase, now)
	lock.phase, lock.start = phase, now
	if phase == "windup" then
		lock.sound("electronicpingshort.wav", 0.3)
	elseif phase == "locked" then
		lock.sound("action_jump_land.mp3", 0.35)
	elseif phase == "search" then
		lock.sound("electronicpingshort.wav", 0.18, 0.6)
	elseif phase == "recover" then
		lock.sound("electronicpingshort.wav", 0.45, 0.4)
	end
end

local function updateLock(now, dt)
	local cfg = CFG.GazeLock
	local phase, t = lock.phase, now - lock.start
	if not phase then
		if state == "observe" and target and charge <= 0 and now > lock.nextAt
			and now - targetSince > CFG.ObserveDelay and valid(target) then
			lock.began, lock.lastSeen = now, valid(target).Position
			lock.set("windup", now)
		end
	else
		local seen = valid(target)
		if seen then lock.lastSeen = seen.Position end
		-- ngắt: Eye Contact được ưu tiên, hoặc mục tiêu chết / rời game
		if phase ~= "recover" and (state ~= "observe" or not alive(target)) then
			lock.set("recover", now)
		elseif phase == "windup" and t > cfg.Windup then
			lock.stareAt = now + cfg.StareEvery
			lock.set(seen and "locked" or "search", now)
		elseif phase == "locked" then
			if now - lock.began > cfg.Duration then
				lock.set("recover", now)
			elseif not seen then
				lock.stareEnd = 0
				lock.set("search", now)
			elseif now > lock.stareAt then
				lock.stareEnd = now + cfg.StareTime
				lock.stareAt = lock.stareEnd + cfg.StareEvery * rng:NextNumber(0.7, 1.4)
				lock.sound("action_jump_land.mp3", 0.25, 0.5)
			end
		elseif phase == "search" then
			if seen then
				lock.began = now
				lock.set("locked", now)
			elseif t > cfg.SearchTime then
				lock.set("recover", now)
			end
		elseif phase == "recover" and t > cfg.Recover then
			lock.phase, lock.nextAt, targetSince = nil, now + cfg.Cooldown, now
		end
	end
	local want = (lock.phase == "windup" or lock.phase == "locked") and 1 or lock.phase == "search" and 0.35 or 0
	lock.blend += (want - lock.blend) * (1 - math.exp(-3 * dt))
end

--------------------------------------------------------------- MỤC 7 + 10: DI CHUYỂN
local function move(dt, now, targetRoot)
	local goal
	if targetRoot then
		local away = (position - targetRoot.Position) * Vector3.new(1, 0, 1)
		local d = away.Magnitude
		if d > 0.1 and (d < CFG.KeepDistance - 3 or d > CFG.KeepDistance + 5) then
			goal = targetRoot.Position + away.Unit * CFG.KeepDistance
			goal = Vector3.new(goal.X, spawnPoint.Y, goal.Z)
		end
	end
	if now > nextDrift then
		nextDrift = now + rng:NextNumber(7, 13)
		local p = findPoint(8)
		driftGoal = p and sees(position, p) and p or nil
	end
	goal = driftGoal or goal
	local desired = Vector3.zero
	if goal then
		local to = goal - position
		if to.Magnitude < 1 then
			driftGoal = nil
		else
			local dir = to.Unit
			-- nếu bị chắn, thử các hướng lệch để lách
			for _, a in ipairs({ 0, 45, -45, 90, -90 }) do
				local try = CFrame.Angles(0, math.rad(a), 0):VectorToWorldSpace(dir)
				if not workspace:Spherecast(position, 2, try * 3, rayParams) and inRoom(position + try * 3, 2) then
					desired = try * math.min(CFG.MoveSpeed, to.Magnitude)
					break
				end
			end
		end
	end
	velocity = velocity:Lerp(desired, 1 - math.exp(-1.6 * dt))
	local step = velocity * dt
	if step.Magnitude > 0.001 then
		if workspace:Spherecast(position, 1.8, step + step.Unit * 0.4, rayParams) or not inRoom(position + step, 2) then
			velocity, driftGoal = Vector3.zero, nil
		else
			position += step
		end
	end
end

--------------------------------------------------------------- MỤC 8: EYE CONTACT
local function hasContact()
	if not alive(player) then return false end
	local from = camera.CFrame.Position
	local to = position - from
	if to.Magnitude > CFG.ContactRange or to.Magnitude < 0.1 then return false end
	local _, onScreen = camera:WorldToViewportPoint(position)
	return onScreen and camera.CFrame.LookVector:Dot(to.Unit) > math.cos(math.rad(CFG.ContactAngle))
		and sees(from, position)
end

local function strike(now)
	local _, hum = alive(player)
	if not hum then return end
	sfx.play("whoosh", 1.3, 0.5)
	sfx.play("stone", 1.5, 0.3)
	if CFG.Effect == "blind" then
		blindUntil = now + CFG.BlindTime
	else
		hum:TakeDamage(CFG.Damage) -- chỉ gọi một lần mỗi đợt
	end
end

-- Để thử nhanh: (getgenv and getgenv() or _G).Witness.GazeLock()
function Witness.GazeLock()
	lock.nextAt, targetSince = 0, 0
end

--------------------------------------------------------------- VÒNG LẶP
local function update(dt)
	dt = math.min(dt, 0.05)
	local now = os.clock()
	local t = now - stateStart
	local myRoot = alive(player)
	local spawning = state == "fragments" or state == "reveal" or state == "assemble" or state == "iris" or state == "stabilize"

	if state ~= "despawn" then
		local changed = latest.Value ~= roomNumber or room.Parent ~= rooms
		if changed and spawning then return Witness.Destroy() end
		if changed or not myRoot or now - born > CFG.Lifetime then Witness.Despawn() t = 0 end
	end

	-- chuỗi xuất hiện
	if state == "fragments" and t > 2.5 then setState("reveal")
	elseif state == "reveal" and t > 2 then setState("assemble")
	elseif state == "assemble" and t > 2.5 then setState("iris")
	elseif state == "iris" and t > 1.5 then setState("stabilize")
	elseif state == "stabilize" and t > 1.2 then setState("observe")
	elseif state == "warning" and t > CFG.WarningTime then
		if hasContact() then strike(now) end
		charge, nextAttack = 0, now + CFG.Cooldown
		setState("recover")
	elseif state == "recover" and t > 1.2 then setState("observe")
	end
	t = now - stateStart

	local active = state == "observe" or state == "warning" or state == "recover"
	if active then updateTarget(now) end
	if active then updateLock(now, dt) end
	local targetRoot = active and target and alive(target)
	if lock.phase == "search" then targetRoot = nil end -- không nhìn xuyên tường

	if state == "observe" then
		if lock.phase == "windup" or lock.phase == "search" or now < lock.stareEnd then
			velocity = velocity:Lerp(Vector3.zero, 1 - math.exp(-5 * dt)) -- đứng lại nhìn chằm chằm
		else
			move(dt, now, targetRoot)
		end
		local contact = target == player and now - targetSince > CFG.ObserveDelay and now > nextAttack and hasContact()
		charge = contact and charge + dt or math.max(0, charge - dt * 2)
		if charge >= CFG.ContactTime then setState("warning") t = 0 end
	else
		velocity = velocity:Lerp(Vector3.zero, 1 - math.exp(-5 * dt))
	end

	-- MỤC 9: biến dạng khi lại gần
	local k = 0
	if active and myRoot then
		k = math.clamp((CFG.DistortRadius - (myRoot.Position - position).Magnitude) / CFG.DistortRadius * 2, 0, 1)
	end
	if k > 0.3 and now > nextFreeze then
		freezeEnd, nextFreeze = now + rng:NextNumber(0.3, 0.7), now + rng:NextNumber(2.5, 5)
	end
	local frozen = now < freezeEnd

	-- MỤC 4-5: hướng nhìn (thân xoay chậm, mống mắt xoay nhanh)
	if targetRoot then
		local look = targetRoot.Position + Vector3.new(0, 1.5, 0) - position
		if look.Magnitude > 0.1 and not frozen then
			facing = facing:Lerp(CFrame.lookAt(Vector3.zero, look), 1 - math.exp(-(1.5 + lock.blend * 2.5) * dt))
			local l = facing:VectorToObjectSpace(look.Unit)
			gazeGoal = Vector2.new(math.atan2(-l.X, -l.Z), math.asin(math.clamp(l.Y, -1, 1)))
		end
	else
		if now > nextLook then
			nextLook = now + rng:NextNumber(1.2, 3.8)
			gazeGoal = Vector2.new(rng:NextNumber(-0.55, 0.55), rng:NextNumber(-0.35, 0.35))
		end
		if state == "despawn" then gazeGoal = Vector2.zero end
	end
	if now > nextDart then
		nextDart = now + rng:NextNumber(0.15, targetRoot and 2.5 or 1.4)
		local amp = (targetRoot and 0.025 or 0.11) + k * 0.2
		micro = Vector2.new(rng:NextNumber(-amp, amp), rng:NextNumber(-amp, amp))
	end
	if lock.phase == "locked" then
		micro = micro:Lerp(Vector2.zero, math.min(1, 10 * dt))
	elseif lock.phase == "search" then
		-- quét chậm quanh vị trí nhìn thấy lần cuối, biên độ rộng dần
		local look = lock.lastSeen - position
		if look.Magnitude > 0.1 then
			facing = facing:Lerp(CFrame.lookAt(Vector3.zero, look), 1 - math.exp(-0.7 * dt))
			local l = facing:VectorToObjectSpace(look.Unit)
			local age = now - lock.start
			local grow = math.min(1, age / 2)
			gazeGoal = Vector2.new(math.atan2(-l.X, -l.Z) + math.sin(age * 1.8) * 0.55 * grow,
				math.asin(math.clamp(l.Y, -1, 1)) + math.sin(age * 2.9) * 0.18 * grow)
		end
	end
	if not frozen then
		local want = gazeGoal + micro
		want = Vector2.new(math.clamp(want.X, -0.6, 0.6), math.clamp(want.Y, -0.5, 0.5))
		gaze = gaze:Lerp(want, 1 - math.exp(-(lock.phase == "search" and 3.5 or 9 + k * 12) * dt))
	end

	local warn01 = state == "warning" and smooth(t / CFG.WarningTime) or 0
	local tense = math.max(warn01, math.clamp(charge / CFG.ContactTime, 0, 1) * 0.5)
	local pupilGoal = 0.5 + math.sin(now * 0.7) * 0.05 + math.sin(now * 2.3) * 0.02 + k * math.sin(now * 13) * 0.08
	pupilGoal = pupilGoal * (1 - tense) + 0.25 * tense
	pupilGoal += (0.33 - pupilGoal) * lock.blend * (1 - tense)
	pupil += (pupilGoal - pupil) * math.min(1, 6 * dt)

	-- chớp mắt chậm, không chớp khi đang tấn công
	if state == "observe" and charge <= 0 and not lock.phase and now > nextBlink then
		blinkStart, nextBlink = now, now + rng:NextNumber(5, 11)
	end
	local b = (now - blinkStart) / 0.55
	local blink = (b > 0 and b < 1) and smooth(math.sin(b * math.pi) * 1.15) or 0

	-- độ hiện hình từng phần
	local orbitA, eyeA, ringA, irisA, dark, spread = 1, 1, 1, 1, 0, 0
	if state == "fragments" then orbitA, eyeA, ringA, irisA = smooth(t), 0, 0, 0
	elseif state == "reveal" then eyeA, ringA, irisA = smooth(t / 2), 0, 0
	elseif state == "assemble" then ringA, irisA = smooth(t / 2.2), 0
	elseif state == "iris" then irisA = smooth(t / 1.5)
	elseif state == "despawn" then
		spread = smooth(t / 3.5)
		orbitA, ringA = 1 - smooth(t / 3.2), 1 - smooth((t - 0.5) / 3)
		dark, eyeA = smooth((t - 1) / 2), 1 - smooth((t - 2) / 2)
		irisA = 1 - smooth((t - 3.8) / 1.2)
	end

	-- dựng khung hình
	local bob = Vector3.new(math.noise(now * 0.4, 0) * 0.3, math.sin(now * 1.1) * 0.25 + math.noise(now * 0.9, 5) * 0.3, 0)
	local center = position + bob
	if not inRoom(center, 1) then center = position end
	local lv = facing:VectorToObjectSpace(velocity)
	local pivot = CFrame.new(center) * facing
		* CFrame.Angles(math.sin(now * 0.63) * 0.06 - lv.Z * -0.02, 0, -lv.X * 0.025 + math.noise(now * 0.5, 9) * 0.06)
	local gazeCF = pivot * CFrame.Angles(0, gaze.X, 0) * CFrame.Angles(gaze.Y, 0, 0)

	for _, item in ipairs(rig.eye) do
		item.part.CFrame = pivot * item.offset
		item.part.Color = item.color:Lerp(Color3.new(0, 0, 0), dark)
		item.part.Transparency = 1 - eyeA
	end
	for _, item in ipairs(rig.gaze) do
		item.part.CFrame = gazeCF * item.offset
		item.part.Transparency = 1 - irisA
	end
	-- đồng tử co giãn: tính lại chỏm cầu nằm trên mống mắt
	local u = R / 2.5
	local zr = 0.471 + math.sqrt(2.089 ^ 2 - pupil ^ 2)
	local d = (2.59 ^ 2 - zr ^ 2 - pupil ^ 2) / (2 * (2.59 - zr))
	local pp = rig.pupil[1].part
	pp.Size = Vector3.one * (2.59 - d) * 2 * u
	pp.CFrame = gazeCF * CFrame.new(0, 0, -d * u)
	pp.Transparency = 1 - irisA

	local iris = rig.gaze[2].part
	iris.Material = tense > 0.3 and Enum.Material.Neon or Enum.Material.SmoothPlastic
	iris.Color = CFG.Teal:Lerp(Color3.fromRGB(215, 255, 245), tense)
	light.Brightness = (1.2 + k * 1.5 + tense * 3 + lock.blend * 1.2) * irisA

	local shake = warn01 * 0.12 + k * 0.035
	local lag = -velocity * 0.18
	for i, item in ipairs(rig.ring) do
		local drift = Vector3.new(math.sin(now * 0.8 + i), math.cos(now * 0.6 + i * 2), 0) * 0.07
		local fly = item.dir * (spread * 5 + (1 - ringA) * (state == "despawn" and 0 or 4))
		local cf = pivot * item.offset
		item.part.CFrame = cf + (drift + fly + lag * 0.4 + rng:NextUnitVector() * shake)
		item.part.Transparency = 1 - ringA
	end
	for i, item in ipairs(rig.orbit) do
		item.angle += item.speed * dt * (1 + k * 3 + (state == "fragments" and 4 or 0))
		local radius = item.radius * (1 + spread + math.sin(now * 0.5 + i) * 0.08)
		-- khi khóa nhìn, quỹ đạo dần xoay về mặt phẳng hướng tới mục tiêu
		local cf = pivot * item.tilt:Lerp(CFrame.identity, lock.blend) * CFrame.new(math.cos(item.angle) * radius, math.sin(item.angle) * radius, 0.4)
		local p = cf.Position + lag + item.dir * spread * 3 + rng:NextUnitVector() * shake
		-- mảnh bị tường chắn thì ép lại phía trong
		local hit = workspace:Raycast(center, p - center, rayParams)
		if hit then p = hit.Position + hit.Normal * 0.3 end
		local spin = CFrame.Angles(item.spin.X * now, item.spin.Y * now, item.spin.Z * now)
		if (lock.lastSeen - p).Magnitude > 0.1 then
			spin = spin:Lerp(CFrame.lookAt(p, lock.lastSeen).Rotation, lock.blend)
		end
		item.part.CFrame = CFrame.new(p) * spin
		item.part.Transparency = 1 - orbitA
	end

	local lidR = R * (0.95 + 0.15 * math.min(1, blink * 4))
	for _, lid in ipairs(lids) do
		local rot = CFrame.Angles(lid.sign * math.rad(100) * (1 - blink), 0, 0)
		local dir = rot:VectorToWorldSpace(lid.dir)
		lid.part.CFrame = pivot * CFrame.lookAt(dir * lidR, dir * lidR * 2, rot.UpVector)
		lid.part.Transparency = (blink > 0.02 and eyeA > 0.9) and 0 or 1
	end

	shell.CFrame = pivot
	shell.Size = Vector3.one * R * (2.4 + k * (0.3 + math.sin(now * 9) * 0.15))
	shell.Transparency = 1 - k * 0.6 * eyeA
	for _, e in ipairs(emitters) do
		e.Enabled = ringA > 0.9 and state ~= "despawn"
		e.Rate = 3 + k * 9 + tense * 12
	end

	label.Visible = state == "warning" and target == player
	if now < blindUntil and state ~= "despawn" then
		veil.BackgroundColor3, veil.BackgroundTransparency = Color3.new(0, 0, 0), 0.05
	else
		veil.BackgroundColor3 = CFG.Teal
		veil.BackgroundTransparency = label.Visible and 0.92 - warn01 * 0.15 or 1
	end

	sfx.update(now, eyeA, tense, k, velocity.Magnitude, blinkStart)

	if state == "despawn" and t > 5.2 then Witness.Destroy() end
end

connection = RunService.Heartbeat:Connect(function(dt)
	local ok, err = pcall(update, dt)
	if not ok then
		warn("[Witness] " .. tostring(err))
		Witness.Destroy()
	end
end)
