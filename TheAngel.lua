--[[
	THE UNBLINKING - client-side, single script
	Stages 1-7: model, AI, animation, six abilities, effects, audio
	Celestial update: portal, heaven ViewportFrame, spawn and despawn
	Press P or the on-screen button to despawn / spawn again.
	Damage is applied by this client only, so a game server may ignore it.
	Running the script again removes the previous instance first.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local localPlayer = Players.LocalPlayer
local environment = (getgenv and getgenv()) or _G
if environment.StopUnblinking then
	environment.StopUnblinking()
end

---------------------------------------------------------------- CONFIG
local Config = {
	Scale = 0.3,            -- overall model size (1 = about 33 studs wide)
	Floor = "Floor",     -- tên Part, hoặc đường dẫn như "Map.Floor"
SpawnRadius = 10,    -- spawn cách tâm Floor tối đa (studs), 0 = đúng tâm
Lifetime = 60,       -- giây, tính sau khi spawn effect xong
	HoverHeight = 8,       -- height of the eye above the floor
	DebugStates = true,

	ActivationDistance = 120,
	DetectionDistance = 75,
	AttackRange = 45,
	PursuitDistance = 130,
	LeashDistance = 180,    -- maximum distance from its home point

	ObserveTime = 2.5,
	DetectTime = 1.8,
	JudgeTime = 2,
	LoseSightTime = 4,

	FlightSpeed = 14,
	Acceleration = 8,
	TurnRate = 2.2,
	ThinkInterval = 0.1,
	PursuitSpeed = 30,
	PursuitRamp = 4,        -- seconds to reach full pursuit speed
	PursuitCooldown = 15,
	KeepDistance = 20,
	MinHitInterval = 1,

	Abilities = {
		DivineGaze = { Cooldown = 14, Range = 45, Warn = 1.3, Duration = 3.5, ExposeTime = 2, Damage = 20, Recovery = 1 },
		JudgementRing = { Cooldown = 18, Range = 34, Warn = 1.6, Duration = 2.2, Radius = 36, Damage = 25, Recovery = 1.3 },
		CelestialCollapse = { Cooldown = 24, Range = 28, Warn = 2.4, Duration = 0.8, Radius = 30, Damage = 35, Knockback = 70, Recovery = 1.8 },
		FalseHeaven = { Cooldown = 35, Range = 45, Warn = 1, Duration = 9, Count = 2, Recovery = 1 },
		DivineVerdict = { Cooldown = 45, Range = 45, Prepare = 1.8, Follow = 1.2, Warn = 1.8, Duration = 1.4, Radius = 9, Damage = 55, Recovery = 1.8 },
	},

	-- Paste your own asset ids ("rbxassetid://..."). Empty = silent.
	Sounds = {
		Ambient = "rbxassetid://9125603019", Hum = "rbxassetid://9125602386", Detect = "rbxassetid://128083266949992", Gaze = "rbxassetid://124793120620800", Ring = "rbxassetid://84317873848171", Collapse = "rbxassetid://84317873848171",
		-- portal and cinematic sounds (reusing your ids; replace freely)
		PortalForm = "rbxassetid://125866279268365", PortalIdle = "rbxassetid://9125602386",
		PortalOpen = "rbxassetid://124793120620800", Materialize = "rbxassetid://133722642409534",
		Wings = "rbxassetid://9120769674", Despawn = "rbxassetid://128083266949992",
		PortalClose = "rbxassetid://139681553729333",
		Illusion = "rbxassetid://133722642409534", Pursuit = "rbxassetid://9120769674", Verdict = "rbxassetid://125866279268365", Impact = "rbxassetid://139681553729333",
	},
}

local Palette = {
	Ivory = Color3.fromRGB(214, 206, 184),
	DirtyWhite = Color3.fromRGB(196, 192, 182),
	PaleGray = Color3.fromRGB(160, 160, 158),
	Gold = Color3.fromRGB(150, 126, 72),
	Iris = Color3.fromRGB(150, 160, 156),
	Black = Color3.fromRGB(14, 13, 12),
}

---------------------------------------------------------------- CLEANUP
local Cleaner = { items = {} }

function Cleaner:Add(item)
	table.insert(self.items, item)
	return item
end

function Cleaner:Clean()
	for i = #self.items, 1, -1 do
		local item = self.items[i]
		if typeof(item) == "RBXScriptConnection" then
			item:Disconnect()
		elseif typeof(item) == "Instance" then
			item:Destroy()
		end
	end
	table.clear(self.items)
end

---------------------------------------------------------------- MODEL
local S = Config.Scale

local function newPart(model, name, size, color, material)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size * S
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.Parent = model
	return part
end

local function ellipsoid(model, name, size, color, material)
	local part = newPart(model, name, size, color, material)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return part
end

-- Offsets are given in unscaled units and scaled here
local function scaled(cf)
	return cf.Rotation + cf.Position * S
end

local function connect(className, name, part0, part1, c0, c1)
	local joint = Instance.new(className)
	joint.Name = name
	joint.C0 = scaled(c0)
	joint.C1 = scaled(c1 or CFrame.identity)
	part1.CFrame = part0.CFrame * joint.C0 * joint.C1:Inverse()
	joint.Part0 = part0
	joint.Part1 = part1
	joint.Parent = part0
	return joint
end

local function weld(part0, part1, offset)
	return connect("Weld", part1.Name, part0, part1, offset)
end

local function motor(name, part0, part1, c0, c1)
	return connect("Motor6D", name, part0, part1, c0, c1)
end

local function buildModel(origin)
	local model = Instance.new("Model")
	model.Name = "TheUnblinking"

	-- References used by every later stage
	local rig = { model = model, rings = {}, wings = {}, tendrils = {}, smallEyes = {}, parts = {} }

	local root = newPart(model, "Root", Vector3.new(1, 1, 1), Palette.Black)
	root.Transparency = 1
	root.Anchored = true
	root.CFrame = origin
	model.PrimaryPart = root
	rig.root = root

	-- Central eye
	local eye = newPart(model, "CentralEye", Vector3.new(8, 8, 8), Palette.Ivory)
	eye.Shape = Enum.PartType.Ball
	rig.eyeJoint = motor("EyeJoint", root, eye, CFrame.identity)
	rig.eye = eye
	weld(eye, ellipsoid(model, "Iris", Vector3.new(4, 4, 1.2), Palette.Iris), CFrame.new(0, 0, -3.5))
	weld(eye, ellipsoid(model, "Pupil", Vector3.new(1.8, 1.8, 0.6), Palette.Black, Enum.Material.Glass), CFrame.new(0, 0, -3.95))

	-- Rings with embedded eyes
	local ringData = {
		{ radius = 8.5, thickness = 0.9, depth = 1.1, segments = 36, eyes = 4,
			tilt = CFrame.Angles(math.rad(18), 0, 0), color = Palette.Gold, material = Enum.Material.Metal },
		{ radius = 12, thickness = 1.3, depth = 1.4, segments = 44, eyes = 5,
			tilt = CFrame.Angles(math.rad(-10), math.rad(32), 0), color = Palette.Ivory, material = Enum.Material.Marble },
		{ radius = 16, thickness = 0.8, depth = 0.9, segments = 52, eyes = 6,
			tilt = CFrame.Angles(math.rad(8), math.rad(-22), 0), color = Palette.PaleGray, material = Enum.Material.Marble },
	}
	for i, data in ringData do
		local hub = newPart(model, "RingHub" .. i, Vector3.new(0.2, 0.2, 0.2), Palette.Black)
		hub.Transparency = 1
		local ring = { hub = hub, joint = motor("Ring" .. i, root, hub, data.tilt), radius = data.radius, pieces = {} }
		local length = 2 * math.pi * data.radius / data.segments * 1.05
		for n = 1, data.segments do
			local angle = n / data.segments * math.pi * 2
			local segment = newPart(model, "Ring" .. i .. "Segment", Vector3.new(length, data.thickness, data.depth), data.color, data.material)
			local rotation = CFrame.Angles(0, 0, angle + math.pi / 2)
			local joint = weld(hub, segment, CFrame.new(math.cos(angle) * data.radius, math.sin(angle) * data.radius, 0) * rotation)
			table.insert(ring.pieces, { joint = joint, angle = angle, z = 0, rotation = rotation,
				segment = segment, length = length, thickness = data.thickness, depth = data.depth })
		end
		for n = 1, data.eyes do
			local angle = n / data.eyes * math.pi * 2 + i * 0.4
			local x, y = math.cos(angle) * data.radius, math.sin(angle) * data.radius
			local front = -data.depth / 2
			local socket = ellipsoid(model, "Socket", Vector3.new(2.1, 1.5, 0.6), Palette.Black)
			local rotation = CFrame.Angles(0, 0, angle + math.pi / 2)
			local held = weld(hub, socket, CFrame.new(x, y, front) * rotation)
			table.insert(ring.pieces, { joint = held, angle = angle, z = front, rotation = rotation })
			local ball = newPart(model, "SmallEye", Vector3.new(1.1, 1.1, 1.1), Palette.DirtyWhite)
			ball.Shape = Enum.PartType.Ball
			local joint = motor("SmallEye", hub, ball, CFrame.new(x, y, front - 0.15))
			weld(ball, ellipsoid(model, "SmallPupil", Vector3.new(0.5, 0.5, 0.2), Palette.Black), CFrame.new(0, 0, -0.52))
			table.insert(ring.pieces, { joint = joint, angle = angle, z = front - 0.15, rotation = CFrame.identity })
			table.insert(rig.smallEyes, { part = ball, joint = joint, ring = i })
		end
		rig.rings[i] = ring
	end

	-- Six asymmetrical wings, two jointed bones each
	local wingData = {
		{ angle = 34, length = 17, depth = 2.2 },
		{ angle = 82, length = 12, depth = 3.0 },
		{ angle = 148, length = 19, depth = 2.6 },
		{ angle = 203, length = 14, depth = 1.8 },
		{ angle = 274, length = 11, depth = 3.2 },
		{ angle = 327, length = 16, depth = 2.4 },
	}
	for i, data in wingData do
		local angle = math.rad(data.angle)
		local half = data.length / 2
		local side = math.cos(angle) >= 0 and 1 or -1 -- feathers hang downward on both sides
		local base = CFrame.new(math.cos(angle) * 3, math.sin(angle) * 3, data.depth) * CFrame.Angles(0, 0, angle)

		local inner = newPart(model, "Wing" .. i .. "Inner", Vector3.new(half, 0.55, 0.45), Palette.DirtyWhite)
		local shoulder = motor("Wing" .. i .. "Shoulder", root, inner, base, CFrame.new(-half / 2, 0, 0))
		local outer = newPart(model, "Wing" .. i .. "Outer", Vector3.new(half, 0.35, 0.3), Palette.DirtyWhite)
		local elbow = motor("Wing" .. i .. "Elbow", inner, outer, CFrame.new(half / 2, 0, 0), CFrame.new(-half / 2, 0, 0))

		for boneIndex, bone in { inner, outer } do
			for n = 1, 8 do
				local t = (boneIndex - 1 + n / 8) / 2 -- 0 at the shoulder, 1 at the tip
				local featherLength = 2.5 + math.sin(t * math.pi * 0.8) * 4
				local x = -half / 2 + (n - 0.5) / 8 * half
				local color = n % 2 == 0 and Palette.Ivory or Palette.DirtyWhite
				local feather = ellipsoid(model, "Feather", Vector3.new(half / 8 * 1.7, featherLength, 0.18), color)
				weld(bone, feather, CFrame.new(x, 0, (n % 2) * 0.1)
					* CFrame.Angles(0, 0, side * math.rad(8 + t * 45))
					* CFrame.new(0, -side * featherLength * 0.45, 0))
			end
		end
		rig.wings[i] = { shoulder = shoulder, elbow = elbow, angle = angle }
	end

	-- Tendrils joining the eye to the inner ring
	for i = 1, 5 do
		local angle = math.rad(i * 72 + 17)
		local previous = root
		local c0 = CFrame.new(math.cos(angle) * 3.4, math.sin(angle) * 3.4, 1.4) * CFrame.Angles(0, 0, angle)
		local chain = {}
		for n = 1, 5 do
			local thickness = 0.42 - n * 0.06
			local segment = newPart(model, "Tendril" .. i, Vector3.new(1.15, thickness, thickness), Palette.Gold, Enum.Material.Metal)
			chain[n] = motor("Tendril" .. i .. "_" .. n, previous, segment, c0, CFrame.new(-0.55, 0, 0))
			previous = segment
			c0 = CFrame.new(0.55, 0, 0) * CFrame.Angles(0, 0, math.rad((i % 2 == 0) and 7 or -7))
		end
		rig.tendrils[i] = chain
	end

	local light = Instance.new("PointLight")
	light.Color = Palette.Ivory
	light.Range = 18
	light.Brightness = 0.5
	light.Parent = rig.eye

	for _, item in model:GetChildren() do
		if item:IsA("BasePart") and item ~= root then
			table.insert(rig.parts, item)
		end
	end

	model.Parent = workspace
	return rig
end

---------------------------------------------------------------- PERCEPTION
local Perception = {}

function Perception.getTarget()
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and root and humanoid.Health > 0 then
		return { character = character, humanoid = humanoid, root = root }
	end
	return nil
end

function Perception.rayParams(model)
	local ignore = { model }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

function Perception.hasLineOfSight(model, from, to)
	return workspace:Raycast(from, to - from, Perception.rayParams(model)) == nil
end

---------------------------------------------------------------- AUDIO
local Audio = { sounds = {} }

function Audio.init(parent)
	table.clear(Audio.sounds)
	for name, id in Config.Sounds do
		if id ~= "" then
			local sound = Instance.new("Sound")
			sound.Name = name
			sound.SoundId = id
			sound.Volume = 0.45
			sound.Looped = name == "Ambient" or name == "Hum" or name == "PortalIdle"
			sound.RollOffMaxDistance = 150
			sound.Parent = parent
			Audio.sounds[name] = sound
		end
	end
end

function Audio.play(name)
	local sound = Audio.sounds[name]
	if sound and not (sound.Looped and sound.IsPlaying) then
		sound:Play()
	end
end

---------------------------------------------------------------- EFFECTS
local Effects = {}

function Effects.init()
	Effects.folder = Cleaner:Add(Instance.new("Folder"))
	Effects.folder.Name = "UnblinkingEffects"
	Effects.folder.Parent = workspace
	local color = Cleaner:Add(Instance.new("ColorCorrectionEffect"))
	color.Name = "UnblinkingColor"
	color.Parent = game:GetService("Lighting")
	Effects.color, Effects.presence = color, 0
end

-- A flat ring drawn with a single adornment
function Effects.ring(job, color)
	local ring = Instance.new("CylinderHandleAdornment")
	ring.Adornee = workspace.Terrain
	ring.Color3 = color
	ring.Height = 0.15
	ring.Transparency = 1
	ring.Parent = Effects.folder
	job:track(ring)
	return function(center, radius, width, transparency)
		ring.CFrame = CFrame.new(center + Vector3.new(0, 0.15, 0)) * CFrame.Angles(math.pi / 2, 0, 0)
		ring.Radius = math.max(radius, 0.1)
		ring.InnerRadius = math.max(radius - width, 0)
		ring.Transparency = transparency
	end
end

function Effects.line(job, color)
	local line = Instance.new("BoxHandleAdornment")
	line.Adornee = workspace.Terrain
	line.Color3 = color
	line.Transparency = 1
	line.Parent = Effects.folder
	job:track(line)
	return line
end

function Effects.emitter(parent, color, rate)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color)
	emitter.Rate = rate
	emitter.Lifetime = NumberRange.new(1.2, 2.2)
	emitter.Speed = NumberRange.new(1, 4)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) })
	emitter.Transparency = NumberSequence.new(0.35, 1)
	emitter.LightEmission = 0.3
	emitter.Parent = parent
	return emitter
end

function Effects.floorBelow(position, model)
	local hit = workspace:Raycast(position, Vector3.new(0, -200, 0), Perception.rayParams(model))
	return hit and hit.Position or position - Vector3.new(0, Config.HoverHeight, 0)
end

---------------------------------------------------------------- ANIMATOR
-- One animator owns every joint of a rig. States and abilities only change
-- target values; critically damped springs blend them, so nothing snaps.
local Spring = {}
Spring.__index = Spring

function Spring.new(value, speed)
	return setmetatable({ value = value, velocity = 0, speed = speed }, Spring)
end

function Spring:Step(goal, dt, speed)
	local w = speed or self.speed
	local offset = self.value - goal
	local decay = math.exp(-w * dt)
	local temp = (self.velocity + w * offset) * dt
	self.value = goal + (offset + temp) * decay
	self.velocity = (self.velocity - w * temp) * decay
	return self.value
end

local StatePoses = {
	Dormant = { spin = 0.2, open = 0.05, align = 0, flap = 0.04, focus = 0, still = 0.3 },
	Floating = { spin = 1, open = 0.4, align = 0, flap = 0.12, focus = 0, still = 0 },
	Observing = { spin = 0.7, open = 0.45, align = 0.1, flap = 0.08, focus = 0.4, still = 0.2 },
	Detecting = { spin = 0.12, open = 1, align = 0.3, flap = 0.04, focus = 1, still = 0.3 },
	Judging = { spin = 0.45, open = 1, align = 0.75, flap = 0.08, focus = 1, still = 0.1 },
	Attacking = { spin = 1, open = 1, align = 0.8, flap = 0.1, focus = 1, still = 0 },
	Pursuing = { spin = 1.3, open = 1, align = 0.2, flap = 0.5, focus = 1, still = 0 },
	Returning = { spin = 0.8, open = 0.7, align = 0, flap = 0.22, focus = 0, still = 0 },
}

local function clampedLook(relative, maxYaw, maxPitch)
	if relative.Magnitude < 0.01 then
		return CFrame.identity
	end
	local unit = relative.Unit
	local yaw = math.clamp(math.atan2(-unit.X, -unit.Z), -maxYaw, maxYaw)
	local pitch = math.clamp(math.asin(math.clamp(unit.Y, -1, 1)), -maxPitch, maxPitch)
	return CFrame.fromOrientation(pitch, yaw, 0)
end

local Animator = {}
Animator.__index = Animator

function Animator.new(rig, seed)
	local random = Random.new(seed)
	local self = setmetatable({
		rig = rig, random = random, time = random:NextNumber(0, 100),
		spin = Spring.new(1, 2), open = Spring.new(0.1, 1.8), align = Spring.new(0, 2.2),
		flap = Spring.new(0.1, 2.5), focus = Spring.new(0, 2.5), still = Spring.new(0, 4),
		rings = {}, wings = {}, eyes = {},
		eyeRotation = CFrame.identity, glance = CFrame.identity, nextGlance = 0,
		lag = Vector3.zero,
	}, Animator)
	for i = 1, #rig.rings do
		self.rings[i] = {
			angle = random:NextNumber(0, 6), scale = Spring.new(1, 5), applied = 1,
			speed = ({ 0.55, -0.34, 0.2 })[i], variation = Spring.new(1, 0.8), goal = 1, nextChange = 0,
		}
	end
	for i = 1, #rig.wings do
		self.wings[i] = { phase = i * 1.7, rate = random:NextNumber(0.85, 1.15), open = Spring.new(0.1, 1.3 + i * 0.17) }
	end
	for i = 1, #rig.smallEyes do
		self.eyes[i] = { rotation = CFrame.identity, wander = CFrame.identity, nextWander = 0, delay = random:NextNumber(0.1, 1.1) }
	end
	return self
end

function Animator:SetRingScale(index, scale)
	local state = self.rings[index]
	if math.abs(state.applied - scale) < 0.002 then
		return
	end
	state.applied = scale
	local ring = self.rig.rings[index]
	for _, piece in ring.pieces do
		local radius = ring.radius * scale * Config.Scale
		piece.joint.C0 = CFrame.new(math.cos(piece.angle) * radius, math.sin(piece.angle) * radius, piece.z * Config.Scale) * piece.rotation
		if piece.segment then
			piece.segment.Size = Vector3.new(piece.length * scale, piece.thickness, piece.depth) * Config.Scale
		end
	end
end

-- info: state, pose (ability overrides), lookAt, velocity, stateTime
function Animator:Update(dt, info)
	self.time += dt
	local t = self.time
	local rig = self.rig
	local base = StatePoses[info.state]
	local pose = info.pose
	local function goal(key)
		if pose[key] ~= nil then
			return pose[key]
		end
		return base[key]
	end

	-- Detection ends in a brief moment of total stillness
	local stillGoal = goal("still")
	if info.state == "Detecting" and info.stateTime > Config.DetectTime * 0.65 then
		stillGoal = 1
	end
	local still = self.still:Step(stillGoal, dt)
	local motion = 1 - math.clamp(still, 0, 1) * 0.95
	local spin = self.spin:Step(goal("spin"), dt)
	local align = math.clamp(self.align:Step(goal("align"), dt), 0, 1)
	local open = self.open:Step(goal("open"), dt)
	local flap = self.flap:Step(goal("flap"), dt)
	local focus = math.clamp(self.focus:Step(goal("focus"), dt), 0, 1)

	for i, state in self.rings do
		local ring = rig.rings[i]
		if t >= state.nextChange then
			state.goal = self.random:NextNumber(0.6, 1.5)
			state.nextChange = t + self.random:NextNumber(3, 7)
		end
		state.angle += dt * state.speed * spin * motion * state.variation:Step(state.goal, dt)
		local wobble = (1 - align) * motion * 0.07
		ring.joint.Transform = CFrame.identity:Lerp(ring.joint.C0.Rotation:Inverse(), align)
			* CFrame.Angles(math.sin(t * 0.23 + i * 2) * wobble, math.cos(t * 0.19 + i) * wobble, state.angle)
		local scales = pose.expand
		self:SetRingScale(i, state.scale:Step(scales and scales[i] or 1, dt, pose.expandSpeed))
	end

	-- Central eye: small deliberate glances, or locked on its target
	if t >= self.nextGlance then
		self.glance = CFrame.fromOrientation(self.random:NextNumber(-0.18, 0.18), self.random:NextNumber(-0.35, 0.35), 0)
		self.nextGlance = t + self.random:NextNumber(1.8, 4.5)
	end
	local eyeGoal = self.glance
	if info.lookAt then
		local relative = rig.root.CFrame:PointToObjectSpace(info.lookAt)
		eyeGoal = eyeGoal:Lerp(clampedLook(relative, 1.1, 0.95), focus)
	end
	self.eyeRotation = self.eyeRotation:Lerp(eyeGoal, 1 - math.exp(-7 * dt))
	rig.eyeJoint.Transform = self.eyeRotation

	for i, state in self.eyes do
		local small = rig.smallEyes[i]
		if t >= state.nextWander then
			state.wander = CFrame.fromOrientation(self.random:NextNumber(-0.5, 0.5), self.random:NextNumber(-0.6, 0.6), 0)
			state.nextWander = t + self.random:NextNumber(0.8, 4)
		end
		local lookGoal = state.wander
		if info.lookAt and focus > state.delay * 0.35 and (info.stateTime > state.delay or info.state ~= "Detecting") then
			local frame = small.joint.Part0.CFrame * small.joint.C0
			lookGoal = clampedLook(frame:PointToObjectSpace(info.lookAt), 0.9, 0.9)
		end
		state.rotation = state.rotation:Lerp(lookGoal, 1 - math.exp(-9 * dt))
		small.joint.Transform = state.rotation
	end

	for i, state in self.wings do
		local wing = rig.wings[i]
		local side = math.cos(wing.angle) >= 0 and 1 or -1
		local unfolded = state.open:Step(open, dt)
		local folded = 1 - unfolded
		state.phase += dt * (1.1 + flap * 5) * state.rate * motion
		local beat = math.sin(state.phase) * flap
		local follow = math.sin(state.phase - 0.9) * flap
		wing.shoulder.Transform = CFrame.Angles(0, -folded * 0.75 + beat * 0.75, side * (beat * 0.22 - folded * 0.25))
		wing.elbow.Transform = CFrame.Angles(0, -folded * 0.55 + follow * 0.9, -side * folded * 1.15 + follow * 0.15)
	end

	-- Tendrils trail behind movement
	self.lag = self.lag:Lerp(rig.root.CFrame:VectorToObjectSpace(info.velocity), 1 - math.exp(-3 * dt))
	for i, chain in rig.tendrils do
		local angle = math.rad(i * 72 + 17)
		local drag = math.clamp((self.lag.X * -math.sin(angle) + self.lag.Y * math.cos(angle)) * -0.008, -0.2, 0.2)
		for n, joint in chain do
			local wave = math.sin(t * 1.15 - n * 0.75 + i * 1.9) * 0.09 * motion
			local depth = math.cos(t * 0.8 - n * 0.6 + i) * 0.07 * motion
			joint.Transform = CFrame.Angles(0, depth + math.clamp(self.lag.Z * 0.012, -0.2, 0.2), wave + drag)
		end
	end
end

function Animator.setFade(rig, fade)
	for _, part in rig.parts do
		part.LocalTransparencyModifier = fade
	end
end

---------------------------------------------------------------- STATE MACHINE
local StateMachine = {}
StateMachine.__index = StateMachine

-- Only these transitions are allowed, so incompatible behaviors cannot overlap
local Transitions = {
	Dormant = { Floating = true },
	Floating = { Dormant = true, Observing = true, Returning = true },
	Observing = { Floating = true, Detecting = true, Returning = true },
	Detecting = { Judging = true, Returning = true },
	Judging = { Attacking = true, Pursuing = true, Returning = true },
	Attacking = { Judging = true, Pursuing = true, Returning = true },
	Pursuing = { Judging = true, Returning = true },
	Returning = { Floating = true, Observing = true },
}

function StateMachine.new(initial)
	local changed = Cleaner:Add(Instance.new("BindableEvent"))
	return setmetatable({
		current = initial,
		enteredAt = os.clock(),
		changedEvent = changed,
		Changed = changed.Event, -- (newState, oldState): animations hook in here
	}, StateMachine)
end

function StateMachine:Elapsed()
	return os.clock() - self.enteredAt
end

function StateMachine:Set(new)
	local old = self.current
	if old == new or not Transitions[old][new] then
		return false
	end
	self.current = new
	self.enteredAt = os.clock()
	self.changedEvent:Fire(new, old)
	return true
end

---------------------------------------------------------------- AI
local Brain = {
	-- Later stages register abilities here: { name, cooldown, range, run = function(brain, target, done) }
	abilities = {},
	cooldowns = {},
	lastAbility = nil,
	velocity = Vector3.zero,
	lastSeen = 0,
	pose = {},
	illusions = {},
	clock = 0,
}

function Brain:PickAbility(distance)
	local choices = {}
	for _, ability in self.abilities do
		if distance <= ability.range and os.clock() >= (self.cooldowns[ability.name] or 0) then
			table.insert(choices, ability)
		end
	end
	if #choices > 1 then
		for i, ability in choices do
			if ability.name == self.lastAbility then
				table.remove(choices, i)
				break
			end
		end
	end
	return choices[math.random(math.max(#choices, 1))]
end

function Brain:Think()
	local machine, rig = self.machine, self.rig
	local state = machine.current
	local position = self.position
	local target = Perception.getTarget()
	local distance, visible = math.huge, false

	if target then
		distance = (target.root.Position - position).Magnitude
		visible = distance <= Config.PursuitDistance
			and Perception.hasLineOfSight(rig.model, position, target.root.Position)
		if visible then
			self.lastSeen = os.clock()
			self.lastKnown = target.root.Position
		end
	end
	self.target = target

	local lost = not target or distance > Config.PursuitDistance
		or os.clock() - self.lastSeen > Config.LoseSightTime
	local leashed = (position - self.home.Position).Magnitude > Config.LeashDistance

	if state == "Dormant" then
		if distance <= Config.ActivationDistance then
			machine:Set("Floating")
		end
	elseif state == "Floating" then
		if visible and distance <= Config.DetectionDistance then
			machine:Set("Observing")
		elseif distance > Config.ActivationDistance then
			machine:Set("Dormant")
		end
	elseif state == "Observing" then
		if not visible or distance > Config.DetectionDistance then
			machine:Set("Floating")
		elseif machine:Elapsed() >= Config.ObserveTime then
			machine:Set("Detecting")
		end
	elseif state == "Returning" then
		if visible and distance <= Config.DetectionDistance and not leashed then
			machine:Set("Observing")
		elseif (position - self.home.Position).Magnitude < 2 then
			machine:Set("Floating")
		end
	elseif lost or leashed then
		-- Covers death, reset, escape and breaking line of sight
		machine:Set("Returning")
	elseif state == "Detecting" then
		if machine:Elapsed() >= Config.DetectTime then
			machine:Set("Judging")
		end
	elseif state == "Judging" then
		if distance > Config.AttackRange then
			machine:Set("Pursuing")
		elseif visible and machine:Elapsed() >= Config.JudgeTime then
			local ability = self:PickAbility(distance)
			if ability and machine:Set("Attacking") then
				self.lastAbility = ability.name
				self.cooldowns[ability.name] = os.clock() + ability.cooldown
				self:Run(ability)
			end
		end
	elseif state == "Pursuing" then
		if visible and distance <= Config.AttackRange * 0.8 then
			machine:Set("Judging")
		end
	end
end

-- A job is one running ability. Cancelling it removes its temporary objects.
local Job = {}
Job.__index = Job

function Job.new()
	return setmetatable({ cancelled = false, items = {} }, Job)
end

function Job:track(item)
	table.insert(self.items, item)
	return item
end

function Job:during(seconds, step)
	local elapsed = 0
	while elapsed < seconds do
		local dt = RunService.Heartbeat:Wait()
		if self.cancelled then
			-- never resume a cancelled ability, so it cannot overwrite the pose
			coroutine.yield()
		end
		elapsed += dt
		if step then
			step(math.min(elapsed / seconds, 1), dt)
		end
	end
	return true
end

function Job:wait(seconds)
	return self:during(seconds)
end

function Job:destroy()
	self.cancelled = true
	for _, item in self.items do
		item:Destroy()
	end
	table.clear(self.items)
end

function Brain:Run(ability)
	local job = Job.new()
	self.job = job
	task.spawn(function()
		local ok, err = pcall(ability.run, self, job)
		if not ok then
			warn("[Unblinking]", ability.name, err)
		end
		local wasCancelled = job.cancelled
		job:destroy()
		if not wasCancelled and self.job == job then
			self.job = nil
			self.pose = {}
			self.machine:Set("Judging")
		end
	end)
end

function Brain:Cancel()
	if self.job then
		self.job:destroy()
		self.job = nil
	end
	self.pose = {}
end

function Brain:AddIllusion(position, duration, seed)
	local rig = buildModel(CFrame.new(position) * self.facing)
	rig.model.Name = "UnblinkingIllusion"
	Cleaner:Add(rig.model)
	Animator.setFade(rig, 1)
	table.insert(self.illusions, {
		rig = rig, animator = Animator.new(rig, seed * 977), position = position,
		born = os.clock(), duration = duration, seed = seed,
	})
end

function Brain:Animate(dt)
	self.clock += dt
	local machine, rig = self.machine, self.rig
	local lookAt = self.target and self.target.root.Position or self.lastKnown
	if machine.current == "Dormant" or machine.current == "Floating" or machine.current == "Returning" then
		lookAt = nil
	end
	if self.phase ~= "Active" then
		-- cinematic: the eye looks straight ahead
		lookAt = self.position + self.facing.LookVector * 60
	end

	local bob = Vector3.new(0, math.sin(self.clock * 0.9) * 0.7 + math.sin(self.clock * 0.37) * 0.35, 0)
	rig.root.CFrame = CFrame.new(self.position + bob) * self.facing
		* CFrame.Angles(self.pitch.value, 0, self.bank.value)

	self.animator:Update(dt, {
		state = machine.current, pose = self.pose, lookAt = lookAt,
		velocity = self.velocity, stateTime = machine:Elapsed(),
	})

	for i = #self.illusions, 1, -1 do
		local illusion = self.illusions[i]
		local age = os.clock() - illusion.born
		if age >= illusion.duration or machine.current == "Returning" then
			illusion.rig.model:Destroy()
			table.remove(self.illusions, i)
			continue
		end
		local sway = Vector3.new(
			math.sin(age * 0.7 + illusion.seed * 2) * 2, math.sin(age * 1.1 + illusion.seed) * 1.2, 0)
		local place = illusion.position + sway
		local facing = lookAt and CFrame.lookAt(place, Vector3.new(lookAt.X, place.Y, lookAt.Z)) or CFrame.new(place) * self.facing
		illusion.rig.root.CFrame = facing
		illusion.animator:Update(dt * (0.85 + illusion.seed * 0.13), {
			state = machine.current, pose = self.pose, lookAt = lookAt,
			velocity = Vector3.zero, stateTime = machine:Elapsed(),
		})
		local edge = math.min(age, illusion.duration - age)
		Animator.setFade(illusion.rig, 1 - math.clamp(edge, 0, 1) * 0.75)
	end

	-- Muted atmosphere while the entity is judging nearby
	local tense = (machine.current == "Judging" or machine.current == "Attacking" or machine.current == "Detecting") and 1 or 0
	Effects.presence += (tense - Effects.presence) * (1 - math.exp(-1.5 * dt))
	Effects.color.Saturation = -0.3 * Effects.presence
	Effects.color.Contrast = 0.08 * Effects.presence
end

-- Flight and Winged Pursuit: acceleration, braking, banking and wall sliding
function Brain:Move(dt)
	local state = self.machine.current
	local position = self.position

	local goal, topSpeed, acceleration = nil, Config.FlightSpeed, Config.Acceleration
	if state == "Pursuing" and self.lastKnown then
		local height = self.lastKnown.Y + Config.HoverHeight - 3
		local offset = Vector3.new(self.lastKnown.X - position.X, 0, self.lastKnown.Z - position.Z)
		if offset.Magnitude > Config.KeepDistance then
			goal = position + offset.Unit * (offset.Magnitude - Config.KeepDistance) + Vector3.new(0, height - position.Y, 0)
		end
		if self.winged then
			local ramp = math.clamp(self.machine:Elapsed() / Config.PursuitRamp, 0, 1)
			topSpeed += (Config.PursuitSpeed - Config.FlightSpeed) * ramp
			acceleration *= 1.5
		end
	elseif state == "Returning" then
		goal = self.home.Position
	end

	local desired = Vector3.zero
	if goal then
		local offset = goal - position
		if offset.Magnitude > 0.5 then
			desired = offset.Unit * math.min(topSpeed, math.sqrt(2 * acceleration * offset.Magnitude))
		end
	end

	local change = desired - self.velocity
	local limit = acceleration * dt
	if change.Magnitude > limit then
		change = change.Unit * limit
	end
	self.velocity += change

	local step = self.velocity * dt
	if step.Magnitude > 0.001 then
		local radius = 4 * Config.Scale
		local params = Perception.rayParams(self.rig.model)
		local hit = workspace:Spherecast(position, radius, step, params)
		if hit then
			self.velocity -= hit.Normal * self.velocity:Dot(hit.Normal)
			step = self.velocity * dt
			if step.Magnitude < 0.001 or workspace:Spherecast(position, radius, step, params) then
				self.velocity, step = Vector3.zero, Vector3.zero
			end
		end
	end
	self.position = position + step

	local look = state == "Returning" and self.home.Position or self.lastKnown
	local oldFacing = self.facing
	if look and state ~= "Dormant" and state ~= "Floating" then
		local flat = Vector3.new(look.X - position.X, 0, look.Z - position.Z)
		if flat.Magnitude > 1 then
			self.facing = oldFacing:Lerp(CFrame.lookAt(Vector3.zero, flat.Unit), 1 - math.exp(-Config.TurnRate * dt))
		end
	end

	local localVelocity = self.facing:VectorToObjectSpace(self.velocity)
	local turn = oldFacing.LookVector:Cross(self.facing.LookVector).Y / math.max(dt, 1 / 240)
	self.bank:Step(math.clamp(turn * 0.25 - localVelocity.X * 0.015, -0.4, 0.4), dt)
	self.pitch:Step(math.clamp(localVelocity.Z * 0.012, -0.3, 0.3), dt)
end

---------------------------------------------------------------- DAMAGE
local lastHit = 0

local function damage(amount)
	local target = Perception.getTarget()
	if not target or os.clock() - lastHit < Config.MinHitInterval then
		return false
	end
	lastHit = os.clock()
	target.humanoid:TakeDamage(amount)
	return true
end

local function flatDistance(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

---------------------------------------------------------------- ABILITIES
-- Every ability: anticipation, execution, recovery
local function register(name, run)
	local settings = Config.Abilities[name]
	table.insert(Brain.abilities, { name = name, cooldown = settings.Cooldown, range = settings.Range, run = run })
end

register("DivineGaze", function(brain, job)
	local c = Config.Abilities.DivineGaze
	Audio.play("Gaze")
	brain.pose = { align = 0.6, open = 0.75, spin = 0.35, flap = 0.14 }
	if not job:wait(c.Warn) then
		return
	end

	local highlight = job:track(Instance.new("Highlight"))
	highlight.FillColor = Palette.Gold
	highlight.OutlineColor = Palette.Ivory
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = Effects.folder

	brain.pose = { align = 0.95, open = 1, spin = 0.2, still = 0.4 }
	local exposure = 0
	job:during(c.Duration, function(_, dt)
		local target = Perception.getTarget()
		if not target then
			return
		end
		local seen = Perception.hasLineOfSight(brain.rig.model, brain.position, target.root.Position)
		exposure = math.max(exposure + (seen and dt or -dt * 1.5), 0)
		local amount = math.clamp(exposure / c.ExposeTime, 0, 1)
		highlight.Adornee = target.character
		highlight.FillTransparency = 1 - amount * 0.5
		highlight.OutlineTransparency = seen and 0.1 or 0.7
		if exposure >= c.ExposeTime then
			damage(c.Damage)
			Audio.play("Impact")
			exposure = 0
		end
	end)
	highlight:Destroy()
	brain.pose = { align = 0.4, open = 0.6, spin = 0.6 }
	job:wait(c.Recovery)
end)

register("JudgementRing", function(brain, job)
	local c = Config.Abilities.JudgementRing
	local center = Effects.floorBelow(brain.position, brain.rig.model)
	local limit = Effects.ring(job, Palette.PaleGray)
	local wave = Effects.ring(job, Palette.Gold)
	Audio.play("Ring")

	brain.pose = { align = 1, open = 0.9, spin = 2.4, expand = { 1.12, 1.2, 1.28 }, expandSpeed = 2.5 }
	if not job:during(c.Warn, function(a)
		limit(center, c.Radius, 0.6, 1 - a * 0.6)
	end) then
		return
	end

	local hit = false
	brain.pose = { align = 1, open = 1, spin = 3.2, flap = 0.25, expand = { 1.3, 1.4, 1.5 }, expandSpeed = 6 }
	job:during(c.Duration, function(a)
		local radius = 3 + (c.Radius - 3) * a
		wave(center, radius, 2.2, 0.35 + a * 0.3)
		local target = Perception.getTarget()
		if target and not hit and math.abs(flatDistance(target.root.Position, center) - radius) < 1.8
			and target.root.Position.Y - center.Y < 5.5 then -- jumping clears the wave
			hit = damage(c.Damage)
		end
	end)

	brain.pose = { align = 0.5, open = 0.7, spin = 0.5 }
	job:during(c.Recovery, function(a)
		limit(center, c.Radius, 0.6, 0.4 + a * 0.6)
		wave(center, c.Radius, 2.2, 0.65 + a * 0.35)
	end)
end)

register("CelestialCollapse", function(brain, job)
	local c = Config.Abilities.CelestialCollapse
	local center = Effects.floorBelow(brain.position, brain.rig.model)
	local limit = Effects.ring(job, Palette.PaleGray)
	local wave = Effects.ring(job, Palette.Ivory)
	local gather = job:track(Effects.emitter(brain.rig.eye, Palette.Gold, 0))
	Audio.play("Collapse")

	-- Outer ring moves first, the inner ring last
	local minimum = { 0.65, 0.6, 0.55 }
	if not job:during(c.Warn, function(a)
		local outer = math.clamp(a / 0.7, 0, 1)
		local middle = math.clamp((a - 0.15) / 0.7, 0, 1)
		local inner = math.clamp((a - 0.3) / 0.7, 0, 1)
		brain.pose = {
			align = 0.6 * a, open = 1 - 0.5 * a, spin = 0.5 + a * a * 4.5, flap = 0.05,
			expand = {
				1 - (1 - minimum[1]) * inner * inner,
				1 - (1 - minimum[2]) * middle * middle,
				1 - (1 - minimum[3]) * outer * outer,
			},
		}
		gather.Rate = a * 45
		limit(center, c.Radius, 0.6, 1 - a * 0.65)
	end) then
		return
	end
	gather.Rate = 0

	Audio.play("Impact")
	gather:Emit(60)
	brain.pose = { align = 1, open = 1.15, spin = 1.2, expand = { 1.25, 1.35, 1.45 }, expandSpeed = 14 }
	local hit = false
	job:during(c.Duration, function(a)
		local radius = c.Radius * (1 - (1 - a) * (1 - a))
		wave(center, radius, 3, a)
		local target = Perception.getTarget()
		if target and not hit and flatDistance(target.root.Position, center) <= radius
			and math.abs(target.root.Position.Y - center.Y) < 14
			and Perception.hasLineOfSight(brain.rig.model, brain.position, target.root.Position) then
			hit = damage(c.Damage)
			if hit then
				local away = (target.root.Position - center) * Vector3.new(1, 0, 1)
				away = away.Magnitude > 0.1 and away.Unit or Vector3.zAxis
				target.root.AssemblyLinearVelocity = away * c.Knockback + Vector3.new(0, c.Knockback * 0.5, 0)
			end
		end
	end)

	brain.pose = { align = 0.3, open = 0.6, spin = 0.4, expandSpeed = 2 }
	job:during(c.Recovery, function(a)
		limit(center, c.Radius, 0.6, 0.35 + a * 0.65)
	end)
end)

register("FalseHeaven", function(brain, job)
	local c = Config.Abilities.FalseHeaven
	Audio.play("Illusion")
	brain.pose = { align = 0.9, open = 0.2, spin = 2, still = 0.2 }
	if not job:wait(c.Warn) then
		return
	end

	local right = brain.facing.RightVector
	for i = 1, c.Count do
		local side = i % 2 == 0 and -1 or 1
		local offset = right * side * (22 + 8 * math.floor((i - 1) / 2))
		-- only where nothing solid lies between the entity and the image
		if not workspace:Raycast(brain.position, offset, Perception.rayParams(brain.rig.model)) then
			brain:AddIllusion(brain.position + offset, c.Duration, i)
		end
	end

	brain.pose = { align = 0.2, open = 1, spin = 0.8, flap = 0.2 }
	job:wait(c.Recovery)
end)

register("DivineVerdict", function(brain, job)
	local c = Config.Abilities.DivineVerdict
	local target = Perception.getTarget()
	if not target then
		return
	end
	Audio.play("Verdict")

	-- 1-3: rings stop and align, wings open, the eye fixes on its target
	brain.pose = { align = 1, open = 1.2, spin = 0, flap = 0.02, still = 0.7 }
	if not job:wait(c.Prepare) then
		return
	end

	-- 4: the symbol appears and follows briefly, then locks in place
	local outer = Effects.ring(job, Palette.Gold)
	local middle = Effects.ring(job, Palette.Ivory)
	local inner = Effects.ring(job, Palette.Gold)
	local lines = {}
	for i = 1, 6 do
		lines[i] = Effects.line(job, Palette.Ivory)
	end
	local center = Effects.floorBelow(target.root.Position, brain.rig.model)
	local function draw(time, transparency)
		outer(center, c.Radius, 0.5, transparency)
		middle(center, c.Radius * 0.66, 0.25, transparency)
		inner(center, c.Radius * 0.25, 0.4, transparency)
		for i, line in lines do
			local angle = i / 6 * math.pi * 2 + time * 0.5
			line.Size = Vector3.new(0.25, 0.1, c.Radius * 1.3)
			line.CFrame = CFrame.new(center + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, angle, 0)
				* CFrame.new(c.Radius * 0.25, 0, 0)
			line.Transparency = transparency
		end
	end
	if not job:during(c.Follow, function(a)
		local now = Perception.getTarget()
		if now then
			center = Effects.floorBelow(now.root.Position, brain.rig.model)
		end
		draw(a, 1 - a * 0.6)
	end) then
		return
	end

	-- 5: warning; the mark no longer moves, so it can be escaped
	if not job:during(c.Warn, function(a)
		draw(1 + a * a * 3, 0.4 - a * 0.25)
	end) then
		return
	end

	-- 6: column of light
	local column = job:track(Instance.new("Part"))
	column.Shape = Enum.PartType.Cylinder
	column.Anchored = true
	column.CanCollide = false
	column.CanQuery = false
	column.CanTouch = false
	column.CastShadow = false
	column.Material = Enum.Material.Neon
	column.Color = Palette.Ivory
	column.Parent = Effects.folder
	Audio.play("Impact")
	brain.pose = { align = 1, open = 1.3, spin = 1.6, flap = 0.3, expand = { 1.18, 1.22, 1.26 }, expandSpeed = 10 }

	local hit = false
	job:during(c.Duration, function(a)
		local width = c.Radius * 2 * math.min(a * 6, 1) * (1 - math.max(a - 0.6, 0) * 1.5)
		column.Size = Vector3.new(120, width, width)
		column.CFrame = CFrame.new(center + Vector3.new(0, 60, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		column.Transparency = 0.5 + a * 0.5
		draw(4, 0.15 + a * 0.85)
		local now = Perception.getTarget()
		if now and not hit and a < 0.4 and flatDistance(now.root.Position, center) <= c.Radius
			and math.abs(now.root.Position.Y - center.Y) < 40 then
			hit = damage(c.Damage)
		end
	end)
	column:Destroy()

	-- 7-8: recovery
	brain.pose = { align = 0.6, open = 0.8, spin = 0.25 }
	job:wait(c.Recovery)
end)

---------------------------------------------------------------- CELESTIAL PORTAL + HEAVEN VIEWPORT
local Portal = (function()
local Config = {
	Portal = { Segments = 40, Parallax = 7, MaxDistance = 450 }, -- lower Segments on weak phones
	Colors = {
		Gold = Color3.fromRGB(214, 184, 118), PaleGold = Color3.fromRGB(240, 221, 170),
		Ivory = Color3.fromRGB(244, 238, 222), White = Color3.fromRGB(255, 252, 242),
		Haze = Color3.fromRGB(246, 232, 204),
	},
}
local C = Config.Colors

local HeavenWorld = {}
HeavenWorld.__index = HeavenWorld

-- ViewportFrame không có Atmosphere, nên giả lập sương bằng cách pha màu theo độ sâu
local function haze(color, z)
	local f = math.clamp((-z - 80) / 750, 0, 0.82)
	return color:Lerp(C.Haze, f)
end

local function part(parent, size, cf, color, shape)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.SmoothPlastic
	p.Size = size
	p.CFrame = cf
	p.Color = haze(color, cf.Position.Z)
	if shape == "Sphere" then
		local m = Instance.new("SpecialMesh")
		m.MeshType = Enum.MeshType.Sphere
		m.Parent = p
	elseif shape == "Cylinder" then
		-- trục của Cylinder là X, nên xoay cho đứng
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(size.Y, size.X, size.Z)
		p.CFrame = cf * CFrame.Angles(0, 0, math.rad(90))
	end
	p.Parent = parent
	return p
end

local function pillar(parent, pos, height, width)
	part(parent, Vector3.new(width * 1.6, 2, width * 1.6), CFrame.new(pos + Vector3.new(0, 1, 0)), C.Ivory)
	part(parent, Vector3.new(width, height, width), CFrame.new(pos + Vector3.new(0, height / 2, 0)), C.White, "Cylinder")
	part(parent, Vector3.new(width * 1.25, 1, width * 1.25), CFrame.new(pos + Vector3.new(0, height - 2, 0)), C.Gold, "Cylinder")
	part(parent, Vector3.new(width * 1.7, 2.5, width * 1.7), CFrame.new(pos + Vector3.new(0, height + 1, 0)), C.Ivory)
end

local function gate(parent, pos, scale)
	local half, h = 26 * scale, 62 * scale
	for _, side in ipairs({ -1, 1 }) do
		pillar(parent, pos + Vector3.new(side * half, 0, 0), h, 8 * scale)
		for i = 1, 4 do -- cánh cổng vàng mở hé
			local x = side * (half - 4 * i * scale)
			part(parent, Vector3.new(0.9 * scale, h * (0.62 + i * 0.05), 0.9 * scale),
				CFrame.new(pos + Vector3.new(x, h * (0.31 + i * 0.025), i * 2 * scale)), C.Gold)
		end
	end
	local prev
	for i = 0, 14 do -- vòm
		local a = math.pi * i / 14
		local point = pos + Vector3.new(math.cos(a) * half, h + math.sin(a) * half * 0.7, 0)
		if prev then
			part(parent, Vector3.new(3.5 * scale, 4 * scale, (point - prev).Magnitude + 1),
				CFrame.lookAt((point + prev) / 2, point), C.PaleGold)
		end
		prev = point
	end
end

local function temple(parent, pos, scale)
	for step = 0, 2 do
		part(parent, Vector3.new(90 - step * 12, 4, 50 - step * 8) * scale,
			CFrame.new(pos + Vector3.new(0, step * 4 * scale, 0)), C.Ivory)
	end
	for i = -3, 3 do
		pillar(parent, pos + Vector3.new(i * 9 * scale, 10 * scale, 10 * scale), 30 * scale, 4 * scale)
	end
	part(parent, Vector3.new(66, 5, 30) * scale, CFrame.new(pos + Vector3.new(0, 45 * scale, 4 * scale)), C.White)
	part(parent, Vector3.new(30, 22, 30) * scale, CFrame.new(pos + Vector3.new(0, 50 * scale, 0)), C.PaleGold, "Sphere")
	part(parent, Vector3.new(2, 24, 2) * scale, CFrame.new(pos + Vector3.new(0, 70 * scale, 0)), C.Gold)
end

function HeavenWorld.new(surfaceGui)
	local self = setmetatable({}, HeavenWorld)
	local rng = Random.new(7) -- seed cố định: mọi client thấy cùng một thế giới

	local sky = Instance.new("Frame")
	sky.Size = UDim2.fromScale(1, 1)
	sky.BorderSizePixel = 0
	sky.BackgroundColor3 = Color3.new(1, 1, 1)
	sky.Parent = surfaceGui
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(196, 207, 222)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 244, 214)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 222, 204)),
	})
	grad.Parent = sky

	local view = Instance.new("ViewportFrame")
	view.Size = UDim2.fromScale(1, 1)
	view.BackgroundTransparency = 1
	view.Ambient = Color3.fromRGB(184, 170, 148)
	view.LightColor = Color3.fromRGB(255, 232, 190)
	view.LightDirection = Vector3.new(-0.4, -0.8, -0.45)
	view.ZIndex = 2
	view.Parent = surfaceGui

	for _, gui in ipairs({ sky, view }) do
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = gui
	end

	local world = Instance.new("WorldModel")
	world.Parent = view
	local camera = Instance.new("Camera")
	camera.FieldOfView = 68
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 34, 0), Vector3.new(0, 36, -160))
	camera.Parent = view
	view.CurrentCamera = camera

	self.sky, self.view, self.camera = sky, view, camera
	self.clouds, self.floaters, self.clock = {}, {}, 0

	-- Đại lộ trắng và các hàng cột dẫn vào chiều sâu
	for i = 0, 9 do
		local z = -40 - i * 38
		part(world, Vector3.new(34, 3, 36), CFrame.new(0, -2, z), C.Ivory)
		part(world, Vector3.new(3, 0.6, 36), CFrame.new(0, -0.2, z), C.PaleGold)
		if i % 2 == 0 then
			pillar(world, Vector3.new(-23, -2, z), 34, 5)
			pillar(world, Vector3.new(23, -2, z), 34, 5)
		end
	end
	gate(world, Vector3.new(0, 0, -150), 0.85)
	gate(world, Vector3.new(0, 0, -370), 1.25)
	temple(world, Vector3.new(0, 4, -540), 1.5)
	temple(world, Vector3.new(-190, 0, -380), 0.9)
	temple(world, Vector3.new(210, 12, -440), 1)

	-- Chân trời rực sáng
	for i, d in ipairs({ 260, 170, 90 }) do
		local p = part(world, Vector3.new(d, d, 2), CFrame.new(0, 80, -850 + i * 4), C.White, "Sphere")
		p.Material = Enum.Material.Neon
		p.Color = C.Haze:Lerp(C.White, i / 3)
		p.Transparency = 0.72 - i * 0.18
	end

	-- Đảo nổi có cột
	for i = 1, 8 do
		local side = (i % 2 == 0) and 1 or -1
		local pos = Vector3.new(side * rng:NextNumber(70, 200), rng:NextNumber(35, 130), -rng:NextNumber(130, 520))
		local model = Instance.new("Model")
		part(model, Vector3.new(26, 4, 20), CFrame.new(pos), C.Ivory)
		part(model, Vector3.new(20, 14, 16), CFrame.new(pos - Vector3.new(0, 8, 0)), C.PaleGold, "Sphere")
		for k = -1, 1 do
			pillar(model, pos + Vector3.new(k * 8, 2, 0), rng:NextNumber(10, 22), 2.4)
		end
		model.WorldPivot = CFrame.new(pos)
		model.Parent = world
		table.insert(self.floaters, { model = model, base = CFrame.new(pos), phase = rng:NextNumber(0, 6) })
	end

	-- Biển mây: 3 lớp, trôi và cuộn vòng nên không bao giờ hết
	for i = 1, 100 do
		local z = -rng:NextNumber(30, 700)
		local x = rng:NextNumber(-420, 420)
		local y = rng:NextNumber(-24, -7)
		if i > 85 then y = rng:NextNumber(90, 190) end -- mây cao
		local size = Vector3.new(rng:NextNumber(50, 120), rng:NextNumber(10, 24), rng:NextNumber(35, 70))
		if i > 85 then size = size * 0.6 end
		local p = part(world, size, CFrame.new(x, y, z), C.White, "Sphere")
		p.Transparency = (i > 85) and 0.45 or rng:NextNumber(0.02, 0.2)
		table.insert(self.clouds, { p = p, x = x, y = y, z = z, speed = rng:NextNumber(1.2, 4) })
	end
	return self
end

function HeavenWorld:update(dt, t, viewerLocal)
	self.clock = self.clock + dt
	if viewerLocal and viewerLocal.Magnitude > 0.1 then
		local u = viewerLocal.Unit
		local k = Config.Portal.Parallax
		local goal = Vector3.new(-u.X * k + math.sin(t * 0.13) * 1.2, 34 + u.Y * k * 0.6, 0)
		local pos = self.camera.CFrame.Position:Lerp(goal, 1 - math.exp(-4 * dt))
		self.camera.CFrame = CFrame.lookAt(pos, Vector3.new(0, 36, -160))
	end
	if self.clock < 1 / 20 then return end -- môi trường chỉ cần 20 Hz
	self.clock = 0
	for _, c in ipairs(self.clouds) do
		local x = ((c.x + t * c.speed + 420) % 840) - 420
		c.p.CFrame = CFrame.new(x, c.y, c.z)
	end
	for _, f in ipairs(self.floaters) do
		f.model:PivotTo(f.base * CFrame.new(0, math.sin(t * 0.35 + f.phase) * 3, 0)
			* CFrame.Angles(0, math.sin(t * 0.08 + f.phase) * 0.12, 0))
	end
end

function HeavenWorld:setReveal(v)
	self.sky.BackgroundTransparency = 1 - v
	self.view.ImageTransparency = 1 - v
	self.view.Visible = v > 0.01
	self.sky.Visible = v > 0.01
end

local TAU = math.pi * 2
local SPARK = "rbxasset://textures/particles/sparkles_main.dds"

local Portal = {}
Portal.__index = Portal

local function newPart(parent, color, neon)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = neon and Enum.Material.Neon or Enum.Material.Metal
	p.Color = color
	p.Transparency = 1
	p.Parent = parent
	return p
end

-- place(self, t) trả về CFrame trong hệ toạ độ cổng (mặt trước là -Z)
function Portal:add(size, color, neon, order, trans, place, layer)
	local piece = {
		part = newPart(self.folder, color, neon),
		size = size, color = color, order = order, trans = trans, place = place, layer = layer,
	}
	table.insert(self.pieces, piece)
	return piece
end

local function radial(a, radius, z)
	return CFrame.new(math.cos(a) * radius, math.sin(a) * radius, z) * CFrame.Angles(0, 0, a)
end

function Portal.new(radius)
	local self = setmetatable({}, Portal)
	local R = radius
	self.radius = R
	self.pieces, self.parts, self.cframes = {}, {}, {}
	self.spin = { 0, 0, 0, 0 }
	self.acc = 0

	local folder = Instance.new("Folder")
	folder.Name = "CelestialPortal"
	folder.Parent = workspace
	self.folder = folder

	-- 4 vòng đồng tâm: bán kính, độ dày, độ sâu, màu, neon
	local rings = {
		{ 1.02, 0.055, -0.5, C.PaleGold, true },
		{ 1.13, 0.085, 0.0, C.Gold, false },
		{ 1.25, 0.025, -0.3, C.Ivory, true },
		{ 1.38, 0.060, 0.3, C.Gold, false },
	}
	for layer, r in ipairs(rings) do
		local n = Config.Portal.Segments
		for k = 0, n - 1 do
			local rr = R * r[1]
			local size = Vector3.new(R * r[2], TAU * rr / n * 1.04, 0.5)
			self:add(size, r[4], r[5], (layer - 1) * 0.12 + (k / n) * 0.5, 0, function(s)
				return radial(k / n * TAU + s.spin[layer], rr, r[3])
			end, layer)
		end
	end
	-- Vạch khắc cổ trên vòng 2
	for k = 0, 23 do
		self:add(Vector3.new(R * 0.06, R * 0.012, 0.2), C.White, true, 0.3 + k / 80, 0.15, function(s)
			return radial(k / 24 * TAU + s.spin[2], R * 1.13, -0.35)
		end, 2)
	end
	-- 8 tháp nhọn trang trí quay chậm
	for k = 0, 7 do
		local function base(s) return radial(k / 8 * TAU + s.spin[4] * 0.6, R * 1.5, 0.2) end
		self:add(Vector3.new(R * 0.2, R * 0.07, 0.7), C.Ivory, false, 0.55 + k / 40, 0, base)
		self:add(Vector3.new(R * 0.09, R * 0.09, 0.5), C.Gold, false, 0.6 + k / 40, 0, function(s)
			return base(s) * CFrame.new(R * 0.14, 0, 0) * CFrame.Angles(0, 0, math.rad(45))
		end)
		self:add(Vector3.new(R * 0.24, R * 0.012, 0.2), C.PaleGold, true, 0.65 + k / 40, 0.2, function(s)
			return base(s) * CFrame.new(R * 0.3, 0, 0)
		end)
	end
	-- Kiến trúc tĩnh: hai trụ hai bên và đỉnh vương miện
	for _, side in ipairs({ -1, 1 }) do
		local x = side * R * 1.68
		self:add(Vector3.new(R * 0.14, R * 1.7, 1.2), C.Ivory, false, 0.45, 0, function() return CFrame.new(x, -R * 0.15, 1) end)
		for _, y in ipairs({ -1, -0.62, 0.45, 0.72 }) do
			self:add(Vector3.new(R * 0.22, R * 0.07, 1.5), C.Gold, false, 0.55, 0, function() return CFrame.new(x, R * y, 1) end)
		end
		self:add(Vector3.new(R * 0.1, R * 0.1, 1), C.PaleGold, true, 0.75, 0.1, function()
			return CFrame.new(x, R * 0.88, 1) * CFrame.Angles(0, 0, math.rad(45))
		end)
	end
	for i = -3, 3 do
		local h = R * (0.42 - math.abs(i) * 0.09)
		self:add(Vector3.new(R * 0.035, h, 0.4), C.Gold, false, 0.7 + math.abs(i) * 0.04, 0, function()
			return CFrame.new(i * R * 0.11, R * 1.66 + h / 2 - math.abs(i) * R * 0.035, 0.8)
		end)
	end
	-- 10 ngôi sao nhỏ bay quanh
	for k = 0, 9 do
		self:add(Vector3.one * R * 0.035, C.White, true, 0.8, 0.1, function(s, t)
			local a = k / 10 * TAU + t * (0.16 + (k % 3) * 0.05)
			local rr = R * (1.62 + 0.08 * math.sin(t * 0.7 + k))
			return radial(a, rr, -1 - math.sin(t * 0.9 + k * 2)) * CFrame.Angles(math.rad(45), t, math.rad(45))
		end)
	end
	-- Gợn năng lượng lan ra (giả lập biến dạng không gian)
	for k = 0, 35 do
		local piece = self:add(Vector3.new(0.15, TAU * R / 36, 0.05), C.White, true, 0.9, 0.82, function(_, t)
			local q = (t * 0.22) % 1
			return radial(k / 36 * TAU, R * (0.55 + q * 0.5) + math.sin(k * 3 + t * 2) * 0.25, -0.8)
		end)
		piece.ripple = true
	end
	for _, piece in ipairs(self.pieces) do table.insert(self.parts, piece.part) end

	-- Mặt cổng: SurfaceGui chứa ViewportFrame
	local disc = newPart(folder, C.White, false)
	disc.Name = "Gateway"
	disc.Size = Vector3.new(R * 2, R * 2, 0.2)
	self.disc = disc
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(1024, 1024)
	gui.LightInfluence = 0
	gui.Parent = disc
	self.world = HeavenWorld.new(gui)

	local light = Instance.new("PointLight")
	light.Color = C.PaleGold
	light.Range = math.min(R * 2.5, 60)
	light.Brightness = 0
	light.Shadows = false
	light.Parent = disc
	self.light = light

	self.emitters, self.beams, self.symbols = {}, {}, {}
	local glyphs = { "✦", "◈", "☉", "✧", "✶", "◇" }
	for k = 0, 11 do
		local a = k / 12 * TAU
		local att = Instance.new("Attachment")
		att.Position = Vector3.new(math.cos(a) * R * 1.1, math.sin(a) * R * 1.1, -0.6)
		att.Parent = disc

		local e = Instance.new("ParticleEmitter")
		e.Texture = SPARK
		e.Color = ColorSequence.new(C.White, C.Gold)
		e.LightEmission = 0.7
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.3, 0.45), NumberSequenceKeypoint.new(1, 0) })
		e.Lifetime = NumberRange.new(2, 3.5)
		e.Speed = NumberRange.new(0.4, 1.4)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Acceleration = Vector3.new(0, 0.35, 0)
		e.Rate = 0
		e.Parent = att
		table.insert(self.emitters, e)

		if k % 2 == 0 then
			local tip = Instance.new("Attachment")
			tip.Position = Vector3.new(math.cos(a) * R * 1.95, math.sin(a) * R * 1.95, -R * 0.35)
			tip.Parent = disc
			local beam = Instance.new("Beam")
			beam.Attachment0, beam.Attachment1 = att, tip
			beam.Color = ColorSequence.new(C.PaleGold)
			beam.Width0, beam.Width1 = R * 0.04, R * 0.22
			beam.LightEmission = 1
			beam.FaceCamera = true
			beam.Parent = disc
			table.insert(self.beams, beam)

			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromScale(R * 0.16, R * 0.16)
			bb.StudsOffsetWorldSpace = Vector3.new(0, 0, 0)
			bb.LightInfluence = 0
			bb.Parent = att
			bb.Adornee = att
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.TextScaled = true
			label.Text = glyphs[k / 2 + 1]
			label.TextColor3 = C.PaleGold
			label.TextTransparency = 1
			label.Parent = bb
			table.insert(self.symbols, label)
		end
	end
	return self
end

-- s = { open = 0..1, view = 0..1, boost = 0..1 }
function Portal:update(dt, t, cf, s)
	local camera = workspace.CurrentCamera
	local far = camera and (camera.CFrame.Position - cf.Position).Magnitude > Config.Portal.MaxDistance

	-- tích phân góc quay để đổi tốc độ mà không bị giật
	local mult = (0.25 + 0.75 * s.open) * (1 + s.boost * 3)
	local speeds = { 0.12, -0.075, 0.2, -0.04 }
	for i = 1, 4 do self.spin[i] = self.spin[i] + speeds[i] * mult * dt end

	self.disc.CFrame = cf
	self.acc = self.acc + dt
	if far and self.acc < 1 / 10 then return end
	self.acc = 0

	local pulse = math.max(0, math.sin(t * 0.9)) ^ 8
	local wave = (t * (0.9 + s.boost * 2.5)) % TAU
	for i, piece in ipairs(self.pieces) do
		local v = math.clamp(s.open * 1.9 - piece.order, 0, 1)
		v = v * v * (3 - 2 * v)
		local local_ = piece.place(self, t)
		self.cframes[i] = cf * local_
		local p = piece.part
		local changed = v ~= piece.v -- chỉ ghi thuộc tính khi thật sự đổi
		piece.v = v
		if changed then p.Size = piece.size * math.max(v, 0.05) end
		local trans = piece.trans
		if piece.ripple then
			local q = (t * 0.22) % 1
			trans = 1 - math.sin(q * math.pi) * (0.14 + s.boost * 0.25)
		end
		if changed or piece.ripple then p.Transparency = 1 - (1 - trans) * v end
		if piece.layer then
			local a = math.atan2(local_.Y, local_.X)
			local d = math.abs((a - wave + math.pi) % TAU - math.pi)
			local glow = math.max(0, 1 - d / 0.7)
			p.Color = piece.color:Lerp(C.White, math.clamp(glow * (0.35 + s.boost * 0.65) + pulse * 0.2, 0, 1))
		end
	end
	workspace:BulkMoveTo(self.parts, self.cframes, Enum.BulkMoveMode.FireCFrameChanged)

	self.light.Brightness = s.open * (0.8 + pulse * 0.4 + s.boost * 1.2)
	for _, e in ipairs(self.emitters) do
		e.Rate = far and 0 or s.open * (2 + s.boost * 5)
	end
	local beamAlpha = s.open * (0.1 + pulse * 0.05 + s.boost * 0.18)
	for _, b in ipairs(self.beams) do
		b.Transparency = NumberSequence.new(1 - beamAlpha, 1)
	end
	local symbolAlpha = s.open * s.boost
	for i, label in ipairs(self.symbols) do
		label.TextTransparency = 1 - symbolAlpha * (0.55 + 0.45 * math.sin(t * 5 + i * 1.3))
	end

	self.world:setReveal(far and 0 or s.view)
	if not far and s.view > 0.01 and camera then
		self.world:update(dt, t, cf:PointToObjectSpace(camera.CFrame.Position))
	end
end

function Portal:burst(n)
	for _, e in ipairs(self.emitters) do e:Emit(n) end
end

function Portal:destroy()
	self.folder:Destroy()
end

return Portal
end)()

---------------------------------------------------------------- SPAWN POINT
local function spawnPoint()
	local character = localPlayer.Character or localPlayer.CharacterAdded:Wait()
	local root = character:WaitForChild("HumanoidRootPart")

	-- nếu có nhiều Floor trùng tên thì chọn cái gần bạn nhất
	local floor, best = nil, math.huge
	for _, item in workspace:GetDescendants() do
		if item.Name == Config.Floor or item:GetFullName() == "Workspace." .. Config.Floor then
			local part = item
			if item:IsA("Model") then
				part = item.PrimaryPart
			end
			if part and part:IsA("BasePart") then
				local distance = (part.Position - root.Position).Magnitude
				if distance < best then
					floor, best = part, distance
				end
			end
		end
	end
	if not floor then
		warn("[Unblinking] Không tìm thấy Floor:", Config.Floor)
		return nil
	end

	local cf, size = floor.CFrame, floor.Size
	local top = cf.Position.Y + (math.abs(cf.RightVector.Y) * size.X
		+ math.abs(cf.UpVector.Y) * size.Y
		+ math.abs(cf.LookVector.Y) * size.Z) / 2

	local angle = math.random() * math.pi * 2
	local radius = math.sqrt(math.random()) * Config.SpawnRadius
	local position = Vector3.new(
		cf.Position.X + math.cos(angle) * radius,
		top + Config.HoverHeight,
		cf.Position.Z + math.sin(angle) * radius)

	local look = Vector3.new(root.Position.X, position.Y, root.Position.Z)
	if (look - position).Magnitude < 0.1 then
		look = position + Vector3.zAxis
	end
	return CFrame.lookAt(position, look)
end

---------------------------------------------------------------- SPAWN / DESPAWN
local Cine = {}
Brain.phase = "Gone" -- Gone, Spawning, Active, Despawning

local function ramp(t, a, b)
	local q = math.clamp((t - a) / (b - a), 0, 1)
	return TweenService:GetValue(q, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
end

-- a part and everything jointed below it
local function collect(part, list)
	list = list or {}
	table.insert(list, part)
	for _, joint in part:GetChildren() do
		if joint:IsA("JointInstance") and joint.Part0 == part and joint.Part1 then
			collect(joint.Part1, list)
		end
	end
	return list
end

local function setAlpha(list, alpha)
	for _, part in list do
		part.LocalTransparencyModifier = 1 - alpha
	end
end

local function forceState(state)
	Brain.machine.current = state
	Brain.machine.enteredAt = os.clock()
	Brain.rig.model:SetAttribute("State", state)
end

function Cine.apply(tendril, eye, wing, ring)
	local groups = Cine.groups
	setAlpha(groups.eye, eye)
	for _, list in groups.tendrils do
		setAlpha(list, tendril)
	end
	for i, list in groups.wings do -- one wing after another
		setAlpha(list, math.clamp(wing * 2 - (i - 1) / 5, 0, 1))
	end
	for i, list in groups.rings do
		setAlpha(list, math.clamp(ring * 1.6 - (i - 1) * 0.3, 0, 1))
	end
	for _, child in Brain.rig.eye:GetChildren() do
		if child:IsA("ParticleEmitter") or child:IsA("Light") then
			child.Enabled = eye > 0.6
		end
	end
end

local function cue(t, at, name)
	if t >= at and not Cine.cues[at] then
		Cine.cues[at] = true
		Audio.play(name)
	end
end

function Cine.spawn()
	if Brain.phase ~= "Gone" or Cine.busy then
		return
	end
	Cine.busy = true
	local home = spawnPoint() -- may wait for the character
	if not home then
	environment.StopUnblinking()
	return
end
	if Cine.stopped then
		return
	end
	local rig = buildModel(home)
	Cleaner:Add(rig.model)

	Brain.rig, Brain.home, Brain.position, Brain.facing = rig, home, home.Position, home.Rotation
	Brain.velocity, Brain.lastKnown, Brain.target, Brain.lastSeen = Vector3.zero, nil, nil, 0
	Brain.cooldowns, Brain.lastAbility, Brain.pose = {}, nil, {}
	Brain.bank, Brain.pitch = Spring.new(0, 3), Spring.new(0, 3)
	Brain.animator = Animator.new(rig, 1)
	-- start folded and aligned, so the springs can unfold it
	local a = Brain.animator
	a.open.value, a.align.value, a.spin.value, a.flap.value = 0, 1, 0, 0
	for _, wing in a.wings do
		wing.open.value = 0
	end
	forceState("Dormant")

	Audio.init(rig.eye)
	Effects.emitter(rig.eye, Palette.Ivory, 3)

	local groups = { eye = collect(rig.eye), wings = {}, rings = {}, tendrils = {} }
	for i, wing in rig.wings do
		groups.wings[i] = collect(wing.shoulder.Part1)
	end
	for i, ring in rig.rings do
		groups.rings[i] = collect(ring.hub)
	end
	for i, chain in rig.tendrils do
		groups.tendrils[i] = collect(chain[1].Part1)
	end
	Cine.groups = groups

	-- portal size follows the model scale
	Cine.radius = 18 * Config.Scale
	Cine.distance = 16 * Config.Scale + 1
	Cine.portal = Portal.new(Cine.radius)
	Cleaner:Add(Cine.portal.folder)
	Cine.anchor, Cine.back = home, home.Rotation
	Cine.cf = home * CFrame.new(0, 1.5, Cine.distance)
	Cine.t, Cine.cues, Cine.motes = 0, {}, {}
	Brain.phase = "Spawning"
	Cine.busy = false
	Cine.apply(0, 0, 0, 0)
end

function Cine.despawn()
	if Brain.phase ~= "Active" then -- only once the arrival has finished
		return
	end
	Brain:Cancel()
	for _, illusion in Brain.illusions do
		illusion.rig.model:Destroy()
	end
	table.clear(Brain.illusions)
	Brain.velocity = Vector3.zero
	forceState("Dormant")
	Cine.anchor = CFrame.new(Brain.position) * Brain.facing
	Cine.t, Cine.cues = 0, {}
	Brain.phase = "Despawning"
end

local function makeMotes()
	local rng = Random.new()
	local parts = Brain.rig.parts
	for _ = 1, 30 do
		local source = parts[rng:NextInteger(1, #parts)]
		local p = Instance.new("Part")
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * rng:NextNumber(0.15, 0.35)
		p.Material = Enum.Material.Neon
		p.Color = Color3.fromRGB(240, 221, 170)
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.Transparency = 1
		p.Parent = Cine.portal.folder
		table.insert(Cine.motes, { part = p, source = source, delay = rng:NextNumber(0, 1),
			bend = rng:NextUnitVector() * rng:NextNumber(2, 6) })
	end
end

-- runs before the animator: moves the entity and chooses its pose
function Cine.drive(dt)
	if Brain.phase == "Active" then
		return
	end
	Cine.t += dt
	local t = Cine.t
	local anchor = Cine.anchor
	local forward = anchor.LookVector
	local old = Brain.position

	if Brain.phase == "Spawning" then
		cue(t, 0, "PortalForm")
		cue(t, 3.6, "PortalOpen")
		cue(t, 4.2, "Materialize")
		cue(t, 6.6, "Wings")
		Brain.position = anchor.Position - forward * Cine.distance * 0.5 * (1 - ramp(t, 4.2, 7.6))
		Brain.pose = {
			open = t < 6.6 and 0 or (t < 8.4 and 0.75 or 0.4),
			align = t < 7.6 and 1 or 0,
			spin = t < 7.6 and 0 or 1,
			flap = t < 6.6 and 0 or 0.12,
			focus = (t > 5.4 and t < 8.4) and 1 or 0,
			still = 0,
		}
		if t >= 9 then
			Brain.phase = "Active"
			Brain.position, Brain.pose = anchor.Position, {}
			Audio.play("Ambient")
			Audio.play("Hum")
			if Config.DebugStates then
				print("[Unblinking] spawn complete")
			end
		end
	else
		cue(t, 0, "Despawn")
		cue(t, 1.2, "Wings")
		cue(t, 2.2, "PortalOpen")
		cue(t, 6.2, "PortalClose")
		local lead = -math.sin(math.clamp((t - 2) / 1.4, 0, 1) * math.pi) * 0.8 -- anticipation
		Brain.position = anchor.Position - forward * ((Cine.distance + 1) * ramp(t, 2.8, 6) + lead)
		Brain.pose = {
			open = t < 1.2 and 0.6 or 0,
			align = t < 1.8 and 0.3 or 1,
			spin = t < 1.8 and 0.6 or 0,
			flap = 0.02,
			focus = 1,
			still = 0,
		}
		if t >= 3.9 and #Cine.motes == 0 then
			makeMotes()
		end
	end
	Brain.velocity = (Brain.position - old) / math.max(dt, 1 / 240) -- drives tendril lag
end

-- runs after the animator: portal, fading, particles
function Cine.render(dt)
	local t = Cine.t
	local s = { open = 1, view = 1, boost = 0 }
	if Brain.phase == "Spawning" then
		s.open = ramp(t, 0.8, 3.8)
		s.view = ramp(t, 2.6, 4.4)
		s.boost = ramp(t, 2.8, 4.2) * (1 - ramp(t, 7.2, 9))
		Cine.apply(ramp(t, 4.2, 5.6), ramp(t, 4.8, 6.2), ramp(t, 6, 8), ramp(t, 7.2, 8.8))
		if t >= 3.6 and not Cine.cues.burst then
			Cine.cues.burst = true
			Cine.portal:burst(10)
		end
		Cine.wasHidden = true
	elseif Brain.phase == "Despawning" then
		s.boost = ramp(t, 2.2, 3.4) * (1 - ramp(t, 6.2, 7.2))
		s.view = 1 - ramp(t, 6.8, 7.7)
		s.open = 1 - ramp(t, 6.2, 7.9)
		Cine.apply(1 - ramp(t, 3.6, 5), 1 - ramp(t, 5.2, 6), 1 - ramp(t, 4, 5.4), 1 - ramp(t, 4.6, 5.8))
	else
		if Cine.wasHidden then
			Cine.apply(1, 1, 1, 1)
			Cine.wasHidden = false
		end
		s.boost = Brain.machine.current == "Attacking" and 0.8 or 0
	end
	Cine.boost = (Cine.boost or 0) + (s.boost - (Cine.boost or 0)) * (1 - math.exp(-5 * dt))
	s.boost = Cine.boost

	-- frozen during the cinematics, following the entity otherwise
	local frame = Brain.phase == "Active" and Brain.rig.root.CFrame or Cine.anchor
	local goal = frame.Rotation
	Cine.back = Cine.back:Lerp(goal, 1 - math.exp(-5 * dt))
	local angle = math.acos(math.clamp(Cine.back.LookVector:Dot(goal.LookVector), -1, 1))
	local maxLag = math.rad(18)
	if angle > maxLag then
		Cine.back = Cine.back:Lerp(goal, 1 - maxLag / angle)
	end
	Cine.cf = CFrame.new(frame.Position - Cine.back.LookVector * Cine.distance
		+ Cine.back.UpVector * (1.5 + math.sin(os.clock() * 0.8) * 0.2)) * Cine.back
	Cine.portal:update(dt, os.clock(), Cine.cf, s)
	if Brain.phase == "Spawning" then -- faint light announcing the arrival
		Cine.portal.light.Brightness = math.max(Cine.portal.light.Brightness, ramp(t, 0, 0.6) * (1 - ramp(t, 0.6, 1.8)) * 2)
	end
	local idle = Audio.sounds.PortalIdle
	if idle then
		Audio.play("PortalIdle")
		idle.Volume = 0.25 * s.open
	end

	for _, m in Cine.motes do
		local q = math.clamp((t - 4 - m.delay) / 1.4, 0, 1)
		if Brain.phase == "Despawning" and q > 0 and q < 1 then
			m.from = m.from or m.source.Position
			local target = Cine.cf.Position
			local mid = m.from:Lerp(target, 0.5) + m.bend
			m.part.Position = m.from:Lerp(mid, q * q):Lerp(mid:Lerp(target, q * q), q * q)
			m.part.Transparency = 1 - math.sin(q * math.pi)
		else
			m.part.Transparency = 1
		end
	end

	if Brain.phase == "Despawning" and t >= 8 then
		Brain.phase = "Gone"
		Brain.target, Brain.pose = nil, {}
		Effects.presence, Effects.color.Saturation, Effects.color.Contrast = 0, 0, 0
		Cine.portal:destroy()
		Brain.rig.model:Destroy()
		table.clear(Cine.motes)
		task.defer(environment.StopUnblinking)
	end
	
end

---------------------------------------------------------------- INITIALIZATION
local function start()
	Brain.machine = StateMachine.new("Dormant")
	Effects.init()

	Cleaner:Add(Brain.machine.Changed:Connect(function(new, old)
		Brain.rig.model:SetAttribute("State", new)
		if old == "Attacking" and new ~= "Judging" then
			Brain:Cancel()
		end
		if new == "Detecting" then
			Audio.play("Detect")
		elseif new == "Pursuing" then
			Brain.winged = os.clock() >= (Brain.cooldowns.WingedPursuit or 0)
			if Brain.winged then
				Brain.cooldowns.WingedPursuit = os.clock() + Config.PursuitCooldown
				Audio.play("Pursuit")
			end
		end
		if Config.DebugStates then
			print(("[Unblinking] %s -> %s"):format(old, new))
		end
	end))

	local sinceThink, alive = 0, 0
	Cleaner:Add(RunService.Heartbeat:Connect(function(dt)
		if Brain.phase == "Gone" then
			return
		end
		local rig = Brain.rig
		if not (rig.model.Parent and rig.root.Parent) then
			environment.StopUnblinking()
			return
		end
		if Brain.phase ~= "Active" then
			return
		end
		-- chỉ đếm khi đã Active, tức là spawn effect đã xong
		alive += dt
		if alive >= Config.Lifetime then
			Cine.despawn()
			return
		end
		sinceThink += dt
		if sinceThink >= Config.ThinkInterval then
			sinceThink = 0
			Brain:Think()
		end
		Brain:Move(dt)
	end))

	Cleaner:Add(RunService.PreSimulation:Connect(function(dt)
		if Brain.phase ~= "Gone" and Brain.rig.model.Parent then
			dt = math.min(dt, 0.1)
			Cine.drive(dt)
			Brain:Animate(dt)
			Cine.render(dt)
		end
	end))

	Cine.spawn()
end

environment.StopUnblinking = function()
	Cine.stopped = true
	Brain.phase = "Gone"
	Brain:Cancel()
	for _, illusion in Brain.illusions do
		illusion.rig.model:Destroy()
	end
	table.clear(Brain.illusions)
	Cleaner:Clean()
end

start()
