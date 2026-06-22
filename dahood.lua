local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local isHoldingSpace = false
local clickConnection = nil
local visualsEnabled = true
local autoClickEnabled = false
local wallDetectEnabled = false

local savedPositions = {}

local function getClosestPlayer()
	local closestPlayer = nil
	local closestDistance = 150
	
	local localChar = LocalPlayer.Character
	if not localChar or not localChar:FindFirstChild("HumanoidRootPart") then
		return nil
	end
	
	local localRoot = localChar.HumanoidRootPart.Position
	
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer and player.Character then
			local root = player.Character:FindFirstChild("HumanoidRootPart")
			local head = player.Character:FindFirstChild("Head")
			if root and head then
				local distance = (localRoot - root.Position).Magnitude
				if distance < closestDistance then
					closestDistance = distance
					closestPlayer = player
				end
			end
		end
	end
	return closestPlayer
end

local function worldToScreen(position)
	local screenPos, onScreen = Camera:WorldToViewportPoint(position)
	return Vector2.new(screenPos.X, screenPos.Y), onScreen
end

-- Improved Wall Detect
local function isBodyPart(part)
	if not part then return false end
	local model = part:FindFirstAncestorWhichIsA("Model")
	return model and model:FindFirstChildWhichIsA("Humanoid") ~= nil
end

local wallDetectActive = false
local floorPart = nil  -- the fake floor we create under the player

local function createFloorPart()
    if floorPart then return end  -- already exists

    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local part = Instance.new("Part")
    part.Name        = "WallDetectFloor"
    part.Size        = Vector3.new(10, 1, 10)
    part.Anchored    = true
    part.CanCollide  = true
    part.Transparency = 1           -- invisible
    part.CFrame      = CFrame.new(root.Position - Vector3.new(0, 3, 0))  -- just below feet
    part.Parent      = Workspace

    floorPart = part
end

local function removeFloorPart()
    if floorPart then
        floorPart:Destroy()
        floorPart = nil
    end
end

local wallDetectActive = false

local function performWallDetect(screenPos)
    if not wallDetectEnabled or not autoClickEnabled then return {} end
    if wallDetectActive then return {} end
    wallDetectActive = true

    local ray = Camera:ScreenPointToRay(screenPos.X, screenPos.Y)
    local rayOrigin    = ray.Origin
    local rayDirection = ray.Direction.Unit

    local excluded = {}
    if LocalPlayer.Character then
        for _, v in ipairs(LocalPlayer.Character:GetDescendants()) do
            table.insert(excluded, v)
        end
        table.insert(excluded, LocalPlayer.Character)
    end

    local raycastParams = RaycastParams.new()
    raycastParams.FilterDescendantsInstances = excluded
    raycastParams.FilterType  = Enum.RaycastFilterType.Exclude
    raycastParams.IgnoreWater = true

    local teleportedParts  = {}
    local hitCache         = {}
    local currentOrigin    = rayOrigin
    local distanceTraveled = 0
    local maxDistance      = 10000
    local maxParts         = 500

    -- Check if the floor under the player is about to disappear
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    local floorNeeded = false

    while distanceTraveled < maxDistance and #teleportedParts < maxParts do
        local remaining = maxDistance - distanceTraveled
        local result    = Workspace:Raycast(currentOrigin, rayDirection * remaining, raycastParams)

        if not result then break end

        local part        = result.Instance
        local hitDistance = (result.Position - currentOrigin).Magnitude

        currentOrigin    = result.Position + rayDirection * 0.01
        distanceTraveled = distanceTraveled + hitDistance + 0.01

        if part and not hitCache[part] then
            hitCache[part] = true
            table.insert(excluded, part)
            raycastParams.FilterDescendantsInstances = excluded

            if not isBodyPart(part) and part.CanCollide then

                -- Check if this part is the floor the player is standing on
                if root then
                    local playerFeet = root.Position - Vector3.new(0, 3, 0)
                    local partTop    = part.Position.Y + (part.Size.Y / 2)
                    local dx         = math.abs(part.Position.X - root.Position.X)
                    local dz         = math.abs(part.Position.Z - root.Position.Z)

                    local isUnderPlayer = (
                        math.abs(playerFeet.Y - partTop) < 2 and
                        dx < (part.Size.X / 2 + 3) and
                        dz < (part.Size.Z / 2 + 3)
                    )

                    if isUnderPlayer then
                        floorNeeded = true
                    end
                end

                local originalCFrame = part.CFrame
                local ok = pcall(function()
                    part.CFrame = CFrame.new(0, 1000000, 0)
                end)
                if ok then
                    savedPositions[part] = originalCFrame
                    table.insert(teleportedParts, part)
                end
            end
        end
    end

    -- Spawn the fake floor if any floor part was teleported away
    if floorNeeded then
        createFloorPart()
    end

    wallDetectActive = false
    return teleportedParts
end

local function restoreWallParts(teleportedParts)
    if not teleportedParts then return end

    for _, part in ipairs(teleportedParts) do
        if savedPositions[part] then
            pcall(function()
                part.CFrame = savedPositions[part]
            end)
            savedPositions[part] = nil
        end
    end

    -- Remove fake floor now that real parts are back
    removeFloorPart()
end

local function startAutoClick()
	if clickConnection then return end
	
	clickConnection = RunService.Heartbeat:Connect(function()
		if not isHoldingSpace or not autoClickEnabled then return end
		
		local targetPlayer = getClosestPlayer()
		if not targetPlayer or not targetPlayer.Character then return end
		
		local head = targetPlayer.Character:FindFirstChild("Head")
		if not head then return end
		
		local screenPos, onScreen = worldToScreen(head.Position)
		if not onScreen then return end
		
		-- Wall Detect
		local teleportedParts = performWallDetect(screenPos)
		
		task.wait(0.000001)
		
		-- Simulate rapid left click
		VirtualInputManager:SendMouseButtonEvent(screenPos.X, screenPos.Y, 0, true, game, 0)
		task.wait(0.000001)
		VirtualInputManager:SendMouseButtonEvent(screenPos.X, screenPos.Y, 0, false, game, 0)
		
		task.wait(0.000001)
		restoreWallParts(teleportedParts)
	end)
end

local function stopAutoClick()
	if clickConnection then
		clickConnection:Disconnect()
		clickConnection = nil
	end
end

-- Visuals
local function setupCharacter(player, character)
	if player == LocalPlayer then return end

	local highlight = character:FindFirstChild("DebugHighlight")
	if not highlight then
		highlight = Instance.new("Highlight")
		highlight.Name = "DebugHighlight"
		highlight.FillColor = Color3.fromRGB(170, 0, 255)
		highlight.OutlineColor = Color3.fromRGB(170, 0, 255)
		highlight.FillTransparency = 0.5
		highlight.Parent = character
	end
	highlight.Enabled = visualsEnabled

	local head = character:FindFirstChild("Head")
	if not head then return end
	
	local gui = head:FindFirstChild("DebugNameGui")
	if not gui then
		gui = Instance.new("BillboardGui")
		gui.Name = "DebugNameGui"
		gui.Size = UDim2.new(0, 200, 0, 50)
		gui.StudsOffset = Vector3.new(0, 2.5, 0)
		gui.AlwaysOnTop = true
		gui.Parent = head

		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = player.Name
		label.TextColor3 = Color3.fromRGB(170, 0, 255)
		label.TextScaled = true
		label.Font = Enum.Font.SourceSansBold
		label.Parent = gui
	end
	gui.Enabled = visualsEnabled
end

local function setupPlayer(player)
	if player.Character then
		setupCharacter(player, player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		setupCharacter(player, character)
	end)
end

-- Modern UI (unchanged)
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "ModernAimbotUI"
screenGui.ResetOnSpawn = false
screenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 280, 0, 220)
mainFrame.Position = UDim2.new(0.5, -140, 0.3, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
mainFrame.BorderSizePixel = 0
mainFrame.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = mainFrame

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(170, 0, 255)
stroke.Thickness = 1.5
stroke.Parent = mainFrame

local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 40)
titleBar.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
titleBar.BorderSizePixel = 0
titleBar.Parent = mainFrame

local titleCorner = Instance.new("UICorner")
titleCorner.CornerRadius = UDim.new(0, 12)
titleCorner.Parent = titleBar

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -80, 1, 0)
titleLabel.Position = UDim2.new(0, 15, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Lithium Aimbot"
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.TextScaled = true
titleLabel.Font = Enum.Font.GothamBold
titleLabel.Parent = titleBar

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 30, 0, 30)
closeBtn.Position = UDim2.new(1, -35, 0.5, -15)
closeBtn.BackgroundTransparency = 1
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(255, 100, 100)
closeBtn.TextScaled = true
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Parent = titleBar

-- Dragging
local dragging = false
local dragStart, startPos

titleBar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = true
		dragStart = input.Position
		startPos = mainFrame.Position
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
		local delta = input.Position - dragStart
		mainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = false
	end
end)

closeBtn.MouseButton1Click:Connect(function()
	screenGui:Destroy()
end)

-- Toggle Creator
local function createToggle(parent, text, yOffset, defaultState, callback)
	local toggleFrame = Instance.new("Frame")
	toggleFrame.Size = UDim2.new(1, -30, 0, 45)
	toggleFrame.Position = UDim2.new(0, 15, 0, yOffset)
	toggleFrame.BackgroundTransparency = 1
	toggleFrame.Parent = parent
	
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(0.7, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = Color3.fromRGB(220, 220, 230)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextScaled = true
	label.Font = Enum.Font.Gotham
	label.Parent = toggleFrame
	
	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Size = UDim2.new(0, 50, 0, 28)
	toggleBtn.Position = UDim2.new(1, -65, 0.5, -14)
	toggleBtn.BackgroundColor3 = defaultState and Color3.fromRGB(170, 0, 255) or Color3.fromRGB(60, 60, 70)
	toggleBtn.Text = ""
	toggleBtn.Parent = toggleFrame
	
	local toggleCorner = Instance.new("UICorner")
	toggleCorner.CornerRadius = UDim.new(1, 0)
	toggleCorner.Parent = toggleBtn
	
	local knob = Instance.new("Frame")
	knob.Size = UDim2.new(0, 24, 0, 24)
	knob.Position = UDim2.new(defaultState and 1 or 0, defaultState and -26 or 2, 0.5, -12)
	knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	knob.Parent = toggleBtn
	
	local knobCorner = Instance.new("UICorner")
	knobCorner.CornerRadius = UDim.new(1, 0)
	knobCorner.Parent = knob
	
	local enabled = defaultState
	
	toggleBtn.MouseButton1Click:Connect(function()
		enabled = not enabled
		callback(enabled)
		
		if enabled then
			toggleBtn.BackgroundColor3 = Color3.fromRGB(170, 0, 255)
			TweenService:Create(knob, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {Position = UDim2.new(1, -26, 0.5, -12)}):Play()
		else
			toggleBtn.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
			TweenService:Create(knob, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {Position = UDim2.new(0, 2, 0.5, -12)}):Play()
		end
	end)
end

-- Toggles
createToggle(mainFrame, "Enable Visuals", 55, true, function(state)
	visualsEnabled = state
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			local highlight = player.Character:FindFirstChild("DebugHighlight")
			if highlight then highlight.Enabled = state end
			local gui = player.Character:FindFirstChild("DebugNameGui", true)
			if gui then gui.Enabled = state end
		end
	end
end)

createToggle(mainFrame, "Enable Auto Click", 110, false, function(state)
	autoClickEnabled = state
	if state and isHoldingSpace then
		startAutoClick()
	else
		stopAutoClick()
	end
end)

createToggle(mainFrame, "Wall Detect", 165, false, function(state)
	wallDetectEnabled = state
end)

-- Input
UserInputService.InputBegan:Connect(function(input, gpe)
	if gpe then return end
	if input.KeyCode == Enum.KeyCode.Space then
		isHoldingSpace = true
		if autoClickEnabled then
			startAutoClick()
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.Space then
		isHoldingSpace = false
		stopAutoClick()
	end
end)

-- Setup
for _, player in ipairs(Players:GetPlayers()) do
	setupPlayer(player)
end
Players.PlayerAdded:Connect(setupPlayer)

print("Neo Aimbot UI - Wall Detect set to max 5000 parts")
