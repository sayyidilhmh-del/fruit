-- ==========================================
-- GROW FRUITS TO FIGHT - V2 [SHELL COLLECTOR // VOID ROOT]
-- Fokus: Pengumpulan Cangkang Berdasarkan Filter Rarity
-- ==========================================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

-- Konfigurasi & Filter Rarity Cangkang
local env = (type(getgenv) == "function" and getgenv()) or _G
if env.Shell_AutoCollect == nil then env.Shell_AutoCollect = false end
if env.Shell_OnlyShellKeyword == nil then env.Shell_OnlyShellKeyword = false end
if env.Shell_AntiAFK == nil then env.Shell_AntiAFK = true end

-- Filter Rarity (Default: hanya ambil Rare ke atas agar tidak penuh sampah Common)
if env.Shell_Rarity == nil then
    env.Shell_Rarity = {
        Common = false,
        Uncommon = false,
        Rare = true,
        Epic = true,
        Legendary = true,
        Mythic = true,
        Secret = true,
    }
end

local RARITY_PRIORITY = {
    Secret = 7,
    Mythic = 6,
    Legendary = 5,
    Epic = 4,
    Rare = 3,
    Uncommon = 2,
    Common = 1,
}

local currentStatus = "Idle"
local collectedCount = 0
local recentlyClaimed = {} -- Anti-loop pada objek yang baru diambil

-- ==========================================
-- 1. DETEKSI CANGKANG & KLASIFIKASI RARITY
-- ==========================================
local function getObjectPart(obj)
    if not obj then return nil end
    if obj:IsA("BasePart") then return obj end
    if obj:IsA("Model") then
        return obj.PrimaryPart
            or obj:FindFirstChild("HumanoidRootPart")
            or obj:FindFirstChild("Handle")
            or obj:FindFirstChildWhichIsA("BasePart", true)
    end
    return nil
end

local function isTreeOrNPC(obj)
    -- Abaikan pohon kebun pemain, NPC, dan musuh
    if obj:IsDescendantOf(workspace:FindFirstChild("ArbresEnclosClient") or workspace) and workspace:FindFirstChild("ArbresEnclosClient") and obj:IsDescendantOf(workspace.ArbresEnclosClient) then
        return true
    end
    if workspace:FindFirstChild("Ennemis") and obj:IsDescendantOf(workspace.Ennemis) then
        return true
    end
    if workspace:FindFirstChild("PNJ") and obj:IsDescendantOf(workspace.PNJ) then
        return true
    end
    if obj:FindFirstChildOfClass("Humanoid") then
        return true
    end
    return false
end

-- Kumpulkan semua teks metadata dari Nama, Attribute, dan BillboardGui
local function extractMetadataText(obj)
    local parts = { obj.Name }
    if obj.Parent and obj.Parent ~= workspace then
        table.insert(parts, obj.Parent.Name)
    end

    for k, v in pairs(obj:GetAttributes()) do
        table.insert(parts, tostring(k) .. "=" .. tostring(v))
    end

    for _, desc in ipairs(obj:GetDescendants()) do
        if desc:IsA("TextLabel") and desc.Text ~= "" then
            table.insert(parts, desc.Text)
        elseif desc:IsA("StringValue") and desc.Value ~= "" then
            table.insert(parts, desc.Value)
        end
    end

    return table.concat(parts, " | "):lower()
end

-- Tentukan Rarity dari teks metadata (mendukung istilah Inggris & Prancis)
local function detectRarity(metaLower)
    if metaLower:find("secret") or metaLower:find("divine") or metaLower:find("celestial") or metaLower:find("godly") or metaLower:find("exclusif") then
        return "Secret"
    end
    if metaLower:find("mythic") or metaLower:find("mythique") then
        return "Mythic"
    end
    if metaLower:find("legendary") or metaLower:find("legendaire") or metaLower:find("légendaire") then
        return "Legendary"
    end
    if metaLower:find("epic") or metaLower:find("epique") or metaLower:find("épique") then
        return "Epic"
    end
    -- Cek uncommon sebelum rare/common agar tidak ketukar
    if metaLower:find("uncommon") or metaLower:find("peu commun") or metaLower:find("inhabitu") then
        return "Uncommon"
    end
    if metaLower:find("rare") or metaLower:find("rareté") or metaLower:find("rarete") then
        return "Rare"
    end
    if metaLower:find("common") or metaLower:find("commun") then
        return "Common"
    end
    return nil
end

local function isShellCandidate(obj, metaLower)
    -- Jika mode Strict Keyword aktif, wajib mengandung kata cangkang/shell/coquillage/pearl
    if env.Shell_OnlyShellKeyword then
        return metaLower:find("shell") ~= nil
            or metaLower:find("cangkang") ~= nil
            or metaLower:find("coquillage") ~= nil
            or metaLower:find("conch") ~= nil
            or metaLower:find("clam") ~= nil
            or metaLower:find("pearl") ~= nil
    end

    -- Jika tidak strict: kecualikan pohon/buah kebun, terima semua pickup ground (FruitsSauvages, Secrets, EtoilesTombees, Model)
    if metaLower:find("tree") or metaLower:find("arbre") or metaLower:find("seed") or metaLower:find("graine") then
        return false
    end
    return true
end

local function findBestShell()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return nil end

    local now = os.clock()
    for obj, expireAt in pairs(recentlyClaimed) do
        if now >= expireAt or not obj.Parent then
            recentlyClaimed[obj] = nil
        end
    end

    -- Folder potensial tempat cangkang / pickup liar berada
    local searchRoots = {
        workspace:FindFirstChild("FruitsSauvages"),
        workspace:FindFirstChild("Secrets"),
        workspace:FindFirstChild("EtoilesTombees"),
    }

    -- Tambahkan folder/model anak workspace selain Ennemis, ArbresEnclosClient, PNJ, Map
    local ignoredTop = {
        Ennemis = true, ArbresEnclosClient = true, PNJ = true,
        Terrain = true, Camera = true, MurArene = true
    }
    for _, child in ipairs(workspace:GetChildren()) do
        if (child:IsA("Folder") or child:IsA("Model")) and not ignoredTop[child.Name] and not Players:GetPlayerFromCharacter(child) then
            table.insert(searchRoots, child)
        end
    end

    local visited = {}
    local bestObj, bestPrompt, bestTouch, bestPart = nil, nil, nil, nil
    local bestScore = -1
    local bestDist = math.huge
    local bestLabel = ""

    local function evaluateContainer(container)
        if not container then return end
        for _, desc in ipairs(container:GetDescendants()) do
            if desc:IsA("ProximityPrompt") or desc:IsA("TouchTransmitter") or desc:IsA("ClickDetector") then
                local item = desc.Parent
                if item and item:IsA("BasePart") and item.Parent and item.Parent ~= workspace and item.Parent:IsA("Model") then
                    item = item.Parent
                end

                if item and not visited[item] and not recentlyClaimed[item] and not isTreeOrNPC(item) then
                    visited[item] = true
                    if desc:IsA("ProximityPrompt") and not desc.Enabled then
                        continue
                    end

                    local part = getObjectPart(item)
                    if part then
                        local meta = extractMetadataText(item)
                        if isShellCandidate(item, meta) then
                            local rarity = detectRarity(meta)
                            -- Hanya ambil jika rarity-nya dicentang oleh user
                            if rarity and env.Shell_Rarity[rarity] == true then
                                local prio = RARITY_PRIORITY[rarity] or 0
                                local dist = (part.Position - root.Position).Magnitude
                                if (prio > bestScore) or (prio == bestScore and dist < bestDist) then
                                    bestScore = prio
                                    bestDist = dist
                                    bestObj = item
                                    bestPart = part
                                    bestPrompt = item:FindFirstChildWhichIsA("ProximityPrompt", true)
                                    bestTouch = item:FindFirstChildWhichIsA("TouchTransmitter", true)
                                    bestLabel = "[" .. rarity:upper() .. "] " .. item.Name
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    for _, folder in ipairs(searchRoots) do
        evaluateContainer(folder)
    end

    if bestObj and bestPart then
        return {
            object = bestObj,
            part = bestPart,
            prompt = bestPrompt,
            touch = bestTouch,
            label = bestLabel
        }
    end
    return nil
end

-- ==========================================
-- 2. WORKER PENGUMPUL CANGKANG
-- ==========================================
local function triggerInteraction(target)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not (root and target and target.part) then return end

    -- Teleport tepat ke posisi cangkang
    root.CFrame = CFrame.new(target.part.Position + Vector3.new(0, 2.5, 0))
    root.AssemblyLinearVelocity = Vector3.zero
    task.wait(0.12)

    if target.prompt and target.prompt.Parent then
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

    if target.touch and target.touch.Parent and type(firetouchinterest) == "function" then
        local touchPart = target.touch.Parent
        pcall(firetouchinterest, root, touchPart, 0)
        task.wait(0.05)
        pcall(firetouchinterest, root, touchPart, 1)
    end

    local click = target.object:FindFirstChildWhichIsA("ClickDetector", true)
    if click and type(fireclickdetector) == "function" then
        pcall(fireclickdetector, click)
    end

    recentlyClaimed[target.object] = os.clock() + 4
    collectedCount += 1
end

task.spawn(function()
    while task.wait(0.25) do
        if not env.Shell_AutoCollect then
            currentStatus = "Idle"
            continue
        end

        local target = findBestShell()
        if target then
            currentStatus = target.label
            triggerInteraction(target)
            task.wait(0.15)
        else
            currentStatus = "Menunggu Rarity Pilihan..."
        end
    end
end)

-- ==========================================
-- 3. ANTI-AFK
-- ==========================================
if not env._GFFShellAntiAFK then
    env._GFFShellAntiAFK = true
    LocalPlayer.Idled:Connect(function()
        if not env.Shell_AntiAFK then return end
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end)
end

-- ==========================================
-- 4. MONOCHROME UI: VOID // ROOT (RARITY SELECTOR)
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
for _, name in ipairs({"GFFShellUI", "GFFMonochromeUI", "RagdollMonochromeUI"}) do
    local old = targetParent:FindFirstChild(name)
    if old then old:Destroy() end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "GFFShellUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = targetParent

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.fromOffset(278, 430)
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
TitleLabel.Text = "Shell Collector V2"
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

-- Stats Card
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
StatsText.Text = "Terkumpul: 0 cangkang"
StatsText.TextColor3 = Theme.Text
StatsText.TextSize = 11
StatsText.TextXAlignment = Enum.TextXAlignment.Left
StatsText.Parent = StatsRow

local function createToggle(labelText, subText, getStateFn, setStateFn, order)
    local Row = Instance.new("TextButton")
    Row.Size = UDim2.new(1, 0, 0, 38)
    Row.BackgroundColor3 = Theme.RowBg
    Row.AutoButtonColor = false
    Row.Text = ""
    Row.LayoutOrder = order
    Row.Parent = Content
    addCorner(Row, 7)
    local RowStroke = addStroke(Row, Theme.Border, 1)

    local hasSub = (type(subText) == "string" and #subText > 0)
    local Label = Instance.new("TextLabel")
    Label.Size = UDim2.new(1, -64, 0, hasSub and 16 or 38)
    Label.Position = UDim2.fromOffset(11, hasSub and 4 or 0)
    Label.BackgroundTransparency = 1
    Label.Font = Enum.Font.GothamSemibold
    Label.Text = labelText
    Label.TextColor3 = Theme.Text
    Label.TextSize = 12
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.Parent = Row

    if hasSub then
        local Sub = Instance.new("TextLabel")
        Sub.Size = UDim2.new(1, -64, 0, 13)
        Sub.Position = UDim2.fromOffset(11, 20)
        Sub.BackgroundTransparency = 1
        Sub.Font = Enum.Font.Code
        Sub.Text = subText
        Sub.TextColor3 = Theme.Muted
        Sub.TextSize = 9
        Sub.TextXAlignment = Enum.TextXAlignment.Left
        Sub.Parent = Row
    end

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
end

-- Kontrol Utama
createToggle(
    "Auto Collect Cangkang",
    "Ambil hanya rarity yang dicentang",
    function() return env.Shell_AutoCollect end,
    function(v) env.Shell_AutoCollect = v end,
    10
)

createToggle(
    "Strict Shell Keyword",
    "Wajib mengandung kata Shell/Coquillage",
    function() return env.Shell_OnlyShellKeyword end,
    function(v) env.Shell_OnlyShellKeyword = v end,
    11
)

-- Header Pemisah Daftar Rarity
local SectionHeader = Instance.new("TextLabel")
SectionHeader.Size = UDim2.new(1, 0, 0, 18)
SectionHeader.BackgroundTransparency = 1
SectionHeader.Font = Enum.Font.Code
SectionHeader.Text = "  FILTER RARITY CANGKANG (PRIORITAS ATAS)"
SectionHeader.TextColor3 = Theme.Muted
SectionHeader.TextSize = 9
SectionHeader.TextXAlignment = Enum.TextXAlignment.Left
SectionHeader.LayoutOrder = 20
SectionHeader.Parent = Content

local rarityList = {
    { key = "Secret",    label = "Secret / Divine", desc = "Prioritas #1 (Tertinggi)" },
    { key = "Mythic",    label = "Mythic",          desc = "Prioritas #2" },
    { key = "Legendary", label = "Legendary",       desc = "Prioritas #3" },
    { key = "Epic",      label = "Epic",            desc = "Prioritas #4" },
    { key = "Rare",      label = "Rare",            desc = "Prioritas #5" },
    { key = "Uncommon",  label = "Uncommon",        desc = "Prioritas #6" },
    { key = "Common",    label = "Common",          desc = "Prioritas #7 (Terendah)" },
}

for idx, item in ipairs(rarityList) do
    createToggle(
        item.label,
        item.desc,
        function() return env.Shell_Rarity[item.key] == true end,
        function(v) env.Shell_Rarity[item.key] = v end,
        20 + idx
    )
end

createToggle(
    "Anti AFK",
    "Cegah kick 20 menit",
    function() return env.Shell_AntiAFK end,
    function(v) env.Shell_AntiAFK = v end,
    50
)

-- Tombol Debug Scan Cangkang di Map (Copy nama asli objek ke clipboard jika diperlukan)
local ScanBtn = Instance.new("TextButton")
ScanBtn.Size = UDim2.new(1, 0, 0, 32)
ScanBtn.BackgroundColor3 = Theme.ButtonBg
ScanBtn.Font = Enum.Font.Code
ScanBtn.Text = "COPY NAMA CANGKANG DI MAP (DEBUG)"
ScanBtn.TextColor3 = Theme.Text
ScanBtn.TextSize = 10
ScanBtn.AutoButtonColor = false
ScanBtn.LayoutOrder = 60
ScanBtn.Parent = Content
addCorner(ScanBtn, 7)
addStroke(ScanBtn, Theme.Border, 1)

ScanBtn.MouseButton1Click:Connect(function()
    local dump = {"=== DUMP PICKUP & CANGKANG DI MAP ==="}
    local ignoredTop = {Ennemis = true, ArbresEnclosClient = true, PNJ = true, Terrain = true, Camera = true, MurArene = true}
    for _, child in ipairs(workspace:GetChildren()) do
        if (child:IsA("Folder") or child:IsA("Model")) and not ignoredTop[child.Name] and not Players:GetPlayerFromCharacter(child) then
            for _, d in ipairs(child:GetDescendants()) do
                if d:IsA("ProximityPrompt") or d:IsA("TouchTransmitter") then
                    local itm = d.Parent
                    if itm then
                        table.insert(dump, child.Name .. " -> " .. extractMetadataText(itm))
                    end
                end
                if #dump >= 45 then break end
            end
        end
        if #dump >= 45 then break end
    end
    local txt = table.concat(dump, "\n")
    local clip = setclipboard or toclipboard or (Clipboard and Clipboard.set)
    if clip then pcall(clip, txt) end
    ScanBtn.Text = "TER-COPY (" .. (#dump - 1) .. " ITEM)!"
    task.delay(2.5, function()
        if ScanBtn and ScanBtn.Parent then
            ScanBtn.Text = "COPY NAMA CANGKANG DI MAP (DEBUG)"
        end
    end)
end)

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
        StatsText.Text = "Terkumpul: " .. tostring(collectedCount) .. " cangkang"
        task.wait(0.25)
    end
end)

CloseBtn.MouseButton1Click:Connect(function()
    uiAlive = false
    env.Shell_AutoCollect = false
    ScreenGui:Destroy()
end)
