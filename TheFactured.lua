--// THE FRACTURED (client-side). Chỉ máy bạn nhìn thấy và chịu ảnh hưởng.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")

local CFG = {
	DetectRadius = 35, Accel = 6, StartSpeed = 4, MaxSpeed = 13,
	Damage = 30, AttackRange = 24, AttackCooldown = 8,
	ProjectileSpeed = 55, HitRadius = 2.6,
	DisassembleEvery = 25, DisassembleTime = 4,
	ScatterTime = 2.5, HoverHeight = 1.2, Lifetime = 90,
	Stone = Color3.fromRGB(116, 113, 108), Teal = Color3.fromRGB(150, 222, 210),
}

local env = (getgenv and getgenv()) or _G
if env.Fractured then env.Fractured.Destroy() end

local player = Players.LocalPlayer
local rng = Random.new()
local latest = ReplicatedStorage:WaitForChild("GameData"):WaitForChild("LatestRoom")
local rooms = workspace:WaitForChild("CurrentRooms")

local roomNumber = latest.Value
local room
for _ = 1, 50 do
	room = rooms:FindFirstChild(tostring(latest.Value))
	roomNumber = latest.Value
	if room then break end
	task.wait(0.1)
end
if not room then warn("[Fractured] Không tìm thấy phòng hiện tại") return end
local parts = room:FindFirstChild("Parts") -- có thể không có

--------------------------------------------------------------- KIỂM TRA KHÔNG GIAN
local boxCF, boxSize = room:GetBoundingBox()
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
rayParams.FilterDescendantsInstances = {room}
rayParams.RespectCanCollide = true
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include
overlap.FilterDescendantsInstances = {room}

local function inRoom(p, margin)
	local l = boxCF:PointToObjectSpace(p)
	local h = boxSize / 2
	return math.abs(l.X) < h.X - margin and math.abs(l.Z) < h.Z - margin and math.abs(l.Y) < h.Y
end

local function isClear(p, size)
	for _, hit in ipairs(workspace:GetPartBoundsInBox(CFrame.new(p), size, overlap)) do
		if hit.CanCollide then return false end
	end
	return true
end

local character = player.Character
local hrp = character and character:FindFirstChild("HumanoidRootPart")
if not hrp then warn("[Fractured] Nhân vật chưa sẵn sàng") return end

-- Điểm tham chiếu bên trong phòng, dùng để loại các điểm nằm sau tường
local refs = {}
if inRoom(hrp.Position, 0) then table.insert(refs, hrp.Position) end
table.insert(refs, boxCF.Position)
if parts then
	for _, d in ipairs(parts:GetDescendants()) do
		if #refs >= 14 then break end
		if d:IsA("BasePart") and d.Size.X > 8 and d.Size.Z > 8 and d.Size.Y < 2 then
			table.insert(refs, d.Position + Vector3.new(0, 4, 0))
		end
	end
end

local function visibleFromRoom(p)
	for _, r in ipairs(refs) do
		if not workspace:Raycast(r, p - r, rayParams) then return true end
	end
	return false
end

local function findPoint(minH, maxH, clearance, taken, spacing, minPlayer)
	for _ = 1, 150 do
		local x = rng:NextNumber(-0.45, 0.45) * boxSize.X
		local z = rng:NextNumber(-0.45, 0.45) * boxSize.Z
		local top = (boxCF * CFrame.new(x, 0, z)).Position
		top = Vector3.new(top.X, math.min(hrp.Position.Y + 5, boxCF.Position.Y + boxSize.Y / 2), top.Z)
		local floor = workspace:Raycast(top, Vector3.new(0, -40, 0), rayParams)
		if floor and floor.Normal.Y > 0.8 and math.abs(floor.Position.Y - (hrp.Position.Y - 3)) < 6 then
			local p = floor.Position + Vector3.new(0, rng:NextNumber(minH, maxH), 0)
			local ok = inRoom(p, 2) and (p - hrp.Position).Magnitude > minPlayer
				and isClear(p, clearance) and visibleFromRoom(p)
			for _, q in ipairs(taken) do
				if (q - p).Magnitude < spacing then ok = false break end
			end
			if ok then return p, floor.Position.Y end
		end
		if _ % 50 == 0 then task.wait() end
	end
end

local assemblyPoint, floorY = findPoint(4.5, 4.5, Vector3.new(5, 7, 5), {}, 0, 14)
if not assemblyPoint then assemblyPoint, floorY = findPoint(4.5, 4.5, Vector3.new(3, 6, 3), {}, 0, 8) end
if not assemblyPoint then warn("[Fractured] Phòng không đủ chỗ để lắp ráp") return end
assemblyPoint += Vector3.new(0, CFG.HoverHeight - 0.5, 0)

--------------------------------------------------------------- DỰNG MẢNH ĐÁ
local model = Instance.new("Model")
model.Name = "TheFractured"
model.Parent = workspace

local function newPart(class, size, color, material)
	local p = Instance.new(class)
	p.Size, p.Color, p.Material = size, color, material
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
	p.CastShadow = false
	p.Parent = model
	return p
end

local frags = {}
local function add(group, pos, size, crack)
	local s = Vector3.new(size.X, size.Y, size.Z) * rng:NextNumber(0.85, 1.15)
	local part = newPart(rng:NextNumber() < 0.45 and "WedgePart" or "Part", s, CFG.Stone, Enum.Material.Slate)
	local f = {
		part = part, group = group,
		offset = CFrame.new(pos) * CFrame.Angles(rng:NextNumber(-.3, .3), rng:NextNumber(-.5, .5), rng:NextNumber(-.3, .3)),
		phase = rng:NextNumber(0, 10), rate = rng:NextNumber(0.6, 2.1),
		driftStart = -10, driftDur = 1, driftDir = Vector3.zero,
		scatterDir = rng:NextUnitVector(),
	}
	if crack then
		f.crack = newPart("Part", Vector3.new(0.07, s.Y * 0.7, 0.07), CFG.Teal, Enum.Material.Neon)
		f.crackOffset = CFrame.new(rng:NextNumber(-.2, .2) * s.X, 0, -s.Z / 2 - 0.02) * CFrame.Angles(0, 0, rng:NextNumber(-.7, .7))
	end
	table.insert(frags, f)
end

-- Gốc toạ độ = lõi ở ngực. Mặt trước hướng -Z.
for _, sx in ipairs({-1, 1}) do
	add("torso", Vector3.new(sx * 1.15, 0.7, -0.3), Vector3.new(1.1, 1.3, 0.5), true)
	add("torso", Vector3.new(sx * 1.0, -0.5, -0.1), Vector3.new(0.9, 0.9, 0.6), false)
	add("torso", Vector3.new(sx * 0.8, 0.5, 0.8), Vector3.new(1.0, 1.6, 0.5), sx > 0)
	add("torso", Vector3.new(sx * 0.45, -1.5, 0.1), Vector3.new(0.75, 0.8, 0.65), false)
	add("torso", Vector3.new(sx * 1.8, 1.55, 0), Vector3.new(1.3, 0.8, 1.0), true)
	-- tay dài, lệch nhau
	local long = sx < 0 and 1.15 or 1
	for i = 1, 6 do
		add("arm", Vector3.new(sx * (2.2 + math.sin(i * 0.9) * 0.45), 1.2 - i * 0.72 * long, rng:NextNumber(-.3, .3)),
			Vector3.new(0.6 - i * 0.04, 0.65, 0.55 - i * 0.03), i == 3)
	end
	add("arm", Vector3.new(sx * 2.1, 1.2 - 7 * 0.72 * long, -0.3), Vector3.new(0.25, 0.9, 0.25), false)
end
-- đầu khuyết, rỗng ở giữa
for i, a in ipairs({20, 70, 125, 180, 230, 320}) do
	local r = math.rad(a)
	add("head", Vector3.new(math.cos(r) * 0.75, 3.1 + math.sin(r) * 0.85, 0), Vector3.new(0.6, 0.55, 0.6), i == 3)
end
-- mảnh vụn đuôi thay cho chân
for i = 1, 9 do
	add("tail", Vector3.new(rng:NextNumber(-.7, .7), -1.8 - i * 0.22, rng:NextNumber(-.4, .6)), Vector3.new(0.45, 0.45, 0.45) * (1 - i * 0.06), false)
end

local core = newPart("Part", Vector3.one * 0.85, CFG.Teal, Enum.Material.Neon)
core.Shape = Enum.PartType.Ball
core.Transparency = 1
local light = Instance.new("PointLight")
light.Color, light.Range, light.Brightness, light.Parent = CFG.Teal, 12, 0, core

local taken = {}
for _, f in ipairs(frags) do
	local p = findPoint(0.7, rng:NextNumber() < 0.8 and 2.5 or 6, f.part.Size + Vector3.one * 0.3, taken, 2, 6)
		or findPoint(0.7, 4, f.part.Size, taken, 0.6, 5)
		or assemblyPoint + rng:NextUnitVector() * 1.5
	table.insert(taken, p)
	f.cf = CFrame.new(p) * CFrame.Angles(rng:NextNumber(0, 6.28), rng:NextNumber(0, 6.28), rng:NextNumber(0, 6.28))
	f.home = f.cf
	f.part.CFrame = f.cf
	if f.crack then f.crack.CFrame = f.cf * f.crackOffset end
end

--------------------------------------------------------------- TRẠNG THÁI
local state, stateStart = "scatter", os.clock()
local root = CFrame.lookAt(assemblyPoint, Vector3.new(hrp.Position.X, assemblyPoint.Y, hrp.Position.Z))
local velocity, speed, headYaw = Vector3.zero, CFG.StartSpeed, 0
local coreAlpha = 0
local nextAttack = os.clock() + 6
local nextSpecial = os.clock() + CFG.DisassembleEvery
local nextDrift, nextDistort, distortUntil = 0, os.clock() + 8, 0
local born = os.clock()
local target, waypoints, wpIndex, pathBusy, nextPath = nil, nil, 1, false, 0
local burstHit, burstAim = false, Vector3.zero
local connection

local function destroy()
	if connection then connection:Disconnect() connection = nil end
	if model then model:Destroy() model = nil end
	env.Fractured = nil
end

--------------------------------------------------------------- ÂM THANH
-- Dùng file có sẵn trong Roblox; có thể thay bằng "rbxassetid://ID" của bạn
local SFX = {
	hum = "rbxassetid://610327604",
	grind = "rbxassetid://4331052561",
	stone = "rbxassetid://139818366003696",
	ping = "rbxassetid://135474771574127",
	whoosh = "rbxassetid://138890894929151",
}
local VOLUME = 1 -- âm lượng tổng

local function newSound(name, volume, pitch, looped, parent)
	local snd = Instance.new("Sound")
	snd.SoundId, snd.Volume, snd.PlaybackSpeed, snd.Looped = SFX[name], volume * VOLUME, pitch, looped
	snd.RollOffMinDistance, snd.RollOffMaxDistance = 8, 80
	snd.Parent = parent or core
	return snd
end

local function play(name, volume, pitch, parent)
	local snd = newSound(name, volume, pitch * rng:NextNumber(0.92, 1.08), false, parent)
	snd.Ended:Connect(function() snd:Destroy() end)
	snd:Play()
	game:GetService("Debris"):AddItem(snd, 6)
end

local hum = newSound("hum", 0, 0.25, true)
local grind = newSound("grind", 0, 0.35, true)
hum:Play()
grind:Play()

local stateSounds = {
	assemble = {{"stone", 0.8, 0.35}, {"ping", 0.3, 0.25}},
	stabilize = {{"stone", 1.2, 0.3}, {"ping", 0.5, 0.4}},
	alert = {{"ping", 0.8, 0.2}, {"stone", 0.6, 0.5}},
	windup = {{"ping", 0.7, 0.55}},
	separate = {{"stone", 1.3, 0.45}},
	burst = {{"whoosh", 1.5, 0.7}, {"stone", 1.5, 0.6}},
	recall = {{"ping", 0.4, 0.3}},
	disassemble = {{"stone", 1.2, 0.3}, {"whoosh", 0.5, 0.4}},
	reassemble = {{"ping", 0.5, 0.35}},
	despawn = {{"ping", 0.8, 0.15}, {"stone", 0.8, 0.25}},
}
local nextClick, nextCreak = 0, 0

local function setState(s)
	state, stateStart = s, os.clock()
	for _, e in ipairs(stateSounds[s] or {}) do
		play(e[1], e[2], e[3])
	end
end

local function beginGather(s)
	for i, f in ipairs(frags) do
		f.from = f.cf
		f.clicked = false
		local base = f.group == "torso" and 0 or f.group == "head" and 1.1 or 0.5
		f.delay = base + rng:NextNumber(0, s == "assemble" and 2.2 or 0.9)
		f.dur = rng:NextNumber(1.2, 2.4)
		f.arc = rng:NextUnitVector() * rng:NextNumber(0.5, 2)
	end
	setState(s)
end

local function despawn()
	if state == "despawn" then return end
	for _, f in ipairs(frags) do
		f.delay = rng:NextNumber(0, 1.2)
	end
	setState("despawn")
end

env.Fractured = {Despawn = despawn, Destroy = destroy}

local function alive(plr)
	local c = plr and plr.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if h and r and h.Health > 0 then return r, h end
end

-- Nhìn tất cả người chơi trong phòng, nhưng sát thương chỉ áp dụng cho bạn
local function findTarget()
	local best, bestD = nil, CFG.DetectRadius
	for _, plr in ipairs(Players:GetPlayers()) do
		local r = alive(plr)
		if r and inRoom(r.Position, 0) then
			local d = (r.Position - root.Position).Magnitude
			if d < bestD and not workspace:Raycast(root.Position, r.Position - root.Position, rayParams) then
				best, bestD = plr, d
			end
		end
	end
	return best
end

local function requestPath(goal)
	if pathBusy or os.clock() < nextPath then return end
	pathBusy, nextPath = true, os.clock() + 0.6
	task.spawn(function()
		local path = PathfindingService:CreatePath({AgentRadius = 2.5, AgentHeight = 6, AgentCanJump = false})
		local ok = pcall(function() path:ComputeAsync(root.Position - Vector3.new(0, 3, 0), goal) end)
		waypoints = ok and path.Status == Enum.PathStatus.Success and path:GetWaypoints() or nil
		wpIndex, pathBusy = 2, false
	end)
end

local function move(goal, dt)
	local desired = Vector3.zero
	if goal then
		local to = goal - root.Position
		local direct = not workspace:Spherecast(root.Position, 1.8, to, rayParams)
		if not direct then
			requestPath(goal)
			local wp = waypoints and waypoints[wpIndex]
			if wp then
				to = wp.Position + Vector3.new(0, 3, 0) - root.Position
				if Vector3.new(to.X, 0, to.Z).Magnitude < 1.5 then wpIndex += 1 end
			else
				to = Vector3.zero
			end
		end
		to = Vector3.new(to.X, 0, to.Z)
		if to.Magnitude > 0.5 then
			speed = math.min(CFG.MaxSpeed, speed + CFG.Accel * 0.4 * dt)
			desired = to.Unit * speed
		end
	else
		speed = CFG.StartSpeed
	end
	velocity = velocity:Lerp(desired, 1 - math.exp(-3 * dt))
	local step = velocity * dt
	if step.Magnitude > 0.001 then
		if workspace:Spherecast(root.Position, 1.5, step + step.Unit * 0.5, rayParams) or not inRoom(root.Position + step, 1) then
			velocity, step = Vector3.zero, Vector3.zero
		end
	end
	local pos = root.Position + step
	local ground = workspace:Raycast(pos, Vector3.new(0, -12, 0), rayParams)
	if ground then floorY = ground.Position.Y end
	local y = pos.Y + (floorY + 4 + CFG.HoverHeight - pos.Y) * math.min(1, 3 * dt)
	root = CFrame.new(pos.X, y, pos.Z) * root.Rotation
end

local function face(point, rate, dt)
	local flat = Vector3.new(point.X, root.Position.Y, point.Z)
	if (flat - root.Position).Magnitude > 0.5 then
		root = root:Lerp(CFrame.lookAt(root.Position, flat), 1 - math.exp(-rate * dt))
	end
end

--------------------------------------------------------------- VÒNG LẶP
local function step(dt)
	dt = math.min(dt, 1 / 20)
	local now, t = os.clock(), os.clock() - stateStart
	local myRoot, myHum = alive(player)

	if state ~= "despawn" then
		local invalid = latest.Value ~= roomNumber or room.Parent ~= rooms
		if invalid and (state == "scatter" or state == "assemble") then destroy() return end
		if invalid or not myRoot or now - born > CFG.Lifetime then despawn() t = 0 end
	end

	local targetRoot = target and alive(target)
	local moveGoal = nil

	if state == "scatter" then
		if t > CFG.ScatterTime then beginGather("assemble") t = 0 end
	elseif state == "assemble" or state == "recall" or state == "reassemble" then
		coreAlpha = math.min(1, coreAlpha + dt)
		if t > 5 then setState("stabilize") end
	elseif state == "stabilize" then
		if t > 0.8 then setState("idle") end
	elseif state == "idle" then
		target = findTarget()
		if target then setState("alert") end
	elseif state == "alert" then
		if not targetRoot then setState("idle")
		elseif t > 1.6 then setState("pursue") end
	elseif state == "pursue" then
		if not targetRoot or not inRoom(targetRoot.Position, 0) then
			target = nil setState("idle")
		else
			local dist = (targetRoot.Position - root.Position).Magnitude
			if dist > 7 then moveGoal = targetRoot.Position end
			face(targetRoot.Position, 3, dt)
			if now > nextAttack and dist < CFG.AttackRange
				and not workspace:Raycast(root.Position, targetRoot.Position - root.Position, rayParams) then
				setState("windup")
			end
		end
	elseif state == "windup" then
		if targetRoot then face(targetRoot.Position, 4, dt) end
		if t > 1 then setState("separate") end
	elseif state == "separate" then
		if t > 0.9 then
			if not targetRoot then beginGather("recall")
			else
				burstHit, burstAim = false, targetRoot.Position
				for i, f in ipairs(frags) do
					local spread = rng:NextUnitVector() * (i % 3 == 0 and 1 or 4)
					f.vel = (burstAim + spread - f.cf.Position).Unit * CFG.ProjectileSpeed * rng:NextNumber(0.8, 1.15)
					f.spin = rng:NextUnitVector() * rng:NextNumber(5, 12)
					f.launchAt = rng:NextNumber(0, 0.35)
					f.stopped = false
				end
				setState("burst")
			end
		end
	elseif state == "burst" then
		if t > 1.4 then
			nextAttack = now + CFG.AttackCooldown
			beginGather("recall")
		end
	elseif state == "disassemble" then
		if t > CFG.DisassembleTime then beginGather("reassemble") end
	end
	t = os.clock() - stateStart

	-- khả năng tự tháo rời
	if (state == "pursue" or state == "idle") and now > nextSpecial then
		nextSpecial = now + CFG.DisassembleEvery
		setState("disassemble")
		t = 0
	end

	if state == "idle" or state == "alert" or state == "pursue" or state == "windup" then
		move(moveGoal, dt)
	else
		velocity = Vector3.zero
	end

	local wantYaw = 0
	if targetRoot and (state == "alert" or state == "pursue") then
		local l = root:PointToObjectSpace(targetRoot.Position)
		wantYaw = math.clamp(math.atan2(-l.X, -l.Z), -1.4, 1.4)
	end
	headYaw += (wantYaw - headYaw) * math.min(1, 2 * dt)

	if now > nextDrift and state == "idle" then
		local f = frags[rng:NextInteger(1, #frags)]
		f.driftStart, f.driftDur, f.driftDir = now, rng:NextNumber(2, 3.5), rng:NextUnitVector() * rng:NextNumber(1, 2.2)
		nextDrift = now + rng:NextNumber(0.7, 2)
	end
	if now > nextDistort and state == "idle" then
		distortUntil, nextDistort = now + 0.45, now + rng:NextNumber(7, 14)
	end

	local bob = CFrame.new(0, math.sin(now * 1.3) * 0.2, 0)
	local base = root * bob
	local head = CFrame.new(0, 3.1, 0) * CFrame.Angles(0, headYaw, 0) * CFrame.new(0, -3.1, 0)
	local localVel = root:VectorToObjectSpace(velocity)

	for i, f in ipairs(frags) do
		local wob = Vector3.new(math.sin(now * f.rate + f.phase), math.sin(now * f.rate * 1.37 + i), math.cos(now * f.rate * 0.8 + f.phase))
		local offset = f.group == "head" and head * f.offset or f.offset
		local trail = -localVel * (f.group == "tail" and 0.12 or f.group == "arm" and 0.07 or 0.015)
		local spreadScale = 1 + velocity.Magnitude / CFG.MaxSpeed * 0.25
		local extra = wob * 0.09 + trail
		local k = (now - f.driftStart) / f.driftDur
		if k > 0 and k < 1 then extra += f.driftDir * math.sin(k * math.pi) end
		if state == "alert" then extra += wob * 0.25 * math.min(1, t) end
		if now < distortUntil then extra += f.scatterDir * math.sin((distortUntil - now) / 0.45 * math.pi) * 0.9 end
		local goal = base * (CFrame.new(offset.Position * spreadScale + extra) * offset.Rotation
			* CFrame.Angles(wob.X * 0.08, wob.Y * 0.1, wob.Z * 0.08))

		if state == "scatter" then
			f.cf = f.home * CFrame.new(wob * 0.2) * CFrame.Angles(t * f.rate * 0.2, t * 0.15, 0)
		elseif state == "assemble" or state == "recall" or state == "reassemble" then
			local a = math.clamp((t - f.delay) / f.dur, 0, 1)
			local s = a * a * (3 - 2 * a)
			if a <= 0 then
				f.cf = f.from * CFrame.Angles(dt * f.rate * 0.3, 0, 0)
			else
				local c = f.from:Lerp(goal, s)
				local p = c.Position + f.arc * math.sin(s * math.pi)
				-- không bay xuyên tường khi đang quay về
				local hit = workspace:Raycast(f.cf.Position, p - f.cf.Position, rayParams)
				if hit and a < 0.8 then p = f.cf.Position:Lerp(assemblyPoint, dt) end
				f.cf = f.cf:Lerp(CFrame.new(p) * c.Rotation, 1 - math.exp(-14 * dt))
				if a >= 1 and not f.clicked then
					f.clicked = true
					if now > nextClick then nextClick = now + 0.09 play("stone", 0.45, 1.5, f.part) end
				end
			end
		elseif state == "windup" then
			f.cf = goal * CFrame.new(rng:NextUnitVector() * 0.1 * t)
		elseif state == "separate" or state == "disassemble" then
			local far = state == "disassemble" and 3.5 or 1.8
			local pos = base:PointToWorldSpace(offset.Position * 1.5) + f.scatterDir * far + wob * 0.4
			local hit = workspace:Raycast(base.Position, pos - base.Position, rayParams)
			if hit then pos = hit.Position + hit.Normal * 0.5 end
			local turn = f.cf.Rotation * CFrame.Angles(dt * f.rate, dt, 0)
			f.cf = CFrame.new(f.cf.Position:Lerp(pos, 1 - math.exp(-(2 + f.rate) * dt))) * turn
		elseif state == "burst" then
			if not f.stopped and t > f.launchAt then
				local from = f.cf.Position
				local delta = f.vel * dt
				local hit = workspace:Raycast(from, delta, rayParams)
				local to = hit and hit.Position or from + delta
				if not inRoom(to, 0.5) then to, f.stopped = from, true end
				if not burstHit and myRoot then
					local seg = to - from
					local u = seg.Magnitude > 0 and math.clamp((myRoot.Position - from):Dot(seg) / seg:Dot(seg), 0, 1) or 0
					if (from + seg * u - myRoot.Position).Magnitude < CFG.HitRadius then
						burstHit = true -- mỗi đợt chỉ trúng một lần
						play("stone", 2, 0.4, myRoot)
						myHum:TakeDamage(CFG.Damage)
					end
				end
				if hit then
					f.stopped = true
					if now > nextClick then nextClick = now + 0.06 play("stone", 0.6, 1.2, f.part) end
				end
				f.cf = CFrame.new(to) * f.cf.Rotation * CFrame.Angles(f.spin.X * dt, f.spin.Y * dt, f.spin.Z * dt)
			end
		elseif state == "despawn" then
			local a = math.clamp((t - f.delay) / 2.5, 0, 1)
			if a > 0 then
				f.cf = f.cf * CFrame.Angles(dt * f.rate, dt * 0.5, 0)
				f.cf += (Vector3.new(0, 2, 0) + f.scatterDir) * dt
				f.part.Transparency = a
				if f.crack then f.crack.Transparency = a end
			end
		else
			f.cf = f.cf:Lerp(goal, 1 - math.exp(-(9 + f.rate * 3) * dt))
		end

		f.part.CFrame = f.cf
		if f.crack then f.crack.CFrame = f.cf * f.crackOffset end
	end

	-- tiếng ù của lõi, tiếng đá nghiến khi di chuyển, tiếng nứt ngẫu nhiên
	local out = state == "despawn" and math.clamp(1 - t / 4.5, 0, 1) or 1
	hum.Volume = (0.15 + coreAlpha * 0.35) * out * VOLUME
	grind.Volume = math.clamp(velocity.Magnitude / CFG.MaxSpeed, 0, 1) * 0.9 * out * VOLUME
	grind.PlaybackSpeed = 0.3 + velocity.Magnitude / CFG.MaxSpeed * 0.3
	if now > nextCreak and state ~= "despawn" then
		nextCreak = now + rng:NextNumber(1.5, 4)
		play("stone", 0.25, rng:NextNumber(0.5, 1.4), frags[rng:NextInteger(1, #frags)].part)
	end

	local pulse = 0.5 + 0.5 * math.sin(now * (state == "pursue" and 6 or 2.5))
	local fade = state == "despawn" and math.clamp((t - 3) / 1.5, 0, 1) or 0
	core.CFrame = (state == "scatter" or state == "assemble") and CFrame.new(assemblyPoint) or base
	core.Size = Vector3.one * (0.75 + pulse * 0.2)
	core.Transparency = math.max(1 - coreAlpha, fade)
	light.Brightness = coreAlpha * (1 + pulse * 1.5) * (1 - fade)

	if state == "despawn" and t > 4.8 then destroy() end
end

connection = RunService.Heartbeat:Connect(function(dt)
	local ok, err = pcall(step, dt)
	if not ok then warn("[Fractured] " .. tostring(err)) destroy() end
end)
