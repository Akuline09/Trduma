-- Aholo_oper1 v3 | Roblox Lua | Executor environment
-- Fixed: ESP Drawing cleanup, Aura tool logic, Aimbot dead/wall/dist/FOV, Silent Aim fallback hook
-- Lang: Lua 5.1 (Roblox executor), Target: Universal Roblox

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local Camera     = workspace.CurrentCamera
local LocalPlayer = Players.LocalPlayer
local Teams      = game:GetService("Teams")
local HttpService = game:GetService("HttpService")

-- ============================================================
-- CONFIG SAVE / LOAD
-- ============================================================
local CONFIG_FILE = "Aholo_oper1_Config.json"

local function loadConfig()
    pcall(function()
        if isfile and readfile and isfile(CONFIG_FILE) then
            local ok, data = pcall(function()
                return HttpService:JSONDecode(readfile(CONFIG_FILE))
            end)
            if ok and type(data) == "table" then
                for k, v in pairs(data) do
                    getgenv()[k] = v
                end
            end
        end
    end)
end

local function saveConfig()
    pcall(function()
        if not writefile then return end
        local keys = {
            "HeadSize","HeadTransparency","HeadHitboxOn","HeadTeamCheck","HeadFriendOnly","HeadSizeType",
            "TorsoHitboxOn","TorsoSize","TorsoTransparency","TorsoTeamCheck","TorsoFriendOnly",
            "HeadDistanceCheck","HeadMaxDistance","TorsoDistanceCheck","TorsoMaxDistance",
            "ESP_Outline","ESP_Tracer","ESP_Info","ESP_HP","ESP_MaxDistance",
            "AuraOn","AuraRange","AuraTeamCheck","AuraFriendOnly","AuraMode",
            "TargetPlayers","TargetNPC","NPCHostileOnly","NPCFriendlyOnly",
            "AdvTeamCheck_Enabled","AdvTeamCheck_Teams",
            "AdvAuraTeamCheck_Enabled","AdvAuraTeamCheck_Teams",
            "AimbotOn","AimbotTeamCheck","AimbotFriendCheck","AimbotNPC","AimbotHitPart",
            "AimbotSmoothness","AimbotMode","AimbotFOV","AimbotShowFOV","AimbotWallCheck",
            "SilentAimOn","SilentAimTeamCheck","SilentAimFriendCheck","SilentAimNPC",
            "SilentAimHitPart","SilentAimFOV","SilentAimShowFOV",
        }
        local data = {}
        for _, k in ipairs(keys) do
            data[k] = getgenv()[k]
        end
        writefile(CONFIG_FILE, HttpService:JSONEncode(data))
    end)
end

loadConfig()

-- ============================================================
-- GLOBAL VARS (or= pattern: keep loaded value if exists)
-- ============================================================
local function def(k, v)
    if getgenv()[k] == nil then getgenv()[k] = v end
end

def("HeadSize",           6)
def("HeadTransparency",   0.5)
def("HeadHitboxOn",       false)
def("HeadTeamCheck",      false)
def("HeadFriendOnly",     false)
def("HeadSizeType",       1)

def("TorsoHitboxOn",      false)
def("TorsoSize",          6)
def("TorsoTransparency",  0.5)
def("TorsoTeamCheck",     false)
def("TorsoFriendOnly",    false)

def("HeadDistanceCheck",  false)
def("HeadMaxDistance",    500)
def("TorsoDistanceCheck", false)
def("TorsoMaxDistance",   500)

def("ESP_Outline",        false)
def("ESP_Tracer",         false)
def("ESP_Info",           false)
def("ESP_HP",             false)
def("ESP_MaxDistance",    2000)

def("AuraOn",             false)
def("AuraRange",          8)
def("AuraTeamCheck",      false)
def("AuraFriendOnly",     false)
def("AuraMode",           "tool")

-- TargetPlayers defaults true (special case: nil or false → true)
if getgenv().TargetPlayers == nil then getgenv().TargetPlayers = true end
def("TargetNPC",          false)
def("NPCHostileOnly",     false)
def("NPCFriendlyOnly",    false)

def("AdvTeamCheck_Enabled",    false)
def("AdvTeamCheck_Teams",      {})
def("AdvAuraTeamCheck_Enabled",false)
def("AdvAuraTeamCheck_Teams",  {})

-- Aimbot
def("AimbotOn",           false)
def("AimbotTeamCheck",    false)
def("AimbotFriendCheck",  false)
def("AimbotNPC",          false)
def("AimbotHitPart",      "Head")
def("AimbotSmoothness",   50)
-- "normal" = snap/lerp to target | "legit" = slow human-like micro-correction
def("AimbotMode",         "normal")
def("AimbotFOV",          200)
def("AimbotShowFOV",      true)
-- wall check: skip targets behind geometry
def("AimbotWallCheck",    false)

-- Silent Aim
def("SilentAimOn",        false)
def("SilentAimTeamCheck", false)
def("SilentAimFriendCheck",false)
def("SilentAimNPC",       false)
def("SilentAimHitPart",   "Head")
def("SilentAimFOV",       300)
def("SilentAimShowFOV",   true)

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
local espData         = {}  -- [key] = { drawings... }

-- ============================================================
-- UTILITY
-- ============================================================
local function safeT(t) return math.clamp(t, 0, 0.99) end

local function getLocalHRP()
    local c = LocalPlayer.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end

local function distTo(pos)
    local h = getLocalHRP()
    return (h and pos) and (h.Position - pos).Magnitude or math.huge
end

local function isAlive(char)
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end

-- Wall check: raycast from local HRP to target, see if hit geometry first
local wallRayParams = RaycastParams.new()
wallRayParams.FilterType = Enum.RaycastFilterType.Exclude

local function hasWall(targetPart)
    local myHRP = getLocalHRP()
    if not myHRP or not targetPart then return false end
    local origin = myHRP.Position
    local dir    = targetPart.Position - origin
    -- Exclude local char and target char from raycast
    local excludeList = { myHRP.Parent }
    if targetPart.Parent then table.insert(excludeList, targetPart.Parent) end
    wallRayParams.FilterDescendantsInstances = excludeList
    local result = workspace:Raycast(origin, dir, wallRayParams)
    -- If raycast hits something before the target → wall in the way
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
-- NPC CACHE  (event-driven)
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
    for _, n in ipairs(npcCache) do if n == obj then return end end
    table.insert(npcCache, obj)
end

local function removeNPCFromCache(obj)
    for i, n in ipairs(npcCache) do
        if n == obj then table.remove(npcCache, i); return end
    end
end

for _, obj in ipairs(workspace:GetDescendants()) do addNPCIfValid(obj) end

workspace.DescendantAdded:Connect(function(d)
    if d:IsA("Model") then
        task.delay(0.1, function() if d and d.Parent then addNPCIfValid(d) end end)
    end
end)
workspace.DescendantRemoving:Connect(function(d)
    if d:IsA("Model") then removeNPCFromCache(d) end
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
                    targeting = true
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
                    local c = p.Character
                    if c and (desc.Value == c or desc.Value:IsDescendantOf(c)) then return true end
                end
            end
        end
    end

    local hrp   = model:FindFirstChild("HumanoidRootPart")
    local myHrp = getLocalHRP()
    if hrp and myHrp then
        local dist = (hrp.Position - myHrp.Position).Magnitude
        if dist < 50 then
            local look = hrp.CFrame.LookVector
            local toP  = (myHrp.Position - hrp.Position).Unit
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
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BoolValue") then
            local n = d.Name:lower()
            if (n=="hostile" or n=="enemy" or n=="aggressive") and d.Value then return "hostile" end
            if (n=="friendly" or n=="ally") and d.Value then return "friendly" end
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
    return v.Team and v.Team.TeamColor.Color or Color3.fromRGB(255, 50, 50)
end

-- ============================================================
-- FAKE HEAD (Type 2)
-- ============================================================
local function createFakeHead(key, realHead)
    if fakeHeads[key] and fakeHeads[key].Parent then return fakeHeads[key] end
    if fakeHeads[key] then pcall(function() fakeHeads[key]:Destroy() end) end

    local fake      = Instance.new("Part")
    fake.Name       = "Head"
    fake.Shape      = Enum.PartType.Ball
    fake.Size       = Vector3.new(getgenv().HeadSize, getgenv().HeadSize, getgenv().HeadSize)
    fake.Transparency = safeT(getgenv().HeadTransparency)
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

    local weld      = Instance.new("Weld")
    weld.Part0      = fake
    weld.Part1      = realHead
    weld.C0         = CFrame.new()
    weld.Parent     = fake

    fakeHeads[key]  = fake
    return fake
end

local function removeFakeHead(key)
    local f = fakeHeads[key]
    if f then pcall(function() f:Destroy() end); fakeHeads[key] = nil end
end

local function clearAllFakeHeads()
    for k, f in pairs(fakeHeads) do pcall(function() f:Destroy() end) end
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
    local d = playerHeadData[player]
    if d and d.original and head and head.Parent then
        pcall(function()
            head.Size=d.original.Size; head.Transparency=d.original.Transparency
            head.Massless=d.original.Massless; head.CanCollide=d.original.CanCollide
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
    local d = npcHeadData[model]
    if d and d.original and d.part and d.part.Parent then
        pcall(function()
            d.part.Size=d.original.Size; d.part.Transparency=d.original.Transparency
            d.part.Massless=d.original.Massless; d.part.CanCollide=d.original.CanCollide
        end)
    else
        local h = model:FindFirstChild("Head")
        if h then pcall(function()
            h.Size=Vector3.new(2,1,1); h.Transparency=0
            h.Massless=false; h.CanCollide=false
        end) end
    end
end

-- ============================================================
-- TORSO DATA
-- ============================================================
local function getTorsoPart(char)
    return char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
        or char:FindFirstChild("LowerTorso")  or char:FindFirstChild("HumanoidRootPart")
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
    local d = playerTorsoData[player]
    if d and d.original and d.part and d.part.Parent then
        pcall(function()
            d.part.Size=d.original.Size; d.part.Transparency=d.original.Transparency
            d.part.CanCollide=d.original.CanCollide; d.part.Massless=d.original.Massless
        end)
    end
end

local function applyTorsoResize(player)
    local d = playerTorsoData[player]
    if not d or not d.part or not d.part.Parent then return end
    pcall(function()
        d.part.Size=Vector3.new(getgenv().TorsoSize,getgenv().TorsoSize,getgenv().TorsoSize)
        d.part.Transparency=safeT(getgenv().TorsoTransparency)
        d.part.CanCollide=false; d.part.Massless=true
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
    local d = npcTorsoData[model]
    if d and d.original and d.part and d.part.Parent then
        pcall(function()
            d.part.Size=d.original.Size; d.part.Transparency=d.original.Transparency
            d.part.CanCollide=d.original.CanCollide; d.part.Massless=d.original.Massless
        end)
    else
        local t = model and getTorsoPart(model)
        if t then pcall(function()
            t.Size=Vector3.new(2,2,1); t.Transparency=0
            t.CanCollide=true; t.Massless=false
        end) end
    end
end

local function resetAllTorsos()
    for p in pairs(playerTorsoData) do restoreTorso(p) end
    playerTorsoData = {}
    for m in pairs(npcTorsoData) do restoreNPCTorso(m) end
    npcTorsoData = {}
end

-- ============================================================
-- APPLY HEADS
-- ============================================================
local function applyHeads()
    local type1    = getgenv().HeadSizeType == 1
    local type2    = getgenv().HeadSizeType == 2
    local hitboxOn = getgenv().HeadHitboxOn
    local torsoOn  = getgenv().TorsoHitboxOn

    if torsoOn then
        -- Restore all heads when torso mode is on
        for k in pairs(fakeHeads) do removeFakeHead(k) end
        for _, v in ipairs(Players:GetPlayers()) do
            if v.Character then
                local h = v.Character:FindFirstChild("Head")
                if h then restoreHead(v, h) end
            end
        end
        for _, m in ipairs(npcCache) do
            if m and m.Parent then restoreNPCHead(m) end
        end
        return
    end

    -- Players
    for _, v in ipairs(Players:GetPlayers()) do
        if v == LocalPlayer or not v.Character then
            removeFakeHead(v)
        else
            local head = v.Character:FindFirstChild("Head")
            if not head then
                removeFakeHead(v)
            else
                if not playerHeadData[v] or playerHeadData[v].part ~= head then
                    playerHeadData[v] = { part=head }
                    saveHeadOriginal(v, head)
                end

                local shouldHit = hitboxOn and shouldTarget(v)
                if shouldHit and getgenv().HeadDistanceCheck then
                    if distTo(head.Position) > getgenv().HeadMaxDistance then shouldHit=false end
                end

                if type1 then
                    removeFakeHead(v)
                    if shouldHit then
                        pcall(function()
                            head.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            head.Transparency=safeT(getgenv().HeadTransparency)
                            head.Massless=true; head.CanCollide=false
                        end)
                    else restoreHead(v, head) end
                elseif type2 then
                    local orig = playerHeadData[v] and playerHeadData[v].original
                    pcall(function()
                        head.Size         = orig and orig.Size         or Vector3.new(2,1,1)
                        head.Transparency = orig and orig.Transparency or 0
                        head.Massless     = orig and orig.Massless     or false
                        head.CanCollide   = orig and orig.CanCollide   or false
                    end)
                    if shouldHit then
                        local fake = createFakeHead(v, head)
                        pcall(function()
                            fake.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            fake.Transparency=safeT(getgenv().HeadTransparency)
                        end)
                    else removeFakeHead(v) end
                else
                    removeFakeHead(v); restoreHead(v, head)
                end
            end
        end
    end

    -- NPCs
    for _, m in ipairs(npcCache) do
        if not m or not m.Parent then
            removeFakeHead(m); npcHeadData[m]=nil
        else
            local head = m:FindFirstChild("Head")
            if not head then
                removeFakeHead(m); npcHeadData[m]=nil
            else
                if not npcHeadData[m] or npcHeadData[m].part ~= head then
                    npcHeadData[m]={ part=head }; saveNPCHeadOriginal(m, head)
                end

                local shouldHit = hitboxOn and shouldTargetNPC(m)
                if shouldHit and getgenv().HeadDistanceCheck then
                    if distTo(head.Position) > getgenv().HeadMaxDistance then shouldHit=false end
                end

                if type1 then
                    removeFakeHead(m)
                    if shouldHit then
                        pcall(function()
                            head.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            head.Transparency=safeT(getgenv().HeadTransparency)
                            head.Massless=true; head.CanCollide=false
                        end)
                    else restoreNPCHead(m) end
                elseif type2 then
                    local orig = npcHeadData[m] and npcHeadData[m].original
                    pcall(function()
                        head.Size         = orig and orig.Size         or Vector3.new(2,1,1)
                        head.Transparency = orig and orig.Transparency or 0
                        head.Massless     = orig and orig.Massless     or false
                        head.CanCollide   = orig and orig.CanCollide   or false
                    end)
                    if shouldHit then
                        local fake = createFakeHead(m, head)
                        if fake then pcall(function()
                            fake.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                            fake.Transparency=safeT(getgenv().HeadTransparency)
                        end) end
                    else removeFakeHead(m) end
                else
                    removeFakeHead(m); restoreNPCHead(m)
                end
            end
        end
    end
end

-- ============================================================
-- APPLY TORSO HITBOX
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
                    playerTorsoData[v] = { part=torso }
                    saveTorsoOriginal(v, torso)
                end
                local shouldHit = shouldTargetTorso(v)
                if shouldHit and getgenv().TorsoDistanceCheck then
                    if distTo(torso.Position) > getgenv().TorsoMaxDistance then shouldHit=false end
                end
                if shouldHit then applyTorsoResize(v) else restoreTorso(v) end
            end
        end
    end

    for _, m in ipairs(npcCache) do
        if m and m.Parent then
            local torso = getTorsoPart(m)
            if torso then
                if not npcTorsoData[m] or npcTorsoData[m].part ~= torso then
                    npcTorsoData[m] = { part=torso }
                    saveNPCTorsoOriginal(m, torso)
                end
                local shouldHit = shouldTargetNPC(m)
                if shouldHit and getgenv().TorsoDistanceCheck then
                    if distTo(torso.Position) > getgenv().TorsoMaxDistance then shouldHit=false end
                end
                if shouldHit then
                    pcall(function()
                        torso.Size=Vector3.new(getgenv().TorsoSize,getgenv().TorsoSize,getgenv().TorsoSize)
                        torso.Transparency=safeT(getgenv().TorsoTransparency)
                        torso.CanCollide=false; torso.Massless=true
                    end)
                else restoreNPCTorso(m) end
            end
        end
    end
end

-- ============================================================
-- MAIN LOOP
-- ============================================================
RunService.RenderStepped:Connect(function()
    applyHeads()
    applyTorsoHitbox()
end)

-- ============================================================
-- AURA (original firetouchinterest approach preserved)
-- ============================================================
RunService.RenderStepped:Connect(function()
    if not getgenv().AuraOn then return end
    local chr = LocalPlayer.Character; if not chr then return end
    local lhrp = getLocalHRP(); if not lhrp then return end

    local function tryHit(model)
        local tool = chr:FindFirstChildOfClass("Tool")
        if not tool or not tool:FindFirstChild("Handle") then return end
        if getgenv().AuraMode == "tool" then
            pcall(function() tool:Activate() end)
            for _, part in next, model:GetChildren() do
                if part:IsA("BasePart") then
                    pcall(function() firetouchinterest(tool.Handle, part, 0) end)
                    pcall(function() firetouchinterest(tool.Handle, part, 1) end)
                end
            end
        end
    end

    local inRange = false

    if getgenv().TargetPlayers then
        for _, v in ipairs(Players:GetPlayers()) do
            if auraTarget(v) and v.Character then
                local hum = v.Character:FindFirstChildOfClass("Humanoid")
                local hrp = v.Character:FindFirstChild("HumanoidRootPart")
                if hum and hrp and hum.Health > 0 then
                    if LocalPlayer:DistanceFromCharacter(hrp.Position) <= getgenv().AuraRange then
                        inRange = true
                        tryHit(v.Character)
                    end
                end
            end
        end
    end

    if getgenv().TargetNPC then
        for _, m in ipairs(npcCache) do
            if shouldTargetNPC(m) then
                local hrp = m:FindFirstChild("HumanoidRootPart")
                if hrp and LocalPlayer:DistanceFromCharacter(hrp.Position) <= getgenv().AuraRange then
                    inRange = true
                    tryHit(m)
                end
            end
        end
    end

    if getgenv().AuraMode == "m1" and inRange then
        if isMobile then
            local tool = chr:FindFirstChildOfClass("Tool")
            if tool then pcall(function() tool:Activate() end) end
        else
            pcall(function() mouse1click() end)
        end
    end
end)

-- ============================================================
-- ESP  (fixed: Drawing objects are userdata, not Instance)
-- ============================================================
local function newDrawLine(col)
    local l = Drawing.new("Line")
    l.Color       = col
    l.Thickness   = 1.2
    l.Transparency= 1
    l.Visible     = false
    return l
end

local function newDrawText(col)
    local t = Drawing.new("Text")
    t.Color        = col
    t.Size         = 13
    t.Center       = true
    t.Outline      = true
    t.OutlineColor = Color3.new(0,0,0)
    t.Transparency = 1
    t.Visible      = false
    return t
end

-- Destroy a single ESP entry and remove its drawings
local function clearESP(key)
    local d = espData[key]
    if not d then return end
    for _, v in pairs(d) do
        -- Drawing objects: remove() | Instance objects (Highlight): Destroy()
        if typeof(v) == "Instance" then
            pcall(function() v:Destroy() end)
        else
            pcall(function() v:Remove() end)
        end
    end
    espData[key] = nil
end

local function clearAllESP()
    for k in pairs(espData) do clearESP(k) end
end

local function getOrCreate(d, field, ctor)
    if not d[field] then d[field] = ctor() end
    return d[field]
end

local function drawESP(key, model, col, nameStr, dist)
    if dist > getgenv().ESP_MaxDistance then
        clearESP(key); return
    end

    local hrp  = model:FindFirstChild("HumanoidRootPart")
    local head = model:FindFirstChild("Head")
    if not hrp or not head then clearESP(key); return end

    local topV, onTop = Camera:WorldToViewportPoint(head.Position + Vector3.new(0, 0.5, 0))
    local botV, onBot = Camera:WorldToViewportPoint(hrp.Position  - Vector3.new(0, 3,   0))
    if (not onTop and not onBot) or topV.Z <= 0 then
        clearESP(key); return
    end

    local d = espData[key]
    if not d then d = {}; espData[key] = d end

    local vp  = Camera.ViewportSize
    local cx  = topV.X
    local y1  = topV.Y
    local y2  = botV.Y
    local tb  = Vector2.new(vp.X * 0.5, vp.Y)

    -- Box ESP (4 lines)
    if getgenv().ESP_Outline then
        local w = math.abs(topV.X - botV.X) * 2 + 20
        local h = math.abs(y1 - y2)
        local bx = cx - w*0.5
        local by = y1
        local l1 = getOrCreate(d,"l1",function() return newDrawLine(col) end)
        local l2 = getOrCreate(d,"l2",function() return newDrawLine(col) end)
        local l3 = getOrCreate(d,"l3",function() return newDrawLine(col) end)
        local l4 = getOrCreate(d,"l4",function() return newDrawLine(col) end)
        l1.Color=col; l1.From=Vector2.new(bx,by);    l1.To=Vector2.new(bx+w,by);    l1.Visible=true
        l2.Color=col; l2.From=Vector2.new(bx,by+h);  l2.To=Vector2.new(bx+w,by+h);  l2.Visible=true
        l3.Color=col; l3.From=Vector2.new(bx,by);    l3.To=Vector2.new(bx,by+h);    l3.Visible=true
        l4.Color=col; l4.From=Vector2.new(bx+w,by);  l4.To=Vector2.new(bx+w,by+h);  l4.Visible=true
    else
        for _, k2 in ipairs({"l1","l2","l3","l4"}) do
            if d[k2] then d[k2].Visible=false end
        end
    end

    -- Tracer
    if getgenv().ESP_Tracer then
        local tr = getOrCreate(d,"tr",function() return newDrawLine(col) end)
        tr.Color=col; tr.From=tb; tr.To=Vector2.new(cx,y2); tr.Visible=true
    elseif d.tr then d.tr.Visible=false end

    -- Name + distance
    local infoY = y1 - 16
    if getgenv().ESP_Info then
        local nm = getOrCreate(d,"nm",function() return newDrawText(col) end)
        local di = getOrCreate(d,"di",function() return newDrawText(Color3.new(1,1,1)) end)
        nm.Color=col; nm.Text=nameStr; nm.Position=Vector2.new(cx,infoY); nm.Visible=true
        di.Text=dist.." m"; di.Position=Vector2.new(cx,infoY+13); di.Visible=true
    else
        if d.nm then d.nm.Visible=false end
        if d.di then d.di.Visible=false end
    end

    -- HP
    if getgenv().ESP_HP then
        local hum   = model:FindFirstChildOfClass("Humanoid")
        local hp    = hum and math.floor(hum.Health) or 0
        local maxHp = hum and math.max(math.floor(hum.MaxHealth),1) or 100
        local pct   = math.floor(hp/maxHp*100)
        local hpCol = Color3.fromRGB(math.floor(255*(1-pct/100)),math.floor(255*(pct/100)),0)
        local hpt   = getOrCreate(d,"hpt",function() return newDrawText(hpCol) end)
        hpt.Color=hpCol; hpt.Text=hp.." HP ("..pct.."%)"
        local hpY = getgenv().ESP_Info and (infoY+26) or (infoY+13)
        hpt.Position=Vector2.new(cx,hpY); hpt.Visible=true
    elseif d.hpt then d.hpt.Visible=false end
end

local espFrameSkip = 0
RunService.RenderStepped:Connect(function()
    local anyOn = getgenv().ESP_Outline or getgenv().ESP_Tracer or getgenv().ESP_Info or getgenv().ESP_HP
    if not anyOn then clearAllESP(); return end

    espFrameSkip = espFrameSkip + 1
    if espFrameSkip % 2 ~= 0 then return end

    local lhrp = getLocalHRP()

    if getgenv().TargetPlayers then
        for _, v in ipairs(Players:GetPlayers()) do
            if shouldTarget(v) then
                local chr = v.Character
                if chr then
                    local hrp = chr:FindFirstChild("HumanoidRootPart")
                    if hrp then
                        local dist = lhrp and math.floor((lhrp.Position-hrp.Position).Magnitude) or 0
                        drawESP(v, chr, getTeamColor(v), v.DisplayName, dist)
                    end
                else clearESP(v) end
            else clearESP(v) end
        end
    else
        -- Clear all player ESPs when players not targeted
        for _, v in ipairs(Players:GetPlayers()) do clearESP(v) end
    end

    if getgenv().TargetNPC then
        local active = {}
        for _, m in ipairs(npcCache) do
            if shouldTargetNPC(m) then
                local hrp = m:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local dist = lhrp and math.floor((lhrp.Position-hrp.Position).Magnitude) or 0
                    active[m] = true
                    drawESP(m, m, getNPCColor(m), m.Name, dist)
                end
            else clearESP(m) end
        end
        -- Clean stale NPC keys
        for k in pairs(espData) do
            local isPlayer = false
            for _, p in ipairs(Players:GetPlayers()) do if p==k then isPlayer=true; break end end
            if not isPlayer and not active[k] then clearESP(k) end
        end
    end

    -- Clean disconnected players
    for k in pairs(espData) do
        if typeof(k)=="Instance" and k:IsA("Player") and not k.Parent then clearESP(k) end
    end
end)

-- ============================================================
-- AIMBOT
--   normal mode: lerp camera toward target at set smoothness
--   legit mode:  tiny per-frame nudge, never snaps, random jitter
-- ============================================================
local AimTarget      = nil
local aimFOVCircle   = Drawing.new("Circle")
aimFOVCircle.Color      = Color3.fromRGB(255, 100, 100)
aimFOVCircle.Thickness  = 1
aimFOVCircle.Filled     = false
aimFOVCircle.Visible    = false

-- legit-mode state
local legitJitter     = Vector2.new(0,0)
local legitJitterTimer= 0

local function getAimbotTarget()
    local mousePos = UIS:GetMouseLocation()
    local fov      = getgenv().AimbotFOV
    local best, bestDist = nil, fov

    local function tryPart(part, char)
        if not isAlive(char) then return end                           -- dead check
        if getgenv().AimbotWallCheck and hasWall(part) then return end -- wall check
        local sp, onScreen = Camera:WorldToViewportPoint(part.Position)
        if not onScreen or sp.Z <= 0 then return end
        local d = (Vector2.new(sp.X, sp.Y) - mousePos).Magnitude
        -- distance from camera as tiebreaker: prefer closer targets
        local worldDist = (Camera.CFrame.Position - part.Position).Magnitude
        if d < bestDist then
            bestDist = d
            best     = { part=part, char=char, worldDist=worldDist }
        end
    end

    if getgenv().TargetPlayers then
        for _, v in ipairs(Players:GetPlayers()) do
            if shouldTargetAimbot(v) and v.Character then
                local part = v.Character:FindFirstChild(getgenv().AimbotHitPart)
                    or v.Character:FindFirstChild("Head")
                if part and part:IsA("BasePart") then
                    tryPart(part, v.Character)
                end
            end
        end
    end

    if getgenv().AimbotNPC then
        for _, m in ipairs(npcCache) do
            local hum = m:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health > 0 then
                local part = m:FindFirstChild(getgenv().AimbotHitPart) or m:FindFirstChild("Head")
                if part and part:IsA("BasePart") then
                    tryPart(part, m)
                end
            end
        end
    end

    return best
end

RunService.RenderStepped:Connect(function(dt)
    -- FOV circle always updates
    aimFOVCircle.Position = Camera.ViewportSize / 2
    aimFOVCircle.Radius   = getgenv().AimbotFOV
    aimFOVCircle.Visible  = getgenv().AimbotShowFOV and getgenv().AimbotOn

    if not getgenv().AimbotOn then
        AimTarget = nil
        return
    end

    -- Hold RMB on PC, always active on mobile
    local holding = isMobile or UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
    if not holding then AimTarget=nil; return end

    -- Validate cached target
    if AimTarget then
        local ok = AimTarget.part and AimTarget.part.Parent
                   and isAlive(AimTarget.char)
                   and (not getgenv().AimbotWallCheck or not hasWall(AimTarget.part))
        if not ok then AimTarget=nil end
    end

    if not AimTarget then
        AimTarget = getAimbotTarget()
    end

    if not AimTarget then return end

    local targetPos  = AimTarget.part.Position
    local smooth     = math.clamp(getgenv().AimbotSmoothness, 1, 100)
    local targetCF   = CFrame.new(Camera.CFrame.Position, targetPos)

    if getgenv().AimbotMode == "legit" then
        -- Legit: micro-step per frame, random jitter, never fully snap
        -- Step size scales with distance to target direction
        local angleDiff = Camera.CFrame.LookVector:Angle(targetCF.LookVector)
        local maxStep   = math.rad(2.5) * (smooth / 100)   -- max 2.5 deg per frame at smooth=100
        local stepAlpha = math.min(angleDiff > 0 and maxStep / angleDiff or 1, smooth / 100 * 0.15)

        -- Jitter: tiny random shake every ~200ms
        legitJitterTimer = legitJitterTimer + dt
        if legitJitterTimer > 0.2 then
            legitJitter      = Vector2.new(
                (math.random()-0.5) * math.rad(0.08),
                (math.random()-0.5) * math.rad(0.08)
            )
            legitJitterTimer = 0
        end

        local lerped = Camera.CFrame:Lerp(targetCF, stepAlpha)
        Camera.CFrame = lerped * CFrame.Angles(legitJitter.Y, legitJitter.X, 0)
    else
        -- Normal: smooth lerp, snap when smoothness=100
        if smooth >= 99 then
            Camera.CFrame = targetCF
        else
            Camera.CFrame = Camera.CFrame:Lerp(targetCF, smooth / 100)
        end
    end
end)

-- ============================================================
-- SILENT AIM
--   Hook Mouse.Hit / Mouse.Target via __index metamethod
--   Fallback: works on most executors that expose hookmetamethod
-- ============================================================
local SilentAimTarget = nil

local saFOVCircle       = Drawing.new("Circle")
saFOVCircle.Color       = Color3.fromRGB(255, 255, 255)
saFOVCircle.Thickness   = 1
saFOVCircle.Filled      = false
saFOVCircle.Visible     = false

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

-- Hook: redirect Mouse.Hit / Mouse.Target and UIS:GetMouseLocation
-- Guards: hookmetamethod + newcclosure + checkcaller required
if hookmetamethod and newcclosure and checkcaller then
    local OldIndex
    OldIndex = hookmetamethod(game, "__index", newcclosure(function(self, index)
        if not checkcaller() and getgenv().SilentAimOn and SilentAimTarget then
            if self == LocalPlayer:GetMouse() then
                if index == "Hit" or index == "hit" then
                    return SilentAimTarget.CFrame
                elseif index == "Target" or index == "target" then
                    return SilentAimTarget
                elseif index == "X" or index == "x" then
                    local sp = Camera:WorldToViewportPoint(SilentAimTarget.Position)
                    return sp.X
                elseif index == "Y" or index == "y" then
                    local sp = Camera:WorldToViewportPoint(SilentAimTarget.Position)
                    return sp.Y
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
local function onPlayerCharAdded(player, character)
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
                    local orig = playerHeadData[player] and playerHeadData[player].original
                    pcall(function()
                        head.Size=orig and orig.Size or Vector3.new(2,1,1)
                        head.Transparency=orig and orig.Transparency or 0
                    end)
                    createFakeHead(player, head)
                elseif getgenv().HeadSizeType == 1 then
                    pcall(function()
                        head.Size=Vector3.new(getgenv().HeadSize,getgenv().HeadSize,getgenv().HeadSize)
                        head.Transparency=safeT(getgenv().HeadTransparency)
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
        v.CharacterAdded:Connect(function(char) onPlayerCharAdded(v, char) end)
        if v.Character then onPlayerCharAdded(v, v.Character) end
    end
end

Players.PlayerAdded:Connect(function(v)
    if v == LocalPlayer then return end
    v.CharacterAdded:Connect(function(char) onPlayerCharAdded(v, char) end)
    if v.Character then onPlayerCharAdded(v, v.Character) end
end)

Players.PlayerRemoving:Connect(function(plr)
    removeFakeHead(plr)
    playerTorsoData[plr] = nil
    playerHeadData[plr]  = nil
    clearESP(plr)
end)

-- ============================================================
-- SYNC HELPERS
-- ============================================================
-- QuickBtn declared after UI; forward declare here
local QuickGui, QuickBtn

local function syncQuickBtn(state)
    if not QuickBtn then return end
    QuickBtn.Text = state and "HEAD\nON" or "HEAD\nOFF"
    QuickBtn.BackgroundColor3 = state
        and Color3.fromRGB(0,185,85) or Color3.fromRGB(0,100,170)
end

local function setHitbox(state)
    getgenv().HeadHitboxOn = state
    syncQuickBtn(state)
    saveConfig()
    pcall(function() Rayfield.Flags.HHit:Set(state) end)
end

local function setTorsoHitbox(state)
    getgenv().TorsoHitboxOn = state
    saveConfig()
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
        for _, m in ipairs(npcCache) do
            if m and m.Parent then restoreNPCHead(m) end
        end
        syncQuickBtn(false)
    else
        resetAllTorsos()
    end
    pcall(function() Rayfield.Flags.TorsoHit:Set(state) end)
end

local function setAura(state)
    getgenv().AuraOn = state
    saveConfig()
    pcall(function() Rayfield.Flags.AOn:Set(state) end)
end

local function setAimbot(state)
    getgenv().AimbotOn = state
    saveConfig()
    -- Show mobile quick-toggle only when aimbot enabled on mobile
    if AimQuickGui then
        AimQuickGui.Enabled = state and isMobile
    end
    pcall(function() Rayfield.Flags.AimOn:Set(state) end)
end

local function setSilentAim(state)
    getgenv().SilentAimOn = state
    saveConfig()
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

TabTarget:CreateToggle({ Name="Players", CurrentValue=getgenv().TargetPlayers, Flag="TP",
    Callback=function(v) getgenv().TargetPlayers=v; saveConfig() end })

TabTarget:CreateToggle({ Name="NPC", CurrentValue=getgenv().TargetNPC, Flag="TNPC",
    Callback=function(v)
        getgenv().TargetNPC=v; saveConfig()
        if not v then
            for _, m in ipairs(npcCache) do
                if m and m.Parent then
                    restoreNPCHead(m); restoreNPCTorso(m); removeFakeHead(m)
                end
            end
            resetAllTorsos()
        end
    end })

TabTarget:CreateSection("NPC Filter")
TabTarget:CreateParagraph({ Title="Color legend",
    Content="Red = Hostile  |  Green = Friendly  |  Orange = Unknown" })

TabTarget:CreateToggle({ Name="Hostile Only", CurrentValue=getgenv().NPCHostileOnly, Flag="NPCHos",
    Callback=function(v) getgenv().NPCHostileOnly=v; saveConfig(); if v then getgenv().NPCFriendlyOnly=false end end })

TabTarget:CreateToggle({ Name="Friendly Only", CurrentValue=getgenv().NPCFriendlyOnly, Flag="NPCFri",
    Callback=function(v) getgenv().NPCFriendlyOnly=v; saveConfig(); if v then getgenv().NPCHostileOnly=false end end })

-- ---- HITBOX -------------------------------------------------
local TabHitbox = Window:CreateTab("Hitbox", 4483362458)
TabHitbox:CreateSection("Head Size Types")
TabHitbox:CreateParagraph({ Title="Head Size Types",
    Content="Type 1: Resize original head\nType 2: Fake head (keep original visible)\nTorso: Resize torso (disables head)" })

TabHitbox:CreateToggle({ Name="Type 1 - Resize Original Head", CurrentValue=(getgenv().HeadSizeType==1), Flag="HType1",
    Callback=function(v)
        if v then
            getgenv().HeadSizeType=1; getgenv().HeadHitboxOn=true
            pcall(function() Rayfield.Flags.HType2:Set(false) end)
            setTorsoHitbox(false); syncQuickBtn(true)
        elseif getgenv().HeadSizeType==1 then
            getgenv().HeadSizeType=0; getgenv().HeadHitboxOn=false; syncQuickBtn(false)
        end
        saveConfig()
    end })

TabHitbox:CreateToggle({ Name="Type 2 - Fake Head", CurrentValue=(getgenv().HeadSizeType==2), Flag="HType2",
    Callback=function(v)
        if v then
            getgenv().HeadSizeType=2; getgenv().HeadHitboxOn=true
            pcall(function() Rayfield.Flags.HType1:Set(false) end)
            setTorsoHitbox(false); syncQuickBtn(true)
        elseif getgenv().HeadSizeType==2 then
            getgenv().HeadSizeType=0; getgenv().HeadHitboxOn=false; syncQuickBtn(false)
        end
        saveConfig()
    end })

TabHitbox:CreateSection("Head Settings")
TabHitbox:CreateInput({ Name="Head Size", CurrentValue=tostring(getgenv().HeadSize), PlaceholderText="1-100",
    RemoveTextAfterFocusLost=false, Flag="HSize",
    Callback=function(v) local n=tonumber(v); if n then getgenv().HeadSize=math.clamp(n,1,100); saveConfig() end end })

TabHitbox:CreateInput({ Name="Head Transparency", CurrentValue=tostring(getgenv().HeadTransparency), PlaceholderText="0-0.99",
    RemoveTextAfterFocusLost=false, Flag="HTrans",
    Callback=function(v) local n=tonumber(v); if n then getgenv().HeadTransparency=math.clamp(n,0,0.99); saveConfig() end end })

TabHitbox:CreateToggle({ Name="Head Hitbox", CurrentValue=getgenv().HeadHitboxOn, Flag="HHit",
    Callback=function(s)
        getgenv().HeadHitboxOn=s; saveConfig()
        if s then setTorsoHitbox(false); pcall(function() Rayfield.Flags.TorsoHit:Set(false) end) end
        syncQuickBtn(s)
    end })

TabHitbox:CreateSection("Head Distance (Anti-Lag)")
TabHitbox:CreateToggle({ Name="Enable Head Distance Limit", CurrentValue=getgenv().HeadDistanceCheck, Flag="HDistCheck",
    Callback=function(v) getgenv().HeadDistanceCheck=v; saveConfig() end })
TabHitbox:CreateInput({ Name="Head Max Distance (studs)", CurrentValue=tostring(getgenv().HeadMaxDistance), PlaceholderText="50-5000",
    RemoveTextAfterFocusLost=false, Flag="HMaxDist",
    Callback=function(v) local n=tonumber(v); if n then getgenv().HeadMaxDistance=math.clamp(n,50,5000); saveConfig() end end })

TabHitbox:CreateSection("Head Filters")
TabHitbox:CreateToggle({ Name="Team Check", CurrentValue=getgenv().HeadTeamCheck, Flag="HTC",
    Callback=function(v)
        getgenv().HeadTeamCheck=v; saveConfig()
        if v and getgenv().AdvTeamCheck_Enabled then
            getgenv().AdvTeamCheck_Enabled=false
            pcall(function() Rayfield.Flags.AdvTeam:Set(false) end)
        end
    end })
TabHitbox:CreateToggle({ Name="Skip Friends", CurrentValue=getgenv().HeadFriendOnly, Flag="HFC",
    Callback=function(v) getgenv().HeadFriendOnly=v; saveConfig() end })

TabHitbox:CreateSection("Torso Hitbox")
TabHitbox:CreateParagraph({ Title="Torso Hitbox",
    Content="Resize torso GOC (UpperTorso/Torso/HRP).\nAp dung NPC toggle + Adv Team + Friend Check.\nDisables head hitbox." })
TabHitbox:CreateToggle({ Name="Enable Torso Hitbox", CurrentValue=getgenv().TorsoHitboxOn, Flag="TorsoHit",
    Callback=function(v) setTorsoHitbox(v) end })
TabHitbox:CreateInput({ Name="Torso Size", CurrentValue=tostring(getgenv().TorsoSize), PlaceholderText="1-100",
    RemoveTextAfterFocusLost=false, Flag="TSize",
    Callback=function(v) local n=tonumber(v); if n then getgenv().TorsoSize=math.clamp(n,1,100); saveConfig() end end })
TabHitbox:CreateInput({ Name="Torso Transparency", CurrentValue=tostring(getgenv().TorsoTransparency), PlaceholderText="0-0.99",
    RemoveTextAfterFocusLost=false, Flag="TTrans",
    Callback=function(v) local n=tonumber(v); if n then getgenv().TorsoTransparency=math.clamp(n,0,0.99); saveConfig() end end })

TabHitbox:CreateSection("Torso Distance (Anti-Lag)")
TabHitbox:CreateToggle({ Name="Enable Torso Distance Limit", CurrentValue=getgenv().TorsoDistanceCheck, Flag="TDistCheck",
    Callback=function(v) getgenv().TorsoDistanceCheck=v; saveConfig() end })
TabHitbox:CreateInput({ Name="Torso Max Distance (studs)", CurrentValue=tostring(getgenv().TorsoMaxDistance), PlaceholderText="50-5000",
    RemoveTextAfterFocusLost=false, Flag="TMaxDist",
    Callback=function(v) local n=tonumber(v); if n then getgenv().TorsoMaxDistance=math.clamp(n,50,5000); saveConfig() end end })

TabHitbox:CreateSection("Torso Filters")
TabHitbox:CreateToggle({ Name="Torso Team Check", CurrentValue=getgenv().TorsoTeamCheck, Flag="TTC",
    Callback=function(v) getgenv().TorsoTeamCheck=v; saveConfig() end })
TabHitbox:CreateToggle({ Name="Torso Skip Friends", CurrentValue=getgenv().TorsoFriendOnly, Flag="TFC",
    Callback=function(v) getgenv().TorsoFriendOnly=v; saveConfig() end })

TabHitbox:CreateSection("Advanced Team Check")
TabHitbox:CreateParagraph({ Title="How it works",
    Content="ON = team se BI DINH headsize | OFF = team KHONG bi dinh\nBat Advanced se tat Team Check cu" })
TabHitbox:CreateToggle({ Name="Enable Advanced Team Check", CurrentValue=getgenv().AdvTeamCheck_Enabled, Flag="AdvTeam",
    Callback=function(v)
        getgenv().AdvTeamCheck_Enabled=v; saveConfig()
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
            Callback=function(val) getgenv().AdvTeamCheck_Teams[name]=val; saveConfig() end })
    end
end)

-- ---- AIM TAB (Aimbot + Silent Aim) -------------------------
local TabAim = Window:CreateTab("Aim", 4483362458)

TabAim:CreateSection("Aimbot")
TabAim:CreateToggle({ Name="Enable Aimbot", CurrentValue=getgenv().AimbotOn, Flag="AimOn",
    Callback=function(v) setAimbot(v) end })

TabAim:CreateDropdown({ Name="Mode", Options={"normal","legit"},
    CurrentOption={getgenv().AimbotMode}, Flag="AimMode", MultipleOptions=false,
    Callback=function(v) getgenv().AimbotMode=v[1]; saveConfig() end })

TabAim:CreateDropdown({ Name="Aim Part", Options={"Head","HumanoidRootPart","UpperTorso","Torso"},
    CurrentOption={getgenv().AimbotHitPart}, Flag="AimPart", MultipleOptions=false,
    Callback=function(v) getgenv().AimbotHitPart=v[1]; saveConfig() end })

TabAim:CreateSlider({ Name="Smoothness", Range={1,100}, Increment=1, CurrentValue=getgenv().AimbotSmoothness, Flag="AimSmooth",
    Callback=function(v) getgenv().AimbotSmoothness=v; saveConfig() end })

TabAim:CreateSlider({ Name="FOV Radius", Range={10,1000}, Increment=10, CurrentValue=getgenv().AimbotFOV, Flag="AimFOV",
    Callback=function(v) getgenv().AimbotFOV=v; saveConfig() end })

TabAim:CreateToggle({ Name="Show FOV Circle", CurrentValue=getgenv().AimbotShowFOV, Flag="AimShowFOV",
    Callback=function(v) getgenv().AimbotShowFOV=v; saveConfig() end })

TabAim:CreateToggle({ Name="Wall Check (skip through walls)", CurrentValue=getgenv().AimbotWallCheck, Flag="AimWall",
    Callback=function(v) getgenv().AimbotWallCheck=v; saveConfig() end })

TabAim:CreateToggle({ Name="Aimbot Team Check", CurrentValue=getgenv().AimbotTeamCheck, Flag="AimTC",
    Callback=function(v) getgenv().AimbotTeamCheck=v; saveConfig() end })
TabAim:CreateToggle({ Name="Aimbot Skip Friends", CurrentValue=getgenv().AimbotFriendCheck, Flag="AimFC",
    Callback=function(v) getgenv().AimbotFriendCheck=v; saveConfig() end })
TabAim:CreateToggle({ Name="Aimbot Target NPC", CurrentValue=getgenv().AimbotNPC, Flag="AimNPC",
    Callback=function(v) getgenv().AimbotNPC=v; saveConfig() end })

TabAim:CreateSection("Silent Aim")
TabAim:CreateParagraph({ Title="Silent Aim", Content="Hook Mouse.Hit/Target — works on executors with hookmetamethod.\nFOV: ang sen trong tam man hinh." })

TabAim:CreateToggle({ Name="Enable Silent Aim", CurrentValue=getgenv().SilentAimOn, Flag="SAOn",
    Callback=function(v) setSilentAim(v) end })

TabAim:CreateDropdown({ Name="Silent Aim Part", Options={"Head","HumanoidRootPart","UpperTorso","Torso"},
    CurrentOption={getgenv().SilentAimHitPart}, Flag="SAPart", MultipleOptions=false,
    Callback=function(v) getgenv().SilentAimHitPart=v[1]; saveConfig() end })

TabAim:CreateSlider({ Name="Silent Aim FOV", Range={10,1000}, Increment=10, CurrentValue=getgenv().SilentAimFOV, Flag="SAFOV",
    Callback=function(v) getgenv().SilentAimFOV=v; saveConfig() end })

TabAim:CreateToggle({ Name="Show SA FOV Circle", CurrentValue=getgenv().SilentAimShowFOV, Flag="SAFOVShow",
    Callback=function(v) getgenv().SilentAimShowFOV=v; saveConfig() end })

TabAim:CreateToggle({ Name="SA Team Check", CurrentValue=getgenv().SilentAimTeamCheck, Flag="SATC",
    Callback=function(v) getgenv().SilentAimTeamCheck=v; saveConfig() end })
TabAim:CreateToggle({ Name="SA Skip Friends", CurrentValue=getgenv().SilentAimFriendCheck, Flag="SAFC",
    Callback=function(v) getgenv().SilentAimFriendCheck=v; saveConfig() end })
TabAim:CreateToggle({ Name="SA Target NPC", CurrentValue=getgenv().SilentAimNPC, Flag="SANPC",
    Callback=function(v) getgenv().SilentAimNPC=v; saveConfig() end })

-- ---- ESP ----------------------------------------------------
local TabESP = Window:CreateTab("ESP", 4483362458)
TabESP:CreateSection("Draw")
TabESP:CreateToggle({ Name="Box ESP (through walls)", CurrentValue=getgenv().ESP_Outline, Flag="EOutline",
    Callback=function(v) getgenv().ESP_Outline=v; saveConfig() end })
TabESP:CreateToggle({ Name="Tracers",      CurrentValue=getgenv().ESP_Tracer, Flag="ETrace",
    Callback=function(v) getgenv().ESP_Tracer=v; saveConfig() end })
TabESP:CreateToggle({ Name="Name + Dist",  CurrentValue=getgenv().ESP_Info,   Flag="EInfo",
    Callback=function(v) getgenv().ESP_Info=v; saveConfig() end })
TabESP:CreateToggle({ Name="Health (HP+%)",CurrentValue=getgenv().ESP_HP,     Flag="EHP",
    Callback=function(v) getgenv().ESP_HP=v; saveConfig() end })
TabESP:CreateSection("Settings")
TabESP:CreateInput({ Name="ESP Max Distance", CurrentValue=tostring(getgenv().ESP_MaxDistance), PlaceholderText="100-10000",
    RemoveTextAfterFocusLost=false, Flag="EMaxDist",
    Callback=function(v) local n=tonumber(v); if n then getgenv().ESP_MaxDistance=math.clamp(n,100,10000); saveConfig() end end })

-- ---- AURA ---------------------------------------------------
local TabAura = Window:CreateTab("Aura", 4483362458)
TabAura:CreateSection("Mode")
TabAura:CreateDropdown({ Name="Aura Mode", Options={"Aura Tool","Auto M1"},
    CurrentOption={(getgenv().AuraMode=="tool") and {"Aura Tool"} or {"Auto M1"}}, Flag="AMode", MultipleOptions=false,
    Callback=function(v) getgenv().AuraMode=(v[1]=="Aura Tool") and "tool" or "m1"; saveConfig() end })
TabAura:CreateSection("Settings")
TabAura:CreateInput({ Name="Range", CurrentValue=tostring(getgenv().AuraRange), PlaceholderText="1-50",
    RemoveTextAfterFocusLost=false, Flag="ARange",
    Callback=function(v) local n=tonumber(v); if n then getgenv().AuraRange=math.clamp(n,1,50); saveConfig() end end })
TabAura:CreateToggle({ Name="Enable Aura", CurrentValue=getgenv().AuraOn, Flag="AOn",
    Callback=function(v) setAura(v) end })
TabAura:CreateSection("Filters")
TabAura:CreateToggle({ Name="Team Check", CurrentValue=getgenv().AuraTeamCheck, Flag="ATC",
    Callback=function(v)
        getgenv().AuraTeamCheck=v; saveConfig()
        if v and getgenv().AdvAuraTeamCheck_Enabled then
            getgenv().AdvAuraTeamCheck_Enabled=false
            pcall(function() Rayfield.Flags.AdvAuraTeam:Set(false) end)
        end
    end })
TabAura:CreateToggle({ Name="Skip Friends", CurrentValue=getgenv().AuraFriendOnly, Flag="AFC",
    Callback=function(v) getgenv().AuraFriendOnly=v; saveConfig() end })

TabAura:CreateSection("Advanced Team Check (Aura)")
TabAura:CreateParagraph({ Title="How it works",
    Content="ON = team se BI DINH aura | OFF = team KHONG bi dinh" })
TabAura:CreateToggle({ Name="Enable Adv Aura Team Check", CurrentValue=getgenv().AdvAuraTeamCheck_Enabled, Flag="AdvAuraTeam",
    Callback=function(v)
        getgenv().AdvAuraTeamCheck_Enabled=v; saveConfig()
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
            Callback=function(val) getgenv().AdvAuraTeamCheck_Teams[name]=val; saveConfig() end })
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
-- QUICK TOGGLE BUTTON (Head)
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
-- AIMBOT QUICK TOGGLE (mobile only, shows when aimbot enabled)
-- ============================================================
local AimQuickGui = Instance.new("ScreenGui")
AimQuickGui.Name           = "AimQuickToggle_op1"
AimQuickGui.ResetOnSpawn   = false
AimQuickGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
AimQuickGui.Enabled        = false   -- shown only on mobile when aimbot on
AimQuickGui.Parent         = game.CoreGui

local AimQuickBtn = Instance.new("TextButton")
AimQuickBtn.Parent                 = AimQuickGui
AimQuickBtn.Size                   = UDim2.new(0,68,0,68)
AimQuickBtn.Position               = UDim2.new(1,-78,1,-164)   -- above head button
AimQuickBtn.BackgroundColor3       = Color3.fromRGB(170,60,0)
AimQuickBtn.BackgroundTransparency = 0.1
AimQuickBtn.Text                   = "AIM\nON"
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
    local newState = not getgenv().AimbotOn
    setAimbot(newState)
    AimQuickBtn.Text = newState and "AIM\nON" or "AIM\nOFF"
    AimQuickBtn.BackgroundColor3 = newState
        and Color3.fromRGB(0,185,85) or Color3.fromRGB(170,60,0)
end)

-- ============================================================
-- NOTIFY
-- ============================================================
task.delay(2, function()
    Rayfield:Notify({
        Title   = "Aholo oper1 v3",
        Content = "ESP fixed | Aimbot: dead/wall/dist/FOV/legit | SA hook | Config saved",
        Duration= 5
    })
end)
