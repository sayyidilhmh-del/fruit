-- ==========================================
-- GROW FRUITS TO FIGHT - V10 [SHELL COLLECTOR // VOID ROOT]
-- Independent >=1M & <1M Toggles + Strict Rarity Priority (Rang -> Luck -> Nearest)
-- ==========================================
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local MIN_PRICE_1M = 1e6

local env = (type(getgenv) == "function" and getgenv()) or _G
for _, stopKey in ipairs({"VOIDROOT_V10_STOP", "VOIDROOT_V9_STOP"}) do
    if env[stopKey] then pcall(env[stopKey]) end
end

if env.ShellV10_FarmHigh == nil then env.ShellV10_FarmHigh = false end
if env.ShellV10_FarmLow == nil then env.ShellV10_FarmLow = false end
if env.ShellV10_MinPrice == nil or env.ShellV10_MinPrice < MIN_PRICE_1M then
    env.ShellV10_MinPrice = MIN_PRICE_1M
end
if env.ShellV10_AntiAFK == nil then env.ShellV10_AntiAFK = true end
if env.ShellV10_ShellFilter == nil then env.ShellV10_ShellFilter = {} end

local connections = {}
local function connect(sig, fn)
    local c = sig:Connect(fn)
    table.insert(connections, c)
    return c
end

local alive = true
local currentStatus = "Idle"
local topPreviewText = "-"
local countHighMap = 0
local countLowMap = 0
local deliveredCount = 0
local recentlyClaimed = {}
local manualBaseCFrame = nil

-- ==========================================
-- 1. ISOLASI TOOL TAS (ANTI-AMBIL DARI BACKPACK)
-- ==========================================
local ownedTools = setmetatable({}, { __mode = "k" })
local activeWildTool = nil
local wildPickupWindowUntil = 0

local function snapshotExistingInventory()
    local char = LocalPlayer.Character
    if char then
        for _, child in ipairs(char:GetChildren()) do
            if child:IsA("Tool") then
                ownedTools[child] = true
            end
        end
    end
    local bp = LocalPlayer:FindFirstChild("Backpack")
    if bp then
        for _, child in ipairs(bp:GetChildren()) do
            if child:IsA("Tool") then
                ownedTools[child] = true
            end
        end
    end
end

snapshotExistingInventory()

local function isWildCandidateTool(tool)
    if not (tool and tool:IsA("Tool")) then return false end
    if ownedTools[tool] then return false end
    if tool:GetAttribute("Chasse") == true or tool:GetAttribute("Enveloppe") ~= nil then
        return true
    end
    local low = tool.Name:lower()
    return low:find("shell", 1, true) ~= nil
        or low:find("kerang", 1, true) ~= nil
        or low:find("cangkang", 1, true) ~= nil
end

local function onNewToolAdded(child)
    if not child:IsA("Tool") then return end
    if ownedTools[child] then return end

    if os.clock() <= wildPickupWindowUntil and isWildCandidateTool(child) then
        activeWildTool = child
    else
        ownedTools[child] = true
    end
end

local function bindContainerListeners(container)
    if not container then return end
    connect(container.ChildAdded, onNewToolAdded)
end

if LocalPlayer.Character then
    bindContainerListeners(LocalPlayer.Character)
end
connect(LocalPlayer.CharacterAdded, function(char)
    activeWildTool = nil
    task.defer(function()
        snapshotExistingInventory()
        bindContainerListeners(char)
        bindContainerListeners(LocalPlayer:FindFirstChild("Backpack"))
    end)
end)
bindContainerListeners(LocalPlayer:FindFirstChild("Backpack"))

connect(ProximityPromptService.PromptTriggered, function(prompt, plr)
    if plr == LocalPlayer and prompt then
        local fs = workspace:FindFirstChild("FruitsSauvages")
        if fs and prompt:IsDescendantOf(fs) then
            wildPickupWindowUntil = os.clock() + 2.5
        end
    end
end)

local function hasActiveWildCarry()
    if not activeWildTool then return false end
    local char = LocalPlayer.Character
    local bp = LocalPlayer:FindFirstChild("Backpack")
    if activeWildTool.Parent == char or activeWildTool.Parent == bp then
        return true
    end
    activeWildTool = nil
    return false
end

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
-- 3. PARSER ANGKA & AUTO-CALIBRATE CONFIG GAME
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

    local cleaned = raw:gsub("<[^>]->", ""):gsub("%s+", ""):lower()
    if cleaned:find(":") or cleaned:match("^%d+s$") then
        return 0
    end

    cleaned = cleaned:gsub("(%d),(%d%d%d)", "%1%2"):gsub("(%d),(%d%d%d)", "%1%2")
    cleaned = cleaned:gsub("(%d),(%d+[kmbtq])", "%1.%2")

    local best = 0
    for numStr, suffix in cleaned:gmatch("([%d%.]+)([kmbtq]?[ai]?)") do
        local num = tonumber(numStr)
        if num then
            local val = (suffix ~= "" and SUFFIX_MULT[suffix]) and (num * SUFFIX_MULT[suffix]) or num
            if val > best then
                best = val
            end
        end
    end
    return best
end

local function trimZeros(str)
    return (str:gsub("%.0+$", ""):gsub("(%.%d*[1-9])0+$", "%1"))
end

local function formatShort(num)
    if not num or num <= 0 then return "0" end
    if num >= 1e18 then return trimZeros(string.format("%.2f", num / 1e18)) .. "Qi" end
    if num >= 1e15 then return trimZeros(string.format("%.2f", num / 1e15)) .. "Qa" end
    if num >= 1e12 then return trimZeros(string.format("%.2f", num / 1e12)) .. "T" end
    if num >= 1e9  then return trimZeros(string.format("%.2f", num / 1e9)) .. "B" end
    if num >= 1e6  then return trimZeros(string.format("%.2f", num / 1e6)) .. "M" end
    if num >= 1e3  then return trimZeros(string.format("%.2f", num / 1e3)) .. "K" end
    return tostring(math.floor(num))
end

local HIGH_SHELL_DB = {
    Demon = {
        display = "Demon / Cangkang Iblis",
        luck = 2e12,
        price = 600e9,
        rarity = "Setan / Demon",
        rang = 17
    },
    Abyss = {
        display = "Abyss / Kerang Jurang",
        luck = 400e9,
        price = 150e9,
        rarity = "Teratas / Supreme",
        rang = 16
    },
    Sakura = {
        display = "Sakura / Kerang Sakura",
        luck = 100e9,
        price = 40e9,
        rarity = "Teratas / Supreme",
        rang = 15
    },
    Divine = {
        display = "Divine / Kerang Ilahi",
        luck = 25e9,
        price = 10e9,
        rarity = "Teratas / Supreme",
        rang = 14
    },
    Galaxy = {
        display = "Galaxy / Cangkang Galaksi",
        luck = 1e9,
        price = 1.2e9,
        rarity = "Ilahi / Divine",
        rang = 13
    },
    Soul = {
        display = "Soul / Kerang Jiwa",
        luck = 50e6,
        price = 150e6,
        rarity = "Mistik / Mythic",
        rang = 12
    },
}

local ALIAS_TO_ENVELOPPE = {
    ["iblis"] = "Demon", ["cangkang iblis"] = "Demon", ["kerang iblis"] = "Demon", ["devil"] = "Demon",
    ["jurang"] = "Abyss", ["kerang jurang"] = "Abyss", ["cangkang jurang"] = "Abyss",
    ["sakura"] = "Sakura", ["kerang sakura"] = "Sakura", ["cangkang sakura"] = "Sakura",
    ["ilahi"] = "Divine", ["kerang ilahi"] = "Divine", ["cangkang ilahi"] = "Divine", ["godly"] = "Divine",
    ["galaksi"] = "Galaxy", ["cangkang galaksi"] = "Galaxy", ["kerang galaksi"] = "Galaxy",
    ["jiwa"] = "Soul", ["kerang jiwa"] = "Soul", ["cangkang jiwa"] = "Soul",
}

local AllConfigByKey = {}
local ShellCatalog = {}
local CatalogByKey = {}
local onCatalogUpdated = nil

local function compareEntries(a, b)
    if a.rang ~= b.rang then return a.rang > b.rang end
    if a.luck ~= b.luck then return a.luck > b.luck end
    if a.price ~= b.price then return a.price > b.price end
    return a.display < b.display
end

local function registerHighShell(envKey, luckVal, rangVal, rarityStr, customDisplay, priceVal, triggerUI)
    if type(envKey) ~= "string" or envKey == "" then return nil end

    local preset = HIGH_SHELL_DB[envKey]
    local finalLuck = math.max(luckVal or 0, preset and preset.luck or 0)
    local finalRang = math.max(rangVal or 0, preset and preset.rang or 0)
    local finalPrice = math.max(priceVal or 0, preset and preset.price or MIN_PRICE_1M)
    local finalRarity = (preset and preset.rarity) or (rarityStr and rarityStr ~= "" and rarityStr) or "$1M+"
    local finalDisplay = customDisplay or (preset and preset.display) or envKey

    local existing = CatalogByKey[envKey]
    if existing then
        local changed = false
        if finalLuck > existing.luck then existing.luck = finalLuck; changed = true end
        if finalRang > existing.rang then existing.rang = finalRang; changed = true end
        if finalPrice > existing.price then existing.price = finalPrice; changed = true end
        if changed then
            table.sort(ShellCatalog, compareEntries)
            if triggerUI and onCatalogUpdated then task.spawn(onCatalogUpdated) end
        end
        return existing
    end

    local entry = {
        key = envKey,
        display = finalDisplay,
        luck = finalLuck,
        rang = finalRang,
        price = finalPrice,
        rarity = finalRarity,
    }
    CatalogByKey[envKey] = entry
    table.insert(ShellCatalog, entry)

    if env.ShellV10_ShellFilter[envKey] == nil then
        env.ShellV10_ShellFilter[envKey] = true
    end

    table.sort(ShellCatalog, compareEntries)
    if triggerUI and onCatalogUpdated then task.spawn(onCatalogUpdated) end
    return entry
end

for key, data in pairs(HIGH_SHELL_DB) do
    AllConfigByKey[key] = { luck = data.luck, rang = data.rang, price = data.price, rarity = data.rarity }
    registerHighShell(key, data.luck, data.rang, data.rarity, data.display, data.price, false)
end

-- Pemindai otomatis ModuleScript di ReplicatedStorage untuk membaca harga asli setiap cangkang
pcall(function()
    local function extractFromTable(tbl, depth)
        if depth > 4 or type(tbl) ~= "table" then return end
        for k, v in pairs(tbl) do
            if type(v) == "table" then
                local rawName = v.Enveloppe or v.Nom or v.Name or (type(k) == "string" and k)
                local rawPrice = v.Prix or v.Price or v.Cout or v.Cost or v.Valeur or v.Value
                local rawLuck = v.Luck or v.Chance or v.Multiplicateur
                local rawRang = v.Rang or v.Rank or v.Tier or v.Order
                local pNum = parseNumericValue(rawPrice)
                local lNum = parseNumericValue(rawLuck)
                local rNum = tonumber(rawRang) or 0

                if type(rawName) == "string" and (pNum > 0 or lNum > 0 or rNum > 0) then
                    AllConfigByKey[rawName] = {
                        luck = lNum,
                        rang = rNum,
                        price = pNum,
                        rarity = tostring(v.Rarete or v.Rarity or "")
                    }
                    if pNum >= MIN_PRICE_1M then
                        registerHighShell(rawName, lNum, rNum, v.Rarete or v.Rarity, nil, pNum, false)
                    end
                end
                extractFromTable(v, depth + 1)
            end
        end
    end

    for _, desc in ipairs(ReplicatedStorage:GetDescendants()) do
        if desc:IsA("ModuleScript") then
            local n = desc.Name:lower()
            if n:find("fruit", 1, true) or n:find("enveloppe", 1, true) or n:find("shell", 1, true) or n:find("config", 1, true) then
                local ok, mod = pcall(require, desc)
                if ok and type(mod) == "table" then
                    extractFromTable(mod, 1)
                end
            end
        end
    end
end)

-- ==========================================
-- 4. INSPEKSI & PENGURUTAN RARITY MUTLAK
-- ==========================================
local HIGH_RARITY_FR = {
    ["legendaire"] = true, ["légendaire"] = true,
    ["mythique"] = true, ["divin"] = true,
    ["supreme"] = true, ["suprême"] = true,
    ["demoniaque"] = true, ["démoniaque"] = true, ["setan"] = true,
}

local function inspectWildShell(shellObj)
    local rawEnv = shellObj:GetAttribute("Enveloppe")
    local rawLuck = shellObj:GetAttribute("Luck")
    local rawRang = shellObj:GetAttribute("Rang")
    local rawRarete = shellObj:GetAttribute("Rarete")

    local envKey = (type(rawEnv) == "string" and rawEnv ~= "" and rawEnv) or shellObj.Name
    local lowKey = envKey:lower():gsub("^kerang%s+", ""):gsub("^cangkang%s+", ""):gsub("%s+shell$", "")
    if ALIAS_TO_ENVELOPPE[lowKey] then
        envKey = ALIAS_TO_ENVELOPPE[lowKey]
    end

    local luck = parseNumericValue(rawLuck)
    local rang = tonumber(rawRang) or 0
    local rarete = type(rawRarete) == "string" and rawRarete or ""

    local anchor = shellObj:FindFirstChild("Ancre")
    if luck <= 0 and anchor then
        local etiq = anchor:FindFirstChild("EtiquetteEnv")
        local luckLbl = etiq and etiq:FindFirstChild("Luck")
        if luckLbl and luckLbl:IsA("TextLabel") then
            luck = parseNumericValue(luckLbl.Text)
        end
    end

    local cfg = AllConfigByKey[envKey]
    local preset = HIGH_SHELL_DB[envKey]

    if luck <= 0 then
        luck = (preset and preset.luck) or (cfg and cfg.luck) or 0
    end
    if rang <= 0 then
        rang = (preset and preset.rang) or (cfg and cfg.rang) or 0
    end

    local estPrice = 0
    if preset and preset.price > 0 then
        estPrice = preset.price
    elseif cfg and cfg.price > 0 then
        estPrice = cfg.price
    elseif luck >= 1e6 then
        estPrice = luck * 3
    elseif luck >= 5000 or rang >= 8 then
        estPrice = math.max(MIN_PRICE_1M, luck * 100)
    else
        estPrice = luck * 50
    end

    local rareteLow = rarete:lower()
    local isHighTier = (estPrice >= MIN_PRICE_1M)
        or (preset ~= nil)
        or (rang >= 8)
        or (luck >= 5000)
        or (HIGH_RARITY_FR[rareteLow] == true)

    local cat = CatalogByKey[envKey]
    local displayName = (cat and cat.display) or (preset and preset.display) or envKey

    return {
        envKey = envKey,
        display = displayName,
        luck = luck,
        rang = rang,
        price = estPrice,
        rarete = rarete,
        isHighTier = isHighTier,
    }
end

local function getSortedWildShells()
    local fs = workspace:FindFirstChild("FruitsSauvages")
    if not fs then
        countHighMap = 0
        countLowMap = 0
        topPreviewText = "-"
        return {}
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return {} end

    local now = os.clock()
    for obj, expireAt in pairs(recentlyClaimed) do
        if now >= expireAt or not obj.Parent then
            recentlyClaimed[obj] = nil
        end
    end

    local farmHigh = (env.ShellV10_FarmHigh == true)
    local farmLow = (env.ShellV10_FarmLow == true)
    local minPriceReq = math.max(MIN_PRICE_1M, tonumber(env.ShellV10_MinPrice) or MIN_PRICE_1M)

    local highCnt = 0
    local lowCnt = 0
    local candidates = {}

    for _, shell in ipairs(fs:GetChildren()) do
        local anchor = shell:FindFirstChild("Ancre")
        local prompt = anchor and (anchor:FindFirstChild("Ramasser") or anchor:FindFirstChildWhichIsA("ProximityPrompt"))
        if anchor and anchor:IsA("BasePart") and prompt and prompt.Enabled then
            local info = inspectWildShell(shell)
            if info.isHighTier then
                highCnt += 1
                registerHighShell(info.envKey, info.luck, info.rang, info.rarete, info.display, info.price, true)
            else
                lowCnt += 1
            end

            local passCategory = (info.isHighTier and farmHigh) or ((not info.isHighTier) and farmLow)
            local passHighFilter = (not info.isHighTier) or (
                info.price >= minPriceReq and env.ShellV10_ShellFilter[info.envKey] ~= false
            )

            if passCategory and passHighFilter and not recentlyClaimed[shell] then
                local dist = (anchor.Position - root.Position).Magnitude
                table.insert(candidates, {
                    shell = shell,
                    anchor = anchor,
                    prompt = prompt,
                    info = info,
                    dist = dist,
                    label = string.format("%s [R%d | x%s | %dm]", info.envKey, info.rang, formatShort(info.luck), math.floor(dist))
                })
            end
        end
    end

    countHighMap = highCnt
    countLowMap = lowCnt

    -- Urutan mutlak: Rang tertinggi -> Luck tertinggi -> Harga tertinggi -> Jarak terdekat
    table.sort(candidates, function(a, b)
        if a.info.rang ~= b.info.rang then
            return a.info.rang > b.info.rang
        end
        if a.info.luck ~= b.info.luck then
            return a.info.luck > b.info.luck
        end
        if a.info.price ~= b.info.price then
            return a.info.price > b.info.price
        end
        return a.dist < b.dist
    end)

    if candidates[1] then
        local top = candidates[1].info
        topPreviewText = string.format("%s (R%d • x%s)", top.envKey, top.rang, formatShort(top.luck))
    else
        topPreviewText = "-"
    end

    return candidates
end

-- ==========================================
-- 5. PICKUP LOCKED TARGET & SETOR KE PLOT BASE
-- ==========================================
local function triggerPromptOnce(prompt)
    if not (prompt and prompt.Parent and prompt.Enabled) then return end
    if type(fireproximityprompt) == "function" then
        pcall(fireproximityprompt, prompt)
    else
        pcall(function()
            prompt:InputHoldBegin()
            task.wait((prompt.HoldDuration or 0.45) + 0.08)
            prompt:InputHoldEnd()
        end)
    end
end

local function executePickup(target)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not (root and target and target.anchor and target.anchor.Parent) then return false end

    snapshotExistingInventory()
    activeWildTool = nil

    local holdTime = (target.prompt.HoldDuration or 0.45)

    -- Kunci target hingga 3x percobaan agar cangkang rarity tertinggi tidak dilewati akibat delay ping
    for attempt = 1, 3 do
        if not alive or (not env.ShellV10_FarmHigh and not env.ShellV10_FarmLow) then
            return false
        end
        if not (target.shell and target.shell.Parent and target.anchor and target.anchor.Parent) then
            break
        end

        root.CFrame = CFrame.new(target.anchor.Position + Vector3.new(0, 2.2, 0))
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        task.wait(attempt == 1 and 0.22 or 0.14)

        wildPickupWindowUntil = os.clock() + holdTime + 1.2
        triggerPromptOnce(target.prompt)

        local waitEnd = os.clock() + holdTime + 0.55
        while os.clock() < waitEnd do
            if hasActiveWildCarry() then
                return true
            end
            if not (target.shell and target.shell.Parent) or not (target.prompt and target.prompt.Enabled) then
                task.wait(0.12)
                return hasActiveWildCarry()
            end
            task.wait(0.05)
        end
    end

    -- Hanya blacklist singkat jika setelah 3 percobaan target masih gagal diambil
    if target.shell and target.shell.Parent then
        recentlyClaimed[target.shell] = os.clock() + 3.0
    end
    return hasActiveWildCarry()
end

local function executeDeliverToBase()
    local baseCF = getMyPlotCFrame()
    if not baseCF then
        currentStatus = "Plot Base tidak ditemukan!"
        task.wait(0.4)
        return false
    end

    local tool = activeWildTool
    if not tool then return true end

    local attempts = 0
    while alive and (env.ShellV10_FarmHigh or env.ShellV10_FarmLow) and attempts < 14 do
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not (root and hum) then return false end

        if tool.Parent == nil or (attempts > 1 and tool.Parent ~= char) then
            ownedTools[tool] = true
            activeWildTool = nil
            deliveredCount += 1
            return true
        end

        if tool.Parent ~= char and attempts <= 1 then
            pcall(function() hum:EquipTool(tool) end)
        end

        attempts += 1
        currentStatus = "Setor Base: " .. tostring(tool:GetAttribute("Enveloppe") or tool.Name)

        local jx = math.random(-20, 20) / 10
        local jz = math.random(-20, 20) / 10
        local yLift = (attempts % 4 == 0) and 3.5 or 0
        root.CFrame = baseCF * CFrame.new(jx, yLift, jz)
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        hum:Move(Vector3.new(math.random() - 0.5, 0, math.random() - 0.5))

        task.wait(0.25)
    end

    if tool then
        ownedTools[tool] = true
    end
    activeWildTool = nil
    return true
end

task.spawn(function()
    while alive do
        local sortedTargets = getSortedWildShells()
        local farmHigh = (env.ShellV10_FarmHigh == true)
        local farmLow = (env.ShellV10_FarmLow == true)

        if not farmHigh and not farmLow then
            currentStatus = "Idle (Semua toggle OFF)"
            task.wait(0.2)
            continue
        end

        local char = LocalPlayer.Character
        if not (char and char:FindFirstChild("HumanoidRootPart")) then
            currentStatus = "Menunggu karakter..."
            task.wait(0.25)
            continue
        end

        if hasActiveWildCarry() then
            local ok = executeDeliverToBase()
            if ok then
                currentStatus = "Tersimpan di Base!"
            end
            task.wait(0.1)
            continue
        end

        local bestTarget = sortedTargets[1]
        if bestTarget then
            currentStatus = "Ambil #1: " .. bestTarget.label
            executePickup(bestTarget)
        else
            currentStatus = string.format("Menunggu target (>=1M:%d | <1M:%d)", countHighMap, countLowMap)
        end

        task.wait(0.16)
    end
end)

-- ==========================================
-- 6. ANTI-AFK
-- ==========================================
connect(LocalPlayer.Idled, function()
    if not env.ShellV10_AntiAFK then return end
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end)
end)

-- ==========================================
-- 7. MONOCHROME UI: VOID // ROOT (V10)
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
    connect(btn.Activated, fire)
    connect(btn.MouseButton1Click, fire)
end

local targetParent = (gethui and gethui()) or CoreGui
for _, name in ipairs({"VoidRootSpyUI", "VoidRootGui", "GFFShellV10UI", "GFFShellV9UI", "GFFShellV8UI", "GFFShellV7UI", "GFFShellV6UI", "GFFShellV5UI", "GFFShellV4UI", "GFFShellV3UI", "GFFShellUI"}) do
    local old = targetParent:FindFirstChild(name)
    if old then old:Destroy() end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "GFFShellV10UI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local okP = pcall(function() ScreenGui.Parent = targetParent end)
if not okP then ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.fromOffset(286, 445)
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
StatsText.Text = "Setor: 0 | >=1M:0 <1M:0 | Next: -"
StatsText.TextColor3 = Theme.Text
StatsText.TextSize = 9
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

-- SAKLAR 1: MANDIRI KHUSUS >= 1M
createToggle(
    Content,
    "Auto Farm >= 1M (Rarity Tertinggi)",
    "Mandiri: ambil >= 1M urut Rang & Luck tertinggi",
    function() return env.ShellV10_FarmHigh end,
    function(v)
        if v then snapshotExistingInventory() end
        env.ShellV10_FarmHigh = v
    end,
    10
)

-- SAKLAR 2: MANDIRI KHUSUS < 1M
createToggle(
    Content,
    "Auto Farm < 1M (Rarity Tertinggi)",
    "Mandiri: ambil < 1M urut Rang & Luck tertinggi",
    function() return env.ShellV10_FarmLow end,
    function(v)
        if v then snapshotExistingInventory() end
        env.ShellV10_FarmLow = v
    end,
    11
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

local MIN_PRESETS = {
    { label = "$1M+",   val = 1e6 },
    { label = "$10M+",  val = 10e6 },
    { label = "$150M+", val = 150e6 },
    { label = "$1.2B+", val = 1.2e9 },
    { label = "$10B+",  val = 10e9 },
    { label = "$150B+", val = 150e9 },
}

local MinCard = Instance.new("Frame")
MinCard.Size = UDim2.new(1, 0, 0, 64)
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
MinTitle.Text = "FILTER HARGA >= 1M: $1M+"
MinTitle.TextColor3 = Theme.Text
MinTitle.TextSize = 10
MinTitle.TextXAlignment = Enum.TextXAlignment.Left
MinTitle.Parent = MinCard

local presetBtns = {}
local shellToggleUpdaters = {}

local function refreshMinDisplay()
    local cur = math.max(MIN_PRICE_1M, tonumber(env.ShellV10_MinPrice) or MIN_PRICE_1M)
    MinTitle.Text = "FILTER HARGA >= 1M: $" .. formatShort(cur) .. "+"
    for _, item in ipairs(presetBtns) do
        local isSel = (item.val == cur)
        item.btn.BackgroundColor3 = isSel and Theme.Accent or Theme.ButtonBg
        item.btn.TextColor3 = isSel and Theme.AccentContrast or Theme.Text
    end
end

for idx, p in ipairs(MIN_PRESETS) do
    local col = (idx - 1) % 3
    local row = math.floor((idx - 1) / 3)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0.333, -5, 0, 17)
    b.Position = UDim2.new(col * 0.333, 4, 0, 23 + (row * 19))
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
        env.ShellV10_MinPrice = p.val
        refreshMinDisplay()
        for _, entry in ipairs(ShellCatalog) do
            local match = (p.val <= MIN_PRICE_1M) or (entry.price >= p.val)
            env.ShellV10_ShellFilter[entry.key] = match
            if shellToggleUpdaters[entry.key] then
                shellToggleUpdaters[entry.key](match)
            end
        end
    end)
end
refreshMinDisplay()

local SectionHeader = Instance.new("TextLabel")
SectionHeader.Size = UDim2.new(1, 0, 0, 18)
SectionHeader.BackgroundTransparency = 1
SectionHeader.Font = Enum.Font.Code
SectionHeader.Text = "  KATALOG >= 1M (EN / ID • TERTINGGI)"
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
SelectAllBtn.Text = "CENTANG SEMUA / ALL"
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
UnselectAllBtn.Text = "MATIKAN SEMUA / NONE"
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
        local subStr = string.format("R%d | $%s | Luck x%s", entry.rang, formatShort(entry.price), formatShort(entry.luck))
        if entry.rarity ~= "" then
            subStr = subStr .. " • " .. entry.rarity
        end

        local updater = createToggle(
            CatalogContainer,
            entry.display,
            subStr,
            function() return env.ShellV10_ShellFilter[entry.key] ~= false end,
            function(v)
                env.ShellV10_ShellFilter[entry.key] = v
                if v and (tonumber(env.ShellV10_MinPrice) or MIN_PRICE_1M) > entry.price then
                    env.ShellV10_MinPrice = MIN_PRICE_1M
                    refreshMinDisplay()
                end
            end,
            idx
        )
        shellToggleUpdaters[entry.key] = updater
    end
end

bindTap(SelectAllBtn, function()
    env.ShellV10_MinPrice = MIN_PRICE_1M
    refreshMinDisplay()
    for _, entry in ipairs(ShellCatalog) do
        env.ShellV10_ShellFilter[entry.key] = true
        if shellToggleUpdaters[entry.key] then
            shellToggleUpdaters[entry.key](true)
        end
    end
end)

bindTap(UnselectAllBtn, function()
    for _, entry in ipairs(ShellCatalog) do
        env.ShellV10_ShellFilter[entry.key] = false
        if shellToggleUpdaters[entry.key] then
            shellToggleUpdaters[entry.key](false)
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

local function makeDraggable(dragHandle, targetFrame)
    local dragging = false
    local activeInput = nil
    local dragStart = Vector2.zero
    local startOffset = Vector2.zero

    connect(dragHandle.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            activeInput = input
            dragStart = Vector2.new(input.Position.X, input.Position.Y)
            startOffset = Vector2.new(targetFrame.Position.X.Offset, targetFrame.Position.Y.Offset)
        end
    end)

    connect(UserInputService.InputChanged, function(input)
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

    connect(UserInputService.InputEnded, function(input)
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
connect(FloatingChip.InputBegan, function(input)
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

task.spawn(function()
    while alive and ScreenGui.Parent do
        SubtitleLabel.Text = "VOID // ROOT • " .. tostring(currentStatus)
        StatsText.Text = string.format("Setor:%d | >=1M:%d <1M:%d | #1:%s", deliveredCount, countHighMap, countLowMap, topPreviewText)
        task.wait(0.25)
    end
end)

env.VOIDROOT_V10_STOP = function()
    alive = false
    env.ShellV10_FarmHigh = false
    env.ShellV10_FarmLow = false
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    if ScreenGui and ScreenGui.Parent then
        ScreenGui:Destroy()
    end
end

bindTap(CloseBtn, env.VOIDROOT_V10_STOP)
