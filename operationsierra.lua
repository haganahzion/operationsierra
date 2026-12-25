--!nocheck
--[[
	Operation Sierra - silent aim, ESP and fullbright

	Made for Wave. Paste this file into the executor and run it.
	Right Shift opens the menu by default; you can change the key in Options.
	The Aetos splash waits 10 seconds, then Continue opens the panel.
	Settings save in the executor workspace folder.

	Shots go through the game's own FEC_Disparo remote: the script replaces the
	direction argument with one that points at your target, so the server still
	handles the hit. The menu is Rayfield, loaded from this repo's rayfield.lua.
	Each tab lists anything the server can notice under "Detectable".
]]

local RAYFIELD_URL = "https://raw.githubusercontent.com/haganahzion/operationsierra/main/rayfield.lua"
local RAYFIELD_URL_FALLBACK = "https://cdn.jsdelivr.net/gh/haganahzion/operationsierra@main/rayfield.lua"

local function fetchRemote(url)
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return body
	end
	ok, body = pcall(function()
		return game.HttpGet(game, url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return body
	end
	return nil
end

local function fetchRayfieldSource()
	for _, url in ipairs({ RAYFIELD_URL, RAYFIELD_URL_FALLBACK }) do
		local body = fetchRemote(url)
		if body then
			return body
		end
	end
	return nil
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")

local env = (typeof(getgenv) == "function" and getgenv()) or _G
if env.OperationSierra and env.OperationSierra.unload then
	pcall(env.OperationSierra.unload)
end

local player = Players.LocalPlayer

local connections = {}
local function track(conn)
	connections[#connections + 1] = conn
	return conn
end

local function untrackAll()
	for _, conn in ipairs(connections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(connections)
end

-- Settings

local SETTINGS_FILE = "OperationSierra/settings.json"

local DEFAULTS = {
	silentAim = true,
	activation = "Always",
	targetPart = "Head",
	targetPriority = "Smart",
	distanceWeight = 2,
	fov = 70,
	showFov = true,
	fovColor = Color3.fromHex("#E0A33B"),
	maxDistance = 0,
	teamCheck = true,
	wallCheck = true,
	highlight = true,
	highlightColor = Color3.fromHex("#FF6B57"),
	debug = true,
	-- ESP
	esp = false,
	espTeamCheck = true,
	espBox = true,
	espHealth = true,
	espName = true,
	espDistance = true,
	espTracer = true,
	espMaxDistance = 500,
	espColor = Color3.fromHex("#3F8CFF"),
	-- World
	fullbright = false,
}

local ENUM_KEYS = {
	aimKey = Enum.KeyCode.LeftAlt,
	cycleKey = Enum.KeyCode.P,
	bind = Enum.KeyCode.RightShift,
}

local Settings = {}
for key, value in pairs(DEFAULTS) do
	Settings[key] = value
end
for key, value in pairs(ENUM_KEYS) do
	Settings[key] = value
end

local ACTIVATIONS = { "Always", "Hold", "Toggle" }
local TARGET_PARTS = { "Head", "UpperTorso", "LowerTorso", "HumanoidRootPart", "Nearest" }
local NEAREST_PARTS = { "Head", "UpperTorso", "LowerTorso", "HumanoidRootPart" }
local PRIORITIES = { "Smart", "Crosshair", "Closest" }

local saveQueued = false
local function saveSettings()
	if typeof(writefile) ~= "function" or saveQueued then
		return
	end
	saveQueued = true
	task.delay(0.4, function()
		saveQueued = false
		local out = {}
		for key, value in pairs(Settings) do
			if typeof(value) == "EnumItem" then
				out[key] = value.Name
			elseif typeof(value) == "Color3" then
				out[key] = "#" .. value:ToHex()
			elseif typeof(value) == "boolean" or typeof(value) == "number" or typeof(value) == "string" then
				out[key] = value
			end
		end
		pcall(function()
			if typeof(isfolder) == "function" and typeof(makefolder) == "function" and not isfolder("OperationSierra") then
				makefolder("OperationSierra")
			end
			writefile(SETTINGS_FILE, HttpService:JSONEncode(out))
		end)
	end)
end

local function loadSettings()
	if typeof(isfile) ~= "function" or typeof(readfile) ~= "function" then
		return
	end
	pcall(function()
		if not isfile(SETTINGS_FILE) then
			return
		end
		local decoded = HttpService:JSONDecode(readfile(SETTINGS_FILE))
		if typeof(decoded) ~= "table" then
			return
		end
		for key, value in pairs(decoded) do
			local default = DEFAULTS[key]
			if default ~= nil then
				if typeof(value) == typeof(default) then
					Settings[key] = value
				elseif typeof(default) == "Color3" and typeof(value) == "string" then
					local ok, color = pcall(function()
						return Color3.fromHex(value)
					end)
					if ok and color then
						Settings[key] = color
					end
				end
			elseif ENUM_KEYS[key] ~= nil and typeof(value) == "string" then
				local ok, enumValue = pcall(function()
					return Enum.KeyCode[value]
				end)
				if ok and enumValue then
					Settings[key] = enumValue
				end
			end
		end
	end)
end

-- Helpers

local function clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

local function now()
	return os.clock()
end

local function listHas(list, wanted)
	for _, value in ipairs(list) do
		if value == wanted then
			return true
		end
	end
	return false
end

local function validateSettings()
	Settings.fov = clamp(Settings.fov, 5, 180)
	Settings.maxDistance = clamp(Settings.maxDistance, 0, 1500)
	Settings.distanceWeight = clamp(Settings.distanceWeight, 0, 10)
	Settings.espMaxDistance = clamp(Settings.espMaxDistance, 50, 2000)
	if not listHas(ACTIVATIONS, Settings.activation) then
		Settings.activation = DEFAULTS.activation
	end
	if not listHas(TARGET_PARTS, Settings.targetPart) then
		Settings.targetPart = DEFAULTS.targetPart
	end
	if not listHas(PRIORITIES, Settings.targetPriority) then
		Settings.targetPriority = DEFAULTS.targetPriority
	end
end

-- Debug file

local SILENT_DEBUG_FILE = "OperationSierra/silent_debug.txt"
local SILENT_DEBUG_MAX_LINES = 500
local SILENT_DEBUG_FLUSH = 0.25
local silentDebug = { lines = {}, history = {}, lastFlush = 0, lastPickNote = 0, lastGolpeNote = 0 }

local function describeArg(value)
	local kind = typeof(value)
	if kind == "Vector3" then
		return string.format("V3(%.2f, %.2f, %.2f)", value.X, value.Y, value.Z)
	elseif kind == "Instance" then
		return value.Name
	elseif kind == "string" then
		return string.format("%q", value)
	elseif kind == "number" then
		return string.format("%.2f", value)
	end
	return tostring(value)
end

local function describeArgs(packed)
	local parts = {}
	for index = 1, math.min(packed.n, 8) do
		parts[index] = describeArg(packed[index])
	end
	if packed.n > 8 then
		parts[9] = "..."
	end
	return table.concat(parts, ", ")
end

local function silentNote(text)
	if not (Settings.silentAim and Settings.debug) then
		return
	end
	if #silentDebug.lines >= SILENT_DEBUG_MAX_LINES then
		table.remove(silentDebug.lines, 1)
	end
	local ok, line = pcall(string.format, "[%6.2f] %s", now(), tostring(text))
	if not ok then
		return
	end
	silentDebug.lines[#silentDebug.lines + 1] = line
end

local function silentFlush()
	if #silentDebug.lines == 0 or now() - silentDebug.lastFlush < SILENT_DEBUG_FLUSH then
		return
	end
	silentDebug.lastFlush = now()
	if typeof(writefile) ~= "function" then
		silentDebug.lines = {}
		return
	end
	for _, line in ipairs(silentDebug.lines) do
		silentDebug.history[#silentDebug.history + 1] = line
	end
	while #silentDebug.history > SILENT_DEBUG_MAX_LINES do
		table.remove(silentDebug.history, 1)
	end
	silentDebug.lines = {}
	local text = table.concat(silentDebug.history, "\n")
	pcall(function()
		if typeof(isfolder) == "function" and typeof(makefolder) == "function" and not isfolder("OperationSierra") then
			makefolder("OperationSierra")
		end
		writefile(SILENT_DEBUG_FILE, text)
	end)
end

-- Targets

local Targets = {
	list = {},
	nextScan = 0,
}

local function cleanTeamName(value)
	if typeof(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

local function playerTeamName(plr)
	if not plr then
		return nil
	end
	local value = cleanTeamName(plr:GetAttribute("FEC_Bando"))
	if value then
		return value
	end
	local team = plr.Team
	if team then
		return cleanTeamName(team.Name)
	end
	return nil
end

local function localTeamName()
	return playerTeamName(player)
end

local function isEnemyTeam(theirTeam)
	local mine = localTeamName()
	if mine == nil or theirTeam == nil then
		return true
	end
	return string.lower(mine) ~= string.lower(theirTeam)
end

local function describeCharacter(character, owner)
	if not character or not character.Parent then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChildWhichIsA("BasePart")
	if not root then
		return nil
	end
	local team
	if owner then
		team = playerTeamName(owner)
	else
		team = cleanTeamName(character:GetAttribute("FEC_Bando"))
	end
	return {
		character = character,
		humanoid = humanoid,
		root = root,
		owner = owner,
		name = owner and owner.Name or character.Name,
		label = owner and owner.DisplayName or character.Name,
		team = team,
		enemy = isEnemyTeam(team),
	}
end

local function refreshTargets()
	local seen = {}
	local list = {}

	local own = player.Character
	if own then
		seen[own] = true
	end

	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player and other.Character and not seen[other.Character] then
			seen[other.Character] = true
			local info = describeCharacter(other.Character, other)
			if info then
				info.isPlayer = true
				list[#list + 1] = info
			end
		end
	end

	for _, child in ipairs(Workspace:GetChildren()) do
		if child:IsA("Model") and not seen[child] and Players:GetPlayerFromCharacter(child) == nil then
			seen[child] = true
			if child:GetAttribute("FEC_Bando") ~= nil then
				local info = describeCharacter(child, nil)
				if info then
					info.isPlayer = false
					list[#list + 1] = info
				end
			end
		end
	end

	Targets.list = list
end

local function wallExcludes(target)
	local filter = {}
	if player.Character then
		filter[#filter + 1] = player.Character
	end
	local camera = Workspace.CurrentCamera
	if camera then
		filter[#filter + 1] = camera
	end
	-- The game's own aim ray (Disparar/PuntoMira) excludes the effects folder too.
	local effects = Workspace:FindFirstChild("FEC_Efectos")
	if effects then
		filter[#filter + 1] = effects
	end
	for _, other in ipairs(Targets.list) do
		if other.character ~= target.character and other.character.Parent then
			filter[#filter + 1] = other.character
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		local character = plr.Character
		if character and character ~= target.character then
			filter[#filter + 1] = character
		end
	end
	return filter
end

local function describeBlocker(instance)
	if instance == nil then
		return "?"
	end
	local ok, fullName = pcall(function()
		return instance:GetFullName()
	end)
	return ok and fullName or tostring(instance.Name)
end

-- Returns visible, blocker. Mirrors the game's bullet ray: FEC_Bala collision
-- group, own body/camera/effects ignored, transparent and non-solid parts skipped.
local function isVisible(target, part, fromPosition)
	local filter = wallExcludes(target)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = filter
	pcall(function()
		params.CollisionGroup = "FEC_Bala"
	end)
	local direction = part.Position - fromPosition
	for _ = 1, 8 do
		local result = Workspace:Raycast(fromPosition, direction, params)
		if not result then
			return true, nil
		end
		local instance = result.Instance
		if instance:IsDescendantOf(target.character) then
			return true, nil
		end
		if instance.Transparency >= 0.9 or not instance.CanCollide then
			filter[#filter + 1] = instance
			params.FilterDescendantsInstances = filter
		else
			return false, instance
		end
	end
	return true, nil
end

-- Weapon range

local armasConfig = nil

local function weaponConfig()
	if armasConfig then
		return armasConfig
	end
	local folder = ReplicatedStorage:FindFirstChild("FEC_Armas")
	local module = folder and folder:FindFirstChild("Config")
	if module and module:IsA("ModuleScript") then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" then
			armasConfig = result
		end
	end
	return armasConfig
end

-- Farther shots are wasted past the weapon's alcance in the game's own gun config.
local function equippedRange()
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local weaponName = tool and tool:GetAttribute("Arma")
	local config = weaponConfig()
	local data = config and weaponName and config[weaponName]
	local range = data and tonumber(data.alcance)
	if range and range > 0 then
		return range
	end
	return nil
end

-- Aim

local Aim = {
	target = nil,
	part = nil,
	screen = nil,
	highlight = nil,
	held = false,
	latched = false,
	manualCharacter = nil,
	candidates = {},
	nextPick = 0,
	via = "muzzle",
}

local function viewportSize()
	return Workspace.CurrentCamera.ViewportSize
end

local function fovRadius(degrees)
	local cam = Workspace.CurrentCamera
	local viewport = cam.ViewportSize
	local half = viewport.Y * 0.5
	local camFov = math.rad(clamp(cam.FieldOfView, 1, 179))
	local wanted = math.rad(clamp(degrees, 1, 179))
	return half * math.tan(wanted * 0.5) / math.tan(camFov * 0.5)
end

local function project(position)
	local cam = Workspace.CurrentCamera
	local screen = cam:WorldToViewportPoint(position)
	if screen.Z <= 0.001 then
		return nil, screen
	end
	return screen, screen
end

local function targetPartNames()
	if Settings.targetPart == "Nearest" then
		return NEAREST_PARTS
	end
	return { Settings.targetPart }
end

local function targetAlive(info, part)
	if not info or not info.character or not info.character.Parent then
		return false
	end
	if not info.humanoid or not info.humanoid.Parent or info.humanoid.Health <= 0 then
		return false
	end
	if Settings.teamCheck and not info.enemy then
		return false
	end
	if not part or not part.Parent then
		return false
	end
	return true
end

local function setHighlight(info)
	if Aim.highlight then
		pcall(function()
			Aim.highlight:Destroy()
		end)
		Aim.highlight = nil
	end
	if info and Settings.highlight and info.character and info.character.Parent then
		local highlight = Instance.new("Highlight")
		highlight.Name = "SierraSilentTarget"
		highlight.FillColor = Settings.highlightColor
		highlight.FillTransparency = 0.55
		highlight.OutlineColor = Settings.highlightColor
		highlight.OutlineSize = 2
		highlight.Adornee = info.character
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.Parent = info.character
		Aim.highlight = highlight
	end
end

local function lockTarget(info, part, screen)
	if Aim.target ~= info or Aim.part ~= part then
		Aim.target = info
		Aim.part = part
		setHighlight(info)
	end
	Aim.screen = screen
end

local function clearTarget()
	Aim.target = nil
	Aim.part = nil
	Aim.screen = nil
	Aim.via = "muzzle"
	setHighlight(nil)
end

local function angleFromCrosshair(camLook, camPos, position)
	local delta = position - camPos
	local distance = delta.Magnitude
	if distance < 0.001 then
		return 0
	end
	local direction = delta.Unit
	local dot = camLook.X * direction.X + camLook.Y * direction.Y + camLook.Z * direction.Z
	return math.deg(math.acos(clamp(dot, -1, 1)))
end

local function candidateScore(candidate)
	local priority = Settings.targetPriority
	if priority == "Closest" then
		return candidate.distance
	end
	if priority == "Crosshair" then
		return candidate.angle
	end
	-- Smart: crosshair angle in degrees plus a penalty for every 100 studs of distance,
	-- so a close enemy near the crosshair beats a far one that happens to sit closer to it.
	return candidate.angle + (candidate.distance / 100) * Settings.distanceWeight
end

local STICKY_BONUS = 0.85

-- Same muzzle the game shoots from, so the wall check sees what the bullet will.
local function shotOrigin()
	local camera = Workspace.CurrentCamera
	local own = player.Character
	local body = camera and camera:FindFirstChild("VistaBrazos")
	if body then
		body = body:FindFirstChild("Cuerpo")
	end
	if not body and own then
		local tool = own:FindFirstChildOfClass("Tool")
		body = tool and tool:FindFirstChild("Cuerpo")
	end
	if body then
		local muzzle = body:FindFirstChild("Boca")
		if muzzle then
			local ok, world = pcall(function()
				return muzzle.WorldPosition
			end)
			if ok and typeof(world) == "Vector3" then
				return world
			end
		end
	end
	local head = own and own:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end
	if camera then
		return camera.CFrame.Position
	end
	return nil
end

-- While scoped the game fires FEC_Disparo straight from the camera position.
local function aimingDownSights()
	local character = player.Character
	return character ~= nil and character:GetAttribute("ApuntaMira") == true
end

-- The FOV is a cone around the camera axis, so it is checked by angle instead
-- of screen pixels: it stays exact while scoped or zoomed (the camera FOV
-- changes) and an enemy counts when any edge of their hitbox touches the circle.
local function characterCandidate(info, camPos, camLook, center, rayFrom, halfFov)
	local options = {}
	for _, name in ipairs(targetPartNames()) do
		local part = info.character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local screen = project(part.Position)
			local delta = part.Position - camPos
			local distance = delta.Magnitude
			if screen and distance >= 0.001 then
				local angle = angleFromCrosshair(camLook, camPos, part.Position)
				local size = math.max(part.Size.X, part.Size.Y, part.Size.Z) * 0.5
				local hitboxAngle = math.deg(math.atan2(size, distance))
				if angle <= halfFov + hitboxAngle then
					local offset = (Vector2.new(screen.X, screen.Y) - center).Magnitude
					options[#options + 1] = {
						part = part,
						screen = screen,
						offset = offset,
						angle = angle,
						distance = distance,
					}
				end
			end
		end
	end
	table.sort(options, function(a, b)
		return a.offset < b.offset
	end)
	local blocker
	for _, option in ipairs(options) do
		local candidate = {
			info = info,
			part = option.part,
			screen = option.screen,
			offset = option.offset,
			angle = option.angle,
			distance = option.distance,
			via = "muzzle",
		}
		if not Settings.wallCheck then
			return candidate, "ok"
		end
		local ok, visible, hit = pcall(isVisible, info, option.part, rayFrom)
		if not ok or visible then
			return candidate, "ok"
		end
		-- The muzzle sits off to the side of the eye, so cover can block the
		-- bullet line while the enemy is plainly visible. The bullet still
		-- starts at the muzzle, but the shot should not be ignored for that.
		local okEye, eyeVisible, eyeHit = pcall(isVisible, info, option.part, camPos)
		if okEye and eyeVisible then
			candidate.via = "camera (muzzle blocked by " .. describeBlocker(hit) .. ")"
			return candidate, "ok"
		end
		blocker = hit or eyeHit
	end
	if #options == 0 then
		return nil, "fov"
	end
	return nil, "wall", blocker and describeBlocker(blocker) or "?"
end

local function targetCandidates()
	local camera = Workspace.CurrentCamera
	if not camera then
		return {}
	end
	local camPos = camera.CFrame.Position
	local camLook = camera.CFrame.LookVector
	local center = Vector2.new(camera.ViewportSize.X * 0.5, camera.ViewportSize.Y * 0.5)
	local radius = fovRadius(Settings.fov)
	local halfFov = clamp(Settings.fov, 1, 179) * 0.5
	local ads = aimingDownSights()
	local weaponRange = equippedRange()
	local rayFrom = camPos
	if not ads then
		rayFrom = shotOrigin() or camPos
	end
	local candidates = {}
	local enemies, missedFov, missedWall = 0, 0, 0
	local blockers = {}

	for _, info in ipairs(Targets.list) do
		if not (Settings.teamCheck and not info.enemy) then
			enemies = enemies + 1
			if info.character.Parent and info.humanoid.Parent and info.humanoid.Health > 0 then
				local candidate, reason, blocker = characterCandidate(info, camPos, camLook, center, rayFrom, halfFov)
				if not candidate then
					if reason == "wall" then
						missedWall += 1
						if #blockers < 3 then
							blockers[#blockers + 1] = info.name .. "<" .. tostring(blocker) .. ">"
						end
					else
						missedFov += 1
					end
				elseif (Settings.maxDistance == 0 or candidate.distance <= Settings.maxDistance)
					and (weaponRange == nil or candidate.distance <= weaponRange) then
					candidates[#candidates + 1] = candidate
				end
			end
		end
	end

	local lockedCharacter = Aim.target and Aim.target.character
	for _, candidate in ipairs(candidates) do
		candidate.score = candidateScore(candidate)
		if lockedCharacter and candidate.info.character == lockedCharacter then
			candidate.score *= STICKY_BONUS
		end
	end

	if #candidates == 0 and now() - silentDebug.lastPickNote >= 0.5 then
		silentDebug.lastPickNote = now()
		local sample = {}
		for index = 1, math.min(#Targets.list, 4) do
			local info = Targets.list[index]
			sample[#sample + 1] = string.format("%s:%s", tostring(info.team), tostring(info.enemy))
		end
		local nearInfo = nil
		for _, info in ipairs(Targets.list) do
			if not (Settings.teamCheck and not info.enemy) and info.character.Parent and info.humanoid.Parent and info.humanoid.Health > 0 then
				for _, name in ipairs(targetPartNames()) do
					local part = info.character:FindFirstChild(name)
					if part and part:IsA("BasePart") then
						local angle = angleFromCrosshair(camLook, camPos, part.Position)
						if not nearInfo or angle < nearInfo.angle then
							nearInfo = { name = tostring(info.name), angle = angle, distance = (part.Position - camPos).Magnitude }
						end
					end
				end
			end
		end
		local nearText = "none"
		if nearInfo then
			nearText = string.format("%s ang=%.1f dist=%.0f", nearInfo.name, nearInfo.angle, nearInfo.distance)
		end
		silentNote(string.format(
			"pick none: list=%d enemies=%d missedFov=%d missedWall=%d fov=%.0f camFov=%.0f radius=%.0f ads=%s wall=%s range=%s nearest=%s blocked=%s mine=%s teams=%s",
			#Targets.list, enemies, missedFov, missedWall, Settings.fov, camera.FieldOfView or 70, radius, tostring(ads),
			tostring(Settings.wallCheck), tostring(weaponRange), nearText,
			table.concat(blockers, ","), tostring(localTeamName()), table.concat(sample, ",")
		))
	end

	table.sort(candidates, function(a, b)
		if math.abs(a.score - b.score) > 0.0001 then
			return a.score < b.score
		end
		if math.abs(a.angle - b.angle) > 0.0001 then
			return a.angle < b.angle
		end
		return a.distance < b.distance
	end)
	return candidates
end

local function refreshAim(force)
	if not force and now() < Aim.nextPick then
		return
	end
	Aim.nextPick = now() + 0.1

	local candidates = targetCandidates()
	Aim.candidates = candidates

	local chosen
	if Aim.manualCharacter then
		for _, candidate in ipairs(candidates) do
			if candidate.info.character == Aim.manualCharacter then
				chosen = candidate
				break
			end
		end
		if not chosen then
			Aim.manualCharacter = nil
		end
	end
	if not chosen then
		chosen = candidates[1]
	end

	if chosen then
		local changed = Aim.target ~= chosen.info or Aim.part ~= chosen.part
		lockTarget(chosen.info, chosen.part, chosen.screen)
		Aim.via = chosen.via
		if changed then
			silentNote(string.format(
				"pick target=%s part=%s dist=%.0f angle=%.1f via=%s ads=%s",
				tostring(chosen.info.name), tostring(chosen.part.Name), tonumber(chosen.distance) or 0,
				tonumber(chosen.angle) or 0, tostring(chosen.via), tostring(aimingDownSights())
			))
		end
	else
		clearTarget()
	end
end

local function cycleTarget()
	if not Settings.silentAim then
		return
	end
	refreshAim(true)
	local candidates = Aim.candidates
	if #candidates == 0 then
		Aim.manualCharacter = nil
		clearTarget()
		return
	end
	local index = 0
	if Aim.target then
		for i, candidate in ipairs(candidates) do
			if candidate.info.character == Aim.target.character then
				index = i
				break
			end
		end
	end
	local nextIndex = (index % #candidates) + 1
	local chosen = candidates[nextIndex]
	-- Wrapping back to the nearest enemy returns to automatic picking.
	Aim.manualCharacter = if nextIndex == 1 then nil else chosen.info.character
	lockTarget(chosen.info, chosen.part, chosen.screen)
	Aim.via = chosen.via
	silentNote(string.format("cycle -> %s (%d/%d)", tostring(chosen.info.name), nextIndex, #candidates))
end

function Aim.active()
	local mode = Settings.activation
	if mode == "Hold" then
		return Aim.held
	end
	if mode == "Toggle" then
		return Aim.latched
	end
	return true
end

local function updateAim()
	-- ESP reads Targets.list too, so keep it fresh even with silent aim off.
	if now() >= Targets.nextScan then
		Targets.nextScan = now() + 0.25
		refreshTargets()
	end
	if not Settings.silentAim then
		if Aim.target then
			clearTarget()
		end
		Aim.manualCharacter = nil
		Aim.candidates = {}
		return
	end
	refreshAim(false)
end

-- Shooting remote hook

local disparoRemote = nil

local function findDisparo()
	if disparoRemote and disparoRemote.Parent then
		return disparoRemote
	end
	disparoRemote = ReplicatedStorage:FindFirstChild("FEC_Disparo")
	return disparoRemote
end

local function handleCall(remote, method, ...)
	if method ~= "FireServer" then
		return nil, false
	end
	if not Settings.silentAim or not Aim.active() then
		return nil, false
	end
	if remote ~= findDisparo() then
		return nil, false
	end
	local args = table.pack(...)
	if args.n < 2 then
		return nil, false
	end
	local origin = args[1]
	local oldDirection = args[2]
	if typeof(origin) ~= "Vector3" or typeof(oldDirection) ~= "Vector3" then
		return nil, false
	end

	if not targetAlive(Aim.target, Aim.part) then
		Targets.nextScan = 0
		refreshTargets()
		refreshAim(true)
	end
	if not targetAlive(Aim.target, Aim.part) then
		silentNote(string.format("shot origin=(%.1f, %.1f, %.1f) no target", origin.X, origin.Y, origin.Z))
		return nil, false
	end

	local targetPos = Aim.part.Position
	local offset = targetPos - origin
	if offset.Magnitude < 0.001 then
		silentNote("shot skipped: target at muzzle")
		return nil, false
	end

	local newDirection = offset.Unit
	args[2] = newDirection
	local targetName = Aim.target.name
	local targetHumanoid = Aim.target.humanoid
	local hpBefore = targetHumanoid.Health
	silentNote(string.format(
		"shot target=%s part=%s hp=%.0f dist=%.0f via=%s origin=(%.1f, %.1f, %.1f) old=(%.3f, %.3f, %.3f) new=(%.3f, %.3f, %.3f)",
		targetName, Aim.part.Name, hpBefore, offset.Magnitude, tostring(Aim.via),
		origin.X, origin.Y, origin.Z,
		oldDirection.X, oldDirection.Y, oldDirection.Z,
		newDirection.X, newDirection.Y, newDirection.Z
	))
	local hitState = { hit = false }
	local function currentHealth()
		local hp = nil
		pcall(function()
			if targetHumanoid and targetHumanoid.Parent then
				hp = targetHumanoid.Health
			end
		end)
		return hp
	end
	task.delay(0.4, function()
		if hitState.hit or not Settings.debug or not Settings.silentAim then
			return
		end
		local hp = currentHealth()
		if hp ~= nil and hp ~= hpBefore then
			hitState.hit = true
			silentNote(string.format("hit check %s HIT hp %.0f -> %.0f", targetName, hpBefore, hp))
		end
	end)
	task.delay(1.4, function()
		if hitState.hit or not Settings.debug or not Settings.silentAim then
			return
		end
		local hp = currentHealth()
		if hp ~= nil then
			silentNote(string.format("hit check %s hp %.0f -> %.0f NO DAMAGE", targetName, hpBefore, hp))
		end
	end)
	return args, true
end

local oldNamecall = nil
local hooked = false
local hookBypass = false

-- Adonis checks debug.info(__namecall) and flags hooks that are plain Lua functions;
-- a newcclosure reports itself as a C function, the same as the real metamethod.
local function hideHook(fn)
	if typeof(newcclosure) == "function" then
		local ok, wrapped = pcall(newcclosure, fn)
		if ok and wrapped ~= nil then
			return wrapped
		end
	end
	return fn
end

local function installHook()
	if hooked or typeof(hookmetamethod) ~= "function" then
		return false
	end
	oldNamecall = hookmetamethod(game, "__namecall", hideHook(function(self, ...)
		local argc = select("#", ...)
		local method = getnamecallmethod()
		if hookBypass or method ~= "FireServer" or self == nil or self ~= findDisparo() then
			if self == nil and argc == 0 then
				return oldNamecall()
			end
			return oldNamecall(self, ...)
		end
		local ok, args, changed = pcall(handleCall, self, method, ...)
		if not (ok and changed and args) then
			return oldNamecall(self, ...)
		end
		hookBypass = true
		local callOk, callResult = pcall(oldNamecall, self, table.unpack(args, 1, args.n))
		hookBypass = false
		if callOk then
			return callResult
		end
		silentNote("dispatch error: " .. tostring(callResult))
		-- Adonis's anti-cheat calls FireServer on objects that do not have it and
		-- expects the original error; swallowing it here kicks you as "hooks detected".
		error(callResult, 0)
	end))
	hooked = true
	return true
end

local function removeHook()
	if not hooked or not oldNamecall then
		return
	end
	hooked = false
	pcall(function()
		hookmetamethod(game, "__namecall", oldNamecall)
	end)
end

-- FOV circle

local Drawings = { circle = nil, ok = false }

pcall(function()
	if Drawing and Drawing.new then
		Drawings.circle = Drawing.new("Circle")
		Drawings.circle.Visible = false
		Drawings.circle.Filled = false
		Drawings.circle.Thickness = 2
		Drawings.circle.Transparency = 1
		pcall(function()
			Drawings.circle.ZIndex = 5
		end)
		Drawings.ok = true
	end
end)

-- ESP

local ESP_HEALTH_GOOD = Color3.fromHex("#2F8F5B")
local ESP_HEALTH_LOW = Color3.fromHex("#FF6B57")
local ESP_OUTLINE = Color3.fromHex("#0B0F17")
local ESP_BAR_BACK = Color3.fromHex("#0B0F17")
local ESP_BAR_WIDTH = 3
local ESP_BAR_GAP = 4
local ESP_FALLBACK_HEIGHT = 2.5
local ESP_FALLBACK_HEAD = 1
local ESP_FALLBACK_WIDTH = 0.55
local ESP_TEXT_WIDTH = 200
local ESP_TEXT_HEIGHT = 16
-- Custom FEC rigs add LOD clones, clothes and tools to the character model;
-- measuring only the rig body parts keeps the box on the visible body.
local ESP_BODY_PARTS = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
	"RightUpperLeg", "RightLowerLeg", "RightFoot",
}
local ESP_PART_FALLBACK = 0.5

local Esp = { slots = {}, ok = false }

local function newDrawing(kinds)
	if not (Drawing and Drawing.new) then
		return nil
	end
	for _, kind in ipairs(kinds) do
		local ok, item = pcall(Drawing.new, kind)
		if ok and item then
			return item
		end
	end
	return nil
end

local function drawingSet(item, property, value)
	pcall(function()
		item[property] = value
	end)
end

local function createEspSlot()
	local box = newDrawing({ "Square", "Rectangle" })
	local healthBack = newDrawing({ "Square", "Rectangle" })
	local healthFill = newDrawing({ "Square", "Rectangle" })
	local name = newDrawing({ "Text" })
	local distance = newDrawing({ "Text" })
	local tracer = newDrawing({ "Line" })
	if not (box and healthBack and healthFill and name and distance and tracer) then
		for _, item in ipairs({ box, healthBack, healthFill, name, distance, tracer }) do
			if item then
				pcall(function()
					item:Remove()
				end)
			end
		end
		return nil
	end
	local slot = {
		box = box,
		healthBack = healthBack,
		healthFill = healthFill,
		name = name,
		distance = distance,
		tracer = tracer,
	}
	for _, item in pairs(slot) do
		drawingSet(item, "Visible", false)
	end
	Esp.ok = true
	return slot
end

local function espSlot(index)
	local slot = Esp.slots[index]
	if slot == nil then
		slot = createEspSlot() or false
		Esp.slots[index] = slot
	end
	return slot or nil
end

local function hideEspSlot(slot)
	if not slot then
		return
	end
	for _, item in pairs(slot) do
		drawingSet(item, "Visible", false)
	end
end

local function espBoundsFromParts(character)
	local low, high
	local function addPoint(point)
		if low then
			low = Vector3.new(math.min(low.X, point.X), math.min(low.Y, point.Y), math.min(low.Z, point.Z))
			high = Vector3.new(math.max(high.X, point.X), math.max(high.Y, point.Y), math.max(high.Z, point.Z))
		else
			low = point
			high = point
		end
	end
	for _, name in ipairs(ESP_BODY_PARTS) do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local ok, point = pcall(function()
				local cframe = part.CFrame
				local size = part.Size
				if typeof(cframe) == "CFrame" and typeof(size) == "Vector3" then
					local out = {}
					local half = size * 0.5
					for _, sx in ipairs({ -1, 1 }) do
						for _, sy in ipairs({ -1, 1 }) do
							for _, sz in ipairs({ -1, 1 }) do
								out[#out + 1] = cframe * Vector3.new(half.X * sx, half.Y * sy, half.Z * sz)
							end
						end
					end
					return out
				end
				local position = part.Position
				local lowPoint = position - Vector3.new(ESP_PART_FALLBACK, ESP_PART_FALLBACK, ESP_PART_FALLBACK)
				local highPoint = position + Vector3.new(ESP_PART_FALLBACK, ESP_PART_FALLBACK, ESP_PART_FALLBACK)
				return { lowPoint, highPoint }
			end)
			if ok and type(point) == "table" then
				for _, corner in ipairs(point) do
					addPoint(corner)
				end
			end
		end
	end
	if not low then
		return nil
	end
	return low, high
end

local function espRectFromParts(character, camera)
	local low, high = espBoundsFromParts(character)
	if not low then
		return nil
	end
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, x in ipairs({ low.X, high.X }) do
		for _, y in ipairs({ low.Y, high.Y }) do
			for _, z in ipairs({ low.Z, high.Z }) do
				local screen = camera:WorldToViewportPoint(Vector3.new(x, y, z))
				if screen.Z <= 0 then
					return nil
				end
				minX = math.min(minX, screen.X)
				minY = math.min(minY, screen.Y)
				maxX = math.max(maxX, screen.X)
				maxY = math.max(maxY, screen.Y)
			end
		end
	end
	return minX, minY, maxX, maxY
end

local function espRectFallback(character, camera)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local head = character:FindFirstChild("Head")
	local topPosition
	if head and head:IsA("BasePart") then
		topPosition = head.Position + Vector3.new(0, ESP_FALLBACK_HEAD, 0)
	else
		topPosition = root.Position + Vector3.new(0, ESP_FALLBACK_HEIGHT, 0)
	end
	local bottomPosition = root.Position - Vector3.new(0, ESP_FALLBACK_HEIGHT, 0)
	local topScreen = camera:WorldToViewportPoint(topPosition)
	local bottomScreen = camera:WorldToViewportPoint(bottomPosition)
	if topScreen.Z <= 0 or bottomScreen.Z <= 0 then
		return nil
	end
	local height = math.abs(bottomScreen.Y - topScreen.Y)
	if height < 1 then
		return nil
	end
	local width = height * ESP_FALLBACK_WIDTH
	local centerX = (topScreen.X + bottomScreen.X) * 0.5
	local topY = math.min(topScreen.Y, bottomScreen.Y)
	return centerX - width * 0.5, topY, centerX + width * 0.5, topY + height
end

local function espRect(character, camera)
	local minX, minY, maxX, maxY = espRectFromParts(character, camera)
	if minX then
		return minX, minY, maxX, maxY
	end
	return espRectFallback(character, camera)
end

local function updateEspSlot(slot, label, humanoid, camera, distance, minX, minY, maxX, maxY)
	local viewport = camera.ViewportSize
	local width = math.max(maxX - minX, 1)
	local height = math.max(maxY - minY, 1)
	local centerX = (minX + maxX) * 0.5
	local maxHealth = math.max(tonumber(humanoid.MaxHealth) or 100, 1)
	local ratio = clamp((tonumber(humanoid.Health) or 0) / maxHealth, 0, 1)
	local healthColor = ratio > 0.5 and ESP_HEALTH_GOOD or ESP_HEALTH_LOW
	local barX = minX - ESP_BAR_GAP - ESP_BAR_WIDTH
	local fillHeight = height * ratio
	local color = Settings.espColor

	drawingSet(slot.box, "Visible", Settings.espBox)
	drawingSet(slot.box, "Position", Vector2.new(minX, minY))
	drawingSet(slot.box, "Size", Vector2.new(width, height))
	drawingSet(slot.box, "Color", color)
	drawingSet(slot.box, "Thickness", 1)
	drawingSet(slot.box, "Transparency", 1)
	drawingSet(slot.box, "Filled", false)

	drawingSet(slot.tracer, "Visible", Settings.espTracer)
	drawingSet(slot.tracer, "From", Vector2.new(viewport.X * 0.5, viewport.Y))
	drawingSet(slot.tracer, "To", Vector2.new(centerX, maxY))
	drawingSet(slot.tracer, "Color", color)
	drawingSet(slot.tracer, "Thickness", 1)
	drawingSet(slot.tracer, "Transparency", 1)

	drawingSet(slot.healthBack, "Visible", Settings.espHealth)
	drawingSet(slot.healthBack, "Position", Vector2.new(barX, minY))
	drawingSet(slot.healthBack, "Size", Vector2.new(ESP_BAR_WIDTH, height))
	drawingSet(slot.healthBack, "Color", ESP_BAR_BACK)
	drawingSet(slot.healthBack, "Filled", true)
	drawingSet(slot.healthBack, "Transparency", 0.35)

	drawingSet(slot.healthFill, "Visible", Settings.espHealth)
	drawingSet(slot.healthFill, "Position", Vector2.new(barX, maxY - fillHeight))
	drawingSet(slot.healthFill, "Size", Vector2.new(ESP_BAR_WIDTH, fillHeight))
	drawingSet(slot.healthFill, "Color", healthColor)
	drawingSet(slot.healthFill, "Filled", true)
	drawingSet(slot.healthFill, "Transparency", 1)

	drawingSet(slot.name, "Visible", Settings.espName)
	drawingSet(slot.name, "Text", label)
	drawingSet(slot.name, "Size", Vector2.new(ESP_TEXT_WIDTH, ESP_TEXT_HEIGHT))
	drawingSet(slot.name, "Center", true)
	drawingSet(slot.name, "Position", Vector2.new(centerX, minY - ESP_TEXT_HEIGHT))
	drawingSet(slot.name, "Color", color)
	drawingSet(slot.name, "Outline", true)
	drawingSet(slot.name, "OutlineColor", ESP_OUTLINE)
	drawingSet(slot.name, "Transparency", 1)

	drawingSet(slot.distance, "Visible", Settings.espDistance)
	drawingSet(slot.distance, "Text", string.format("%d studs", math.floor(distance + 0.5)))
	drawingSet(slot.distance, "Size", Vector2.new(ESP_TEXT_WIDTH, ESP_TEXT_HEIGHT))
	drawingSet(slot.distance, "Center", true)
	drawingSet(slot.distance, "Position", Vector2.new(centerX, maxY + 4))
	drawingSet(slot.distance, "Color", color)
	drawingSet(slot.distance, "Outline", true)
	drawingSet(slot.distance, "OutlineColor", ESP_OUTLINE)
	drawingSet(slot.distance, "Transparency", 1)
end

local function tickEsp(camera)
	local used = 0
	if Settings.esp then
		local viewport = camera.ViewportSize
		local camPos = camera.CFrame.Position
		for _, info in ipairs(Targets.list) do
			local character = info.character
			if character and character.Parent and info.humanoid and info.humanoid.Parent and info.humanoid.Health > 0 then
				if not Settings.espTeamCheck or info.enemy then
					local root = info.root
					local position = root and root.Position
					if position then
						local distance = (position - camPos).Magnitude
						if distance <= Settings.espMaxDistance then
							local minX, minY, maxX, maxY = espRect(character, camera)
							if minX and maxX >= 0 and maxY >= 0 and minX <= viewport.X and minY <= viewport.Y then
								used += 1
								local slot = espSlot(used)
								if slot then
									updateEspSlot(slot, info.label, info.humanoid, camera, distance, minX, minY, maxX, maxY)
								end
							end
						end
					end
				end
			end
		end
	end
	for index = used + 1, #Esp.slots do
		local slot = Esp.slots[index]
		if slot then
			hideEspSlot(slot)
		end
	end
end

function Esp.clear()
	for _, slot in pairs(Esp.slots) do
		if slot then
			pcall(function()
				slot.box:Remove()
				slot.healthBack:Remove()
				slot.healthFill:Remove()
				slot.name:Remove()
				slot.distance:Remove()
				slot.tracer:Remove()
			end)
		end
	end
	table.clear(Esp.slots)
	Esp.ok = false
end

-- Fullbright

local FULLBRIGHT_VALUES = {
	Ambient = Color3.fromRGB(180, 180, 180),
	OutdoorAmbient = Color3.fromRGB(180, 180, 180),
	Brightness = 2,
	ClockTime = 14,
	FogEnd = 100000,
	EnvironmentDiffuseScale = 1,
	EnvironmentSpecularScale = 1,
	ExposureCompensation = 0.2,
}
-- The day/night cycle tints these too, pinned to their daytime (ClockTime 14) values.
local FULLBRIGHT_EFFECTS = {
	ColorCorrection = { Saturation = 0.06, Brightness = 0, Contrast = 0.06 },
	Atmosphere = { Density = 0.17, Haze = 0.25, Color = Color3.fromRGB(207, 217, 225) },
}
local Fullbright = { saved = nil, applied = false, writing = false, lastDriftNote = 0 }
local fullbrightConnections = {}

local function fullbrightEffects()
	local list = {}
	for name in pairs(FULLBRIGHT_EFFECTS) do
		local instance = Lighting:FindFirstChild(name)
		if instance then
			list[#list + 1] = { name = name, instance = instance }
		end
	end
	return list
end

-- The game's day/night cycle (CicloCiudad) rewrites Lighting every Heartbeat,
-- so this runs every frame while fullbright is on.
local function pushFullbright()
	if not Fullbright.applied or Fullbright.writing then
		return
	end
	Fullbright.writing = true
	for key, value in pairs(FULLBRIGHT_VALUES) do
		pcall(function()
			if Lighting[key] ~= value then
				Lighting[key] = value
			end
		end)
	end
	for _, entry in ipairs(fullbrightEffects()) do
		for key, value in pairs(FULLBRIGHT_EFFECTS[entry.name]) do
			pcall(function()
				if entry.instance[key] ~= value then
					entry.instance[key] = value
				end
			end)
		end
	end
	Fullbright.writing = false
end

-- Put the values back the instant the game rewrites any of them, not only next frame.
local function watchFullbright()
	if #fullbrightConnections > 0 then
		return
	end
	for key in pairs(FULLBRIGHT_VALUES) do
		local ok, connection = pcall(function()
			return Lighting:GetPropertyChangedSignal(key):Connect(function()
				if Fullbright.applied and Lighting[key] ~= FULLBRIGHT_VALUES[key] then
					pcall(pushFullbright)
				end
			end)
		end)
		if ok and connection then
			fullbrightConnections[#fullbrightConnections + 1] = connection
		end
	end
end

local function stopFullbrightWatch()
	for _, connection in ipairs(fullbrightConnections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	fullbrightConnections = {}
end

local function applyFullbright()
	if Fullbright.applied then
		pushFullbright()
		return
	end
	local saved = { lighting = {}, effects = {} }
	for key in pairs(FULLBRIGHT_VALUES) do
		local ok, value = pcall(function()
			return Lighting[key]
		end)
		if ok then
			saved.lighting[key] = value
		end
	end
	for _, entry in ipairs(fullbrightEffects()) do
		local props = {}
		for key in pairs(FULLBRIGHT_EFFECTS[entry.name]) do
			local ok, value = pcall(function()
				return entry.instance[key]
			end)
			if ok then
				props[key] = value
			end
		end
		saved.effects[entry.name] = props
	end
	Fullbright.saved = saved
	Fullbright.applied = true
	watchFullbright()
	pushFullbright()
end

local function restoreFullbright()
	if not Fullbright.applied then
		return
	end
	Fullbright.applied = false
	local saved = Fullbright.saved
	Fullbright.saved = nil
	if not saved then
		return
	end
	for key, value in pairs(saved.lighting or {}) do
		pcall(function()
			Lighting[key] = value
		end)
	end
	for name, props in pairs(saved.effects or {}) do
		local instance = Lighting:FindFirstChild(name)
		if instance then
			for key, value in pairs(props) do
				pcall(function()
					instance[key] = value
				end)
			end
		end
	end
end

-- Debug: shows if Lighting is being reset between our frames.
local function logFullbrightDrift()
	if not (Fullbright.applied and Settings.silentAim and Settings.debug) then
		return
	end
	local current = now()
	if current - Fullbright.lastDriftNote < 0.25 then
		return
	end
	local okClock, clock = pcall(function()
		return Lighting.ClockTime
	end)
	local okAmbient, ambient = pcall(function()
		return Lighting.Ambient
	end)
	local okBrightness, brightness = pcall(function()
		return Lighting.Brightness
	end)
	local ambientR = okAmbient and ambient and ambient.R or nil
	local clockBad = okClock and type(clock) == "number" and math.abs(clock - FULLBRIGHT_VALUES.ClockTime) > 0.001
	local ambientBad = type(ambientR) == "number" and math.abs(ambientR - 180 / 255) > 0.02
	local brightnessBad = okBrightness and type(brightness) == "number" and math.abs(brightness - FULLBRIGHT_VALUES.Brightness) > 0.001
	if clockBad or ambientBad or brightnessBad then
		Fullbright.lastDriftNote = current
		silentNote(string.format(
			"light drift: clock=%.2f ambientR=%.2f brightness=%.2f",
			type(clock) == "number" and clock or -1,
			type(ambientR) == "number" and ambientR or -1,
			type(brightness) == "number" and brightness or -1
		))
	end
end

local function updateFullbright()
	if Settings.fullbright then
		applyFullbright()
	else
		restoreFullbright()
	end
end

local function tickDrawings()
	logFullbrightDrift()
	pushFullbright()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	tickEsp(camera)
	if not Drawings.ok then
		return
	end
	local viewport = camera.ViewportSize
	local center = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
	local visible = Settings.silentAim and Settings.showFov
	local radius = fovRadius(Settings.fov)
	pcall(function()
		Drawings.circle.Visible = visible
		Drawings.circle.Position = center
		Drawings.circle.Radius = radius
		Drawings.circle.Color = Settings.fovColor
	end)
end

local function clearDrawings()
	Esp.clear()
	if not Drawings.ok then
		return
	end
	pcall(function()
		Drawings.circle:Remove()
	end)
	Drawings.ok = false
end

-- UI

local AETOS_URL = "https://aetosai.app/"
local PROMO_SECONDS = 10
local PROMO_ORANGE = Color3.fromRGB(255, 122, 47)
local PROMO_BLUE = Color3.fromRGB(92, 160, 255)

local DARK_THEME = {
	TextColor = Color3.fromHex("#E8EEF9"),
	Background = Color3.fromHex("#0D111A"),
	Topbar = Color3.fromHex("#121826"),
	Shadow = Color3.fromHex("#000000"),
	NotificationBackground = Color3.fromHex("#141B2B"),
	NotificationActionsBackground = Color3.fromHex("#1E2A42"),
	TabBackground = Color3.fromHex("#161F30"),
	TabStroke = Color3.fromHex("#2A3650"),
	TabBackgroundSelected = Color3.fromHex("#E0A33B"),
	TabTextColor = Color3.fromHex("#C7D2E6"),
	SelectedTabTextColor = Color3.fromHex("#0B0F17"),
	ElementBackground = Color3.fromHex("#151D2C"),
	ElementBackgroundHover = Color3.fromHex("#1C273B"),
	SecondaryElementBackground = Color3.fromHex("#1F2B42"),
	ElementStroke = Color3.fromHex("#2B3852"),
	SecondaryElementStroke = Color3.fromHex("#313F5C"),
	SliderBackground = Color3.fromHex("#1F2B42"),
	SliderProgress = Color3.fromHex("#E0A33B"),
	SliderStroke = Color3.fromHex("#3A4A6A"),
	ToggleBackground = Color3.fromHex("#1F2B42"),
	ToggleEnabled = Color3.fromHex("#E0A33B"),
	ToggleDisabled = Color3.fromHex("#273349"),
	ToggleEnabledStroke = Color3.fromHex("#F0BE63"),
	ToggleDisabledStroke = Color3.fromHex("#3A4A6A"),
	ToggleEnabledOuterStroke = Color3.fromHex("#0D111A"),
	ToggleDisabledOuterStroke = Color3.fromHex("#2B3852"),
	DropdownSelected = Color3.fromHex("#2A3A58"),
	DropdownUnselected = Color3.fromHex("#151D2C"),
	InputBackground = Color3.fromHex("#111827"),
	InputStroke = Color3.fromHex("#334260"),
	PlaceholderColor = Color3.fromHex("#7F8BA3"),
}

local Ui = {
	rayfield = nil,
	window = nil,
	nextStatus = 0,
	targetLabel = nil,
	lastTargetText = nil,
	tracked = {},
	promo = nil,
	promoConnection = nil,
}

local unload
local rayfieldBind = nil

local function toast(message)
	local rayfield = Ui.rayfield
	if not rayfield then
		return
	end
	pcall(function()
		rayfield:Notify({ Title = "Operation Sierra", Content = message, Duration = 3 })
	end)
end

local function tidyRayfieldTabs()
	local roots = {}
	local okHui, hui = pcall(function()
		return gethui and gethui() or nil
	end)
	if okHui and hui then
		roots[#roots + 1] = hui
	end
	local okCore, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if okCore and coreGui then
		roots[#roots + 1] = coreGui
		local okRobloxGui, robloxGui = pcall(function()
			return coreGui:FindFirstChild("RobloxGui")
		end)
		if okRobloxGui and robloxGui then
			roots[#roots + 1] = robloxGui
		end
	end
	for _, root in ipairs(roots) do
		local okGui, gui = pcall(function()
			return root:FindFirstChild("Rayfield")
		end)
		if okGui and gui then
			local okTabs, tabs = pcall(function()
				local main = gui:FindFirstChild("Main")
				return main and main:FindFirstChild("TabList")
			end)
			if okTabs and tabs then
				local okTab, settingsTab = pcall(function()
					return tabs:FindFirstChild("Rayfield Settings")
				end)
				if okTab and settingsTab then
					pcall(function()
						settingsTab.Visible = false
					end)
				end
			end
		end
	end
end

local function openAetosLink(hint)
	local opened = false
	local okGui, guiService = pcall(function()
		return game:GetService("GuiService")
	end)
	if okGui and guiService then
		local okMethod, openBrowser = pcall(function()
			return guiService.OpenBrowserWindow
		end)
		if okMethod and typeof(openBrowser) == "function" then
			opened = pcall(function()
				guiService:OpenBrowserWindow(AETOS_URL)
			end)
		end
	end
	if not opened then
		local okEnv, env = pcall(getgenv)
		local envTable = okEnv and type(env) == "table" and env or nil
		for _, name in ipairs({ "open_url", "openurl", "openUrl" }) do
			local fn = nil
			if envTable then
				fn = rawget(envTable, name)
			end
			if type(fn) ~= "function" and typeof(getfenv) == "function" then
				local okFenv, fenv = pcall(getfenv)
				if okFenv and type(fenv) == "table" then
					fn = rawget(fenv, name)
				end
			end
			if type(fn) == "function" then
				opened = pcall(fn, AETOS_URL)
				if opened then
					break
				end
			end
		end
	end
	local copied = false
	if typeof(setclipboard) == "function" then
		copied = pcall(setclipboard, AETOS_URL)
	end
	if hint then
		if opened then
			hint.Text = "Opened in your browser - aetosai.app"
		elseif copied then
			hint.Text = "Link copied - paste it into your browser"
		else
			hint.Text = "Visit https://aetosai.app/"
		end
	end
end

local function showPromo(onContinue)
	local localPlayer = player
	if not localPlayer then
		onContinue()
		return
	end
	local parent = localPlayer:FindFirstChild("PlayerGui")
	if not parent then
		onContinue()
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "OperationSierraPromo"
	gui.DisplayOrder = 10000
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.Parent = parent
	Ui.promo = gui

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(5, 7, 12)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(560, 344)
	card.BackgroundColor3 = Color3.fromRGB(13, 17, 26)
	card.BorderSizePixel = 0
	card.Parent = backdrop

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 18)
	cardCorner.Parent = card

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = PROMO_ORANGE
	cardStroke.Thickness = 1.5
	cardStroke.Transparency = 0.35
	cardStroke.Parent = card

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 24)
	padding.PaddingBottom = UDim.new(0, 24)
	padding.PaddingLeft = UDim.new(0, 28)
	padding.PaddingRight = UDim.new(0, 28)
	padding.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = card

	local function addLabel(name, text, width, height, textSize, bold, color, order)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.LayoutOrder = order
		label.Size = UDim2.fromOffset(width, height)
		label.BackgroundTransparency = 1
		label.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
		label.Text = text
		label.TextSize = textSize
		label.TextColor3 = color or Color3.fromRGB(232, 238, 249)
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Center
		label.TextYAlignment = Enum.TextYAlignment.Center
		label.Parent = card
		return label
	end

	addLabel("Kicker", "OPERATION SIERRA EXPLOITS", 480, 18, 14, true, PROMO_ORANGE, 1)
	addLabel("MadeBy", "This exploit was made by Aetos AI.", 500, 34, 25, true, nil, 2)
	addLabel("Tagline", "Make your own exploits today with this uncensored AI.", 500, 42, 16, false, Color3.fromRGB(184, 196, 218), 3)

	local link = Instance.new("TextButton")
	link.Name = "AetosLink"
	link.LayoutOrder = 4
	link.Size = UDim2.fromOffset(480, 28)
	link.BackgroundTransparency = 1
	link.AutoButtonColor = false
	link.Font = Enum.Font.GothamBold
	link.Text = AETOS_URL
	link.TextSize = 18
	link.TextColor3 = PROMO_BLUE
	link.Parent = card

	local hint = addLabel("LinkHint", "Click the link to open it in your browser.", 500, 16, 13, false, Color3.fromRGB(127, 139, 163), 5)

	link.Activated:Connect(function()
		pcall(openAetosLink, hint)
	end)

	local spacer = Instance.new("Frame")
	spacer.Name = "Spacer"
	spacer.LayoutOrder = 6
	spacer.Size = UDim2.fromOffset(1, 4)
	spacer.BackgroundTransparency = 1
	spacer.Parent = card

	local track = Instance.new("Frame")
	track.Name = "ProgressTrack"
	track.LayoutOrder = 7
	track.Size = UDim2.fromOffset(460, 10)
	track.BackgroundColor3 = Color3.fromRGB(34, 45, 66)
	track.BorderSizePixel = 0
	track.Parent = card
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(1, 0)
	trackCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Name = "ProgressFill"
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = PROMO_ORANGE
	fill.BorderSizePixel = 0
	fill.Parent = track
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	local status = addLabel("PromoStatus", "Continue in " .. tostring(PROMO_SECONDS) .. "s", 500, 18, 14, false, Color3.fromRGB(184, 196, 218), 8)

	local button = Instance.new("TextButton")
	button.Name = "ContinueButton"
	button.LayoutOrder = 9
	button.Size = UDim2.fromOffset(210, 44)
	button.BackgroundColor3 = Color3.fromRGB(42, 51, 69)
	button.BorderSizePixel = 0
	button.AutoButtonColor = false
	button.Active = false
	button.Font = Enum.Font.GothamBold
	button.Text = "Continue"
	button.TextSize = 17
	button.TextColor3 = Color3.fromRGB(135, 148, 170)
	button.Parent = card
	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 10)
	buttonCorner.Parent = button

	TweenService:Create(backdrop, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { BackgroundTransparency = 0.25 }):Play()

	local startedAt = os.clock()
	local ready = false
	local closing = false
	local function stop()
		if Ui.promoConnection then
			pcall(function()
				Ui.promoConnection:Disconnect()
			end)
			Ui.promoConnection = nil
		end
	end
	local function finish(alpha)
		if ready then
			return
		end
		ready = true
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		status.Text = "Ready - click Continue"
		button.Active = true
		button.AutoButtonColor = true
		button.BackgroundColor3 = PROMO_ORANGE
		button.TextColor3 = Color3.fromRGB(13, 17, 26)
		stop()
	end
	Ui.promoConnection = RunService.RenderStepped:Connect(function()
		if closing then
			return
		end
		local elapsed = os.clock() - startedAt
		if elapsed >= PROMO_SECONDS then
			finish(1)
			return
		end
		local alpha = math.clamp(elapsed / PROMO_SECONDS, 0, 1)
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		status.Text = "Continue in " .. tostring(math.max(1, math.ceil(PROMO_SECONDS - elapsed))) .. "s"
	end)
	button.Activated:Connect(function()
		if not ready or closing then
			return
		end
		closing = true
		stop()
		pcall(function()
			TweenService:Create(backdrop, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
		end)
		task.delay(0.25, function()
			if Ui.promo == gui then
				Ui.promo = nil
			end
			pcall(function()
				gui:Destroy()
			end)
			onContinue()
		end)
	end)
end

local function buildUi()
	local ok, loaded = pcall(function()
		if typeof(loadstring) ~= "function" then
			error("loadstring is not available in this executor")
		end
		local source = fetchRayfieldSource()
		if not source then
			error("could not download Rayfield from GitHub")
		end
		local chunk = loadstring(source)
		if not chunk then
			error("the download of Rayfield did not compile")
		end
		return chunk()
	end)
	if not ok or typeof(loaded) ~= "table" then
		warn("Operation Sierra: Rayfield failed to load (" .. tostring(loaded) .. ")")
		return
	end
	local rayfield = loaded
	Ui.rayfield = rayfield
	rayfieldBind = Settings.bind

	local window = rayfield:CreateWindow({
		Name = "Operation Sierra Exploits",
		LoadingTitle = "Operation Sierra Exploits",
		LoadingSubtitle = "Made by Aetos AI - Make your own exploits today!",
		Theme = DARK_THEME,
		ToggleUIKeybind = Settings.bind,
		ConfigurationSaving = { Enabled = false },
		Discord = { Enabled = false },
		KeySystem = false,
		DisableBuildWarnings = true,
		DisableRayfieldPrompts = true,
	})
	Ui.window = window
	if not window then
		return
	end
	tidyRayfieldTabs()

	local function addToggle(tab, name, key)
		tab:CreateToggle({
			Name = name,
			Flag = "os_" .. key,
			CurrentValue = Settings[key] == true,
			Callback = function(value)
				Settings[key] = value
				if key == "fullbright" then
					updateFullbright()
				end
				saveSettings()
			end,
		})
		Ui.tracked[#Ui.tracked + 1] = { flag = "os_" .. key, key = key }
	end

	local function addSlider(tab, name, key, minValue, maxValue, step, suffix)
		tab:CreateSlider({
			Name = name,
			Flag = "os_" .. key,
			Range = { minValue, maxValue },
			Increment = step,
			Suffix = suffix,
			CurrentValue = Settings[key],
			Callback = function(value)
				Settings[key] = value
				saveSettings()
			end,
		})
	end

	local function addDropdown(tab, name, key, options)
		tab:CreateDropdown({
			Name = name,
			Flag = "os_" .. key,
			Options = options,
			CurrentOption = { tostring(Settings[key]) },
			Callback = function(selected)
				local value = type(selected) == "table" and selected[1] or selected
				if value == nil then
					return
				end
				Settings[key] = value
				saveSettings()
			end,
		})
	end

	local function addColor(tab, name, key)
		tab:CreateColorPicker({
			Name = name,
			Flag = "os_" .. key,
			Color = Settings[key],
			Callback = function(color)
				Settings[key] = color
				saveSettings()
				if key == "highlightColor" and Aim.target and Settings.highlight then
					setHighlight(Aim.target)
				end
			end,
		})
	end

	local function addKeybind(tab, name, key, onChange)
		tab:CreateKeybind({
			Name = name,
			Flag = "os_" .. key,
			CurrentKeybind = Settings[key].Name,
			HoldToInteract = false,
			CallOnChange = true,
			Callback = function(keyName)
				local okKey, code = pcall(function()
					return Enum.KeyCode[keyName]
				end)
				if not okKey or not code then
					return
				end
				Settings[key] = code
				saveSettings()
				if onChange then
					onChange(code)
				end
			end,
		})
	end

	local silentTab = window:CreateTab("Silent Aim", 0)
	local targetLabel = silentTab:CreateParagraph({ Title = "Target", Content = "No target in view" })
	Ui.targetLabel = targetLabel

	silentTab:CreateSection("Silent aim")
	addToggle(silentTab, "Silent aim", "silentAim")
	addDropdown(silentTab, "Activation", "activation", ACTIVATIONS)
	addDropdown(silentTab, "Target part", "targetPart", TARGET_PARTS)
	addDropdown(silentTab, "Target priority", "targetPriority", PRIORITIES)
	addSlider(silentTab, "Distance weight", "distanceWeight", 0, 10, 1, " per 100 studs")
	addSlider(silentTab, "FOV", "fov", 5, 180, 1, "deg")
	addToggle(silentTab, "Show FOV circle", "showFov")
	addColor(silentTab, "FOV colour", "fovColor")
	addSlider(silentTab, "Max distance", "maxDistance", 0, 1500, 10, " studs")
	addToggle(silentTab, "Team check", "teamCheck")
	addToggle(silentTab, "Wall check", "wallCheck")
	addToggle(silentTab, "Highlight target", "highlight")
	addColor(silentTab, "Highlight colour", "highlightColor")
	silentTab:CreateParagraph({
		Title = "Target priority",
		Content = "Smart picks the enemy with the best mix of closeness to your crosshair and distance, so a close enemy near the crosshair beats a far one that is only slightly closer to it. Distance weight controls how much distance counts: 0 is crosshair only, higher favours close enemies. Crosshair picks whoever is nearest the crosshair inside the circle. Closest picks the nearest enemy inside the circle. The locked enemy keeps a small bonus so shots stay on them while they are still a good pick, and Cycle target steps through enemies in the same order.",
	})
	silentTab:CreateParagraph({
		Title = "Detectable: silent aim",
		Content = "Low risk. Every shot you fire is redirected to the chosen enemy inside the FOV circle; the server gets a normal FEC_Disparo shot pointed at them. A strict aim-angle check or a watching player can tell. Max distance 0 keeps the weapon's own range, and shots are skipped for enemies past your equipped gun's range. Target part Nearest picks whichever body part is closest to your crosshair. Turn Team check off to target teammates too.",
	})
	silentTab:CreateSection("Debug")
	addToggle(silentTab, "Write debug file", "debug")
	silentTab:CreateParagraph({
		Title = "Debug file",
		Content = "Saves shot details to OperationSierra/silent_debug.txt in your executor workspace folder.",
	})

	local espTab = window:CreateTab("ESP", 0)
	espTab:CreateSection("ESP")
	addToggle(espTab, "ESP", "esp")
	addToggle(espTab, "Enemies only", "espTeamCheck")
	addToggle(espTab, "Box", "espBox")
	addToggle(espTab, "Health bar", "espHealth")
	addToggle(espTab, "Name", "espName")
	addToggle(espTab, "Distance", "espDistance")
	addToggle(espTab, "Tracer", "espTracer")
	addSlider(espTab, "Draw distance", "espMaxDistance", 50, 2000, 25, " studs")
	addColor(espTab, "ESP colour", "espColor")
	espTab:CreateParagraph({
		Title = "Detectable: ESP",
		Content = "Low risk. The boxes, health bars, names, distance and tracers are drawn on your screen only, so the server cannot see them; a player watching your screen or recording can. Enemies only hides teammates.",
	})

	local optionsTab = window:CreateTab("Options", 0)
	optionsTab:CreateSection("World")
	addToggle(optionsTab, "Fullbright", "fullbright")
	optionsTab:CreateParagraph({
		Title = "Detectable: fullbright",
		Content = "Very low risk. Brightens the lighting on your screen only; the server and other players do not see it, so only someone watching your screen can tell. Turning it off or unloading restores your original lighting.",
	})
	optionsTab:CreateSection("Keys")
	addKeybind(optionsTab, "Aim key", "aimKey", function()
		Aim.held = false
		Aim.latched = false
	end)
	addKeybind(optionsTab, "Cycle target", "cycleKey")
	addKeybind(optionsTab, "Menu key", "bind")
	optionsTab:CreateParagraph({
		Title = "Keys",
		Content = "The aim key is used when Activation is Hold or Toggle. Cycle target steps through every enemy inside the FOV circle. A new Menu key works right away; the old one keeps working until you rerun the script.",
	})
	optionsTab:CreateSection("Script")
	optionsTab:CreateButton({
		Name = "Unload script",
		Callback = function()
			unload()
		end,
	})
	optionsTab:CreateParagraph({
		Title = "Unloading",
		Content = "Puts the shooting hook, FOV circle, ESP drawings, highlight, lighting and window back the way they were.",
	})
	optionsTab:CreateSection("About")
	optionsTab:CreateParagraph({
		Title = "Made by Aetos AI",
		Content = "https://aetosai.app/",
	})
end

local function syncUiSettings()
	local rayfield = Ui.rayfield
	local flags = rayfield and rayfield.Flags
	if typeof(flags) ~= "table" then
		return
	end
	for _, item in ipairs(Ui.tracked) do
		local element = flags[item.flag]
		if element then
			local value = element.CurrentValue
			if typeof(value) == "boolean" and Settings[item.key] ~= value then
				Settings[item.key] = value
				if item.key == "highlight" then
					setHighlight(Aim.target)
				elseif item.key == "fullbright" then
					updateFullbright()
				end
				silentNote(string.format("ui sync %s=%s", tostring(item.key), tostring(value)))
				saveSettings()
			end
		end
	end
end

local function refreshStatus()
	local label = Ui.targetLabel
	if not label then
		return
	end
	local text
	if Aim.target and Aim.part then
		local camera = Workspace.CurrentCamera
		local distance = camera and math.floor((Aim.part.Position - camera.CFrame.Position).Magnitude + 0.5) or 0
		text = string.format("%s - %s, %d studs", Aim.target.label, Aim.part.Name, distance)
	else
		text = "No target in view"
	end
	if text ~= Ui.lastTargetText then
		Ui.lastTargetText = text
		local ok = pcall(function()
			label:Set({ Title = "Target", Content = text })
		end)
		if not ok then
			Ui.targetLabel = nil
		end
	end
end

-- Input

local function onInputBegan(input, processed)
	if input.KeyCode == Settings.aimKey and Settings.activation ~= "Always" then
		if UserInputService:GetFocusedTextBox() then
			return
		end
		Aim.held = true
		if Settings.activation == "Toggle" then
			Aim.latched = not Aim.latched
		end
		silentNote(string.format("aim key down mode=%s latched=%s", tostring(Settings.activation), tostring(Aim.latched)))
		return
	end
	if input.KeyCode == Settings.cycleKey then
		if UserInputService:GetFocusedTextBox() then
			return
		end
		cycleTarget()
		return
	end
	if processed then
		return
	end
	if input.KeyCode == Settings.bind and Settings.bind ~= rayfieldBind then
		local rayfield = Ui.rayfield
		if rayfield then
			pcall(function()
				rayfield:SetVisibility(not rayfield:IsVisible())
			end)
		end
	end
end

local function onInputEnded(input)
	if input.KeyCode == Settings.aimKey then
		Aim.held = false
	end
end

-- Start and stop

unload = function()
	pcall(saveSettings)
	pcall(silentFlush)
	untrackAll()
	pcall(function()
		RunService:UnbindFromRenderStep("OperationSierraRender")
	end)
	pcall(function()
		RunService:UnbindFromRenderStep("OperationSierraFullbright")
	end)
	removeHook()
	pcall(clearTarget)
	pcall(clearDrawings)
	pcall(stopFullbrightWatch)
	pcall(restoreFullbright)
	if Ui.promoConnection then
		pcall(function()
			Ui.promoConnection:Disconnect()
		end)
		Ui.promoConnection = nil
	end
	if Ui.promo then
		pcall(function()
			Ui.promo:Destroy()
		end)
		Ui.promo = nil
	end
	if Ui.rayfield then
		pcall(function()
			Ui.rayfield:Destroy()
		end)
		Ui.rayfield = nil
	end
	Ui.window = nil
	Ui.targetLabel = nil
	Ui.lastTargetText = nil
	if env.OperationSierra and env.OperationSierra.unload == unload then
		env.OperationSierra = nil
	end
end

local function boot()
	loadSettings()
	validateSettings()
	updateFullbright()
	buildUi()
	local rayfield = Ui.rayfield
	if rayfield then
		pcall(function()
			rayfield:SetVisibility(false)
		end)
		showPromo(function()
			local current = Ui.rayfield
			if current then
				pcall(function()
					current:SetVisibility(true)
				end)
			end
		end)
	end
	installHook()
	local golpeFx = ReplicatedStorage:FindFirstChild("FEC_GolpeFX")
	if golpeFx and golpeFx:IsA("RemoteEvent") then
		track(golpeFx.OnClientEvent:Connect(function(...)
			local current = now()
			if current - silentDebug.lastGolpeNote < 0.2 then
				return
			end
			silentDebug.lastGolpeNote = current
			silentNote("golpe fx: " .. describeArgs(table.pack(...)))
		end))
	end
	track(UserInputService.InputBegan:Connect(onInputBegan))
	track(UserInputService.InputEnded:Connect(onInputEnded))
	track(RunService.Heartbeat:Connect(function()
		pushFullbright()
		syncUiSettings()
		updateAim()
		silentFlush()
	end))
	RunService:BindToRenderStep("OperationSierraRender", Enum.RenderPriority.Camera.Value + 20, function()
		tickDrawings()
		if now() >= Ui.nextStatus then
			Ui.nextStatus = now() + 0.25
			refreshStatus()
		end
	end)
	-- Runs last in the render step, as close to drawing as possible.
	pcall(function()
		RunService:BindToRenderStep("OperationSierraFullbright", Enum.RenderPriority.Last.Value, pushFullbright)
	end)
	env.OperationSierra = { unload = unload, version = "1.0" }
	if hooked then
		toast("Loaded. " .. Settings.bind.Name .. " opens the panel.")
	else
		toast("Loaded, but this executor cannot hook shots.")
	end
end

boot()
