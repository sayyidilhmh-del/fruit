-- ==========================================
-- GROW FRUITS TO FIGHT - V4 [SHELL COLLECTOR // VOID ROOT]
-- Fokus: 100% Cangkang (Auto-Load Database FruitConfig + Filter Nilai >= 1M+ & Per Nama)
-- ==========================================
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

local env = (type(getgenv) == "function" and getgenv()) or _G
if env.ShellV4_AutoCollect == nil then env.ShellV4_AutoCollect = false end
if env.ShellV4_MinValue == nil then env.ShellV4_MinValue = 1000 end -- Default: >= 1K
if env.ShellV4_AntiAFK == nil then env.ShellV4_AntiAFK = true end
if env.ShellV4_ShellFilter == nil then env.ShellV4_ShellFilter = {} end

local currentStatus = "Idle"
local collectedCount = 0
local recentlyClaimed = {}

-- ==========================================
-- 1. PARSER NILAI ANGKA (1, 10K, 1M, 100M, 1B+)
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
    local numStr, suffix = cleaned:match("([%d%.]+)([a-z]*)")
    local num = tonumber(numStr)
    if not num then return 0 end

    if suffix and suffix ~= "" and SUFFIX_MULT[suffix] then
        return num * SUFFIX_MULT[suffix]
    end
    return num
end

local function formatShortValue(num)
    if not num or num <= 0 then return "?" end
    if num >= 1e15 then return string.format("%.2gQa", num / 1e15) end
    if num >= 1e12 then return string.format("%.2gT", num / 1e12) end
    if num >= 1e9  then return string.format("%.2gB", num / 1e9) end
    if num >= 1e6  then return string.format("%.2gM", num / 1e6) end
    if num >= 1e3  then return string.format("%.2gK", num / 1e3) end
    return tostring(math.floor(num))
end

-- ==========================================
-- 2. AUTO-LOAD DATABASE CANGKANG DARI FRUITCONFIG
-- ==========================================
local ShellCatalog = {} -- { name = string, value = number, valText = string, rarity = string }
local CatalogByName = {}

local function registerShellEntry(name, numericVal, rarityStr)
    if type(name) ~= "string" or name == "" then return end
    local existing = CatalogByName[name]
    if existing then
        if numericVal > existing.value then
            existing.value = numericVal
            existing.valText = formatShortValue(numericVal)
        end
        if rarityStr and rarityStr ~= "" then
            existing.rarity = rarityStr
        end
        return
    end

    local entry = {
        name = name,
        value = numericVal or 0,
        valText = formatShortValue(numericVal or 0),
        rarity = tostring(rarityStr or "")
    }
    CatalogByName[name] = entry
    table.insert(ShellCatalog, entry)

    if env.ShellV4_ShellFilter[name] == nil then
        env.ShellV4_ShellFilter[name] = true
    end
end

-- Seed awal dari yang sudah terdeteksi di server
local BASE_SEEDS = {
    {"White", 1}, {"Sprout", 3}, {"Leaf", 10}, {"Coral", 30},
    {"Dew", 100}, {"Jade", 300}, {"Amber", 1000}, {"Ruby", 3000}, {"Frost", 10000}
}
for _, s in ipairs(BASE_SEEDS) do
    registerShellEntry(s[1], s[2], "")
end

-- Baca seluruh database asli dari ReplicatedStorage.FruitSystem.FruitConfig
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
                local rawVal = v.Valeur or v.Value or v.Prix or v.Price or v.Gain or v.Argent or v.Reward or v.Montant
                local rawRar = v.Rarete or v.Rarity or v.Tier or v.Classe
                local itemName = (type(v.Nom) == "string" and v.Nom)
                    or (type(v.Name) == "string" and v.Name)
                    or (type(k) == "string" and k)
                    or nil

                local numVal = parseNumericValue(rawVal)
                if itemName and numVal > 0 then
                    registerShellEntry(itemName, numVal, rawRar)
                else
                    scanTable(v, depth + 1)
                end
            end
        end
    end

    scanTable(data, 1)
end

loadDatabaseFromFruitConfig()

-- Urutkan katalog dari nilai tertinggi (1M+ di paling atas) ke terendah
local function sortCatalog()
    table.sort(ShellCatalog, function(a, b)
        if a.value ~= b.value then
            return a.value > b.value
        end
        return a.name < b.name
    end)
end
sortCatalog()

-- ==========================================
-- 3. DETEKSI CANGKANG DI WORKSPACE.FRUITSSAUVAGES
-- ==========================================
local function getShellAnchor(shellObj)
    if not (shellObj and shellObj.Parent) then return nil, nil end
    local anchor = shellObj:FindFirstChild("Ancre")
    local prompt = (anchor and anchor:FindFirstChildWhichIsA("ProximityPrompt"))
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

local function extractLiveShellValue(shellObj)
    -- 1. Cek TextLabel pada BillboardGui cangkang (contoh: "10K", "1.5M", "250M")
    for _, d in ipairs(shellObj:GetDescendants()) do
        if d:IsA("TextLabel") and d.Text ~= "" then
            local parsed = parseNumericValue(d.Text)
            if parsed > 0 then
                return parsed, d.Text:gsub("%s+", "")
            end
        end
    end
    -- 2. Cek Attributes pada model/Ancre
    for _, v in pairs(shellObj:GetAttributes()) do
        local parsed = parseNumericValue(v)
        if parsed > 0 then
            return parsed, formatShortValue(parsed)
        end
    end
    -- 3. Fallback ke katalog database
    local cat = CatalogByName[shellObj.Name]
    if cat and cat.value > 0 then
        return cat.value, cat.valText
    end
    return 0, "?"
end

local onNewShellDiscovered = nil

local function getBestShell()
    local fs = workspace:FindFirstChild("FruitsSauvages")
    if not fs then return nil end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return nil end

    local now = os.clock()
    for obj, expireAt in pairs(recentlyClaimed) do
        if now >= expireAt or not obj.Parent then
            recentlyClaimed[obj] = nil
        end
    end

    local bestShell, bestAnchor, bestPrompt = nil, nil, nil
    local bestVal = -1
    local bestDist = math.huge
    local bestLabel = ""

    for _, shell in ipairs(fs:GetChildren()) do
        if not recentlyClaimed[shell] then
            local anchor, prompt = getShellAnchor(shell)
            if anchor and prompt and prompt.Enabled then
                local shellName = shell.Name
                local numVal, valStr = extractLiveShellValue(shell)

                -- Daftarkan otomatis jika cangkang baru muncul di map dan belum ada di katalog
                if not CatalogByName[shellName] then
                    registerShellEntry(shellName, numVal, "")
                    sortCatalog()
                    if onNewShellDiscovered then
                        task.spawn(onNewShellDiscovered)
                    end
                elseif numVal > CatalogByName[shellName].value then
                    CatalogByName[shellName].value = numVal
                    CatalogByName[shellName].valText = valStr
                end

                local nameAllowed = (env.ShellV4_ShellFilter[shellName] ~= false)
                local valueAllowed = (numVal >= (tonumber(env.ShellV4_MinValue) or 0))

                if nameAllowed and valueAllowed then
                    local dist = (anchor.Position - root.Position).Magnitude
                    if (numVal > bestVal) or (numVal == bestVal and dist < bestDist) then
                        bestVal = numVal
                        bestDist = dist
                        bestShell = shell
                        bestAnchor = anchor
                        bestPrompt = prompt
                        bestLabel = string.format("%s (%s)", shellName, valStr)
                    end
                end
            end
        end
    end

    if bestShell and bestAnchor and bestPrompt then
        return {
            shell = bestShell,
            anchor = bestAnchor,
            prompt = bestPrompt,
            label = bestLabel
        }
    end
    return nil
end

-- ==========================================
-- 4. WORKER PENGUMPUL CANGKANG
-- ==========================================
local function collectShell(target)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not (root and target and target.anchor and target.anchor.Parent) then return end

    root.CFrame = CFrame.new(target.anchor.Position + Vector3.new(0, 2.2, 0))
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    task.wait(0.1)

    if target.prompt and target.prompt.Parent and target.prompt.Enabled then
        if type(fireproximityprompt) == "function" then
            pcall(fireproximityprompt, target.prompt)
        else
            pcall(function()
                target.prompt:InputHoldBegin()
                task.wait((target.prompt.HoldDuration or 0) + 0.05)
                target.prompt:InputHoldEnd()
            end)
        end
    end

    recentlyClaimed[target.shell] = os.clock() + 3
    collectedCount += 1
end

task.spawn(function()
    while task.wait(0.2) do
        if not env.ShellV4_AutoCollect then
            currentStatus = "Idle"
            continue
        end

        local target = getBestShell()
        if target then
            currentStatus = target.label
            collectShell(target)
            task.wait(0.12)
        else
            currentStatus = "Menunggu >= " .. formatShortValue(env.ShellV4_MinValue)
        end
    end
end)

-- ==========================================
-- 5. ANTI-AFK
-- ==========================================
if not env._GFFShellV4AntiAFK then
    env._GFFShellV4AntiAFK = true
    LocalPlayer.Idled:Connect(function()
        if not env.ShellV4_AntiAFK then return end
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end)
end

-- ==========================================
-- 6. MONOCHROME UI: VOID // ROOT (DYNAMIC CATALOG + MIN VALUE)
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

local targetParent = (gethui and gethui()) or CoreGui
for _, name in ipairs({"GFFShellV4UI", "GFFShellV3UI", "GFFShellUI", "GFFMonochromeUI"}) do
    local old = targetParent:FindFirstChild(name)
    if old then old:Destroy() end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "GFFShellV4UI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = targetParent

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.fromOffset(278, 435)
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
TitleLabel.Text = "Shell Collector V4"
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

-- Counter & DB Count Bar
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
StatsText.Text = "Diambil: 0 | DB: " .. tostring(#ShellCatalog) .. " jenis"
StatsText.TextColor3 = Theme.Text
StatsText.TextSize = 11
StatsText.TextXAlignment = Enum.TextXAlignment.Left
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

    Row.MouseButton1Click:Connect(function()
        local nextVal = not getStateFn()
        setStateFn(nextVal)
        updateVisual(nextVal)
    end)

    return updateVisual
end

-- Master Toggle
createToggle(
    Content,
    "Auto Collect Cangkang",
    "Prioritas nilai tertinggi di FruitsSauvages",
    function() return env.ShellV4_AutoCollect end,
    function(v) env.ShellV4_AutoCollect = v end,
    10
)

-- ==========================================
-- KONTROL BATAS NILAI MINIMUM (1 sampai 1B+)
-- ==========================================
local MIN_PRESETS = {
    { label = "ALL",   val = 0 },
    { label = "1K+",   val = 1e3 },
    { label = "10K+",  val = 1e4 },
    { label = "100K+", val = 1e5 },
    { label = "1M+",   val = 1e6 },
    { label = "10M+",  val = 1e7 },
    { label = "100M+", val = 1e8 },
    { label = "1B+",   val = 1e9 },
}

local MinCard = Instance.new("Frame")
MinCard.Size = UDim2.new(1, 0, 0, 62)
MinCard.BackgroundColor3 = Theme.RowBg
MinCard.BorderSizePixel = 0
MinCard.LayoutOrder = 15
MinCard.Parent = Content
addCorner(MinCard, 7)
addStroke(MinCard, Theme.Border, 1)

local MinTitle = Instance.new("TextLabel")
MinTitle.Size = UDim2.new(1, -16, 0, 18)
MinTitle.Position = UDim2.fromOffset(8, 4)
MinTitle.BackgroundTransparency = 1
MinTitle.Font = Enum.Font.Code
MinTitle.Text = "MIN NILAI CANGKANG: " .. formatShortValue(env.ShellV4_MinValue)
MinTitle.TextColor3 = Theme.Text
MinTitle.TextSize = 10
MinTitle.TextXAlignment = Enum.TextXAlignment.Left
MinTitle.Parent = MinCard

local presetBtns = {}
local function refreshMinDisplay()
    local cur = tonumber(env.ShellV4_MinValue) or 0
    MinTitle.Text = "MIN NILAI CANGKANG: " .. (cur <= 0 and "SEMUA (1+)" or (formatShortValue(cur) .. "+"))
    for _, item in ipairs(presetBtns) do
        local isSel = (item.val == cur)
        item.btn.BackgroundColor3 = isSel and Theme.Accent or Theme.ButtonBg
        item.btn.TextColor3 = isSel and Theme.AccentContrast or Theme.Text
    end
end

for idx, p in ipairs(MIN_PRESETS) do
    local col = (idx - 1) % 4
    local row = math.floor((idx - 1) / 4)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0.25, -5, 0, 16)
    b.Position = UDim2.new(col * 0.25, 4, 0, 24 + (row * 18))
    b.BackgroundColor3 = Theme.ButtonBg
    b.Font = Enum.Font.Code
    b.Text = p.label
    b.TextColor3 = Theme.Text
    b.TextSize = 9
    b.AutoButtonColor = false
    b.Parent = MinCard
    addCorner(b, 4)

    table.insert(presetBtns, { btn = b, val = p.val })
    b.MouseButton1Click:Connect(function()
        env.ShellV4_MinValue = p.val
        refreshMinDisplay()
    end)
end
refreshMinDisplay()

-- ==========================================
-- DAFTAR CHECKLIST NAMA CANGKANG (DARI DATABASE & MAP)
-- ==========================================
local SectionHeader = Instance.new("TextLabel")
SectionHeader.Size = UDim2.new(1, 0, 0, 18)
SectionHeader.BackgroundTransparency = 1
SectionHeader.Font = Enum.Font.Code
SectionHeader.Text = "  FILTER PER NAMA CANGKANG (TERTINGGI -> TERENDAH)"
SectionHeader.TextColor3 = Theme.Muted
SectionHeader.TextSize = 9
SectionHeader.TextXAlignment = Enum.TextXAlignment.Left
SectionHeader.LayoutOrder = 20
SectionHeader.Parent = Content

-- Tombol Select All / Deselect All Nama Cangkang
local BulkBar = Instance.new("Frame")
BulkBar.Size = UDim2.new(1, 0, 0, 24)
BulkBar.BackgroundTransparency = 1
BulkBar.LayoutOrder = 21
BulkBar.Parent = Content

local SelectAllBtn = Instance.new("TextButton")
SelectAllBtn.Size = UDim2.new(0.5, -3, 1, 0)
SelectAllBtn.Position = UDim2.new(0, 1, 0, 0)
SelectAllBtn.BackgroundColor3 = Theme.ButtonBg
SelectAllBtn.Font = Enum.Font.Code
SelectAllBtn.Text = "CENTANG SEMUA NAMA"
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
UnselectAllBtn.Text = "MATIKAN SEMUA NAMA"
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

local shellToggleUpdaters = {}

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
            function() return env.ShellV4_ShellFilter[entry.name] ~= false end,
            function(v) env.ShellV4_ShellFilter[entry.name] = v end,
            idx
        )
        shellToggleUpdaters[entry.name] = updater
    end
end

SelectAllBtn.MouseButton1Click:Connect(function()
    for _, entry in ipairs(ShellCatalog) do
        env.ShellV4_ShellFilter[entry.name] = true
        if shellToggleUpdaters[entry.name] then
            shellToggleUpdaters[entry.name](true)
        end
    end
end)

UnselectAllBtn.MouseButton1Click:Connect(function()
    for _, entry in ipairs(ShellCatalog) do
        env.ShellV4_ShellFilter[entry.name] = false
        if shellToggleUpdaters[entry.name] then
            shellToggleUpdaters[entry.name](false)
        end
    end
end)

onNewShellDiscovered = rebuildCatalogUI
rebuildCatalogUI()

createToggle(
    Content,
    "Anti AFK",
    "Cegah kick 20 menit",
    function() return env.ShellV4_AntiAFK end,
    function(v) env.ShellV4_AntiAFK = v end,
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

FloatingChip.MouseButton1Click:Connect(function()
    local curPos = UserInputService:GetMouseLocation()
    if (curPos - chipPressStart).Magnitude < 18 or UserInputService.TouchEnabled then
        FloatingChip.Visible = false
        MainFrame.Visible = true
    end
end)

MinBtn.MouseButton1Click:Connect(function()
    MainFrame.Visible = false
    FloatingChip.Visible = true
end)

local uiAlive = true
task.spawn(function()
    while uiAlive and ScreenGui.Parent do
        SubtitleLabel.Text = "VOID // ROOT • " .. tostring(currentStatus)
        StatsText.Text = "Diambil: " .. tostring(collectedCount) .. " | DB: " .. tostring(#ShellCatalog) .. " jenis"
        task.wait(0.25)
    end
end)

CloseBtn.MouseButton1Click:Connect(function()
    uiAlive = false
    env.ShellV4_AutoCollect = false
    ScreenGui:Destroy()
end)
