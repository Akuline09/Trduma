-- Aholo_oper1 v4 | Roblox Lua | Executor environment
-- Fixed: ESP Highlight (gốc), no config save, legit aim natural, mobile aim button

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local Camera     = workspace.CurrentCamera
local LocalPlayer = Players.LocalPlayer
local Teams      = game:GetService("Teams")

-- ============================================================
-- GLOBAL VARS (không lưu config nữa, reset mỗi lần inject)
-- ============================================================
getgenv().HeadSize         = 6
getgenv().HeadTransparency = 0.5
getgenv().HeadHitboxOn     = false
getgenv().HeadTeamCheck    = false
getgenv().HeadFriendOnly   = false
getgenv().HeadSizeType     = 1

getgenv().TorsoHitboxOn      = false
getgenv().TorsoSize          = 6
getgenv().TorsoTransparency  = 0.5
getgenv().TorsoTeamCheck     = false
getgenv().TorsoFriendOnly    = false

getgenv().HeadDistanceCheck  = false
getgenv().HeadMaxDistance    = 500
getgenv().TorsoDistanceCheck = false
getgenv().TorsoMaxDistance   = 500

getgenv().ESP_Outline    = false
getgenv().ESP_Tracer     = false
getgenv().ESP_Info       = false
getgenv().ESP_HP         = false
getgenv().ESP_MaxDistance = 2000

getgenv().AuraOn         = false
getgenv().AuraRange      = 8
getgenv().AuraTeamCheck  = false
getgenv().AuraFriendOnly = false
getgenv().AuraMode       = "tool"

getgenv().TargetPlayers   = true
getgenv().TargetNPC       = false
getgenv().NPCHostileOnly  = false
getgenv().NPCFriendlyOnly = false

getgenv().AdvTeamCheck_Enabled      = false
getgenv().AdvTeamCheck_Teams        = {}
getgenv().AdvAuraTeamCheck_Enabled  = false
getgenv().AdvAuraTeamCheck_Teams    = {}

-- Aimbot
getgenv().AimbotOn         = false
getgenv().AimbotTeamCheck  = false
getgenv().AimbotFriendCheck= false
getgenv().AimbotNPC        = false
getgenv().AimbotHitPart    = "Head"
getgenv().AimbotSmoothness = 50
getgenv().AimbotMode       = "normal"
getgenv().AimbotFOV        = 200
getgenv().AimbotShowFOV    = true
getgenv().AimbotWallCheck  = false

-- Silent Aim
getgenv().SilentAimOn          = false
getgenv().SilentAimTeamCheck   = false
getgenv().SilentAimFriendCheck = false
getgenv().SilentAimNPC         = false
getgenv().SilentAimHitPart     = "Head"
getgenv().SilentAimFOV         = 300
getgenv().SilentAimShowFOV     = true

local isMobile = UIS.TouchEnabled and not UIS.KeyboardEnabled

-- ============================================================
-- STATE
-- ============================================================
local npcCache        = {}
local npcHeadData     = {}
local npcTorsoData    = {}
local fakeHeads       = {}
local playerTorsoData = {}
local playerHeadData  = {}
local playerCharacters= {}
local espData         = {}

-- ============================================================
-- UTILITY
-- ============================================================
local function safeTransparency(t)
    return math.clamp(t, 0, 0.99)
end

local function getLocalHRP()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function getDistanceTo(pos)
    local hrp = getLocalHRP()
    if hrp and pos then return (hrp.Position - pos).Magnitude end
    return math.huge
end

local function isAlive(char)
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end

-- Wall check
local wallRayParams = RaycastParams.new()
wallRayParams.FilterType = Enum.RaycastFilterType.Exclude

local function hasWall(targetPart)
    local myHRP = getLocalHRP()
    if not myHRP or not targetPart then return false end
    local origin = myHRP.Position
    local dir    = targetPart.Position - origin
    local excl   = { myHRP.Parent }
    if targetPart.Parent then table.insert(excl, targetPart.Parent) end
    wallRayParams.FilterDescendantsInstances = excl
    local result = workspace:Raycast(origin, dir, wallRayParams)
    return result ~= nil
end

-- ============================================================
-- TEAM SCANNING
-- ============================================================
local function getAllTeamNames()
    local names = {}
    for _, team in ipairs(Teams:GetTeams()) do
        table.insert(names, team.Name)
    end
    return names
end

local function refreshTeamList()
    local names = getAllTeamNames()
    for _, name in ipairs(names) do
        if getgenv().AdvTeamCheck_Teams[name]     == nil then getgenv().AdvTeamCheck_Teams[name]     = true end
        if getgenv().AdvAuraTeamCheck_Teams[name] == nil then getgenv().AdvAuraTeamCheck_Teams[name] = true end
    end
    return names
end

-- ============================================================
-- NPC CACHE
-- ============================================================
local function isValidNPC(obj)
    if not obj:IsA("Model") then return false end
    if obj == LocalPlayer.Character then return false end
    if not obj:FindFirstChildOfClass("Humanoid") then return false end
    if not obj:FindFirstChild("HumanoidRootPart") then return false end
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character == obj then return false end
    end
    return true
end

local function addNPCIfValid(obj)
    if not isValidNPC(obj) then return end
    for _, npc in ipairs(npcCache) do if npc == obj then return end end
    table.insert(npcCache, obj)
end

local function removeNPCFromCache(obj)
    for i, npc in ipairs(npcCache) do
        if npc == obj then table.remove(npcCache, i); return end
    end
end

for _, obj in ipairs(workspace:GetDescendants()) do addNPCIfValid(obj) end

workspace.DescendantAdded:Connect(function(desc)
    if desc:IsA("Model") then
        task.delay(0.1, function() if desc and desc.Parent then addNPCIfValid(desc) end end)
    end
end)
workspace.DescendantRemoving:Connect(function(desc)
    if desc:IsA("Model") then removeNPCFromCache(desc) end
end)

-- ============================================================
-- NPC ALIGNMENT
-- ============================================================
local function isNPCTargetingPlayer(model)
    local hum = model:FindFirstChildOfClass("Humanoid")
    if not hum then return false end

    local targeting = false
    pcall(function()
        if hum.Target and hum.Target:IsDescendantOf(workspace) then
            for _, p in ipairs(Players:GetPlayers()) do
                if p.Character and (hum.Target == p.Character or hum.Target:IsDescendantOf(p.Character)) then
                    targeting = true; return
                end
            end
        end
    end)
    if targeting then return true end

    for _, desc in ipairs(model:GetDescendants()) do
        if desc:IsA("ObjectValue") and desc.Value then
            local n = desc.Name:lower()
            if n:find("target") or n:find("attack") or n:find("victim") or n:find("aggro") then
                for _, p in ipairs(Players:GetPlayers()) do
                    local chr = p.Character
                    if chr and (desc.Value == chr or desc.Value:IsDescendantOf(chr)) then return true end
                end
            end
        end
    end

    local hrp   = model:FindFirstChild("HumanoidRootPart")
    local myHrp = getLocalHRP()
    if hrp and myHrp then
        local dist = (hrp.Position - myHrp.Position).Magnitude
        if dist < 50 then
            local look  = hrp.CFrame.LookVector
            local toP   = (myHrp.Position - hrp.Position).Unit
            if look:Dot(toP) > 0.7 and hum and hum.MoveDirection.Magnitude > 0 then
                if hum.MoveDirection.Unit:Dot(toP) > 0.5 then return true end
            end
        end
    end
    return false
end

local function getNPCAlign(model)
    if isNPCTargetingPlayer(model) then return "hostile" end
    for _, a in ipairs({"Hostile","IsHostile","Enemy","IsEnemy","Aggressive","hostile","enemy"}) do
        if model:GetAttribute(a) == true then return "hostile" end
    end
    for _, a in ipairs({"Friendly","IsFriendly","Ally","IsAlly","friendly","ally"}) do
        if model:GetAttribute(a) == true then return "friendly" end
    end
    for _, desc in ipairs(model:GetDescendants()) do
        if desc:IsA("BoolValue") then
            local n = desc.Name:lower()
            if (n=="hostile" or n=="enemy" or n=="aggressive") and desc.Value then return "hostile" end
            if (n=="friendly" or n=="ally") and desc.Value then return "friendly" end
        end
    end
    return "unknown"
end

local function shouldTargetNPC(model)
    if not getgenv().TargetNPC then return false end
    if not model or not model.Parent then return false end
    local hum = model:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    local align = getNPCAlign(model)
    if getgenv().NPCHostileOnly  and align ~= "hostile"  then return false end
    if getgenv().NPCFriendlyOnly and align ~= "friendly" then return false end
    return true
end

local function getNPCColor(model)
    local a = getNPCAlign(model)
    if a == "hostile"  then return Color3.fromRGB(255, 60, 60) end
    if a == "friendly" then return Color3.fromRGB(60, 220, 60) end
    return Color3.fromRGB(255, 160, 0)
end

-- ============================================================
-- TARGET FILTERS
-- ============================================================
local function shouldTarget(v)
    if v == LocalPlayer then return false end
    if not getgenv().TargetPlayers then return false end
    if getgenv().AdvTeamCheck_Enabled then
        if v.Team then return getgenv().AdvTeamCheck_Teams[v.Team.Name] == true end
        return true
    end
    if getgenv().HeadTeamCheck   and LocalPlayer.Team == v.Team then return false end
    if getgenv().HeadFriendOnly  and LocalPlayer:IsFriendsWith(v.UserId) then return false end
    return true
end

local function shouldTargetTorso(v)
    if v == LocalPlayer then return false end
    if not getgenv().TargetPlayers then return false end
    if getgenv().AdvTeamCheck_Enabled then
        if v.Team then return getgenv().AdvTeamCheck_Teams[v.Team.Name] == true end
        return true
    end
    if getgenv().TorsoTeamCheck  and LocalPlayer.Team == v.Team then return false end
    if getgenv().TorsoFriendOnly and LocalPlayer:IsFriendsWith(v.UserId) then return false end
    return true
end

local function auraTarget(v)
    if v == LocalPlayer then return false end
    if getgenv().AdvAuraTeamCheck_Enabled then
        if v.Team then return getgenv().AdvAuraTeamCheck_Teams[v.Team.Name] == true end
        return true
    end
    if getgenv().AuraTeamCheck   and LocalPlayer.Team == v.Team then return false end
    if getgenv().AuraFriendOnly  and LocalPlayer:IsFriendsWith(v.UserId) then return false end
    return true
end

local function shouldTargetAimbot(v)
    if v == LocalPlayer then return false end
    if not getgenv().TargetPlayers then return false end
    if getgenv().AdvTeamCheck_Enabled then
        if v.Team then return getgenv().AdvTeamCheck_Teams[v.Team.Name] == true end
        return true
    end
    if getgenv().AimbotTeamCheck   and LocalPlayer.Team == v.Team then return false end
    if getgenv().AimbotFriendCheck and LocalPlayer:IsFriendsWith(v.UserId) then return false end
    return true
end

local function shouldTargetSA(v)
    if v == LocalPlayer then return false end
    if not getgenv().TargetPlayers then return false end
    if getgenv().AdvTeamCheck_Enabled then
        if v.Team then return getgenv().AdvTeamCheck_Teams[v.Team.Name] == true end
        return true
    end
    if getgenv().SilentAimTeamCheck   and LocalPlayer.Team == v.Team then return false end
    if getgenv().SilentAimFriendCheck and LocalPlayer:IsFriendsWith(v.UserId) then return false end
    return true
end

local function getTeamColor(v)
    if v.Team then return v.Team.TeamColor.Color end
    return Color3.fromRGB(255, 50, 50)
end

-- ============================================================
-- FAKE HEAD (Type 2)
-- ============================================================
local function createFakeHead(targetKey, realHead)
    if fakeHeads[targetKey] and fakeHeads[targetKey].Parent then return fakeHeads[targetKey] end
    if fakeHeads[targetKey] then pcall(function() fakeHeads[targetKey]:Destroy() end) end

    local fake = Instance.new("Part")
    fake.Name       = "Head"
    fake.Shape      = Enum.PartType.Ball
    fake.Size       = Vector3.new(getgenv().HeadSize, getgenv().HeadSize, getgenv().HeadSize)
    fake.Transparency = safeTransparency(getgenv().HeadTransparency)
    fake.CanCollide = false
    fake.CanTouch   = true
    fake.CanQuery   = true
    fake.Massless   = true
    fake.Anchored   = false
    fake.Color      = realHead.Color
    fake.Material   = realHead.Material
    fake.TopSurface = Enum.SurfaceType.Smooth
    fake.BottomSurface = Enum.SurfaceType.Smooth
    fake.Parent     = realHead.Parent

    local weld = Instance.new("Weld")
    weld.Part0 = fake; weld.Part1 = realHead
    weld.C0 = CFrame.new(); weld.Parent = fake

    fakeHeads[targetKey] = fake
    return fake
end

local function removeFakeHead(targetKey)
    local fake = fakeHeads[targetKey]
    if fake then pcall(function() fake:Destroy() end); fakeHeads[targetKey] = nil end
end

local function clearAllFakeHeads()
    for k, fake in pairs(fakeHeads) do pcall(function() fake:Destroy() end) end
    fakeHeads = {}
end

-- ============================================================
-- HEAD DATA
-- ============================================================
local function saveHeadOriginal(player, head)
    if not player or not head then return end
    if not playerHeadData[player] then playerHeadData[player] = {} end
    if not playerHeadData[player].original then
        playerHeadData[player].original = {
            Size=head.Size, Transparency=head.Transparency,
            Massless=head.Massless, CanCollide=head.CanCollide
        }
    end
end

local function restoreHead(player, head)
    local data = playerHeadData[player]
    if data and data.original and head and head.Parent then
        pcall(function()
            head.Size=data.original.Size; head.Transparency=data.original.Transparency
            head.Massless=data.original.Massless; head.CanCollide=data.original.CanCollide
        end)
    else
        pcall(function()
            head.Size=Vector3.new(2,1,1); head.Transparency=0
            head.Massless=false; head.CanCollide=false
        end)
    end
end

local function saveNPCHeadOriginal(model, head)
    if not npcHeadData[model] then npcHeadData[model] = {} end
    if not npcHeadData[model].original then
        npcHeadData[model].original = {
            Size=head.Size, Transparency=head.Transparency,
            Massless=head.Massless, CanCollide=head.CanCollide
        }
    end
    npcHeadData[model].part = head
end

local function restoreNPCHead(model)
    local data = npcHeadData[model]
    if data and data.original and data.part and data.part.Parent then
        pcall(function()
            data.part.Size=data.original.Size; data.part.Transparency=data.original.Transparency
            data.part.Massless=data.original.Massless; data.part.CanCollide=data.original.CanCollide
        end)
    else
        local head = model:FindFirstChild("Head")
        if head then pcall(function()
            head.Size=Vector3.new(2,1,1); head.Transparency=0
            head.Massless=false; head.CanCollide=false
        end) end
    end
end

-- ============================================================
-- TORSO DATA
-- ============================================================
local function getTorsoPart(char)
    return char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
        or char:FindFirstChild("LowerTorso") or char:FindFirstChild("HumanoidRootPart")
end

local function saveTorsoOriginal(player, torso)
    if not player or not torso then return end
    if not playerTorsoData[player] then playerTorsoData[player] = {} end
    if not playerTorsoData[player].original then
        playerTorsoData[player].original = {
            Size=torso.Size, Transparency=torso.Transparency,
            CanCollide=torso.CanCollide, Massless=torso.Massless
        }
    end
    playerTorsoData[player].part = torso
end

local function restoreTorso(player)
    local data = playerTorsoData[player]
    if data and data.original and data.part and data.part.Parent then
        pcall(function()
            data.part.Size=data.original.Size; data.part.Transparency=data.original.Transparency
            data.part.CanCollide=data.original.CanCollide; data.part.Massless=data.original.Massless
        end)
    end
end

local function applyTorsoResize(player)
    local data = playerTorsoData[player]
    if not data or not data.part or not data.part.Parent then return end
    pcall(function()
        data.part.Size=Vector3.new(getgenv().TorsoSize,getgenv().TorsoSize,getgenv().TorsoSize)
        data.part.Transparency=safeTransparency(getgenv().TorsoTransparency)
        data.part.CanCollide=false; data.part.Massless=true
    end)
end

local function saveNPCTorsoOriginal(model, torso)
    if not npcTorsoData[model] then npcTorsoData[model] = {} end
    if not npcTorsoData[model].original then
        npcTorsoData[model].original = {
            Size=torso.Size, Transparency=torso.Transparency,
            CanCollide=torso.CanCollide, Massless=torso.Massless
        }
    end
    npcTorsoData[model].part = torso
end

local function restoreNPCTorso(model)
    local data = npcTorsoData[model]
    if data and data.original and data.part and data.part.Parent then
        pcall(function()
            data.part.Size=data.original.Size; data.part.Transparency=data.original.Transparency
            data.part.CanCollide=data.original.CanCollide; data.part.Massless=data.original.Massless
        end)
    else
        local torso = getTorsoPart(model)
        if torso then pcall(function()
            torso.Size=Vector3.new(2,2,1); torso.Transparency=0
            torso.CanCollide=true; torso.Massless=false
        end) end
    end
end

local function resetAllTorsos()
    for player in pairs(playerTorsoData) do restoreTorso(player) end
    playerTorsoData = {}
    for model in pairs(npcTorsoData) do restoreNPCTorso(model) end
    npcTorsoData = {}
end

-- ============================================================
-- APPLY HEADS (giữ nguyên logic gốc)
-- ============================================================
local function applyHeads()
    local type1    = getgenv().HeadSizeType == 1
    local type2    = getgenv().HeadSizeType == 2
    local hitboxOn = getgenv().HeadHitboxOn
    local torsoOn  = getgenv().TorsoHitboxOn

    if torsoOn then
        for k in pairs(fakeHeads) do removeFakeHead(k) end
        for _, v in ipairs(Players:GetPlayers()) do
            if v.Character then
                local head = v.Character:FindFirstChild("Head")
                if head then restoreHead(v, head) end
            end
        end
        for _, model in ipairs(npcCache) do
            if model and model.Parent then restoreNPCHead(model) end
        end
        return
    end

    for _, v in ipairs(Players:GetPlayers()) do
        if v == LocalPlayer or not v.Character then
            removeFakeHead(v)
        else
            local head = v.Character:FindFirstChild("Head")
            if not head then
                removeFakeHead(v)
            else
                if not playerHeadData[v] or playerHeadData[v].part ~= head then
                    playerHeadData[v] = { part = head }
                    saveHeadOriginal(v, head)
                end

                local shouldHit = hitboxOn and shouldTarget(v)
                if shouldHit and getgenv().HeadDistanceCheck then
                    if getDistanceTo(head.Position) > getgenv().HeadMaxDistance then shouldHit = false end
                end

                if type1 then
                    removeFakeHead(v)
                    if shouldHit then
                        pcall(function()
                            head.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            head.Transparency=safeTransparency(getgenv().HeadTransparency)
                            head.Massless=true; head.CanCollide=false
                        end)
                    else restoreHead(v, head) end
                elseif type2 then
                    pcall(function()
                        head.Size         = playerHeadData[v].original and playerHeadData[v].original.Size         or Vector3.new(2,1,1)
                        head.Transparency = playerHeadData[v].original and playerHeadData[v].original.Transparency or 0
                        head.Massless     = playerHeadData[v].original and playerHeadData[v].original.Massless     or false
                        head.CanCollide   = playerHeadData[v].original and playerHeadData[v].original.CanCollide   or false
                    end)
                    if shouldHit then
                        local fake = createFakeHead(v, head)
                        pcall(function()
                            fake.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            fake.Transparency=safeTransparency(getgenv().HeadTransparency)
                        end)
                    else removeFakeHead(v) end
                else
                    removeFakeHead(v); restoreHead(v, head)
                end
            end
        end
    end

    for _, model in ipairs(npcCache) do
        if not model or not model.Parent then
            removeFakeHead(model); npcHeadData[model] = nil
        else
            local head = model:FindFirstChild("Head")
            if not head then
                removeFakeHead(model); npcHeadData[model] = nil
            else
                if not npcHeadData[model] or npcHeadData[model].part ~= head then
                    npcHeadData[model] = { part = head }
                    saveNPCHeadOriginal(model, head)
                end

                local shouldHit = hitboxOn and shouldTargetNPC(model)
                if shouldHit and getgenv().HeadDistanceCheck then
                    if getDistanceTo(head.Position) > getgenv().HeadMaxDistance then shouldHit = false end
                end

                if type1 then
                    removeFakeHead(model)
                    if shouldHit then
                        pcall(function()
                            head.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            head.Transparency=safeTransparency(getgenv().HeadTransparency)
                            head.Massless=true; head.CanCollide=false
                        end)
                    else restoreNPCHead(model) end
                elseif type2 then
                    pcall(function()
                        local orig = npcHeadData[model] and npcHeadData[model].original
                        head.Size         = orig and orig.Size         or Vector3.new(2,1,1)
                        head.Transparency = orig and orig.Transparency or 0
                        head.Massless     = orig and orig.Massless     or false
                        head.CanCollide   = orig and orig.CanCollide   or false
                    end)
                    if shouldHit then
                        local fake = createFakeHead(model, head)
                        if fake then pcall(function()
                            fake.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            fake.Transparency=safeTransparency(getgenv().HeadTransparency)
                        end) end
                    else removeFakeHead(model) end
                else
                    removeFakeHead(model); restoreNPCHead(model)
                end
            end
        end
    end
end

-- ============================================================
-- APPLY TORSO HITBOX (giữ nguyên logic gốc)
-- ============================================================
local function applyTorsoHitbox()
    if not getgenv().TorsoHitboxOn then
        resetAllTorsos()
        return
    end

    for _, v in ipairs(Players:GetPlayers()) do
        if v ~= LocalPlayer and v.Character then
            local torso = getTorsoPart(v.Character)
            if torso then
                if not playerTorsoData[v] or playerTorsoData[v].part ~= torso then
                    saveTorsoOriginal(v, torso)
                end
                local shouldHit = shouldTargetTorso(v)
                if shouldHit and getgenv().TorsoDistanceCheck then
                    local theirHrp = v.Character:FindFirstChild("HumanoidRootPart")
                    local myHrp   = getLocalHRP()
                    if myHrp and theirHrp then
                        if (myHrp.Position - theirHrp.Position).Magnitude > getgenv().TorsoMaxDistance then
                            shouldHit = false
                        end
                    end
                end
                if shouldHit then applyTorsoResize(v) else restoreTorso(v) end
            end
        end
    end

    for _, model in ipairs(npcCache) do
        if model and model.Parent then
            local torso = getTorsoPart(model)
            if torso then
                local shouldHit = shouldTargetNPC(model)
                if shouldHit and getgenv().TorsoDistanceCheck then
                    if getDistanceTo(torso.Position) > getgenv().TorsoMaxDistance then shouldHit = false end
                end
                if shouldHit then
                    if not npcTorsoData[model] or npcTorsoData[model].part ~= torso then
                        saveNPCTorsoOriginal(model, torso)
                    end
                    pcall(function()
                        torso.Size=Vector3.new(getgenv().TorsoSize,getgenv().TorsoSize,getgenv().TorsoSize)
                        torso.Transparency=safeTransparency(getgenv().TorsoTransparency)
                        torso.CanCollide=false; torso.Massless=true
                    end)
                else restoreNPCTorso(model) end
            end
        end
    end
end

RunService.RenderStepped:Connect(applyHeads)
RunService.RenderStepped:Connect(applyTorsoHitbox)

-- ============================================================
-- AURA (giữ nguyên logic gốc - firetouchinterest)
-- ============================================================
RunService.RenderStepped:Connect(function()
    if not getgenv().AuraOn then return end
    local chr = LocalPlayer.Character; if not chr then return end
    local inRange = false

    for _, v in ipairs(Players:GetPlayers()) do
        if auraTarget(v) then
            local vc = v.Character; if vc then
                local hum = vc:FindFirstChildOfClass("Humanoid")
                local hrp = vc:FindFirstChild("HumanoidRootPart")
                if hum and hrp and hum.Health > 0 then
                    if LocalPlayer:DistanceFromCharacter(hrp.Position) <= getgenv().AuraRange then
                        inRange = true
                        if getgenv().AuraMode == "tool" then
                            local tool = chr:FindFirstChildOfClass("Tool")
                            if tool and tool:FindFirstChild("Handle") then
                                tool:Activate()
                                for _, part in next, vc:GetChildren() do
                                    if part:IsA("BasePart") then
                                        firetouchinterest(tool.Handle, part, 0)
                                        firetouchinterest(tool.Handle, part, 1)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if getgenv().TargetNPC then
        for _, model in ipairs(npcCache) do
            if shouldTargetNPC(model) then
                local hrp = model:FindFirstChild("HumanoidRootPart")
                if hrp and LocalPlayer:DistanceFromCharacter(hrp.Position) <= getgenv().AuraRange then
                    inRange = true
                    if getgenv().AuraMode == "tool" then
                        local tool = chr:FindFirstChildOfClass("Tool")
                        if tool and tool:FindFirstChild("Handle") then
                            tool:Activate()
                            for _, part in next, model:GetChildren() do
                                if part:IsA("BasePart") then
                                    firetouchinterest(tool.Handle, part, 0)
                                    firetouchinterest(tool.Handle, part, 1)
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if getgenv().AuraMode == "m1" and inRange then
        local tool = chr:FindFirstChildOfClass("Tool")
        if isMobile then
            if tool then pcall(function() tool:Activate() end) end
        else
            pcall(function() mouse1click() end)
        end
    end
end)

-- ============================================================
-- ESP (giữ nguyên logic gốc - Highlight + Drawing)
-- clearESP gốc: typeof(obj)=="Instance" → Destroy(), else → Remove()
-- ============================================================
local function clearESP(key)
    local d = espData[key]; if not d then return end
    for _, obj in pairs(d) do
        pcall(function()
            if typeof(obj) == "Instance" then obj:Destroy() else obj:Remove() end
        end)
    end
    espData[key] = nil
end

local function clearAll()
    for k in pairs(espData) do clearESP(k) end
end

local function newText(col)
    local t = Drawing.new("Text")
    t.Visible=true; t.Color=col; t.Size=13
    t.Font=Drawing.Fonts.UI; t.Outline=true
    t.OutlineColor=Color3.new(0,0,0); t.Center=true
    return t
end

local function newLine(col)
    local l = Drawing.new("Line")
    l.Visible=true; l.Color=col; l.Thickness=1.2; l.Transparency=1
    return l
end

local function getBounds(model)
    local hrp  = model:FindFirstChild("HumanoidRootPart")
    local head = model:FindFirstChild("Head")
    if not hrp or not head then return end
    local top, onT = Camera:WorldToViewportPoint(head.Position + Vector3.new(0, head.Size.Y * 0.5, 0))
    local bot, onB = Camera:WorldToViewportPoint(hrp.Position  - Vector3.new(0, 3, 0))
    if not onT or not onB or top.Z <= 0 then return end
    return top, bot
end

local function drawESP(key, model, col, nameStr, dist)
    if not espData[key] then espData[key] = {} end
    local d = espData[key]

    if dist > getgenv().ESP_MaxDistance then
        for _, k2 in pairs({"tr","nm","di","hpt"}) do
            if d[k2] then pcall(function() d[k2]:Remove() end); d[k2] = nil end
        end
        if d.hl then d.hl:Destroy(); d.hl = nil end
        return
    end

    -- Highlight (Outline ESP) — giữ nguyên như bản gốc
    if getgenv().ESP_Outline then
        if not d.hl then
            local hl = Instance.new("Highlight")
            hl.FillTransparency    = 1
            hl.OutlineTransparency = 0
            hl.DepthMode           = Enum.HighlightDepthMode.AlwaysOnTop
            hl.Parent              = workspace
            d.hl = hl
        end
        d.hl.Adornee      = model
        d.hl.OutlineColor = col
    elseif d.hl then
        d.hl:Destroy(); d.hl = nil
    end

    local top, bot = getBounds(model)
    if not top then
        for _, k2 in pairs({"tr","nm","di","hpt"}) do
            if d[k2] then pcall(function() d[k2]:Remove() end); d[k2] = nil end
        end
        return
    end

    local vp  = Camera.ViewportSize
    local tb  = Vector2.new(vp.X * 0.5, vp.Y)
    local cx  = top.X
    local y1  = top.Y
    local y2  = bot.Y

    if getgenv().ESP_Tracer then
        if not d.tr then d.tr = newLine(col) end
        d.tr.Color=col; d.tr.From=tb; d.tr.To=Vector2.new(cx, y2); d.tr.Visible=true
    elseif d.tr then d.tr.Visible=false end

    local infoY = y1 - 16
    if getgenv().ESP_Info then
        if not d.nm then d.nm = newText(col) end
        if not d.di then d.di = newText(Color3.new(1,1,1)) end
        d.nm.Color=col; d.nm.Text=nameStr
        d.nm.Position=Vector2.new(cx, infoY); d.nm.Visible=true
        d.di.Text=dist.." m"
        d.di.Position=Vector2.new(cx, infoY+13); d.di.Visible=true
    elseif d.nm then
        d.nm.Visible=false
        if d.di then d.di.Visible=false end
    end

    if getgenv().ESP_HP then
        local hum   = model:FindFirstChildOfClass("Humanoid")
        local hp    = hum and math.floor(hum.Health)    or 0
        local maxHp = hum and math.max(math.floor(hum.MaxHealth), 1) or 100
        local pct   = math.floor(hp / maxHp * 100)
        local hpCol = Color3.fromRGB(math.floor(255*(1-pct/100)), math.floor(255*(pct/100)), 0)
        if not d.hpt then d.hpt = newText(hpCol) end
        d.hpt.Color=hpCol; d.hpt.Text=hp.." HP ("..pct.."%)"
        local hpY = getgenv().ESP_Info and (infoY+26) or (infoY+13)
        d.hpt.Position=Vector2.new(cx, hpY); d.hpt.Visible=true
    elseif d.hpt then d.hpt.Visible=false end
end

local espFrameSkip = 0
RunService.RenderStepped:Connect(function()
    local anyOn = getgenv().ESP_Outline or getgenv().ESP_Tracer or getgenv().ESP_Info or getgenv().ESP_HP
    if not anyOn then clearAll(); return end

    espFrameSkip = espFrameSkip + 1
    if espFrameSkip % 2 ~= 0 then return end

    local lhrp = getLocalHRP()

    if getgenv().TargetPlayers then
        for _, v in ipairs(Players:GetPlayers()) do
            if shouldTarget(v) then
                local chr = v.Character; if chr then
                    local hrp = chr:FindFirstChild("HumanoidRootPart"); if hrp then
                        local dist = lhrp and math.floor((lhrp.Position - hrp.Position).Magnitude) or 0
                        drawESP(v, chr, getTeamColor(v), v.DisplayName, dist)
                    end
                else clearESP(v) end
            else clearESP(v) end
        end
    end

    if getgenv().TargetNPC then
        local active = {}
        for _, model in ipairs(npcCache) do
            if shouldTargetNPC(model) then
                local hrp = model:FindFirstChild("HumanoidRootPart"); if hrp then
                    local dist = lhrp and math.floor((lhrp.Position - hrp.Position).Magnitude) or 0
                    active[model] = true
                    drawESP(model, model, getNPCColor(model), model.Name, dist)
                end
            else clearESP(model) end
        end
        for k in pairs(espData) do
            local isP = false
            for _, p in ipairs(Players:GetPlayers()) do if p == k then isP=true; break end end
            if not isP and not active[k] then clearESP(k) end
        end
    end

    for k in pairs(espData) do
        if typeof(k) == "Instance" and k:IsA("Player") and not k.Parent then clearESP(k) end
    end
end)

-- ============================================================
-- AIMBOT
-- normal: lerp camera
-- legit: tốc độ biến thiên + jitter tự nhiên (không cứng interval)
-- ============================================================
local AimTarget    = nil
local aimFOVCircle = Drawing.new("Circle")
aimFOVCircle.Color      = Color3.fromRGB(255, 100, 100)
aimFOVCircle.Thickness  = 1
aimFOVCircle.Filled     = false
aimFOVCircle.Visible    = false

-- Legit state: jitter tích lũy, không reset theo interval cứng
local legitJitterX    = 0
local legitJitterY    = 0
local legitJitterSeed = math.random() * 1000  -- seed cho noise giả

local function getAimbotTarget()
    local mousePos = UIS:GetMouseLocation()
    local fov      = getgenv().AimbotFOV
    local best, bestDist = nil, fov

    local function tryPart(part, char)
        if not isAlive(char) then return end
        if getgenv().AimbotWallCheck and hasWall(part) then return end
        local sp, onScreen = Camera:WorldToViewportPoint(part.Position)
        if not onScreen or sp.Z <= 0 then return end
        local d = (Vector2.new(sp.X, sp.Y) - mousePos).Magnitude
        if d < bestDist then bestDist=d; best={part=part, char=char} end
    end

    if getgenv().TargetPlayers then
        for _, v in ipairs(Players:GetPlayers()) do
            if shouldTargetAimbot(v) and v.Character then
                local part = v.Character:FindFirstChild(getgenv().AimbotHitPart)
                    or v.Character:FindFirstChild("Head")
                if part and part:IsA("BasePart") then tryPart(part, v.Character) end
            end
        end
    end

    if getgenv().AimbotNPC then
        for _, m in ipairs(npcCache) do
            local hum = m:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health > 0 then
                local part = m:FindFirstChild(getgenv().AimbotHitPart) or m:FindFirstChild("Head")
                if part and part:IsA("BasePart") then tryPart(part, m) end
            end
        end
    end

    return best
end

RunService.RenderStepped:Connect(function(dt)
    aimFOVCircle.Position = Camera.ViewportSize / 2
    aimFOVCircle.Radius   = getgenv().AimbotFOV
    aimFOVCircle.Visible  = getgenv().AimbotShowFOV and getgenv().AimbotOn

    if not getgenv().AimbotOn then AimTarget=nil; return end

    local holding = isMobile or UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
    if not holding then AimTarget=nil; return end

    -- Validate target mỗi frame
    if AimTarget then
        local ok = AimTarget.part and AimTarget.part.Parent
                   and isAlive(AimTarget.char)
                   and (not getgenv().AimbotWallCheck or not hasWall(AimTarget.part))
        if not ok then AimTarget=nil end
    end

    if not AimTarget then AimTarget = getAimbotTarget() end
    if not AimTarget then return end

    local targetPos = AimTarget.part.Position
    local smooth    = math.clamp(getgenv().AimbotSmoothness, 1, 100)
    local targetCF  = CFrame.new(Camera.CFrame.Position, targetPos)

    if getgenv().AimbotMode == "legit" then
        -- Legit: tốc độ biến thiên theo sin(time) → lúc nhanh lúc chậm tự nhiên
        -- Jitter tích lũy dần, không nhảy cứng
        legitJitterSeed = legitJitterSeed + dt * 2.3
        local noise1 = math.sin(legitJitterSeed * 1.7) * math.cos(legitJitterSeed * 0.9)
        local noise2 = math.sin(legitJitterSeed * 0.6) * math.cos(legitJitterSeed * 2.1)

        -- Speed biến thiên: base + dao động ~±30%
        local speedMod  = 1 + 0.3 * math.sin(legitJitterSeed * 0.4)
        local baseAlpha = (smooth / 100) * 0.08 * speedMod

        local angleDiff = Camera.CFrame.LookVector:Angle(targetCF.LookVector)
        -- Cap bước tối đa để không snap
        local maxStep   = math.rad(2.0) * (smooth / 100)
        local stepAlpha = math.min(angleDiff > 0 and maxStep / angleDiff or 1, baseAlpha)

        -- Jitter: nhẹ, tích lũy liên tục, không reset cứng
        local jStrength = math.rad(0.04) * (1 - smooth / 100 * 0.5)  -- smooth cao → jitter nhỏ hơn
        legitJitterX = legitJitterX * 0.85 + noise1 * jStrength
        legitJitterY = legitJitterY * 0.85 + noise2 * jStrength

        local lerped = Camera.CFrame:Lerp(targetCF, stepAlpha)
        Camera.CFrame = lerped * CFrame.Angles(legitJitterY, legitJitterX, 0)
    else
        -- Normal: lerp thẳng
        if smooth >= 99 then
            Camera.CFrame = targetCF
        else
            Camera.CFrame = Camera.CFrame:Lerp(targetCF, smooth / 100)
        end
    end
end)

-- ============================================================
-- SILENT AIM
-- ============================================================
local SilentAimTarget = nil

local saFOVCircle     = Drawing.new("Circle")
saFOVCircle.Color     = Color3.fromRGB(255, 255, 255)
saFOVCircle.Thickness = 1
saFOVCircle.Filled    = false
saFOVCircle.Visible   = false

local function getSilentAimTarget()
    local center   = Camera.ViewportSize / 2
    local fov      = getgenv().SilentAimFOV
    local best, bd = nil, fov

    local function tryPart(part, char)
        if char and not isAlive(char) then return end
        local sp, onScreen = Camera:WorldToViewportPoint(part.Position)
        if not onScreen or sp.Z <= 0 then return end
        local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
        if d < bd then bd=d; best=part end
    end

    if getgenv().TargetPlayers then
        for _, v in ipairs(Players:GetPlayers()) do
            if shouldTargetSA(v) and v.Character then
                local part = v.Character:FindFirstChild(getgenv().SilentAimHitPart, true)
                    or v.Character:FindFirstChild("Head")
                if part and part:IsA("BasePart") then tryPart(part, v.Character) end
            end
        end
    end

    if getgenv().SilentAimNPC then
        for _, m in ipairs(npcCache) do
            local hum = m:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health > 0 then
                local part = m:FindFirstChild(getgenv().SilentAimHitPart, true)
                    or m:FindFirstChild("Head")
                if part and part:IsA("BasePart") then tryPart(part, m) end
            end
        end
    end

    return best
end

RunService.RenderStepped:Connect(function()
    saFOVCircle.Position = Camera.ViewportSize / 2
    saFOVCircle.Radius   = getgenv().SilentAimFOV
    saFOVCircle.Visible  = getgenv().SilentAimShowFOV and getgenv().SilentAimOn

    if getgenv().SilentAimOn then
        SilentAimTarget = getSilentAimTarget()
    else
        SilentAimTarget = nil
    end
end)

if hookmetamethod and newcclosure and checkcaller then
    local OldIndex
    OldIndex = hookmetamethod(game, "__index", newcclosure(function(self, index)
        if not checkcaller() and getgenv().SilentAimOn and SilentAimTarget then
            if self == LocalPlayer:GetMouse() then
                if index == "Hit" or index == "hit" then return SilentAimTarget.CFrame
                elseif index == "Target" or index == "target" then return SilentAimTarget
                elseif index == "X" or index == "x" then
                    local sp = Camera:WorldToViewportPoint(SilentAimTarget.Position); return sp.X
                elseif index == "Y" or index == "y" then
                    local sp = Camera:WorldToViewportPoint(SilentAimTarget.Position); return sp.Y
                end
            end
        end
        return OldIndex(self, index)
    end))

    if getnamecallmethod then
        local OldNameCall
        OldNameCall = hookmetamethod(game, "__namecall", newcclosure(function(...)
            local method = getnamecallmethod()
            local args   = { ... }
            if not checkcaller() and getgenv().SilentAimOn and SilentAimTarget then
                if args[1] == UIS and (method == "GetMouseLocation" or method == "getMouseLocation") then
                    local sp = Camera:WorldToViewportPoint(SilentAimTarget.Position)
                    return Vector2.new(sp.X, sp.Y)
                end
            end
            return OldNameCall(...)
        end))
    end
end

-- ============================================================
-- RESPAWN FIX
-- ============================================================
local function onPlayerCharacterAdded(player, character)
    playerTorsoData[player] = nil
    playerHeadData[player]  = nil
    removeFakeHead(player)

    task.delay(0.5, function()
        if not character or not character.Parent then return end

        if getgenv().HeadHitboxOn and shouldTarget(player) then
            local head = character:FindFirstChild("Head")
            if head then
                saveHeadOriginal(player, head)
                if getgenv().HeadSizeType == 2 then
                    pcall(function()
                        head.Size         = playerHeadData[player].original.Size
                        head.Transparency = playerHeadData[player].original.Transparency
                        head.Massless     = playerHeadData[player].original.Massless
                        head.CanCollide   = playerHeadData[player].original.CanCollide
                    end)
                    createFakeHead(player, head)
                elseif getgenv().HeadSizeType == 1 then
                    pcall(function()
                        head.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                        head.Transparency=safeTransparency(getgenv().HeadTransparency)
                        head.Massless=true; head.CanCollide=false
                    end)
                end
            end
        end

        if getgenv().TorsoHitboxOn and shouldTargetTorso(player) then
            local torso = getTorsoPart(character)
            if torso then
                saveTorsoOriginal(player, torso)
                task.delay(0.3, function()
                    if torso and torso.Parent and getgenv().TorsoHitboxOn then
                        applyTorsoResize(player)
                    end
                end)
            end
        end
    end)
end

for _, v in ipairs(Players:GetPlayers()) do
    if v ~= LocalPlayer then
        playerCharacters[v] = v.Character
        v.CharacterAdded:Connect(function(char)
            playerCharacters[v] = char
            onPlayerCharacterAdded(v, char)
        end)
        if v.Character then onPlayerCharacterAdded(v, v.Character) end
    end
end

Players.PlayerAdded:Connect(function(v)
    if v == LocalPlayer then return end
    playerCharacters[v] = v.Character
    v.CharacterAdded:Connect(function(char)
        playerCharacters[v] = char
        onPlayerCharacterAdded(v, char)
    end)
    if v.Character then onPlayerCharacterAdded(v, v.Character) end
end)

Players.PlayerRemoving:Connect(function(plr)
    removeFakeHead(plr)
    playerTorsoData[plr] = nil
    playerHeadData[plr]  = nil
    playerCharacters[plr] = nil
    clearESP(plr)
end)

-- ============================================================
-- SYNC HELPERS
-- ============================================================
local QuickGui, QuickBtn
local AimQuickGui, AimQuickBtn

local function syncQuickBtn(state)
    if not QuickBtn then return end
    QuickBtn.Text = state and "HEAD\nON" or "HEAD\nOFF"
    QuickBtn.BackgroundColor3 = state
        and Color3.fromRGB(0,185,85) or Color3.fromRGB(0,100,170)
end

local function setHitbox(state)
    getgenv().HeadHitboxOn = state
    syncQuickBtn(state)
    pcall(function() Rayfield.Flags.HHit:Set(state) end)
end

local function setTorsoHitbox(state)
    getgenv().TorsoHitboxOn = state
    if state then
        getgenv().HeadHitboxOn = false
        getgenv().HeadSizeType = 0
        pcall(function() Rayfield.Flags.HHit:Set(false) end)
        pcall(function() Rayfield.Flags.HType1:Set(false) end)
        pcall(function() Rayfield.Flags.HType2:Set(false) end)
        clearAllFakeHeads()
        for _, v in ipairs(Players:GetPlayers()) do
            if v.Character then
                local h = v.Character:FindFirstChild("Head")
                if h then restoreHead(v, h) end
            end
        end
        for _, model in ipairs(npcCache) do
            if model and model.Parent then restoreNPCHead(model) end
        end
        syncQuickBtn(false)
    else
        resetAllTorsos()
    end
    pcall(function() Rayfield.Flags.TorsoHit:Set(state) end)
end

local function setAura(state)
    getgenv().AuraOn = state
    pcall(function() Rayfield.Flags.AOn:Set(state) end)
end

local function setAimbot(state)
    getgenv().AimbotOn = state
    if AimQuickGui then
        AimQuickGui.Enabled = state and isMobile
    end
    if AimQuickBtn then
        AimQuickBtn.Text = state and "AIM\nON" or "AIM\nOFF"
        AimQuickBtn.BackgroundColor3 = state
            and Color3.fromRGB(0,185,85) or Color3.fromRGB(170,60,0)
    end
    pcall(function() Rayfield.Flags.AimOn:Set(state) end)
end

local function setSilentAim(state)
    getgenv().SilentAimOn = state
    pcall(function() Rayfield.Flags.SAOn:Set(state) end)
end

-- ============================================================
-- RAYFIELD UI
-- ============================================================
Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

local Window = Rayfield:CreateWindow({
    Name                   = "Aholo oper1",
    LoadingTitle           = "Aholo oper1",
    LoadingSubtitle        = "remake by : Aholo",
    Theme                  = "Rose",
    DisableRayfieldPrompts = true,
    DisableBuildWarnings   = true,
    ConfigurationSaving    = { Enabled=false },
    KeySystem              = false,
})

-- ---- TARGET -------------------------------------------------
local TabTarget = Window:CreateTab("Target", 4483362458)
TabTarget:CreateSection("Target Mode")

TabTarget:CreateToggle({ Name="Players", CurrentValue=true, Flag="TP",
    Callback=function(v) getgenv().TargetPlayers=v end })

TabTarget:CreateToggle({ Name="NPC", CurrentValue=false, Flag="TNPC",
    Callback=function(v)
        getgenv().TargetNPC=v
        if not v then
            for _, model in ipairs(npcCache) do
                if model and model.Parent then
                    restoreNPCHead(model); restoreNPCTorso(model); removeFakeHead(model)
                end
            end
            resetAllTorsos()
        end
    end })

TabTarget:CreateSection("NPC Filter")
TabTarget:CreateParagraph({ Title="Color legend",
    Content="Red = Hostile (attacking player)  |  Green = Friendly  |  Orange = Unknown" })

TabTarget:CreateToggle({ Name="Hostile Only", CurrentValue=false, Flag="NPCHos",
    Callback=function(v) getgenv().NPCHostileOnly=v; if v then getgenv().NPCFriendlyOnly=false end end })

TabTarget:CreateToggle({ Name="Friendly Only", CurrentValue=false, Flag="NPCFri",
    Callback=function(v) getgenv().NPCFriendlyOnly=v; if v then getgenv().NPCHostileOnly=false end end })

-- ---- HITBOX -------------------------------------------------
local TabHitbox = Window:CreateTab("Hitbox", 4483362458)
TabHitbox:CreateSection("Head Size Types")
TabHitbox:CreateParagraph({ Title="Head Size Types",
    Content="Type 1: Resize original head\nType 2: Fake head (keep original visible)\nTorso: Resize torso (disables head)" })

TabHitbox:CreateToggle({ Name="Type 1 - Resize Original Head", CurrentValue=false, Flag="HType1",
    Callback=function(v)
        if v then
            getgenv().HeadSizeType=1; getgenv().HeadHitboxOn=true
            pcall(function() Rayfield.Flags.HType2:Set(false) end)
            pcall(function() Rayfield.Flags.TorsoHit:Set(false) end)
            setTorsoHitbox(false); syncQuickBtn(true)
        elseif getgenv().HeadSizeType==1 then
            getgenv().HeadSizeType=0; getgenv().HeadHitboxOn=false; syncQuickBtn(false)
        end
    end })

TabHitbox:CreateToggle({ Name="Type 2 - Fake Head (Keep Original Visible)", CurrentValue=false, Flag="HType2",
    Callback=function(v)
        if v then
            getgenv().HeadSizeType=2; getgenv().HeadHitboxOn=true
            pcall(function() Rayfield.Flags.HType1:Set(false) end)
            pcall(function() Rayfield.Flags.TorsoHit:Set(false) end)
            setTorsoHitbox(false); syncQuickBtn(true)
        elseif getgenv().HeadSizeType==2 then
            getgenv().HeadSizeType=0; getgenv().HeadHitboxOn=false; syncQuickBtn(false)
        end
    end })

TabHitbox:CreateSection("Head Settings")
TabHitbox:CreateInput({ Name="Head Size", CurrentValue="6", PlaceholderText="1-100",
    RemoveTextAfterFocusLost=false, Flag="HSize",
    Callback=function(v) local n=tonumber(v); if n then getgenv().HeadSize=math.clamp(n,1,100) end end })

TabHitbox:CreateInput({ Name="Head Transparency", CurrentValue="0.5", PlaceholderText="0.0-0.99",
    RemoveTextAfterFocusLost=false, Flag="HTrans",
    Callback=function(v) local n=tonumber(v); if n then getgenv().HeadTransparency=math.clamp(n,0,0.99) end end })

TabHitbox:CreateToggle({ Name="Head Hitbox", CurrentValue=false, Flag="HHit",
    Callback=function(s)
        getgenv().HeadHitboxOn=s
        if s then setTorsoHitbox(false); pcall(function() Rayfield.Flags.TorsoHit:Set(false) end) end
        syncQuickBtn(s)
    end })

TabHitbox:CreateSection("Head Distance (Anti-Lag)")
TabHitbox:CreateToggle({ Name="Enable Head Distance Limit", CurrentValue=false, Flag="HDistCheck",
    Callback=function(v) getgenv().HeadDistanceCheck=v end })
TabHitbox:CreateInput({ Name="Head Max Distance (studs)", CurrentValue="500", PlaceholderText="50-5000",
    RemoveTextAfterFocusLost=false, Flag="HMaxDist",
    Callback=function(v) local n=tonumber(v); if n then getgenv().HeadMaxDistance=math.clamp(n,50,5000) end end })

TabHitbox:CreateSection("Head Filters")
TabHitbox:CreateToggle({ Name="Team Check", CurrentValue=false, Flag="HTC",
    Callback=function(v)
        getgenv().HeadTeamCheck=v
        if v and getgenv().AdvTeamCheck_Enabled then
            getgenv().AdvTeamCheck_Enabled=false
            pcall(function() Rayfield.Flags.AdvTeam:Set(false) end)
        end
    end })
TabHitbox:CreateToggle({ Name="Skip Friends", CurrentValue=false, Flag="HFC",
    Callback=function(v) getgenv().HeadFriendOnly=v end })

TabHitbox:CreateSection("Torso Hitbox")
TabHitbox:CreateParagraph({ Title="Torso Hitbox",
    Content="Resize torso GOC (UpperTorso/Torso/HRP).\nDisables head hitbox when active." })
TabHitbox:CreateToggle({ Name="Enable Torso Hitbox", CurrentValue=false, Flag="TorsoHit",
    Callback=function(v) setTorsoHitbox(v) end })
TabHitbox:CreateInput({ Name="Torso Size", CurrentValue="6", PlaceholderText="1-100",
    RemoveTextAfterFocusLost=false, Flag="TSize",
    Callback=function(v) local n=tonumber(v); if n then getgenv().TorsoSize=math.clamp(n,1,100) end end })
TabHitbox:CreateInput({ Name="Torso Transparency", CurrentValue="0.5", PlaceholderText="0.0-0.99",
    RemoveTextAfterFocusLost=false, Flag="TTrans",
    Callback=function(v) local n=tonumber(v); if n then getgenv().TorsoTransparency=math.clamp(n,0,0.99) end end })

TabHitbox:CreateSection("Torso Distance (Anti-Lag)")
TabHitbox:CreateToggle({ Name="Enable Torso Distance Limit", CurrentValue=false, Flag="TDistCheck",
    Callback=function(v) getgenv().TorsoDistanceCheck=v end })
TabHitbox:CreateInput({ Name="Torso Max Distance (studs)", CurrentValue="500", PlaceholderText="50-5000",
    RemoveTextAfterFocusLost=false, Flag="TMaxDist",
    Callback=function(v) local n=tonumber(v); if n then getgenv().TorsoMaxDistance=math.clamp(n,50,5000) end end })

TabHitbox:CreateSection("Torso Filters")
TabHitbox:CreateToggle({ Name="Torso Team Check", CurrentValue=false, Flag="TTC",
    Callback=function(v) getgenv().TorsoTeamCheck=v end })
TabHitbox:CreateToggle({ Name="Torso Skip Friends", CurrentValue=false, Flag="TFC",
    Callback=function(v) getgenv().TorsoFriendOnly=v end })

TabHitbox:CreateSection("Advanced Team Check")
TabHitbox:CreateParagraph({ Title="How it works",
    Content="ON = team se BI DINH headsize | OFF = team KHONG bi dinh\nBat Advanced se tat Team Check cu" })
TabHitbox:CreateToggle({ Name="Enable Advanced Team Check", CurrentValue=false, Flag="AdvTeam",
    Callback=function(v)
        getgenv().AdvTeamCheck_Enabled=v
        if v and getgenv().HeadTeamCheck then
            getgenv().HeadTeamCheck=false
            pcall(function() Rayfield.Flags.HTC:Set(false) end)
        end
        if v then refreshTeamList() end
    end })

task.delay(0.5, function()
    local names = refreshTeamList()
    for _, name in ipairs(names) do
        local flag = "AdvTeam_"..name:gsub(" ","_")
        local dval = getgenv().AdvTeamCheck_Teams[name]; if dval==nil then dval=true end
        TabHitbox:CreateToggle({ Name="[HEAD] "..name, CurrentValue=dval, Flag=flag,
            Callback=function(val) getgenv().AdvTeamCheck_Teams[name]=val end })
    end
end)

-- ---- AIM TAB -----------------------------------------------
local TabAim = Window:CreateTab("Aim", 4483362458)

TabAim:CreateSection("Aimbot")
TabAim:CreateToggle({ Name="Enable Aimbot", CurrentValue=false, Flag="AimOn",
    Callback=function(v) setAimbot(v) end })

TabAim:CreateDropdown({ Name="Mode", Options={"normal","legit"},
    CurrentOption={"normal"}, Flag="AimMode", MultipleOptions=false,
    Callback=function(v) getgenv().AimbotMode=v[1] end })

TabAim:CreateDropdown({ Name="Aim Part", Options={"Head","HumanoidRootPart","UpperTorso","Torso"},
    CurrentOption={"Head"}, Flag="AimPart", MultipleOptions=false,
    Callback=function(v) getgenv().AimbotHitPart=v[1] end })

TabAim:CreateSlider({ Name="Smoothness", Range={1,100}, Increment=1, CurrentValue=50, Flag="AimSmooth",
    Callback=function(v) getgenv().AimbotSmoothness=v end })

TabAim:CreateSlider({ Name="FOV Radius", Range={10,1000}, Increment=10, CurrentValue=200, Flag="AimFOV",
    Callback=function(v) getgenv().AimbotFOV=v end })

TabAim:CreateToggle({ Name="Show FOV Circle", CurrentValue=true, Flag="AimShowFOV",
    Callback=function(v) getgenv().AimbotShowFOV=v end })

TabAim:CreateToggle({ Name="Wall Check (skip through walls)", CurrentValue=false, Flag="AimWall",
    Callback=function(v) getgenv().AimbotWallCheck=v end })

TabAim:CreateToggle({ Name="Aimbot Team Check", CurrentValue=false, Flag="AimTC",
    Callback=function(v) getgenv().AimbotTeamCheck=v end })
TabAim:CreateToggle({ Name="Aimbot Skip Friends", CurrentValue=false, Flag="AimFC",
    Callback=function(v) getgenv().AimbotFriendCheck=v end })
TabAim:CreateToggle({ Name="Aimbot Target NPC", CurrentValue=false, Flag="AimNPC",
    Callback=function(v) getgenv().AimbotNPC=v end })

TabAim:CreateSection("Silent Aim")
TabAim:CreateParagraph({ Title="Silent Aim",
    Content="Hook Mouse.Hit/Target — works on executors with hookmetamethod.\nFOV: vong tron xung quanh tam man hinh." })

TabAim:CreateToggle({ Name="Enable Silent Aim", CurrentValue=false, Flag="SAOn",
    Callback=function(v) setSilentAim(v) end })

TabAim:CreateDropdown({ Name="Silent Aim Part", Options={"Head","HumanoidRootPart","UpperTorso","Torso"},
    CurrentOption={"Head"}, Flag="SAPart", MultipleOptions=false,
    Callback=function(v) getgenv().SilentAimHitPart=v[1] end })

TabAim:CreateSlider({ Name="Silent Aim FOV", Range={10,1000}, Increment=10, CurrentValue=300, Flag="SAFOV",
    Callback=function(v) getgenv().SilentAimFOV=v end })

TabAim:CreateToggle({ Name="Show SA FOV Circle", CurrentValue=true, Flag="SAFOVShow",
    Callback=function(v) getgenv().SilentAimShowFOV=v end })

TabAim:CreateToggle({ Name="SA Team Check", CurrentValue=false, Flag="SATC",
    Callback=function(v) getgenv().SilentAimTeamCheck=v end })
TabAim:CreateToggle({ Name="SA Skip Friends", CurrentValue=false, Flag="SAFC",
    Callback=function(v) getgenv().SilentAimFriendCheck=v end })
TabAim:CreateToggle({ Name="SA Target NPC", CurrentValue=false, Flag="SANPC",
    Callback=function(v) getgenv().SilentAimNPC=v end })

-- ---- ESP ----------------------------------------------------
local TabESP = Window:CreateTab("ESP", 4483362458)
TabESP:CreateSection("Draw")
TabESP:CreateToggle({ Name="Outline ESP (through walls)", CurrentValue=false, Flag="EOutline",
    Callback=function(v) getgenv().ESP_Outline=v end })
TabESP:CreateToggle({ Name="Tracers",       CurrentValue=false, Flag="ETrace",
    Callback=function(v) getgenv().ESP_Tracer=v end })
TabESP:CreateToggle({ Name="Name + Dist",   CurrentValue=false, Flag="EInfo",
    Callback=function(v) getgenv().ESP_Info=v end })
TabESP:CreateToggle({ Name="Health (HP+%)", CurrentValue=false, Flag="EHP",
    Callback=function(v) getgenv().ESP_HP=v end })
TabESP:CreateSection("Settings")
TabESP:CreateInput({ Name="ESP Max Distance", CurrentValue="2000", PlaceholderText="100-10000",
    RemoveTextAfterFocusLost=false, Flag="EMaxDist",
    Callback=function(v) local n=tonumber(v); if n then getgenv().ESP_MaxDistance=math.clamp(n,100,10000) end end })

-- ---- AURA ---------------------------------------------------
local TabAura = Window:CreateTab("Aura", 4483362458)
TabAura:CreateSection("Mode")
TabAura:CreateDropdown({ Name="Aura Mode", Options={"Aura Tool","Auto M1"},
    CurrentOption={"Aura Tool"}, Flag="AMode", MultipleOptions=false,
    Callback=function(v) getgenv().AuraMode=(v[1]=="Aura Tool") and "tool" or "m1" end })
TabAura:CreateSection("Settings")
TabAura:CreateInput({ Name="Range", CurrentValue="8", PlaceholderText="1-50",
    RemoveTextAfterFocusLost=false, Flag="ARange",
    Callback=function(v) local n=tonumber(v); if n then getgenv().AuraRange=math.clamp(n,1,50) end end })
TabAura:CreateToggle({ Name="Enable Aura", CurrentValue=false, Flag="AOn",
    Callback=function(v) setAura(v) end })
TabAura:CreateSection("Filters")
TabAura:CreateToggle({ Name="Team Check", CurrentValue=false, Flag="ATC",
    Callback=function(v)
        getgenv().AuraTeamCheck=v
        if v and getgenv().AdvAuraTeamCheck_Enabled then
            getgenv().AdvAuraTeamCheck_Enabled=false
            pcall(function() Rayfield.Flags.AdvAuraTeam:Set(false) end)
        end
    end })
TabAura:CreateToggle({ Name="Skip Friends", CurrentValue=false, Flag="AFC",
    Callback=function(v) getgenv().AuraFriendOnly=v end })

TabAura:CreateSection("Advanced Team Check (Aura)")
TabAura:CreateParagraph({ Title="How it works",
    Content="ON = team se BI DINH aura | OFF = team KHONG bi dinh" })
TabAura:CreateToggle({ Name="Enable Adv Aura Team Check", CurrentValue=false, Flag="AdvAuraTeam",
    Callback=function(v)
        getgenv().AdvAuraTeamCheck_Enabled=v
        if v and getgenv().AuraTeamCheck then
            getgenv().AuraTeamCheck=false
            pcall(function() Rayfield.Flags.ATC:Set(false) end)
        end
        if v then refreshTeamList() end
    end })

task.delay(0.5, function()
    local names = refreshTeamList()
    for _, name in ipairs(names) do
        local flag = "AdvAuraTeam_"..name:gsub(" ","_")
        local dval = getgenv().AdvAuraTeamCheck_Teams[name]; if dval==nil then dval=true end
        TabAura:CreateToggle({ Name="[AURA] "..name, CurrentValue=dval, Flag=flag,
            Callback=function(val) getgenv().AdvAuraTeamCheck_Teams[name]=val end })
    end
end)

-- ---- SETTINGS -----------------------------------------------
local TabSettings = Window:CreateTab("Settings", 4483362458)
TabSettings:CreateSection("Performance")
local PerfLabel = TabSettings:CreateLabel("FPS: --  |  Ping: -- ms")
local fpsCount, lastFPSTs = 0, tick()
RunService.RenderStepped:Connect(function()
    fpsCount = fpsCount + 1
    if tick()-lastFPSTs >= 1 then
        local fps=fpsCount; fpsCount=0; lastFPSTs=tick()
        local ping=0
        pcall(function()
            ping=math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue())
        end)
        PerfLabel:Set("FPS: "..fps.."  |  Ping: "..ping.." ms")
    end
end)

-- ---- KEYBINDS -----------------------------------------------
local keybindActions  = {}
local currentKeybinds = { Hitbox=Enum.KeyCode.F, Aura=Enum.KeyCode.G, GUI=Enum.KeyCode.Insert }

local function registerKeybind(name, kc, fn)
    for key, info in pairs(keybindActions) do
        if info.name==name then keybindActions[key]=nil; break end
    end
    if kc then keybindActions[kc]={ name=name, func=fn } end
    currentKeybinds[name]=kc
end

UIS.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    local info = keybindActions[input.KeyCode]
    if info then pcall(info.func) end
end)

local function parseKeyCode(keyName)
    if not keyName or keyName=="" then return nil end
    keyName = tostring(keyName):gsub("%s+","")
    local map = {
        [";"]=Enum.KeyCode.Semicolon,[","]=Enum.KeyCode.Comma,["."]=Enum.KeyCode.Period,
        ["/"]=Enum.KeyCode.Slash,["'"]=Enum.KeyCode.Quote,["\\"]=Enum.KeyCode.BackSlash,
        ["["]=Enum.KeyCode.LeftBracket,["]"]=Enum.KeyCode.RightBracket,
        ["-"]=Enum.KeyCode.Minus,["="]=Enum.KeyCode.Equals,["`"]=Enum.KeyCode.Grave,
        ["Insert"]=Enum.KeyCode.Insert,["Delete"]=Enum.KeyCode.Delete,
        ["Home"]=Enum.KeyCode.Home,["End"]=Enum.KeyCode.End,
        ["PageUp"]=Enum.KeyCode.PageUp,["PageDown"]=Enum.KeyCode.PageDown,
        ["Return"]=Enum.KeyCode.Return,["Enter"]=Enum.KeyCode.Return,
        ["Backspace"]=Enum.KeyCode.Backspace,["Tab"]=Enum.KeyCode.Tab,
        ["Space"]=Enum.KeyCode.Space,["Escape"]=Enum.KeyCode.Escape,
        ["Up"]=Enum.KeyCode.Up,["Down"]=Enum.KeyCode.Down,
        ["Left"]=Enum.KeyCode.Left,["Right"]=Enum.KeyCode.Right,
    }
    if map[keyName] then return map[keyName] end
    local ok, r = pcall(function() return Enum.KeyCode[keyName] end)
    return (ok and r) or nil
end

TabSettings:CreateSection("Keybinds (click to rebind)")
TabSettings:CreateKeybind({ Name="Toggle Head Hitbox", CurrentKeybind="F", HoldToInteract=false, Flag="KB_Hit", CallOnChange=true,
    Callback=function(k) local kc=parseKeyCode(k); if kc then registerKeybind("Hitbox",kc,function() setHitbox(not getgenv().HeadHitboxOn) end) end end })
TabSettings:CreateKeybind({ Name="Toggle Aura", CurrentKeybind="G", HoldToInteract=false, Flag="KB_Aura", CallOnChange=true,
    Callback=function(k) local kc=parseKeyCode(k); if kc then registerKeybind("Aura",kc,function() setAura(not getgenv().AuraOn) end) end end })
TabSettings:CreateKeybind({ Name="Open / Close GUI", CurrentKeybind="Insert", HoldToInteract=false, Flag="KB_GUI", CallOnChange=true,
    Callback=function(k) local kc=parseKeyCode(k); if kc then registerKeybind("GUI",kc,function() pcall(function() Rayfield:ToggleUI() end) end) end end })

task.delay(1, function()
    registerKeybind("Hitbox",Enum.KeyCode.F,function() setHitbox(not getgenv().HeadHitboxOn) end)
    registerKeybind("Aura",  Enum.KeyCode.G,function() setAura(not getgenv().AuraOn) end)
    registerKeybind("GUI",   Enum.KeyCode.Insert,function() pcall(function() Rayfield:ToggleUI() end) end)
end)

TabSettings:CreateSection("Quick Button")
TabSettings:CreateToggle({ Name="Show Quick Toggle Button", CurrentValue=false, Flag="ShowQuick",
    Callback=function(v) if QuickGui then QuickGui.Enabled=v end end })

-- ============================================================
-- QUICK TOGGLE (Head)
-- ============================================================
QuickGui = Instance.new("ScreenGui")
QuickGui.Name           = "QuickToggle_op1"
QuickGui.ResetOnSpawn   = false
QuickGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
QuickGui.Enabled        = false
QuickGui.Parent         = game.CoreGui

QuickBtn = Instance.new("TextButton")
QuickBtn.Parent                 = QuickGui
QuickBtn.Size                   = UDim2.new(0,68,0,68)
QuickBtn.Position               = UDim2.new(1,-78,1,-86)
QuickBtn.BackgroundColor3       = Color3.fromRGB(0,100,170)
QuickBtn.BackgroundTransparency = 0.1
QuickBtn.Text                   = "HEAD\nOFF"
QuickBtn.TextColor3             = Color3.fromRGB(255,255,255)
QuickBtn.Font                   = Enum.Font.GothamBold
QuickBtn.TextSize               = 12
QuickBtn.TextWrapped            = true
QuickBtn.Active                 = true
QuickBtn.Draggable              = true
Instance.new("UICorner",QuickBtn).CornerRadius = UDim.new(0.2,0)
local qs = Instance.new("UIStroke",QuickBtn)
qs.Color=Color3.fromRGB(0,200,255); qs.Thickness=2
QuickBtn.MouseButton1Click:Connect(function()
    setHitbox(not getgenv().HeadHitboxOn)
end)

-- ============================================================
-- AIMBOT QUICK TOGGLE (mobile, hiện khi aimbot bật)
-- ============================================================
AimQuickGui = Instance.new("ScreenGui")
AimQuickGui.Name           = "AimQuickToggle_op1"
AimQuickGui.ResetOnSpawn   = false
AimQuickGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
AimQuickGui.Enabled        = false
AimQuickGui.Parent         = game.CoreGui

AimQuickBtn = Instance.new("TextButton")
AimQuickBtn.Parent                 = AimQuickGui
AimQuickBtn.Size                   = UDim2.new(0,68,0,68)
AimQuickBtn.Position               = UDim2.new(1,-78,1,-164)
AimQuickBtn.BackgroundColor3       = Color3.fromRGB(170,60,0)
AimQuickBtn.BackgroundTransparency = 0.1
AimQuickBtn.Text                   = "AIM\nOFF"
AimQuickBtn.TextColor3             = Color3.fromRGB(255,255,255)
AimQuickBtn.Font                   = Enum.Font.GothamBold
AimQuickBtn.TextSize               = 12
AimQuickBtn.TextWrapped            = true
AimQuickBtn.Active                 = true
AimQuickBtn.Draggable              = true
Instance.new("UICorner",AimQuickBtn).CornerRadius = UDim.new(0.2,0)
local as = Instance.new("UIStroke",AimQuickBtn)
as.Color=Color3.fromRGB(255,120,0); as.Thickness=2

AimQuickBtn.MouseButton1Click:Connect(function()
    setAimbot(not getgenv().AimbotOn)
end)

-- ============================================================
-- NOTIFY
-- ============================================================
task.delay(2, function()
    Rayfield:Notify({
        Title   = "Aholo oper1 v4",
        Content = "ESP Highlight fixed | Legit aim natural | Mobile aim button | No config save",
        Duration= 5
    })
end)
