-- ==========================================
-- GROW FRUITS TO FIGHT - V10 [SHELL COLLECTOR // VOID ROOT]
-- Alur: Rarity Tertinggi (>= 1M) -> Terdekat -> Setor Plot Base (Sequential Lock)
-- ==========================================
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local MIN_FLOOR = 1e6 -- Hanya 1M ke atas

local env = (type(getgenv) == "function" and getgenv()) or _G
if env.ShellV10_AutoCollect == nil then env.ShellV10_AutoCollect = false end
if env.ShellV10_MinValue == nil or env.ShellV10_MinValue < MIN_FLOOR then
    env.ShellV10_MinValue = MIN_FLOOR
end
if env.ShellV10_AntiAFK == nil then env.ShellV10_AntiAFK = true end
if env.ShellV10_ShellFilter == nil then env.ShellV10_ShellFilter = {} end

local currentStatus = "Idle"
local topPreviewText = "-"
local deliveredCount = 0
local liveHighCount = 0
local recentlyClaimed = {}
local activeWildTool = nil
local expectingWildUntil = 0
local wildDeliveryDeadline = 0
local manualBaseCFrame = nil

-- ==========================================
-- 1. PELACAK CANGKANG LIAR YANG SEDANG DIBAWA (ANTI-LOOP)
-- ==========================================
ProximityPromptService.PromptTriggered:Connect(function(prompt, plr)
    if plr == LocalPlayer and prompt then
        local fs = workspace:FindFirstChild("FruitsSauvages")
        if fs and prompt:IsDescendantOf(fs) then
            expectingWildUntil = os.clock() + 2.0
        end
    end
end)

local function bindCharacterTracker(char)
    if not char then return end
    char.ChildAdded:Connect(function(child)
        if child:IsA("Tool") and child.Name:lower():find("shell") then
            if os.clock() <= expectingWildUntil then
                activeWildTool = child
                wildDeliveryDeadline = os.clock() + 8
            end
        end
    end)
    char.ChildRemoved:Connect(function(child)
        if child == activeWildTool then
            activeWildTool = nil
        end
    end)
end

if LocalPlayer.Character then
    bindCharacterTracker(LocalPlayer.Character)
end
LocalPlayer.CharacterAdded:Connect(bindCharacterTracker)

-- ==========================================
-- 2. AUTO-DETECT BASE PLOT (WORKSPACE.MAP.LOBBY.PLOTS)
-- ==========================================
local function getMyPlotCFrame()
    if manualBaseCFrame then
        return manualBaseCFrame
    end

    local map = workspace:FindFirstChild("Map")
    local lobby = map and map:FindFirstChild("Lobby")
    local plots = lobby and lobby:FindFirstChild("Plots")
    local myName = LocalPlayer.Name:lower()
    local myId = tostring(LocalPlayer.UserId)

    if plots then
        for _, plot in ipairs(plots:GetChildren()) do
            local isMine = false
            if plot.Name:lower():find(myName, 1, true) then
                isMine = true
            end
            if not isMine then
                for _, v in pairs(plot:GetAttributes()) do
                    local s = tostring(v):lower()
                    if s == myName or s == myId or s:find(myName, 1, true) then
                        isMine = true
                        break
                    end
                end
            end
            if not isMine then
                for _, desc in ipairs(plot:GetDescendants()) do
                    if desc:IsA("TextLabel") and desc.Text ~= "" and desc.Text:lower():find(myName, 1, true) then
                        isMine = true
                        break
                    end
                    for _, v in pairs(desc:GetAttributes()) do
                        local s = tostring(v):lower()
                        if s == myName or s == myId then
                            isMine = true
                            break
                        end
                    end
                    if isMine then break end
                end
            end

            if isMine and plot:IsA("Model") then
                local cf, size = plot:GetBoundingBox()
                local floorY = cf.Position.Y - (size.Y * 0.5) + 3.5
                return CFrame.new(cf.Position.X, floorY, cf.Position.Z)
            end
        end
    end

    return nil
end

-- ==========================================
-- 3. PARSER & FORMATTER NILAI ANGKA (ANTI-TIMER FALSE MATCH)
-- ==========================================
local SUFFIX_MULT = {
    k = 1e3,
    m = 1e6,
    b = 1e9,
    t = 1e12,
    qa = 1e15,
    qi = 1e18,
}

local function parseNumericValue(raw)
    if type(raw) == "number" then return raw end
    if type(raw) ~= "string" then return 0 end

    local cleaned = raw:gsub(",", ""):gsub("%s+", ""):lower()
    -- Abaikan format timer despawn (contoh: "45s", "01:20")
    if cleaned:find(":") or cleaned:match("^%d+s$") then
        return 0
    end

    local bestParsed = 0
    for numStr, suffix in cleaned:gmatch("([%d%.]+)([kmbtq]?[ai]?)") do
        local num = tonumber(numStr)
        if num then
            local val = num
            if suffix ~= "" and SUFFIX_MULT[suffix] then
                val = num * SUFFIX_MULT[suffix]
            end
            if val > bestParsed then
                bestParsed = val
            end
        end
    end
    return bestParsed
end

local function trimZeros(str)
    return (str:gsub("%.0+$", ""):gsub("(%.%d*[1-9])0+$", "%1"))
end

local function formatShortValue(num)
    if not num or num <= 0 then return "?" end
    if num >= 1e15 then return trimZeros(string.format("%.2f", num / 1e15)) .. "Qa" end
    if num >= 1e12 then return trimZeros(string.format("%.2f", num / 1e12)) .. "T" end
    if num >= 1e9  then return trimZeros(string.format("%.2f", num / 1e9)) .. "B" end
    if num >= 1e6  then return trimZeros(string.format("%.2f", num / 1e6)) .. "M" end
    if num >= 1e3  then return trimZeros(string.format("%.2f", num / 1e3)) .. "K" end
    return tostring(math.floor(num))
end

-- ==========================================
-- 4. KATALOG REAL-TIME KHUSUS 1M+ (TERBESAR DI ATAS)
-- ==========================================
local ShellCatalog = {}
local CatalogByName = {}
local onCatalogUpdated = nil

local function registerShellEntry(name, numericVal, rarityStr, triggerUI)
    if type(name) ~= "string" or name == "" then return end
    if (numericVal or 0) < MIN_FLOOR then return end

    local cleanName = name:gsub("%s+[Ss]hell$", "")
    local existing = CatalogByName[cleanName]
    if existing then
        local changed = false
        if numericVal > existing.value then
            existing.value = numericVal
            existing.valText = formatShortValue(numericVal)
            changed = true
        end
        if rarityStr and rarityStr ~= "" and existing.rarity ~= tostring(rarityStr) then
            existing.rarity = tostring(rarityStr)
            changed = true
        end
        if changed then
            table.sort(ShellCatalog, function(a, b)
                if a.value ~= b.value then return a.value > b.value end
                return a.name < b.name
            end)
            if triggerUI and onCatalogUpdated then
                task.spawn(onCatalogUpdated)
            end
        end
        return
    end

    local entry = {
        name = cleanName,
        value = numericVal,
        valText = formatShortValue(numericVal),
        rarity = tostring(rarityStr or "")
    }
    CatalogByName[cleanName] = entry
    table.insert(ShellCatalog, entry)

    if env.ShellV10_ShellFilter[cleanName] == nil then
        env.ShellV10_ShellFilter[cleanName] = (numericVal >= (tonumber(env.ShellV10_MinValue) or MIN_FLOOR))
    end

    table.sort(ShellCatalog, function(a, b)
        if a.value ~= b.value then
            return a.value > b.value
        end
        return a.name < b.name
    end)

    if triggerUI and onCatalogUpdated then
        task.spawn(onCatalogUpdated)
    end
end

registerShellEntry("Blaze", 1e6, "", false)

local function loadDatabaseFromFruitConfig()
    local fsFolder = ReplicatedStorage:FindFirstChild("FruitSystem")
    local fcMod = fsFolder and fsFolder:FindFirstChild("FruitConfig")
    if not (fcMod and fcMod:IsA("ModuleScript")) then return end

    local ok, data = pcall(require, fcMod)
    if not (ok and type(data) == "table") then return end

    local function scanTable(tbl, depth)
        if depth > 3 then return end
        for k, v in pairs(tbl) do
            if type(v) == "table" then
                local itemName = (type(v.Nom) == "string" and v.Nom)
                    or (type(v.Name) == "string" and v.Name)
                    or (type(k) == "string" and k)
                    or nil
                local rawRar = v.Rarete or v.Rarity or v.Tier or v.Classe

                local maxFieldVal = 0
                for _, fv in pairs(v) do
                    local parsed = parseNumericValue(fv)
                    if parsed > maxFieldVal then
                        maxFieldVal = parsed
                    end
                end

                if itemName and maxFieldVal >= MIN_FLOOR then
                    registerShellEntry(itemName, maxFieldVal, rawRar, false)
                else
                    scanTable(v, depth + 1)
                end
            end
        end
    end

    scanTable(data, 1)
end

loadDatabaseFromFruitConfig()

-- Ambil nilai TERBESAR dari semua TextLabel, Attribute, & Catalog pada cangkang
local function extractLiveShellValue(shellObj)
    local cleanName = shellObj.Name:gsub("%s+[Ss]hell$", "")
    local cat = CatalogByName[cleanName]
    local maxVal = (cat and cat.value) or 0

    for _, d in ipairs(shellObj:GetDescendants()) do
        if d:IsA("TextLabel") and d.Text ~= "" then
            local parsed = parseNumericValue(d.Text)
            if parsed > maxVal then
                maxVal = parsed
            end
        end
    end

    for _, v in pairs(shellObj:GetAttributes()) do
        local parsed = parseNumericValue(v)
        if parsed > maxVal then
            maxVal = parsed
        end
    end

    local anchor = shellObj:FindFirstChild("Ancre")
    if anchor then
        for _, v in pairs(anchor:GetAttributes()) do
            local parsed = parseNumericValue(v)
            if parsed > maxVal then
                maxVal = parsed
            end
        end
    end

    return maxVal, formatShortValue(maxVal)
end

-- ==========================================
-- 5. TARGETING: RARITY TERTINGGI -> JARAK TERDEKAT
-- ==========================================
local function getShellAnchorAndPrompt(shellObj)
    if not (shellObj and shellObj.Parent) then return nil, nil end
    local anchor = shellObj:FindFirstChild("Ancre")
    local prompt = (anchor and (anchor:FindFirstChild("Ramasser") or anchor:FindFirstChildWhichIsA("ProximityPrompt")))
        or shellObj:FindFirstChildWhichIsA("ProximityPrompt", true)

    if not anchor then
        if shellObj:IsA("BasePart") then
            anchor = shellObj
        elseif shellObj:IsA("Model") then
            anchor = shellObj.PrimaryPart or shellObj:FindFirstChildWhichIsA("BasePart", true)
        end
    end

    if anchor and anchor:IsA("BasePart") then
        return anchor, prompt
    end
    return nil, nil
end

local function findBestTarget()
    local fs = workspace:FindFirstChild("FruitsSauvages")
    if not fs then
        liveHighCount = 0
        topPreviewText = "-"
        return nil
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return nil end

    local now = os.clock()
    for obj, expireAt in pairs(recentlyClaimed) do
        if now >= expireAt or not obj.Parent then
            recentlyClaimed[obj] = nil
        end
    end

    local minReq = math.max(MIN_FLOOR, tonumber(env.ShellV10_MinValue) or MIN_FLOOR)
    local count1M = 0
    local bestShell, bestAnchor, bestPrompt = nil, nil, nil
    local bestVal = -1
    local bestDist = math.huge
    local bestName = ""
    local bestValStr = ""

    for _, shell in ipairs(fs:GetChildren()) do
        local anchor, prompt = getShellAnchorAndPrompt(shell)
        if anchor and prompt and prompt.Enabled then
            local cleanName = shell.Name:gsub("%s+[Ss]hell$", "")
            local numVal, valStr = extractLiveShellValue(shell)

            if numVal >= MIN_FLOOR then
                count1M += 1
                registerShellEntry(cleanName, numVal, "", true)
            end

            if not recentlyClaimed[shell] and numVal >= minReq then
                local nameAllowed = (env.ShellV10_ShellFilter[cleanName] ~= false)
                if nameAllowed then
                    local dist = (anchor.Position - root.Position).Magnitude
                    -- ATURAN UTAMA:
                    -- 1. Rarity/nilai lebih tinggi selalu menang (numVal > bestVal)
                    -- 2. Jika rarity/nilai sama persis (numVal == bestVal), pilih yang terdekat (dist < bestDist)
                    if (numVal > bestVal) or (numVal == bestVal and dist < bestDist) then
                        bestVal = numVal
                        bestDist = dist
                        bestShell = shell
                        bestAnchor = anchor
                        bestPrompt = prompt
                        bestName = cleanName
                        bestValStr = valStr
                    end
                end
            end
        end
    end

    liveHighCount = count1M

    if bestShell and bestAnchor and bestPrompt then
        local label = string.format("%s (%s | %dm)", bestName, bestValStr, math.floor(bestDist))
        topPreviewText = string.format("%s (%s)", bestName, bestValStr)
        return {
            shell = bestShell,
            anchor = bestAnchor,
            prompt = bestPrompt,
            label = label
        }
    end

    topPreviewText = "-"
    return nil
end

-- ==========================================
-- 6. EKSEKUSI SIKLUS TUNGGAL (SEQUENTIAL LOCK)
-- ==========================================
local function triggerRamasser(prompt)
    if not (prompt and prompt.Parent and prompt.Enabled) then return end
    if type(fireproximityprompt) == "function" then
        pcall(fireproximityprompt, prompt)
    else
        pcall(function()
            prompt:InputHoldBegin()
            task.wait((prompt.HoldDuration or 0) + 0.05)
            prompt:InputHoldEnd()
        end)
    end
end

local function executePickup(target)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not (root and target and target.anchor and target.anchor.Parent) then return false end

    local preTools = {}
    for _, child in ipairs(char:GetChildren()) do
        if child:IsA("Tool") then
            preTools[child] = true
        end
    end

    local capturedTool = nil
    local addConn = char.ChildAdded:Connect(function(child)
        if child:IsA("Tool") and not preTools[child] and child.Name:lower():find("shell") then
            capturedTool = child
        end
    end)

    root.CFrame = CFrame.new(target.anchor.Position + Vector3.new(0, 2.2, 0))
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    task.wait(0.12)

    expectingWildUntil = os.clock() + 2.0
    triggerRamasser(target.prompt)
    recentlyClaimed[target.shell] = os.clock() + 3

    local waitUntil = os.clock() + 0.5
    while os.clock() < waitUntil and not capturedTool do
        task.wait(0.03)
    end
    addConn:Disconnect()

    if capturedTool and capturedTool.Parent == char then
        activeWildTool = capturedTool
        wildDeliveryDeadline = os.clock() + 8
        return true
    end

    return false
end

local function executeDeliverToBase()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return false end

    if not (activeWildTool and activeWildTool.Parent == char) or os.clock() > wildDeliveryDeadline then
        activeWildTool = nil
        return true
    end

    local baseCF = getMyPlotCFrame()
    if not baseCF then
        currentStatus = "Plot Base tidak ditemukan!"
        task.wait(0.4)
        return false
    end

    local jitterX = math.random(-20, 20) / 10
    local jitterZ = math.random(-20, 20) / 10
    root.CFrame = baseCF * CFrame.new(jitterX, 0, jitterZ)
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    task.wait(0.16)

    if not (activeWildTool and activeWildTool.Parent == char) then
        activeWildTool = nil
        deliveredCount += 1
        return true
    end

    return false
end

-- Single Sequential Worker (tidak pernah menumpuk proses)
local isWorkerBusy = false
task.spawn(function()
    while task.wait(0.18) do
        if isWorkerBusy then continue end
        isWorkerBusy = true

        local ok, err = pcall(function()
            local topTarget = findBestTarget()

            if not env.ShellV10_AutoCollect then
                currentStatus = "Idle"
                return
            end

            local char = LocalPlayer.Character
            if not (char and char:FindFirstChild("HumanoidRootPart")) then
                return
            end

            -- 1. Jika sedang membawa cangkang liar, selesaikan pengantaran ke Base dulu!
            if activeWildTool then
                if activeWildTool.Parent == char and os.clock() <= wildDeliveryDeadline then
                    currentStatus = "Setor Base: " .. activeWildTool.Name
                    local done = executeDeliverToBase()
                    if done then
                        currentStatus = "Tersimpan di Base!"
                    end
                    return
                else
                    activeWildTool = nil
                end
            end

            -- 2. Cari rarity tertinggi -> terdekat, lalu ambil
            if topTarget then
                currentStatus = "Ambil: " .. topTarget.label
                executePickup(topTarget)
            else
                local minReq = math.max(MIN_FLOOR, tonumber(env.ShellV10_MinValue) or MIN_FLOOR)
                currentStatus = "Menunggu >= " .. formatShortValue(minReq)
            end
        end)

        if not ok then
            warn("[ShellCollectorV10]", err)
        end
        isWorkerBusy = false
    end
end)

-- ==========================================
-- 7. ANTI-AFK
-- ==========================================
if not env._GFFShellV10AntiAFK then
    env._GFFShellV10AntiAFK = true
    LocalPlayer.Idled:Connect(function()
        if not env.ShellV10_AntiAFK then return end
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end)
end

-- ==========================================
-- 8. MONOCHROME UI: VOID // ROOT (V10)
-- ==========================================
local Theme = {
    Bg = Color3.fromRGB(14, 14, 16),
    HeaderBg = Color3.fromRGB(22, 22, 25),
    RowBg = Color3.fromRGB(22, 22, 25),
    Border = Color3.fromRGB(52, 52, 58),
    ActiveBorder = Color3.fromRGB(195, 195, 202),
    Text = Color3.fromRGB(242, 242, 244),
    Muted = Color3.fromRGB(154, 154, 163),
    Accent = Color3.fromRGB(235, 235, 239),
    AccentContrast = Color3.fromRGB(15, 15, 18),
    TrackOff = Color3.fromRGB(40, 40, 45),
    KnobOff = Color3.fromRGB(140, 140, 145),
    ButtonBg = Color3.fromRGB(32, 32, 36),
}

local function addCorner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = parent
    return c
end

local function addStroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness or 1
    s.Parent = parent
    return s
end

local function bindTap(btn, callback)
    local lastFire = 0
    local function fire()
        local now = os.clock()
        if now - lastFire < 0.15 then return end
        lastFire = now
        callback()
    end
    btn.Activated:Connect(fire)
    btn.MouseButton1Click:Connect(fire)
end

local targetParent = (gethui and gethui()) or CoreGui
for _, name in ipairs({"GFFShellV10UI", "GFFShellV9UI", "GFFShellV8UI", "GFFShellV7UI", "GFFShellV6UI", "GFFShellV5UI", "GFFShellV4UI", "GFFShellV3UI", "GFFShellUI"}) do
    local old = targetParent:FindFirstChild(name)
    if old then old:Destroy() end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "GFFShellV10UI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = targetParent

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.fromOffset(278, 415)
MainFrame.Position = UDim2.fromOffset(24, 54)
MainFrame.BackgroundColor3 = Theme.Bg
MainFrame.BackgroundTransparency = 0.04
MainFrame.BorderSizePixel = 0
MainFrame.ClipsDescendants = true
MainFrame.Active = true
MainFrame.Parent = ScreenGui
addCorner(MainFrame, 10)
addStroke(MainFrame, Theme.Border, 1.2)

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 46)
Header.BackgroundColor3 = Theme.HeaderBg
Header.BorderSizePixel = 0
Header.Active = true
Header.Parent = MainFrame
addCorner(Header, 10)

local HeaderCover = Instance.new("Frame")
HeaderCover.Size = UDim2.new(1, 0, 0, 10)
HeaderCover.Position = UDim2.new(0, 0, 1, -10)
HeaderCover.BackgroundColor3 = Theme.HeaderBg
HeaderCover.BorderSizePixel = 0
HeaderCover.Parent = Header

local HeaderGlyph = Instance.new("TextLabel")
HeaderGlyph.Size = UDim2.fromOffset(22, 22)
HeaderGlyph.Position = UDim2.fromOffset(10, 12)
HeaderGlyph.BackgroundTransparency = 1
HeaderGlyph.Font = Enum.Font.Code
HeaderGlyph.Text = "⋈"
HeaderGlyph.TextColor3 = Theme.Text
HeaderGlyph.TextSize = 18
HeaderGlyph.Parent = Header

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Size = UDim2.new(1, -96, 0, 18)
TitleLabel.Position = UDim2.fromOffset(36, 7)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.Text = "Shell Collector V10"
TitleLabel.TextColor3 = Theme.Text
TitleLabel.TextSize = 13
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = Header

local SubtitleLabel = Instance.new("TextLabel")
SubtitleLabel.Size = UDim2.new(1, -96, 0, 14)
SubtitleLabel.Position = UDim2.fromOffset(36, 25)
SubtitleLabel.BackgroundTransparency = 1
SubtitleLabel.Font = Enum.Font.Code
SubtitleLabel.Text = "VOID // ROOT • Idle"
SubtitleLabel.TextColor3 = Theme.Muted
SubtitleLabel.TextSize = 10
SubtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
SubtitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
SubtitleLabel.Parent = Header

local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.fromOffset(24, 24)
MinBtn.Position = UDim2.new(1, -56, 0.5, -12)
MinBtn.BackgroundColor3 = Theme.ButtonBg
MinBtn.Font = Enum.Font.Code
MinBtn.Text = "-"
MinBtn.TextColor3 = Theme.Text
MinBtn.TextSize = 14
MinBtn.AutoButtonColor = false
MinBtn.Parent = Header
addCorner(MinBtn, 6)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.fromOffset(24, 24)
CloseBtn.Position = UDim2.new(1, -28, 0.5, -12)
CloseBtn.BackgroundColor3 = Theme.ButtonBg
CloseBtn.Font = Enum.Font.Code
CloseBtn.Text = "X"
CloseBtn.TextColor3 = Theme.Text
CloseBtn.TextSize = 11
CloseBtn.AutoButtonColor = false
CloseBtn.Parent = Header
addCorner(CloseBtn, 6)

local Content = Instance.new("ScrollingFrame")
Content.Size = UDim2.new(1, -14, 1, -56)
Content.Position = UDim2.fromOffset(7, 50)
Content.BackgroundTransparency = 1
Content.BorderSizePixel = 0
Content.ScrollBarThickness = 2
Content.ScrollBarImageColor3 = Theme.Border
Content.CanvasSize = UDim2.new(0, 0, 0, 0)
Content.AutomaticCanvasSize = Enum.AutomaticSize.Y
Content.Parent = MainFrame

local ContentPad = Instance.new("UIPadding")
ContentPad.PaddingLeft = UDim.new(0, 3)
ContentPad.PaddingRight = UDim.new(0, 5)
ContentPad.PaddingBottom = UDim.new(0, 6)
ContentPad.Parent = Content

local ListLayout = Instance.new("UIListLayout")
ListLayout.Padding = UDim.new(0, 5)
ListLayout.SortOrder = Enum.SortOrder.LayoutOrder
ListLayout.Parent = Content

-- Emblem Card: Death's-Head Hawkmoth ASCII (VOID // ROOT)
local EmblemCard = Instance.new("Frame")
EmblemCard.Size = UDim2.new(1, 0, 0, 102)
EmblemCard.BackgroundColor3 = Color3.fromRGB(18, 18, 21)
EmblemCard.BorderSizePixel = 0
EmblemCard.LayoutOrder = 0
EmblemCard.Parent = Content
addCorner(EmblemCard, 7)
addStroke(EmblemCard, Theme.Border, 1)

local AsciiLogo = Instance.new("TextLabel")
AsciiLogo.Size = UDim2.new(1, -8, 0, 84)
AsciiLogo.Position = UDim2.fromOffset(4, 2)
AsciiLogo.BackgroundTransparency = 1
AsciiLogo.Font = Enum.Font.Code
AsciiLogo.TextSize = 5
AsciiLogo.LineHeight = 0.92
AsciiLogo.TextColor3 = Theme.Text
AsciiLogo.Text = table.concat({
    "\\               /",
    ";;;;      \\           /      ;;;;",
    "`VOID888bo.   :       :   .od8880x01'",
    "888NULL88b.  :       :  .d88ROOT888",
    "88888' `Y8b. `       ' .d8Y' `88888",
    "j8888! .db. Yb. '   ' .dY .db. !8888k",
    "`888  Y88Y  `b  ( )  d'  Y88Y  888'",
    "888b  \"\"     ','     \"\"  d888",
    "j8SHELL888\"'     ':'     '\"888SHELL8k",
    "'Y'   .8'     d' 'b     '8.   'Y'",
    "!   .8' db   d'; ;`b   db '8.   !",
    "d88  ``  8 ; ; 8  ``  88b",
    "d888b .d8  ','  8b. d888b",
    ":888VOID888Y' 'Y888NULL888:",
    "'! ROOT888'     `8880x01 !'",
    "'8Y `Y         Y' Y8'"
}, "\n")
AsciiLogo.Parent = EmblemCard

local BrandTitle = Instance.new("TextLabel")
BrandTitle.Size = UDim2.new(1, 0, 0, 14)
BrandTitle.Position = UDim2.new(0, 0, 1, -15)
BrandTitle.BackgroundTransparency = 1
BrandTitle.Font = Enum.Font.Code
BrandTitle.Text = "V O I D  / /  R O O T"
BrandTitle.TextColor3 = Theme.Muted
BrandTitle.TextSize = 9
BrandTitle.Parent = EmblemCard

-- Stats Bar
local StatsRow = Instance.new("Frame")
StatsRow.Size = UDim2.new(1, 0, 0, 28)
StatsRow.BackgroundColor3 = Theme.RowBg
StatsRow.BorderSizePixel = 0
StatsRow.LayoutOrder = 1
StatsRow.Parent = Content
addCorner(StatsRow, 7)
addStroke(StatsRow, Theme.Border, 1)

local StatsText = Instance.new("TextLabel")
StatsText.Size = UDim2.new(1, -20, 1, 0)
StatsText.Position = UDim2.fromOffset(10, 0)
StatsText.BackgroundTransparency = 1
StatsText.Font = Enum.Font.Code
StatsText.Text = "Setor: 0 | Top: -"
StatsText.TextColor3 = Theme.Text
StatsText.TextSize = 10
StatsText.TextXAlignment = Enum.TextXAlignment.Left
StatsText.TextTruncate = Enum.TextTruncate.AtEnd
StatsText.Parent = StatsRow

local function createToggle(parentContainer, labelText, subText, getStateFn, setStateFn, order)
    local Row = Instance.new("TextButton")
    Row.Size = UDim2.new(1, 0, 0, 38)
    Row.BackgroundColor3 = Theme.RowBg
    Row.AutoButtonColor = false
    Row.Text = ""
    Row.LayoutOrder = order
    Row.Parent = parentContainer
    addCorner(Row, 7)
    local RowStroke = addStroke(Row, Theme.Border, 1)

    local Label = Instance.new("TextLabel")
    Label.Size = UDim2.new(1, -64, 0, 16)
    Label.Position = UDim2.fromOffset(11, 4)
    Label.BackgroundTransparency = 1
    Label.Font = Enum.Font.GothamSemibold
    Label.Text = labelText
    Label.TextColor3 = Theme.Text
    Label.TextSize = 12
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.TextTruncate = Enum.TextTruncate.AtEnd
    Label.Parent = Row

    local Sub = Instance.new("TextLabel")
    Sub.Size = UDim2.new(1, -64, 0, 13)
    Sub.Position = UDim2.fromOffset(11, 20)
    Sub.BackgroundTransparency = 1
    Sub.Font = Enum.Font.Code
    Sub.Text = subText
    Sub.TextColor3 = Theme.Muted
    Sub.TextSize = 9
    Sub.TextXAlignment = Enum.TextXAlignment.Left
    Sub.TextTruncate = Enum.TextTruncate.AtEnd
    Sub.Parent = Row

    local Track = Instance.new("Frame")
    Track.Size = UDim2.fromOffset(38, 20)
    Track.Position = UDim2.new(1, -48, 0.5, -10)
    Track.BackgroundColor3 = Theme.TrackOff
    Track.BorderSizePixel = 0
    Track.Parent = Row
    addCorner(Track, 999)

    local Knob = Instance.new("Frame")
    Knob.Size = UDim2.fromOffset(14, 14)
    Knob.Position = UDim2.fromOffset(3, 3)
    Knob.BackgroundColor3 = Theme.KnobOff
    Knob.BorderSizePixel = 0
    Knob.Parent = Track
    addCorner(Knob, 999)

    local function updateVisual(state)
        local ti = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        TweenService:Create(Track, ti, {BackgroundColor3 = state and Theme.Accent or Theme.TrackOff}):Play()
        TweenService:Create(Knob, ti, {
            Position = state and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3),
            BackgroundColor3 = state and Theme.AccentContrast or Theme.KnobOff
        }):Play()
        TweenService:Create(RowStroke, ti, {Color = state and Theme.ActiveBorder or Theme.Border}):Play()
    end

    updateVisual(getStateFn())

    bindTap(Row, function()
        local nextVal = not getStateFn()
        setStateFn(nextVal)
        updateVisual(nextVal)
    end)

    return updateVisual
end

createToggle(
    Content,
    "Auto Collect 1M+ (Highest -> Nearest)",
    "Rarity tertinggi -> terdekat -> setor Base",
    function() return env.ShellV10_AutoCollect end,
    function(v) env.ShellV10_AutoCollect = v end,
    10
)

local BaseOverrideBtn = Instance.new("TextButton")
BaseOverrideBtn.Size = UDim2.new(1, 0, 0, 26)
BaseOverrideBtn.BackgroundColor3 = Theme.ButtonBg
BaseOverrideBtn.Font = Enum.Font.Code
BaseOverrideBtn.Text = "BASE: AUTO-PLOT (KLIK UNTUK OVERRIDE)"
BaseOverrideBtn.TextColor3 = Theme.Text
BaseOverrideBtn.TextSize = 9
BaseOverrideBtn.AutoButtonColor = false
BaseOverrideBtn.LayoutOrder = 12
BaseOverrideBtn.Parent = Content
addCorner(BaseOverrideBtn, 6)
addStroke(BaseOverrideBtn, Theme.Border, 1)

bindTap(BaseOverrideBtn, function()
    if manualBaseCFrame then
        manualBaseCFrame = nil
        BaseOverrideBtn.Text = "BASE: AUTO-PLOT (KLIK UNTUK OVERRIDE)"
    else
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if root then
            manualBaseCFrame = root.CFrame
            BaseOverrideBtn.Text = "BASE: MANUAL LOCKED (KLIK = AUTO)"
        end
    end
end)

-- Kontrol Batas Nilai Minimum (1M+)
local MIN_PRESETS = {
    { label = "1M+",   val = 1e6 },
    { label = "10M+",  val = 1e7 },
    { label = "100M+", val = 1e8 },
    { label = "1B+",   val = 1e9 },
}

local MinCard = Instance.new("Frame")
MinCard.Size = UDim2.new(1, 0, 0, 46)
MinCard.BackgroundColor3 = Theme.RowBg
MinCard.BorderSizePixel = 0
MinCard.LayoutOrder = 15
MinCard.Parent = Content
addCorner(MinCard, 7)
addStroke(MinCard, Theme.Border, 1)

local MinTitle = Instance.new("TextLabel")
MinTitle.Size = UDim2.new(1, -16, 0, 18)
MinTitle.Position = UDim2.fromOffset(8, 3)
MinTitle.BackgroundTransparency = 1
MinTitle.Font = Enum.Font.Code
MinTitle.Text = "MIN NILAI CANGKANG: 1M+"
MinTitle.TextColor3 = Theme.Text
MinTitle.TextSize = 10
MinTitle.TextXAlignment = Enum.TextXAlignment.Left
MinTitle.Parent = MinCard

local presetBtns = {}
local shellToggleUpdaters = {}

local function refreshMinDisplay()
    local cur = math.max(MIN_FLOOR, tonumber(env.ShellV10_MinValue) or MIN_FLOOR)
    MinTitle.Text = "MIN NILAI CANGKANG: " .. formatShortValue(cur) .. "+"
    for _, item in ipairs(presetBtns) do
        local isSel = (item.val == cur)
        item.btn.BackgroundColor3 = isSel and Theme.Accent or Theme.ButtonBg
        item.btn.TextColor3 = isSel and Theme.AccentContrast or Theme.Text
    end
end

for idx, p in ipairs(MIN_PRESETS) do
    local col = idx - 1
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0.25, -5, 0, 18)
    b.Position = UDim2.new(col * 0.25, 4, 0, 23)
    b.BackgroundColor3 = Theme.ButtonBg
    b.Font = Enum.Font.Code
    b.Text = p.label
    b.TextColor3 = Theme.Text
    b.TextSize = 9
    b.AutoButtonColor = false
    b.Parent = MinCard
    addCorner(b, 4)

    table.insert(presetBtns, { btn = b, val = p.val })
    bindTap(b, function()
        env.ShellV10_MinValue = p.val
        refreshMinDisplay()
        for _, entry in ipairs(ShellCatalog) do
            local match = (entry.value >= p.val)
            env.ShellV10_ShellFilter[entry.name] = match
            if shellToggleUpdaters[entry.name] then
                shellToggleUpdaters[entry.name](match)
            end
        end
    end)
end
refreshMinDisplay()

-- Daftar Checklist Nama Cangkang (>= 1M)
local SectionHeader = Instance.new("TextLabel")
SectionHeader.Size = UDim2.new(1, 0, 0, 18)
SectionHeader.BackgroundTransparency = 1
SectionHeader.Font = Enum.Font.Code
SectionHeader.Text = "  KATALOG 1M+ (TERBESAR -> TERKECIL)"
SectionHeader.TextColor3 = Theme.Muted
SectionHeader.TextSize = 9
SectionHeader.TextXAlignment = Enum.TextXAlignment.Left
SectionHeader.LayoutOrder = 20
SectionHeader.Parent = Content

local BulkBar = Instance.new("Frame")
BulkBar.Size = UDim2.new(1, 0, 0, 25)
BulkBar.BackgroundTransparency = 1
BulkBar.LayoutOrder = 21
BulkBar.Parent = Content

local SelectAllBtn = Instance.new("TextButton")
SelectAllBtn.Size = UDim2.new(0.5, -3, 1, 0)
SelectAllBtn.Position = UDim2.new(0, 1, 0, 0)
SelectAllBtn.BackgroundColor3 = Theme.ButtonBg
SelectAllBtn.Font = Enum.Font.Code
SelectAllBtn.Text = "CENTANG SEMUA 1M+"
SelectAllBtn.TextColor3 = Theme.Text
SelectAllBtn.TextSize = 9
SelectAllBtn.AutoButtonColor = false
SelectAllBtn.Parent = BulkBar
addCorner(SelectAllBtn, 5)
addStroke(SelectAllBtn, Theme.Border, 1)

local UnselectAllBtn = Instance.new("TextButton")
UnselectAllBtn.Size = UDim2.new(0.5, -3, 1, 0)
UnselectAllBtn.Position = UDim2.new(0.5, 2, 0, 0)
UnselectAllBtn.BackgroundColor3 = Theme.ButtonBg
UnselectAllBtn.Font = Enum.Font.Code
UnselectAllBtn.Text = "MATIKAN SEMUA"
UnselectAllBtn.TextColor3 = Theme.Text
UnselectAllBtn.TextSize = 9
UnselectAllBtn.AutoButtonColor = false
UnselectAllBtn.Parent = BulkBar
addCorner(UnselectAllBtn, 5)
addStroke(UnselectAllBtn, Theme.Border, 1)

local CatalogContainer = Instance.new("Frame")
CatalogContainer.Size = UDim2.new(1, 0, 0, 0)
CatalogContainer.AutomaticSize = Enum.AutomaticSize.Y
CatalogContainer.BackgroundTransparency = 1
CatalogContainer.LayoutOrder = 22
CatalogContainer.Parent = Content

local CatalogLayout = Instance.new("UIListLayout")
CatalogLayout.Padding = UDim.new(0, 5)
CatalogLayout.SortOrder = Enum.SortOrder.LayoutOrder
CatalogLayout.Parent = CatalogContainer

local function rebuildCatalogUI()
    for _, child in ipairs(CatalogContainer:GetChildren()) do
        if child:IsA("GuiObject") then
            child:Destroy()
        end
    end
    table.clear(shellToggleUpdaters)

    for idx, entry in ipairs(ShellCatalog) do
        local subStr = "Nilai: " .. entry.valText
        if entry.rarity ~= "" then
            subStr = subStr .. " • " .. entry.rarity
        end

        local updater = createToggle(
            CatalogContainer,
            entry.name,
            subStr,
            function() return env.ShellV10_ShellFilter[entry.name] ~= false end,
            function(v)
                env.ShellV10_ShellFilter[entry.name] = v
                if v and entry.value >= MIN_FLOOR and (tonumber(env.ShellV10_MinValue) or MIN_FLOOR) > entry.value then
                    env.ShellV10_MinValue = MIN_FLOOR
                    refreshMinDisplay()
                end
            end,
            idx
        )
        shellToggleUpdaters[entry.name] = updater
    end
end

bindTap(SelectAllBtn, function()
    env.ShellV10_MinValue = MIN_FLOOR
    refreshMinDisplay()
    for _, entry in ipairs(ShellCatalog) do
        env.ShellV10_ShellFilter[entry.name] = true
        if shellToggleUpdaters[entry.name] then
            shellToggleUpdaters[entry.name](true)
        end
    end
end)

bindTap(UnselectAllBtn, function()
    for _, entry in ipairs(ShellCatalog) do
        env.ShellV10_ShellFilter[entry.name] = false
        if shellToggleUpdaters[entry.name] then
            shellToggleUpdaters[entry.name](false)
        end
    end
end)

onCatalogUpdated = rebuildCatalogUI
rebuildCatalogUI()

createToggle(
    Content,
    "Anti AFK",
    "Cegah kick 20 menit",
    function() return env.ShellV10_AntiAFK end,
    function(v) env.ShellV10_AntiAFK = v end,
    50
)

-- Free-Drag 360° untuk Mouse & Touch
local function makeDraggable(dragHandle, targetFrame)
    local dragging = false
    local activeInput = nil
    local dragStart = Vector2.zero
    local startOffset = Vector2.zero

    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            activeInput = input
            dragStart = Vector2.new(input.Position.X, input.Position.Y)
            startOffset = Vector2.new(targetFrame.Position.X.Offset, targetFrame.Position.Y.Offset)
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input == activeInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
            local cam = workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            local sz = targetFrame.AbsoluteSize
            targetFrame.Position = UDim2.fromOffset(
                math.clamp(startOffset.X + delta.X, -(sz.X - 60), vp.X - 60),
                math.clamp(startOffset.Y + delta.Y, 0, math.max(40, vp.Y - 46))
            )
        end
    end)

    UserInputService.InputEnded:Connect(function(input)
        if input == activeInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
            activeInput = nil
        end
    end)
end

makeDraggable(Header, MainFrame)
makeDraggable(EmblemCard, MainFrame)

local FloatingChip = Instance.new("TextButton")
FloatingChip.Size = UDim2.fromOffset(44, 44)
FloatingChip.Position = UDim2.fromOffset(16, 120)
FloatingChip.BackgroundColor3 = Theme.HeaderBg
FloatingChip.Font = Enum.Font.Code
FloatingChip.Text = "⋈"
FloatingChip.TextColor3 = Theme.Accent
FloatingChip.TextSize = 18
FloatingChip.Visible = false
FloatingChip.AutoButtonColor = false
FloatingChip.Parent = ScreenGui
addCorner(FloatingChip, 10)
addStroke(FloatingChip, Theme.ActiveBorder, 1.2)
makeDraggable(FloatingChip, FloatingChip)

local chipPressStart = Vector2.zero
FloatingChip.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        chipPressStart = Vector2.new(input.Position.X, input.Position.Y)
    end
end)

bindTap(FloatingChip, function()
    local curPos = UserInputService:GetMouseLocation()
    if (curPos - chipPressStart).Magnitude < 18 or UserInputService.TouchEnabled then
        FloatingChip.Visible = false
        MainFrame.Visible = true
    end
end)

bindTap(MinBtn, function()
    MainFrame.Visible = false
    FloatingChip.Visible = true
end)

local uiAlive = true
task.spawn(function()
    while uiAlive and ScreenGui.Parent do
        SubtitleLabel.Text = "VOID // ROOT • " .. tostring(currentStatus)
        StatsText.Text = string.format("Setor: %d | 1M+ Map: %d | Top: %s", deliveredCount, liveHighCount, topPreviewText)
        task.wait(0.2)
    end
end)

bindTap(CloseBtn, function()
    uiAlive = false
    env.ShellV10_AutoCollect = false
    ScreenGui:Destroy()
end)
