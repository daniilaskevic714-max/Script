--[[
    Prison Life Tools v2.0
    Modernized & cleaned up

    Features:
    - Teleports (Police, Criminal Base, Prison, Yard, Cafeteria, Gate)
    - Anti-stun bypass (taser/arrest recovery)
    - ESP (team-colored highlights + name tags)
    - Spectate (cycle players, auto-skip dead/invalid)
    - Silent Aim (Stefanuk12 Aiming module)
    - QoL: WalkSpeed / JumpPower / Noclip toggles
    - Re-execute safe (cleans up previous instance)
]]

local __PLT_OK, __PLT_ERR = xpcall(function()

-- =========================
-- Services / locals
-- =========================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    warn("[PL Tools] LocalPlayer not found")
    return
end

local Camera = workspace.CurrentCamera

-- Cleanup previous instance if re-executed
local existingGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") and LocalPlayer.PlayerGui:FindFirstChild("PrisonLifeTools")
if existingGui then
    existingGui:Destroy()
end
pcall(function()
    if type(getgenv) == "function" then
        local env = getgenv()
        if type(env) == "table" and type(env.PLT_Cleanup) == "function" then
            env.PLT_Cleanup()
        end
    end
end)

-- =========================
-- State
-- =========================
local State = {
    Bypass = false,
    ESP = false,
    Noclip = false,
    Speed = false,
    Jump = false,
    SilentAim = false,
    Spectate = false,
}

local Connections = {}
local ESPObjects = {} -- [Player] = {Highlight=?, Billboard=?}
local Spectate = { Target = nil, DiedConn = nil, CharConn = nil }

Connections.CameraChanged = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    local cam = workspace.CurrentCamera
    if cam then Camera = cam end
end)

local Config = {
    WalkSpeedNormal = 16,
    WalkSpeedBoost = 28,
    JumpNormal = 50,
    JumpBoost = 100,
}

-- =========================
-- Character helpers
-- =========================
local function getCharacter(plr)
    plr = plr or LocalPlayer
    return plr.Character
end

local function getHumanoid(plr)
    local char = getCharacter(plr)
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function getRoot(plr)
    local char = getCharacter(plr)
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function isAlive(plr)
    local hum = getHumanoid(plr)
    return hum and hum.Health > 0
end

-- =========================
-- Notifications
-- =========================
local NotifyGui, NotifyList

local function ensureNotifyGui()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return end
    if NotifyGui and NotifyGui.Parent then return end

    NotifyGui = Instance.new("ScreenGui")
    NotifyGui.Name = "PLT_Notifications"
    NotifyGui.ResetOnSpawn = false
    NotifyGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    NotifyGui.Parent = pg

    NotifyList = Instance.new("Frame")
    NotifyList.Name = "List"
    NotifyList.AnchorPoint = Vector2.new(1, 1)
    NotifyList.Position = UDim2.new(1, -16, 1, -16)
    NotifyList.Size = UDim2.new(0, 260, 0, 200)
    NotifyList.BackgroundTransparency = 1
    NotifyList.Parent = NotifyGui

    local layout = Instance.new("UIListLayout")
    layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    layout.Padding = UDim.new(0, 6)
    layout.Parent = NotifyList
end

local function notify(text, kind)
    kind = kind or "info"
    pcall(ensureNotifyGui)
    if not NotifyList or not NotifyList.Parent then
        print("[PL Tools] " .. tostring(text))
        return
    end

    local colors = {
        info = Color3.fromRGB(45, 50, 65),
        success = Color3.fromRGB(30, 120, 70),
        warn = Color3.fromRGB(160, 110, 30),
        error = Color3.fromRGB(160, 55, 55),
    }

    local item = Instance.new("Frame")
    item.Size = UDim2.new(1, 0, 0, 34)
    item.BackgroundColor3 = colors[kind] or colors.info
    item.BackgroundTransparency = 0.1
    item.BorderSizePixel = 0
    item.Parent = NotifyList

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = item

    pcall(function()
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(255, 255, 255)
        stroke.Transparency = 0.85
        stroke.Thickness = 1
        stroke.Parent = item
    end)

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.new(1, -16, 1, 0)
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Font = Enum.Font.Gotham
    label.TextSize = 13
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.Text = tostring(text)
    pcall(function() label.TextTruncate = Enum.TextTruncate.AtEnd end)
    label.Parent = item

    item.BackgroundTransparency = 1
    label.TextTransparency = 1
    pcall(function()
        TweenService:Create(item, TweenInfo.new(0.18), {BackgroundTransparency = 0.1}):Play()
        TweenService:Create(label, TweenInfo.new(0.18), {TextTransparency = 0}):Play()
    end)

    task.delay(2.2, function()
        if not item or not item.Parent then return end
        local ok = pcall(function()
            local t1 = TweenService:Create(item, TweenInfo.new(0.25), {BackgroundTransparency = 1})
            local t2 = TweenService:Create(label, TweenInfo.new(0.25), {TextTransparency = 1})
            t1:Play() t2:Play()
            t1.Completed:Wait()
        end)
        if not ok then
            item.BackgroundTransparency = 1
            label.TextTransparency = 1
        end
        if item and item.Parent then item:Destroy() end
    end)
end
-- =========================
-- Teleport
-- =========================
local Locations = {
    {
        name = "Police Armory",
        icon = "🔵",
        color = Color3.fromRGB(0, 100, 180),
        pos = Vector3.new(836, 99, 2271),
        patterns = {"policearmory", "armory", "policestation"},
    },
    {
        name = "Criminal Base",
        icon = "🔴",
        color = Color3.fromRGB(170, 40, 40),
        pos = Vector3.new(-864, 94, 2085),
        patterns = {"criminalbase", "criminalarmory", "criminals"},
    },
    {
        name = "Prison Cells",
        icon = "🔒",
        color = Color3.fromRGB(90, 90, 110),
        pos = Vector3.new(918, 99, 2440),
        patterns = {"cellblock", "cell", "jail"},
    },
    {
        name = "Cafeteria",
        icon = "🍽️",
        color = Color3.fromRGB(150, 130, 50),
        pos = Vector3.new(933, 99, 2290),
        patterns = {"cafeteria", "canteen", "dining"},
    },
    {
        name = "Yard",
        icon = "🌤️",
        color = Color3.fromRGB(70, 140, 70),
        pos = Vector3.new(780, 98, 2461),
        patterns = {"yard"},
    },
    {
        name = "Gate / Exit",
        icon = "🚪",
        color = Color3.fromRGB(110, 110, 130),
        pos = Vector3.new(492, 98, 2216),
        patterns = {"gate", "exit", "door"},
    },
}

local function findPositionByPatterns(patterns)
    for _, obj in ipairs(workspace:GetDescendants()) do
        local lname = string.lower(obj.Name)
        for _, pat in ipairs(patterns) do
            if lname:find(pat, 1, true) then
                if obj:IsA("BasePart") then
                    return obj.Position
                end
                if obj:IsA("Model") then
                    local part = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true)
                    if part then return part.Position end
                end
            end
        end
    end
    return nil
end

local function teleportTo(position, label)
    local root = getRoot()
    if not root then
        notify("No character/root", "error")
        return false
    end
    if not position then
        notify("Location not found: " .. tostring(label), "warn")
        return false
    end

    local ok, err = pcall(function()
        root.CFrame = CFrame.new(position + Vector3.new(0, 3, 0))
    end)

    if ok then
        notify("Teleported: " .. tostring(label), "success")
        return true
    else
        notify("Teleport failed: " .. tostring(err), "error")
        return false
    end
end

local function teleportLocation(loc)
    -- Prefer known static position (fast, reliable for Prison Life)
    if loc.pos then
        return teleportTo(loc.pos, loc.name)
    end
    local found = findPositionByPatterns(loc.patterns or {})
    return teleportTo(found, loc.name)
end
-- =========================
-- Bypass (anti-stun / taser recovery)
-- =========================
local function applyBypass(hum, char)
    if not hum then return end

    -- Restore movement if stunned
    if hum.PlatformStand then
        hum.PlatformStand = false
    end
    if hum.Sit then
        hum.Sit = false
    end

    local targetSpeed = State.Speed and Config.WalkSpeedBoost or Config.WalkSpeedNormal
    local targetJump = State.Jump and Config.JumpBoost or Config.JumpNormal

    if hum.WalkSpeed < targetSpeed then
        hum.WalkSpeed = targetSpeed
    end
    if hum.JumpPower < targetJump then
        hum.JumpPower = targetJump
    end

    -- Remove common stun objects
    if char then
        local stunAnim = char:FindFirstChild("StunAnimation")
        if stunAnim then stunAnim:Destroy() end

        -- Some versions place stun-related values/constraints
        for _, name in ipairs({"Taser", "Tased", "HandCuffs", "Arrested"}) do
            local inst = char:FindFirstChild(name)
            if inst and (inst:IsA("BoolValue") or inst:IsA("NumberValue") or inst:IsA("IntValue")) then
                pcall(function() inst:Destroy() end)
            end
        end
    end
end

local function startBypassLoop()
    if Connections.Bypass then Connections.Bypass:Disconnect() end
    Connections.Bypass = RunService.Heartbeat:Connect(function()
        if not State.Bypass then return end
        local hum = getHumanoid()
        local char = getCharacter()
        if hum then
            applyBypass(hum, char)
        end
    end)
end

local function stopBypassLoop()
    if Connections.Bypass then
        Connections.Bypass:Disconnect()
        Connections.Bypass = nil
    end
end

local function setBypass(enabled)
    State.Bypass = enabled
    if enabled then
        startBypassLoop()
        notify("Bypass ON", "success")
    else
        stopBypassLoop()
        -- restore defaults gently (respect active toggles)
        local hum = getHumanoid()
        if hum then
            hum.WalkSpeed = State.Speed and Config.WalkSpeedBoost or Config.WalkSpeedNormal
            hum.JumpPower = State.Jump and Config.JumpBoost or Config.JumpNormal
            hum.PlatformStand = false
        end
        notify("Bypass OFF", "warn")
    end
end
-- =========================
-- Movement QoL (Speed / Jump / Noclip)
-- =========================
local function applyMovement()
    local hum = getHumanoid()
    local char = getCharacter()
    if not hum then return end

    if State.Speed then
        if hum.WalkSpeed ~= Config.WalkSpeedBoost then
            hum.WalkSpeed = Config.WalkSpeedBoost
        end
    end
    if State.Jump then
        if hum.JumpPower ~= Config.JumpBoost then
            hum.JumpPower = Config.JumpBoost
        end
    end

    if State.Noclip and char then
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then
                part.CanCollide = false
            end
        end
    end
end

local function startMovementLoop()
    if Connections.Movement then Connections.Movement:Disconnect() end
    Connections.Movement = RunService.Stepped:Connect(function()
        if State.Speed or State.Jump or State.Noclip then
            applyMovement()
        end
    end)
end

local function stopMovementLoopIfIdle()
    if not State.Speed and not State.Jump and not State.Noclip then
        if Connections.Movement then
            Connections.Movement:Disconnect()
            Connections.Movement = nil
        end
    end
end

local function setSpeed(enabled)
    State.Speed = enabled
    local hum = getHumanoid()
    if hum then
        hum.WalkSpeed = enabled and Config.WalkSpeedBoost or Config.WalkSpeedNormal
    end
    if enabled then startMovementLoop() else stopMovementLoopIfIdle() end
    notify("Speed " .. (enabled and "ON (" .. Config.WalkSpeedBoost .. ")" or "OFF"), enabled and "success" or "warn")
end

local function setJump(enabled)
    State.Jump = enabled
    local hum = getHumanoid()
    if hum then
        hum.UseJumpPower = true
        hum.JumpPower = enabled and Config.JumpBoost or Config.JumpNormal
    end
    if enabled then startMovementLoop() else stopMovementLoopIfIdle() end
    notify("Jump " .. (enabled and "ON (" .. Config.JumpBoost .. ")" or "OFF"), enabled and "success" or "warn")
end

local function setNoclip(enabled)
    State.Noclip = enabled
    if enabled then
        startMovementLoop()
        notify("Noclip ON", "success")
    else
        stopMovementLoopIfIdle()
        -- restore collisions
        local char = getCharacter()
        if char then
            for _, part in ipairs(char:GetDescendants()) do
                if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                    part.CanCollide = true
                end
            end
            local hrp = char:FindFirstChild("HumanoidRootPart")
            if hrp then hrp.CanCollide = true end
        end
        notify("Noclip OFF", "warn")
    end
end
-- =========================
-- ESP
-- =========================
local function getTeamColor(plr)
    -- Prefer actual Team (reliable in Prison Life)
    if plr.Team then
        local name = string.lower(plr.Team.Name or "")
        if name:find("guard") or name:find("police") then
            return Color3.fromRGB(0, 140, 255)
        end
        if name:find("inmate") or name:find("prisoner") then
            return Color3.fromRGB(255, 165, 0)
        end
        if name:find("criminal") then
            return Color3.fromRGB(255, 60, 60)
        end
        -- Use TeamColor as fallback
        local ok, brick = pcall(function() return plr.TeamColor end)
        if ok and brick then
            return brick.Color
        end
    end

    -- Fallback: shirt/pants name heuristic
    local char = plr.Character
    if char then
        local shirt = char:FindFirstChildOfClass("Shirt")
        if shirt then
            local s = string.lower(shirt.ShirtTemplate or shirt.Name or "")
            if s:find("police") or s:find("guard") then return Color3.fromRGB(0, 140, 255) end
            if s:find("prison") or s:find("inmate") or s:find("orange") then return Color3.fromRGB(255, 165, 0) end
        end
        local pants = char:FindFirstChildOfClass("Pants")
        if pants then
            local p = string.lower(pants.PantsTemplate or pants.Name or "")
            if p:find("police") or p:find("guard") then return Color3.fromRGB(0, 140, 255) end
            if p:find("prison") or p:find("inmate") or p:find("orange") then return Color3.fromRGB(255, 165, 0) end
        end
    end

    return Color3.fromRGB(255, 255, 255)
end

local function clearESPForPlayer(plr)
    local entry = ESPObjects[plr]
    if not entry then return end
    if entry.Highlight and entry.Highlight.Parent then
        entry.Highlight:Destroy()
    end
    if entry.Billboard and entry.Billboard.Parent then
        entry.Billboard:Destroy()
    end
    ESPObjects[plr] = nil
end

local function clearAllESP()
    for plr, _ in pairs(ESPObjects) do
        clearESPForPlayer(plr)
    end
    -- Also sweep stray objects parented to characters (in case of orphaned)
    for _, plr in ipairs(Players:GetPlayers()) do
        local char = plr.Character
        if char then
            local h = char:FindFirstChild("PLT_Highlight")
            if h then h:Destroy() end
            local head = char:FindFirstChild("Head")
            if head then
                local b = head:FindFirstChild("PLT_NameTag")
                if b then b:Destroy() end
            end
        end
    end
end

local function applyESPToPlayer(plr)
    if not State.ESP then return end
    if plr == LocalPlayer then return end

    local char = plr.Character
    if not char then return end
    local head = char:FindFirstChild("Head")
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local color = getTeamColor(plr)
    local entry = ESPObjects[plr] or {}

    -- Highlight
    local highlight = entry.Highlight
    if not highlight or not highlight.Parent or highlight.Adornee ~= char then
        if highlight and highlight.Parent then highlight:Destroy() end
        -- remove any stale one
        local old = char:FindFirstChild("PLT_Highlight")
        if old then old:Destroy() end

        highlight = Instance.new("Highlight")
        highlight.Name = "PLT_Highlight"
        highlight.Adornee = char
        highlight.FillTransparency = 0.75
        highlight.OutlineTransparency = 0
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.Parent = char
        entry.Highlight = highlight
    end
    highlight.FillColor = color
    highlight.OutlineColor = color

    -- Name tag billboard
    if head then
        local billboard = entry.Billboard
        if not billboard or not billboard.Parent or billboard.Adornee ~= head then
            if billboard and billboard.Parent then billboard:Destroy() end
            local oldB = head:FindFirstChild("PLT_NameTag")
            if oldB then oldB:Destroy() end

            billboard = Instance.new("BillboardGui")
            billboard.Name = "PLT_NameTag"
            billboard.Adornee = head
            billboard.Size = UDim2.new(0, 160, 0, 40)
            billboard.StudsOffset = Vector3.new(0, 2.8, 0)
            billboard.AlwaysOnTop = true
            billboard.LightInfluence = 0
            billboard.Parent = head

            local nameLabel = Instance.new("TextLabel")
            nameLabel.Name = "Label"
            nameLabel.BackgroundTransparency = 1
            nameLabel.Size = UDim2.new(1, 0, 1, 0)
            nameLabel.Font = Enum.Font.GothamBold
            nameLabel.TextScaled = false
            nameLabel.TextSize = 13
            nameLabel.TextStrokeTransparency = 0.3
            nameLabel.TextColor3 = Color3.new(1, 1, 1)
            nameLabel.Parent = billboard

            entry.Billboard = billboard
        end

        local label = entry.Billboard:FindFirstChild("Label")
        if label then
            local dist = 0
            local myRoot = getRoot()
            if myRoot and hrp then
                dist = math.floor((myRoot.Position - hrp.Position).Magnitude)
            end
            label.Text = string.format("%s  [%dm]", plr.Name, dist)
            label.TextColor3 = color
        end
    end

    ESPObjects[plr] = entry
end

local function refreshESP()
    if not State.ESP then return end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            pcall(applyESPToPlayer, plr)
        end
    end
end

local function setESP(enabled)
    State.ESP = enabled
    if enabled then
        refreshESP()
        -- periodic refresh to update distance / catch respawns missed by events
        if Connections.ESPRefresh then Connections.ESPRefresh:Disconnect() end
        local accum = 0
        Connections.ESPRefresh = RunService.Heartbeat:Connect(function(dt)
            accum = accum + dt
            if accum >= 0.5 then
                accum = 0
                refreshESP()
            end
        end)
        notify("ESP ON", "success")
    else
        if Connections.ESPRefresh then
            Connections.ESPRefresh:Disconnect()
            Connections.ESPRefresh = nil
        end
        clearAllESP()
        notify("ESP OFF", "warn")
    end
end
-- =========================
-- Forward declarations (assigned later)
-- =========================
local setSpectateTarget, stopSpectate, spectateNext, clearSpectateBinds
local cleanup

-- =========================
-- Player tracking (ESP)
-- =========================
local function hookPlayer(plr)
    if plr == LocalPlayer then return end

    plr.CharacterAdded:Connect(function()
        task.wait(0.5)
        if State.ESP then
            pcall(applyESPToPlayer, plr)
        end
    end)

    plr.CharacterRemoving:Connect(function()
        clearESPForPlayer(plr)
    end)
end

for _, plr in ipairs(Players:GetPlayers()) do
    hookPlayer(plr)
end

Connections.PlayerAdded = Players.PlayerAdded:Connect(function(plr)
    hookPlayer(plr)
    if State.ESP then
        task.delay(1, function()
            if State.ESP then pcall(applyESPToPlayer, plr) end
        end)
    end
end)

Connections.PlayerRemoving = Players.PlayerRemoving:Connect(function(plr)
    clearESPForPlayer(plr)
    if State.Spectate and Spectate.Target == plr then
        clearSpectateBinds()
        Spectate.Target = nil
        notify(plr.Name .. " left the game", "warn")
        task.defer(function()
            if State.Spectate and Spectate.Target == nil then
                -- try to move to someone else
                local candidates = {}
                for _, p in ipairs(Players:GetPlayers()) do
                    if p ~= LocalPlayer and isAlive(p) then table.insert(candidates, p) end
                end
                if #candidates > 0 then
                    pcall(function() setSpectateTarget(candidates[1]) end)
                else
                    pcall(stopSpectate)
                end
            end
        end)
    end
end)
-- =========================
-- Spectate
-- =========================
local function getSpectateCandidates()
    local list = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            table.insert(list, plr)
        end
    end
    table.sort(list, function(a, b) return a.Name:lower() < b.Name:lower() end)
    return list
end

clearSpectateBinds = function()
    if Spectate.DiedConn then
        Spectate.DiedConn:Disconnect()
        Spectate.DiedConn = nil
    end
    if Spectate.CharConn then
        Spectate.CharConn:Disconnect()
        Spectate.CharConn = nil
    end
end

local function attachCameraTo(plr)
    local char = getCharacter(plr)
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        Camera.CameraSubject = hum
    else
        Camera.CameraSubject = char
    end
    return true
end

stopSpectate = function()
    State.Spectate = false
    clearSpectateBinds()
    Spectate.Target = nil

    local myHum = getHumanoid()
    local myChar = getCharacter()
    if myHum then
        Camera.CameraSubject = myHum
    elseif myChar then
        Camera.CameraSubject = myChar
    end

    notify("Spectate OFF", "warn")
end

setSpectateTarget = function(plr)
    if not plr or plr == LocalPlayer then
        stopSpectate()
        return false
    end

    local char = plr.Character
    if not char then
        notify(plr.Name .. " has no character", "warn")
        return false
    end

    clearSpectateBinds()
    Spectate.Target = plr
    State.Spectate = true
    attachCameraTo(plr)
    notify("Spectating: " .. plr.Name, "info")

    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        Spectate.DiedConn = hum.Died:Connect(function()
            if State.Spectate and Spectate.Target == plr then
                notify(plr.Name .. " died, switching...", "warn")
                task.delay(0.4, function()
                    if State.Spectate and Spectate.Target == plr then
                        -- try next alive
                        local candidates = getSpectateCandidates()
                        local picked = nil
                        for _, c in ipairs(candidates) do
                            if c ~= plr and isAlive(c) then
                                picked = c
                                break
                            end
                        end
                        if picked then
                            setSpectateTarget(picked)
                        else
                            stopSpectate()
                        end
                    end
                end)
            end
        end)
    end

    -- If they respawn, reattach
    Spectate.CharConn = plr.CharacterAdded:Connect(function(newChar)
        if not (State.Spectate and Spectate.Target == plr) then return end
        task.wait(0.3)
        if not (State.Spectate and Spectate.Target == plr) then return end
        local newHum = newChar:WaitForChild("Humanoid", 5)
        if newHum then
            Camera.CameraSubject = newHum
            if Spectate.DiedConn then Spectate.DiedConn:Disconnect() end
            Spectate.DiedConn = newHum.Died:Connect(function()
                if State.Spectate and Spectate.Target == plr then
                    notify(plr.Name .. " died, switching...", "warn")
                    task.delay(0.4, function()
                        if State.Spectate and Spectate.Target == plr then
                            local candidates = getSpectateCandidates()
                            for _, c in ipairs(candidates) do
                                if c ~= plr and isAlive(c) then
                                    setSpectateTarget(c)
                                    return
                                end
                            end
                            stopSpectate()
                        end
                    end)
                end
            end)
        end
    end)

    return true
end

spectateNext = function(direction)
    direction = direction or 1
    local candidates = getSpectateCandidates()
    if #candidates == 0 then
        notify("No players to spectate", "warn")
        stopSpectate()
        return
    end

    local currentIndex = 0
    for i, p in ipairs(candidates) do
        if p == Spectate.Target then
            currentIndex = i
            break
        end
    end

    for step = 1, #candidates do
        local idx = ((currentIndex - 1 + direction * step) % #candidates) + 1
        local plr = candidates[idx]
        if plr and plr ~= LocalPlayer and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") then
            setSpectateTarget(plr)
            return
        end
    end

    notify("No valid spectate targets", "warn")
    stopSpectate()
end
-- =========================
-- Silent Aim (external module)
-- =========================
local SilentAim = {
    Loaded = false,
    Module = nil, -- Aiming module table if available
}

local function resolveAimingModule()
    -- Common exposure patterns
    if type(getgenv) == "function" then
        local env = getgenv()
        if type(env.Aiming) == "table" then return env.Aiming end
        if type(env.AimingModule) == "table" then return env.AimingModule end
    end
    if type(_G.Aiming) == "table" then return _G.Aiming end
    return nil
end

local function loadSilentAim()
    if SilentAim.Loaded then return true end

    local ok, result = pcall(function()
        -- Stefanuk12 Aiming module - Universal Silent Aim example
        return loadstring(game:HttpGet("https://raw.githubusercontent.com/Stefanuk12/Aiming/main/Examples/UniversalSilentAim.lua", true))()
    end)

    if not ok then
        warn("[PL Tools] Silent Aim load failed: " .. tostring(result))
        return false, result
    end

    SilentAim.Loaded = true

    -- Try to capture module reference
    if type(result) == "table" then
        SilentAim.Module = result
    else
        SilentAim.Module = resolveAimingModule()
    end

    -- Some builds expose Aiming globally after load
    if not SilentAim.Module then
        task.defer(function()
            SilentAim.Module = resolveAimingModule()
        end)
    end

    return true
end

local function setSilentAimEnabled(enabled)
    -- Prefer module table toggle
    local mod = SilentAim.Module or resolveAimingModule()
    if type(mod) == "table" then
        SilentAim.Module = mod

        -- Common API shapes
        if type(mod.Enabled) == "boolean" or mod.Enabled == nil then
            mod.Enabled = enabled
            if type(mod.ShowFOV) == "boolean" then
                -- keep FOV visibility in sync if present (optional, don't force)
            end
            return true
        end

        if type(mod.Toggle) == "function" then
            local ok = pcall(function() mod.Toggle(enabled) end)
            return ok
        end

        -- Some variants nest settings
        if type(mod.Settings) == "table" then
            mod.Settings.Enabled = enabled
            return true
        end
    end

    -- Fallback: try getgenv().Aiming again
    if type(getgenv) == "function" then
        local env = getgenv()
        if type(env.Aiming) == "table" then
            env.Aiming.Enabled = enabled
            SilentAim.Module = env.Aiming
            return true
        end
    end

    return false
end

local function toggleSilentAim()
    if not SilentAim.Loaded then
        notify("Loading Silent Aim module...", "info")
        local ok, err = loadSilentAim()
        if not ok then
            notify("Silent Aim load failed", "error")
            return
        end
        -- Give the script a moment to initialize globals
        task.wait(0.2)
        SilentAim.Module = SilentAim.Module or resolveAimingModule()
    end

    local want = not State.SilentAim
    local ok = setSilentAimEnabled(want)
    if ok then
        State.SilentAim = want
        notify("Silent Aim " .. (want and "ON" or "OFF"), want and "success" or "warn")
    else
        -- If we couldn't toggle but the module was just loaded, assume it's active
        if want and SilentAim.Loaded then
            State.SilentAim = true
            notify("Silent Aim loaded (toggle may be limited)", "warn")
        else
            notify("Silent Aim toggle not supported by module", "error")
        end
    end
end
-- =========================
-- GUI
-- =========================
local PlayerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 10)
if not PlayerGui then
    warn("[PL Tools] PlayerGui not found, aborting")
    return
end

local gui = Instance.new("ScreenGui")
gui.Name = "PrisonLifeTools"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.IgnoreGuiInset = false
gui.Parent = PlayerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.Size = UDim2.new(0, 230, 0, 430)
root.Position = UDim2.new(1, 20, 0.5, -215) -- start off-screen for tween
root.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
root.BackgroundTransparency = 0.05
root.BorderSizePixel = 0
root.Active = true
root.Parent = gui

pcall(function()
    TweenService:Create(root, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
        Position = UDim2.new(1, -250, 0.5, -215)
    }):Play()
end)

local rootCorner = Instance.new("UICorner")
rootCorner.CornerRadius = UDim.new(0, 12)
rootCorner.Parent = root

pcall(function()
    local rootStroke = Instance.new("UIStroke")
    rootStroke.Color = Color3.fromRGB(255, 255, 255)
    rootStroke.Transparency = 0.88
    rootStroke.Thickness = 1
    rootStroke.Parent = root
end)

-- Title bar
local titleBar = Instance.new("Frame")
titleBar.Name = "TitleBar"
titleBar.Size = UDim2.new(1, 0, 0, 40)
titleBar.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
titleBar.BackgroundTransparency = 0.1
titleBar.BorderSizePixel = 0
titleBar.Parent = root

local titleCorner = Instance.new("UICorner")
titleCorner.CornerRadius = UDim.new(0, 12)
titleCorner.Parent = titleBar

-- cover bottom corners of title bar so it blends with root
local titleFill = Instance.new("Frame")
titleFill.Size = UDim2.new(1, 0, 0, 12)
titleFill.Position = UDim2.new(0, 0, 1, -12)
titleFill.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
titleFill.BackgroundTransparency = 0.1
titleFill.BorderSizePixel = 0
titleFill.Parent = titleBar

local titleLabel = Instance.new("TextLabel")
titleLabel.BackgroundTransparency = 1
titleLabel.Position = UDim2.new(0, 14, 0, 0)
titleLabel.Size = UDim2.new(1, -80, 1, 0)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 15
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Text = "Prison Life Tools"
titleLabel.Parent = titleBar

local subtitle = Instance.new("TextLabel")
subtitle.BackgroundTransparency = 1
subtitle.Position = UDim2.new(0, 14, 0, 22)
subtitle.Size = UDim2.new(1, -80, 0, 14)
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 10
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.TextColor3 = Color3.fromRGB(170, 175, 190)
subtitle.Text = "v2.0  •  modernized"
subtitle.Parent = titleBar

local function makeTopButton(text, offsetX, bg)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0, 26, 0, 26)
    b.Position = UDim2.new(1, offsetX, 0, 7)
    b.BackgroundColor3 = bg
    b.BackgroundTransparency = 0.15
    b.Text = text
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.BorderSizePixel = 0
    b.AutoButtonColor = true
    b.Parent = titleBar
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 7)
    c.Parent = b
    return b
end

local closeBtn = makeTopButton("×", -34, Color3.fromRGB(170, 55, 55))
local miniBtn  = makeTopButton("–", -64, Color3.fromRGB(60, 65, 80))

-- Content
local content = Instance.new("ScrollingFrame")
content.Name = "Content"
content.Position = UDim2.new(0, 10, 0, 48)
content.Size = UDim2.new(1, -20, 1, -58)
content.BackgroundTransparency = 1
content.BorderSizePixel = 0
content.CanvasSize = UDim2.new(0, 0, 0, 0)
content.ScrollBarThickness = 4
content.ScrollBarImageColor3 = Color3.fromRGB(120, 130, 160)
content.ScrollingDirection = Enum.ScrollingDirection.Y
content.Parent = root

local listLayout = Instance.new("UIListLayout")
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0, 6)
listLayout.Parent = content

-- Manual canvas sizing (more compatible than AutomaticCanvasSize)
local function updateCanvasSize()
    content.CanvasSize = UDim2.new(0, 0, 0, listLayout.AbsoluteContentSize.Y + 12)
end
listLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(updateCanvasSize)
updateCanvasSize()

local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 2)
pad.PaddingBottom = UDim.new(0, 6)
pad.PaddingLeft = UDim.new(0, 2)
pad.PaddingRight = UDim.new(0, 2)
pad.Parent = content

local layoutOrder = 0
local function nextOrder()
    layoutOrder = layoutOrder + 1
    return layoutOrder
end
-- Custom drag (title bar)
do
    local dragging = false
    local dragStart, startPos

    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = root.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    titleBar.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local delta = input.Position - dragStart
        root.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end)
end

-- Minimize / close
local minimized = false
miniBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    content.Visible = not minimized
    if minimized then
        root.Size = UDim2.new(0, 230, 0, 40)
        miniBtn.Text = "+"
    else
        root.Size = UDim2.new(0, 230, 0, 430)
        miniBtn.Text = "–"
    end
end)

-- (close button wired to cleanup below)

-- UI builders
local function createSection(text)
    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1
    lbl.Size = UDim2.new(1, -4, 0, 18)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextColor3 = Color3.fromRGB(150, 160, 185)
    lbl.Text = string.upper(text)
    lbl.LayoutOrder = nextOrder()
    lbl.Parent = content
    return lbl
end

local function createButton(text, bgColor, onClick)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -4, 0, 32)
    btn.BackgroundColor3 = bgColor or Color3.fromRGB(55, 60, 75)
    btn.BackgroundTransparency = 0.1
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = true
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 13
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Text = text
    btn.LayoutOrder = nextOrder()
    btn.Parent = content

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = btn

    pcall(function()
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(255, 255, 255)
        stroke.Transparency = 0.92
        stroke.Thickness = 1
        stroke.Parent = btn
    end)

    btn.MouseButton1Click:Connect(function()
        local ok, err = pcall(onClick)
        if not ok then
            warn("[PL Tools] Button error: " .. tostring(err))
            notify("Error: " .. tostring(err), "error")
        end
    end)

    return btn
end

local function createToggle(text, default, onToggle, onColor, offColor)
    onColor = onColor or Color3.fromRGB(40, 140, 75)
    offColor = offColor or Color3.fromRGB(55, 60, 75)

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -4, 0, 32)
    btn.BackgroundColor3 = default and onColor or offColor
    btn.BackgroundTransparency = 0.1
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = true
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 13
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.LayoutOrder = nextOrder()
    btn.Parent = content

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = btn

    pcall(function()
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(255, 255, 255)
        stroke.Transparency = 0.92
        stroke.Thickness = 1
        stroke.Parent = btn
    end)

    local state = default and true or false

    local function render()
        btn.Text = text .. (state and ": ON" or ": OFF")
        btn.BackgroundColor3 = state and onColor or offColor
    end

    btn.MouseButton1Click:Connect(function()
        local newState = not state
        local ok, err = pcall(onToggle, newState)
        if not ok then
            warn("[PL Tools] Toggle error: " .. tostring(err))
            notify("Error: " .. tostring(err), "error")
            return
        end
        state = newState
        render()
    end)

    render()

    -- allow external sync
    local api = {}
    function api:Set(value)
        state = value and true or false
        render()
    end
    function api:Get()
        return state
    end
    api.Button = btn
    return api
end

-- =========================
-- UI Content
-- =========================
createSection("Teleports")

for _, loc in ipairs(Locations) do
    createButton(loc.icon .. "  " .. loc.name, loc.color, function()
        teleportLocation(loc)
    end)
end

createSection("Player")

local bypassToggle = createToggle("🛡️  Bypass", false, function(on)
    setBypass(on)
end, Color3.fromRGB(40, 140, 75), Color3.fromRGB(150, 55, 55))

local speedToggle = createToggle("⚡  Speed", false, function(on)
    setSpeed(on)
end, Color3.fromRGB(40, 140, 75), Color3.fromRGB(55, 60, 75))

local jumpToggle = createToggle("🦘  Jump", false, function(on)
    setJump(on)
end, Color3.fromRGB(40, 140, 75), Color3.fromRGB(55, 60, 75))

local noclipToggle = createToggle("👻  Noclip", false, function(on)
    setNoclip(on)
end, Color3.fromRGB(40, 140, 75), Color3.fromRGB(55, 60, 75))

createSection("Visuals")

local espToggle = createToggle("👁️  ESP", false, function(on)
    setESP(on)
end, Color3.fromRGB(0, 140, 120), Color3.fromRGB(55, 60, 75))

createSection("Spectate")

createButton("⏭️  Next Player", Color3.fromRGB(60, 95, 150), function()
    spectateNext(1)
end)

createButton("⏮️  Previous Player", Color3.fromRGB(60, 95, 150), function()
    spectateNext(-1)
end)

createButton("⏹️  Stop Spectate", Color3.fromRGB(150, 55, 55), function()
    stopSpectate()
end)

createSection("Combat")

local saToggle = createToggle("🎯  Silent Aim", false, function(on)
    if on then
        -- toggleSilentAim() handles loading + toggling; but our toggle UI expects onToggle to apply the desired state.
        -- We'll handle it manually to keep UI in sync.
        if not SilentAim.Loaded then
            notify("Loading Silent Aim module...", "info")
            local okLoad = loadSilentAim()
            if not okLoad then
                error("Silent Aim load failed")
            end
            task.wait(0.2)
            SilentAim.Module = SilentAim.Module or resolveAimingModule()
        end
        local ok = setSilentAimEnabled(true)
        if ok then
            State.SilentAim = true
            notify("Silent Aim ON", "success")
        else
            State.SilentAim = true
            notify("Silent Aim loaded (toggle may be limited)", "warn")
        end
    else
        local ok = setSilentAimEnabled(false)
        State.SilentAim = false
        if ok then
            notify("Silent Aim OFF", "warn")
        else
            notify("Silent Aim OFF (best effort)", "warn")
        end
    end
end, Color3.fromRGB(170, 45, 45), Color3.fromRGB(55, 60, 75))

createSection("Utility")

createButton("🚪  Remove Doors (local)", Color3.fromRGB(80, 85, 100), function()
    local count = 0
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") then
            local n = string.lower(obj.Name)
            if n == "door" or n == "doors" or n:find("door", 1, true) then
                -- local-only: make passable
                obj.CanCollide = false
                obj.Transparency = math.max(obj.Transparency, 0.5)
                count = count + 1
            end
        end
        if obj:IsA("Model") and string.lower(obj.Name):find("door", 1, true) then
            for _, p in ipairs(obj:GetDescendants()) do
                if p:IsA("BasePart") then
                    p.CanCollide = false
                    p.Transparency = math.max(p.Transparency, 0.5)
                    count = count + 1
                end
            end
        end
    end
    notify("Doors made passable: " .. count .. " parts", "success")
end)

createButton("💀  Respawn / Reset", Color3.fromRGB(120, 70, 40), function()
    local hum = getHumanoid()
    if hum then
        hum.Health = 0
        notify("Respawning...", "info")
    else
        notify("No humanoid found", "error")
    end
end)

createButton("🧹  Unload Script", Color3.fromRGB(90, 35, 35), function()
    cleanup()
end)

-- Small footer
local footer = Instance.new("TextLabel")
footer.BackgroundTransparency = 1
footer.Size = UDim2.new(1, -4, 0, 18)
footer.Font = Enum.Font.Gotham
footer.TextSize = 10
footer.TextColor3 = Color3.fromRGB(120, 125, 140)
footer.Text = "RightShift: show/hide UI"
footer.LayoutOrder = nextOrder()
footer.Parent = content


-- =========================
-- Local character respawn handling
-- =========================
Connections.LocalCharacterAdded = LocalPlayer.CharacterAdded:Connect(function(char)
    local hum = char:WaitForChild("Humanoid", 10)
    if not hum then return end

    -- Reapply movement settings on respawn
    if State.Speed then
        hum.WalkSpeed = Config.WalkSpeedBoost
    end
    if State.Jump then
        hum.UseJumpPower = true
        hum.JumpPower = Config.JumpBoost
    end
    if State.Bypass then
        hum.WalkSpeed = State.Speed and Config.WalkSpeedBoost or Config.WalkSpeedNormal
        hum.JumpPower = State.Jump and Config.JumpBoost or Config.JumpNormal
        hum.PlatformStand = false
    end

    -- If not spectating someone else, keep camera on local humanoid
    task.defer(function()
        if not (State.Spectate and Spectate.Target) then
            local h = char:FindFirstChildOfClass("Humanoid")
            if h then Camera.CameraSubject = h end
        end
    end)
end)
-- =========================
-- Cleanup / Unload
-- =========================
local cleanedUp = false
cleanup = function()
    if cleanedUp then return end
    cleanedUp = true

    -- stop features
    pcall(function() State.Bypass = false end)
    pcall(function() State.ESP = false end)
    pcall(function() State.Noclip = false end)
    pcall(function() State.Speed = false end)
    pcall(function() State.Jump = false end)
    pcall(stopSpectate)
    pcall(clearAllESP)
    pcall(stopBypassLoop)
    pcall(stopMovementLoopIfIdle)

    -- disconnect all tracked connections
    for name, conn in pairs(Connections) do
        if conn and type(conn) == "userdata" and conn.Disconnect then
            pcall(function() conn:Disconnect() end)
        end
        Connections[name] = nil
    end

    -- restore movement
    local hum = getHumanoid()
    if hum then
        pcall(function()
            hum.WalkSpeed = Config.WalkSpeedNormal
            hum.JumpPower = Config.JumpNormal
            hum.PlatformStand = false
        end)
    end

    -- restore camera
    local myHum = getHumanoid()
    if myHum then
        pcall(function() Camera.CameraSubject = myHum end)
    end

    -- remove gui
    if gui and gui.Parent then
        gui:Destroy()
    end
    if NotifyGui and NotifyGui.Parent then
        NotifyGui:Destroy()
    end

    pcall(function()
        if type(getgenv) == "function" then
            getgenv().PLT_Cleanup = nil
        end
    end)

    print("[PL Tools] Unloaded.")
end

pcall(function()
    if type(getgenv) == "function" then
        getgenv().PLT_Cleanup = cleanup
    end
end)

-- Rewire close button to unload
closeBtn.MouseButton1Click:Connect(function()
    cleanup()
end)

-- Keybind: RightShift toggles GUI visibility
Connections.ToggleGui = UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        if root and root.Parent then
            root.Visible = not root.Visible
        end
    end
end)

-- =========================
-- Boot
-- =========================
pcall(function()
    notify("Prison Life Tools v2.0 loaded  (RightShift = hide/show)", "success")
end)
print("[PL Tools] v2.0 loaded. RightShift = toggle GUI.")

end, function(e)
    local tb = tostring(e)
    pcall(function()
        if debug and debug.traceback then
            tb = debug.traceback(tostring(e), 2)
        end
    end)
    return tb
end)

if not __PLT_OK then
    warn("[PL Tools] LOAD ERROR: " .. tostring(__PLT_ERR))
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "PL Tools Error",
            Text = tostring(__PLT_ERR):sub(1, 180),
            Duration = 12
        })
    end)
end
