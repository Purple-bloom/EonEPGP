local addonName, privateTable = ...

-- Database local references
local dbSettings = {}
local dbPlayers = {}
local dbCharacters = {}
local dbRaidRewards = {}
local dbBidPrios = {}
local importResult = {}

local defaults = {
    minRarity = 4,           -- 4 = Epic (Default)
    enableAutolootBoE = false,
    reloadOnSave = true,     -- Default to enabled
    minimapPos = 45          -- Default angle in degrees
}

local rarityMap = {
    [1] = "Common",
    [2] = "Uncommon",
    [3] = "Rare",
    [4] = "Epic",
    [5] = "Legendary"
}

local receivedBids = {}
local bidFrames = {}
local currentItemLink = nil
local currentItemName = nil

-- Backdrop definitions for BackdropTemplate frames
local DIALOG_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true,
    tileSize = 32,
    edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
}

local WIDE_DIALOG_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true,
    tileSize = 32,
    edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

local TEXTBOX_BACKDROP = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

function EonEPGP_ApplyTextBoxBackdrop(frame)
    if frame and frame.SetBackdrop then
        frame:SetBackdrop(TEXTBOX_BACKDROP)
        frame:SetBackdropColor(0, 0, 0, 0.6)
        frame:SetBackdropBorderColor(0.5, 0.5, 0.5, 0.8)
    end
end

function EonEPGP_ApplyBackdrops()
    for _, name in ipairs({ "EonEPGPFrame", "PrioFrame", "EpgpLootInteractFrame" }) do
        local frame = _G[name]
        if frame and frame.SetBackdrop then
            frame:SetBackdrop(DIALOG_BACKDROP)
        end
    end

    for _, name in ipairs({ "EonEPGPConfigFrame", "EonEPGPImportFrame", "EonEPGPEpAwardFrame", "EonEPGPExportFrame" }) do
        local frame = _G[name]
        if frame and frame.SetBackdrop then
            frame:SetBackdrop(WIDE_DIALOG_BACKDROP)
        end
    end

    EonEPGP_ApplyTextBoxBackdrop(_G.EonEPGPImportFrameTextBackground)
    EonEPGP_ApplyTextBoxBackdrop(_G.EonEPGPExportFrameTextBackground)
end

-- Helper for case-insensitive lookup
local function GetPlayerPrio(name)
    if not name then return 0 end
    local lowerName = string.lower(name)
    return importResult[lowerName] or 0
end

local function GetRaidCount()
    if GetNumGroupMembers then
        return IsInRaid() and GetNumGroupMembers() or 0
    end
    return (GetNumRaidMembers and GetNumRaidMembers()) or 0
end

-- ----------------------------------------------------
-- PARSER / IMPORT LOGIC
-- ----------------------------------------------------
function EonEPGP_ImportFromString(input)
    if not input or input == "" then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r Import failed: Text box was empty!")
        return
    end

    input = string.gsub(input, "[\r\n]", "")

    if type(EonEPGPData) ~= "table" then EonEPGPData = {} end
    if type(EonEPGPPrios) ~= "table" then EonEPGPPrios = {} end

    EonEPGPData.settings = EonEPGPData.settings or {}
    EonEPGPData.players = EonEPGPData.players or {}
    EonEPGPData.characters = EonEPGPData.characters or {}
    EonEPGPData.raidRewards = EonEPGPData.raidRewards or {}
    EonEPGPData.bidPrios = EonEPGPData.bidPrios or {}

    for k in pairs(EonEPGPPrios) do
        EonEPGPPrios[k] = nil
    end

    dbSettings = EonEPGPData.settings
    dbPlayers = EonEPGPData.players
    dbCharacters = EonEPGPData.characters
    dbRaidRewards = EonEPGPData.raidRewards
    dbBidPrios = EonEPGPData.bidPrios
    importResult = EonEPGPPrios

    local settingsStr   = string.match(input, "{SETTINGS}([^{}]+)") or ""
    local playersStr    = string.match(input, "{PLAYERS}([^{}]+)") or ""
    local charactersStr = string.match(input, "{CHARACTERS}([^{}]+)") or ""
    local rewardsStr    = string.match(input, "{RAIDREWARDS}([^{}]+)") or ""

    if settingsStr == "" or playersStr == "" or charactersStr == "" or rewardsStr == "" then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r Import failed: Missing required sections in import string.")
        if settingsStr == "" then DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r No Settings found.") end
        if playersStr == "" then DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r No Players found.") end
        if charactersStr == "" then DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r No Characters found.") end
        if rewardsStr == "" then DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r No Rewards found.") end
        return
    end

    for entry in string.gmatch(settingsStr, "([^;]+)") do
        local key, val = string.match(entry, "([^:]+):(%d+%.?%d*)")
        if key and val then
            local numVal = tonumber(val)
            dbSettings[key] = numVal

            if key == "lowminimumprio" then
                dbBidPrios["low"] = numVal
            elseif key == "midminimumprio" then
                dbBidPrios["mid"] = numVal
            elseif key == "highminimumprio" then
                dbBidPrios["high"] = numVal
            end
        end
    end

    local importedPlayerCount = 0
    for entry in string.gmatch(playersStr, "([^;]+)") do
        local pID, epVal, gpVal = string.match(entry, "(%d+):EP:(%d+%.?%d*),GP:(%d+%.?%d*)")
        if pID and epVal and gpVal then
            local numericID = tonumber(pID)
            dbPlayers[numericID] = {
                id = numericID,
                ep = tonumber(epVal),
                gp = tonumber(gpVal)
            }
            importedPlayerCount = importedPlayerCount + 1
        end
    end

    local importedCharCount = 0
    for entry in string.gmatch(charactersStr, "([^;]+)") do
        local pID, charList = string.match(entry, "(%d+):(.+)")
        if pID and charList then
            local numericID = tonumber(pID)
            local playerData = dbPlayers[numericID]

            for singleChar in string.gmatch(charList, "([^,]+)") do
                local charName, roleType = string.match(singleChar, "^(.-)%-([^-]+)$")

                if charName and roleType then
                    charName = string.gsub(charName, "%s+", "")
                    roleType = string.gsub(roleType, "%s+", "")

                    local lowerCharName = string.lower(charName)
                    local isAlt = (string.lower(roleType) ~= "main")

                    dbCharacters[lowerCharName] = {
                        name = charName,
                        playerId = numericID,
                        isAlt = isAlt,
                        role = roleType
                    }

                    if playerData and playerData.gp and playerData.gp > 0 then
                        importResult[lowerCharName] = playerData.ep / playerData.gp
                    else
                        importResult[lowerCharName] = 0
                    end

                    importedCharCount = importedCharCount + 1
                end
            end
        end
    end

    for entry in string.gmatch(rewardsStr, "([^;]+)") do
        local rID, rewardName, val = string.match(entry, "(%d+):(.+)[:,-](%d+)")
        if rID and rewardName and val then
            local numericID = tonumber(rID)
            dbRaidRewards[numericID] = {
                id = numericID,
                name = rewardName,
                value = tonumber(val)
            }
        end
    end

    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[EonEPGP]|r Import Complete! Loaded " .. importedCharCount .. " characters across " .. importedPlayerCount .. " player profiles.")

    if GetRaidCount() > 0 then
        SendChatMessage("New data imported. Whisper \"prio\" to get a reply with your prio.", "RAID")
    end
end

function EonEPGP_ExecuteImport()
    if EonEPGPImportEditBox then
        local text = EonEPGPImportEditBox:GetText()
        EonEPGP_ImportFromString(text)
        EonEPGPImportEditBox:SetText("")
        EonEPGPImportEditBox:ClearFocus()
    end
    if EonEPGPImportFrame then
        EonEPGPImportFrame:Hide()
    end
end

function EonEPGP_ResetData(input)
    EonEPGPData.settings = {}
    EonEPGPData.players = {}
    EonEPGPData.characters = {}
    EonEPGPData.raidRewards = {}
    EonEPGPData.bidPrios = {}
    EonEPGPPrios = {}
    dbSettings = {}
    dbPlayers = {}
    dbCharacters = {}
    dbRaidRewards = {}
    dbBidPrios = {}
    importResult = {}
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[EonEPGP]|r Reset all data. There are no more characters, raidrewards or website settings loaded.")
end

-- ----------------------------------------------------
-- HELPER FUNCTIONS
-- ----------------------------------------------------
local function EonEPGP_GetMinimapRadius()
    local width = (Minimap and Minimap:GetWidth()) or 140
    return (width * 0.5) + 10
end

local function UpdateMinimapButtonPosition(btn, angle)
    if not btn or not Minimap then
        return
    end
    local deg = tonumber(angle)
    if not deg then
        deg = (EonEPGP and EonEPGP.minimapPos) or (defaults and defaults.minimapPos) or 225
    end
    local radius = EonEPGP_GetMinimapRadius()
    local rad = math.rad(deg)
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius

    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function CreateMinimapButton()
    if _G.EonEPGPMinimapButton then
        return _G.EonEPGPMinimapButton
    end

    local btn = CreateFrame("Button", "EonEPGPMinimapButton", Minimap)
    btn:SetSize(33, 33)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
    btn:SetMovable(true)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local icon = btn:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture("Interface\\Icons\\inv_misc_elvencoins")
    icon:SetSize(21, 21)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(56, 56)
    border:SetPoint("CENTER", btn, "CENTER", 11, -12)

    local highlight = btn:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    highlight:SetBlendMode("ADD")
    highlight:SetAllPoints(btn)

    EonEPGP = EonEPGP or {}
    local startAngle = EonEPGP.minimapPos or (defaults and defaults.minimapPos) or 225
    UpdateMinimapButtonPosition(btn, startAngle)

    btn:RegisterForDrag("LeftButton")

    btn:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        self:SetScript("OnUpdate", function(frame)
            local xmin, ymin = Minimap:GetCenter()
            if not xmin or not ymin then
                return
            end
            local xpos, ypos = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale() or 1

            xpos = xpos / scale
            ypos = ypos / scale

            local angle = math.deg(math.atan2(ypos - ymin, xpos - xmin))
            if angle < 0 then
                angle = angle + 360
            end

            EonEPGP.minimapPos = angle
            UpdateMinimapButtonPosition(frame, angle)
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self:UnlockHighlight()
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("EonEPGP")
        GameTooltip:AddLine("Left-click to open EonEPGP settings", 1, 1, 1)
        GameTooltip:AddLine("Drag to move button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    btn:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            local cfg = _G.EonEPGPConfigFrame
            if not cfg then
                DEFAULT_CHAT_FRAME:AddMessage("EonEPGP: Config frame not found (check XML/Lua load errors).")
                return
            end
            if cfg:IsShown() then
                cfg:Hide()
            else
                cfg:Show()
            end
        end
    end)

    return btn
end

function EonEPGP_InitConfigUI()
    if not EonEPGPRarityDropdown or not UIDropDownMenu_Initialize then return end
    UIDropDownMenu_Initialize(EonEPGPRarityDropdown, function(self, level)
        for value = 1, 5 do
            local info = UIDropDownMenu_CreateInfo()
            info.text = rarityMap[value]
            info.value = value
            info.func = function(btn)
                UIDropDownMenu_SetSelectedValue(EonEPGPRarityDropdown, btn.value)
                UIDropDownMenu_SetText(EonEPGPRarityDropdown, rarityMap[btn.value])
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
end

local function LoadConfigIntoUI()
    if not EonEPGPRarityDropdown then return end
    UIDropDownMenu_SetSelectedValue(EonEPGPRarityDropdown, EonEPGP.minRarity)
    UIDropDownMenu_SetText(EonEPGPRarityDropdown, rarityMap[EonEPGP.minRarity])

    EonEPGPAutolootCheck:SetChecked(EonEPGP.enableAutolootBoE)

    if EonEPGPReloadOnSaveCheck then
        local isReloadEnabled = defaults.reloadOnSave
        if EonEPGP.reloadOnSave ~= nil then
            isReloadEnabled = EonEPGP.reloadOnSave
        end
        EonEPGPReloadOnSaveCheck:SetChecked(isReloadEnabled)
    end
end

function EonEPGP_SaveConfig()
    EonEPGP.minRarity = UIDropDownMenu_GetSelectedValue(EonEPGPRarityDropdown) or defaults.minRarity
    EonEPGP.enableAutolootBoE = EonEPGPAutolootCheck:GetChecked() and true or false

    if EonEPGPReloadOnSaveCheck then
        EonEPGP.reloadOnSave = EonEPGPReloadOnSaveCheck:GetChecked() and true or false
    end

    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[EonEPGP]|r Settings saved successfully.")
    EonEPGPConfigFrame:Hide()
end

function EonEPGP_PresenceCheck()
    local numRaidMembers = GetRaidCount()

    if numRaidMembers == 0 then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r Presence check failed: You are not in a raid group.")
        return
    end

    local missingCharacters = {}

    for i = 1, numRaidMembers do
        local unitName = UnitName("raid" .. i)
        if unitName then
            local lowerName = string.lower(unitName)
            local charData = dbCharacters[lowerName]

            if not charData or not charData.playerId then
                table.insert(missingCharacters, unitName)
            end
        end
    end

    if #missingCharacters > 0 then
        local charListStr = table.concat(missingCharacters, ", ")
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000The following characters are not in the system: " .. charListStr .. "|r")
    else
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00All characters are present in the system.|r")
    end
end

function LoadPrioData()
    if type(EonEPGPData) ~= "table" then EonEPGPData = {} end
    if type(EonEPGPPrios) ~= "table" then EonEPGPPrios = {} end

    EonEPGPData.settings = EonEPGPData.settings or {}
    EonEPGPData.players = EonEPGPData.players or {}
    EonEPGPData.characters = EonEPGPData.characters or {}
    EonEPGPData.raidRewards = EonEPGPData.raidRewards or {}
    EonEPGPData.bidPrios = EonEPGPData.bidPrios or {}

    dbSettings = EonEPGPData.settings
    dbPlayers = EonEPGPData.players
    dbCharacters = EonEPGPData.characters
    dbRaidRewards = EonEPGPData.raidRewards
    dbBidPrios = EonEPGPData.bidPrios

    importResult = EonEPGPPrios
end

local mainFrame = CreateFrame("Frame")
mainFrame:RegisterEvent("ADDON_LOADED")

mainFrame:SetScript("OnEvent", function(self, event, loadedAddon)
    if loadedAddon == addonName then
        if type(EonEPGPData) ~= "table" then EonEPGPData = {} end
        if EonEPGP == nil then EonEPGP = {} end

        EonEPGPData.actionLog = EonEPGPData.actionLog or EonEPGPActionLog or ""
        EonEPGPData.lastActionExport = EonEPGPData.lastActionExport or EonEPGPLastActionExport or ""

        EonEPGPActionLog = EonEPGPData.actionLog
        EonEPGPLastActionExport = EonEPGPData.lastActionExport

        for key, val in pairs(defaults) do
            if EonEPGP[key] == nil then
                EonEPGP[key] = val
            end
        end

        EonEPGP_ApplyBackdrops()
        LoadPrioData()
        CreateMinimapButton()
        EonEPGP_InitConfigUI()

        if EonEPGPConfigFrame then
            EonEPGPConfigFrame:SetScript("OnShow", LoadConfigIntoUI)
        end

        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[EonEPGP]|r loaded.")
    end
end)

local GetRaidMembers = function()
    local raidMembers = {}
    for i = 1, GetRaidCount() do
        local name = UnitName("raid" .. i)
        if name and UnitIsConnected("raid" .. i) then
            table.insert(raidMembers, name)
        end
    end
    table.sort(raidMembers, function(a, b)
        local prioA = GetPlayerPrio(a)
        local prioB = GetPlayerPrio(b)
        return prioA > prioB
    end)
    return raidMembers
end

local ShowImportField = function()
    EonEPGPImportFrame:Show()
    EonEPGPImportEditBox:SetText("")
    EonEPGPImportEditBox:HighlightText()
    EonEPGPImportEditBox:SetFocus()
end

local PrintAllPrios = function()
    local raidMembers = GetRaidMembers()

    local printString = ""
    local maxMsgLen = 256
    local bufferLen = 30
    for _, character in pairs(raidMembers) do
        local prioNotNil = GetPlayerPrio(character)
        printString = printString .. "<" .. character .. ":" .. string.format("%.2f", prioNotNil) .. "> "
        if string.len(printString) >= maxMsgLen - bufferLen then
            SendChatMessage(printString, "RAID")
            printString = ""
        end
    end
    if printString ~= "" then
        SendChatMessage(printString, "RAID")
    end
end

local ShowRaidMembers = function()
    local raidMembers = GetRaidMembers()
    table.sort(raidMembers)
    StaticPopupDialogs["RAIDMEMBERS_OUTPUT"] = {
        text = "All currently logged in raid members:",
        button1 = "Okay",
        button2 = "Cancel",
        hasEditBox = true,
        maxLetters = 2000,
        OnAccept = function(self)
            local editBox = self.editBox or _G[self:GetName() .. "EditBox"]
            if editBox then editBox:SetText("") end
        end,
        EditBoxOnEnterPressed = function(self)
            self:SetText("")
            self:GetParent():Hide()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
    }
    local dialog = StaticPopup_Show("RAIDMEMBERS_OUTPUT")
    if dialog then
        dialog.data = table.concat(raidMembers, ", ")
        local editBox = dialog.editBox or _G[dialog:GetName() .. "EditBox"]
        if editBox then editBox:SetText(dialog.data) end
    end
end

local ShowPrio = function()
    local raidMembers = GetRaidMembers()

    local text = ""
    for _, character in pairs(raidMembers) do
        local prioNotNil = GetPlayerPrio(character)
        text = text .. character .. ": " .. string.format("%.2f", prioNotNil) .. "\n"
    end
    PrioText:SetText(text)
    PrioFrame:Show()
end

function Prio_Hide()
    PrioFrame:Hide()
end

local matchTable = {
    ["ms low"] = "MS LOW", ["low"] = "MS LOW", ["min"] = "MS LOW", ["ms min"] = "MS LOW",
    ["ms mid"] = "MS MID", ["mid"] = "MS MID", ["medium"] = "MS MID", ["med"] = "MS MID", ["ms med"] = "MS MID",
    ["ms high"] = "MS HIGH", ["high"] = "MS HIGH", ["max"] = "MS HIGH", ["ms max"] = "MS HIGH",
    ["os low"] = "OS LOW", ["os min"] = "OS LOW",
    ["os mid"] = "OS MID", ["os medium"] = "OS MID",
    ["os high"] = "OS HIGH", ["os max"] = "OS HIGH",
}

local bidPriorityOrder = {
    ["MS HIGH"] = 1,
    ["MS MID"] = 2,
    ["MS LOW"] = 3,
    ["OS HIGH"] = 4,
    ["OS MID"] = 5,
    ["OS LOW"] = 6,
}

function EonEPGP_OnLoad(self)
    local frame = self or _G.EonEPGPFrame
    if frame then
        frame:RegisterEvent("CHAT_MSG_ADDON")
        frame:RegisterEvent("CHAT_MSG_WHISPER")
    end
end

function EonEPGP_UpdateWindow()
    local sortedEntries = {}
    for player, bidPriority in pairs(receivedBids) do
        local importedPrio = GetPlayerPrio(player)
        table.insert(sortedEntries, { name = player, bidPriority = bidPriority, prio = importedPrio })
    end

    table.sort(sortedEntries, function(a, b)
        if a.bidPriority == b.bidPriority then
            return a.prio > b.prio
        end
        return bidPriorityOrder[a.bidPriority] < bidPriorityOrder[b.bidPriority]
    end)

    local rowOffset = 20
    local rowPosition = -30
    for _, character in ipairs(sortedEntries) do
        local rowFrame = bidFrames[character.name]
        rowFrame:SetPoint("TOPLEFT", EonEPGPFrame, "TOPLEFT", 10, rowPosition)
        rowFrame:Show()
        rowPosition = rowPosition - rowOffset
    end

    EonEPGPFrame:Show()
end

-- LOOT WINDOW
local lootRows = {}
local activeLoot = {}

local function GetValidatedBid(playerName, originalBid)
    if not originalBid then return nil, "INVALID", false, nil end

    local lowerName = string.lower(playerName)
    local charData = dbCharacters[lowerName]
    local isAlt = charData and charData.isAlt or false
    local isOS = (string.find(originalBid, "^OS") or isAlt)

    local highThresh = dbBidPrios["high"] or 0
    local midThresh  = dbBidPrios["mid"] or 0
    local lowThresh  = dbBidPrios["low"] or 0

    local currentPrio = GetPlayerPrio(playerName)
    local prefix = isOS and "OS " or "MS "
    local changeReason = nil

    if isAlt and string.find(originalBid, "^MS") then
        changeReason = "Alt character (converted to OS)"
    end

    if string.find(originalBid, "HIGH") then
        if currentPrio >= highThresh then
            return prefix .. "HIGH", "HIGH", isOS, changeReason
        elseif currentPrio >= midThresh then
            local reason = "Downgraded from HIGH to MID (Prio " .. string.format("%.2f", currentPrio) .. " < " .. highThresh .. ")"
            changeReason = changeReason and (changeReason .. " & " .. reason) or reason
            return prefix .. "MID", "MID", isOS, changeReason
        elseif currentPrio >= lowThresh then
            local reason = "Downgraded from HIGH to LOW (Prio " .. string.format("%.2f", currentPrio) .. " < " .. midThresh .. ")"
            changeReason = changeReason and (changeReason .. " & " .. reason) or reason
            return prefix .. "LOW", "LOW", isOS, changeReason
        else
            return nil, "INVALID", isOS, "Insufficient Prio (" .. string.format("%.2f", currentPrio) .. " < " .. lowThresh .. ")"
        end
    end

    if string.find(originalBid, "MID") then
        if currentPrio >= midThresh then
            return prefix .. "MID", "MID", isOS, changeReason
        elseif currentPrio >= lowThresh then
            local reason = "Downgraded from MID to LOW (Prio " .. string.format("%.2f", currentPrio) .. " < " .. midThresh .. ")"
            changeReason = changeReason and (changeReason .. " & " .. reason) or reason
            return prefix .. "LOW", "LOW", isOS, changeReason
        else
            return nil, "INVALID", isOS, "Insufficient Prio (" .. string.format("%.2f", currentPrio) .. " < " .. lowThresh .. ")"
        end
    end

    if string.find(originalBid, "LOW") then
        if currentPrio >= lowThresh then
            return prefix .. "LOW", "LOW", isOS, changeReason
        else
            return nil, "INVALID", isOS, "Insufficient Prio (" .. string.format("%.2f", currentPrio) .. " < " .. lowThresh .. ")"
        end
    end

    return nil, "INVALID", isOS, "Invalid Bid"
end

function EonEPGP_Award(playerName)
    local effectiveBid = receivedBids[playerName]
    if not effectiveBid then return end
    if not currentItemLink then
        currentItemLink = "Unknown"
        currentItemName = "Unknown"
    end

    local prioNotNil = GetPlayerPrio(playerName)
    SendChatMessage(playerName .. " receives " .. currentItemLink .. " for " .. effectiveBid .. " with a current prio of " .. string.format("%.2f", prioNotNil) .. ". ", "RAID_WARNING", nil, nil)

    local bidTypeToID = {
        ["MS LOW"] = 1, ["MS MID"] = 2, ["MS HIGH"] = 3,
        ["OS LOW"] = 4, ["OS MID"] = 5, ["OS HIGH"] = 6
    }
    local bidTypeId = bidTypeToID[effectiveBid] or 1

    local gpEntry = "{GP}" .. bidTypeId .. ";" .. playerName .. ";" .. (currentItemName or "Unknown")
    local existingLog = (EonEPGPData and EonEPGPData.actionLog) or EonEPGPActionLog or ""
    if existingLog == "" then
        existingLog = gpEntry
    else
        existingLog = existingLog .. gpEntry
    end
    EonEPGPActionLog = existingLog
    if EonEPGPData then EonEPGPData.actionLog = existingLog end

    local costTier = "low"
    if string.find(effectiveBid, "MID") then
        costTier = "mid"
    elseif string.find(effectiveBid, "HIGH") then
        costTier = "high"
    end

    local isOS = string.find(effectiveBid, "^OS") and true or false

    local lowerName = string.lower(playerName)
    local charData = dbCharacters[lowerName]
    if charData and charData.playerId then
        local playerData = dbPlayers[charData.playerId]
        if playerData then
            local costKey = costTier .. "cost"
            local baseGpCost = dbSettings[costKey] or 0
            local finalGpCost = baseGpCost

            if isOS then
                local discountPercent = dbSettings["offspecgpdiscount"] or 0
                finalGpCost = baseGpCost * (1 - (discountPercent / 100))
            end

            playerData.gp = (playerData.gp or 0) + finalGpCost

            if playerData.gp > 0 then
                importResult[lowerName] = playerData.ep / playerData.gp
            end

            local osMsg = isOS and " [OS Discount Applied]" or ""
            DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[EonEPGP]|r " .. playerName .. " awarded +" .. finalGpCost .. " GP (" .. costTier .. ")" .. osMsg .. ". New GP: " .. playerData.gp)
        end
    end

    for i, itemData in ipairs(activeLoot) do
        if itemData.link == currentItemLink then
            table.remove(activeLoot, i)
            break
        end
    end

    EonEPGP_ClearEntries()
    EonEPGP_RefreshLootList()
end

function EonEPGP_RefreshLootList()
    EonEPGP_HideAllItemRows()

    for i, itemData in ipairs(activeLoot) do
        CreateLootRow(itemData.slot, itemData.name, itemData.tex, itemData.link, i)
    end

    EpgpLootInteractFrame:Show()
end

function EonEPGP_StartBidding(slot, link, name)
    SendChatMessage("BID NOW FOR " .. link, "RAID_WARNING", nil, nil)

    local title = _G.EonEPGPTitle
    if title then
        title:SetText("Bidding: " .. link)
    end

    currentItemLink = link
    currentItemName = name
end

function CreateLootRow(slotIndex, itemName, itemTexture, itemLink, displayIndex)
    local f = lootRows[displayIndex]

    if not f then
        f = CreateFrame("Button", "EpgpLootRow" .. displayIndex, EpgpLootInteractFrame, "EpgpLootItemTemplate")
        table.insert(lootRows, f)
    end
    f:ClearAllPoints()
    if displayIndex == 1 then
        f:SetPoint("TOPLEFT", EpgpLootInteractFrame, "TOPLEFT", 10, -35)
    else
        f:SetPoint("TOPLEFT", lootRows[displayIndex - 1], "BOTTOMLEFT", 0, -5)
    end

    f.itemSlot = slotIndex
    f.itemLink = itemLink
    f.itemName = itemName

    if f.Text then f.Text:SetText(itemLink or itemName) end
    if f.Icon then f.Icon:SetTexture(itemTexture) end

    f:Show()
end

local scannerTooltip = CreateFrame("GameTooltip", "MyBoPScannerTooltip", nil, "GameTooltipTemplate")
scannerTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")

local function IsItemLinkBoP(itemLink)
    if not itemLink then return false end

    scannerTooltip:ClearLines()
    scannerTooltip:SetHyperlink(itemLink)

    for i = 1, scannerTooltip:NumLines() do
        local line = _G["MyBoPScannerTooltipTextLeft" .. i]
        if line and line:GetText() == ITEM_BIND_ON_PICKUP then
            return true
        end
    end

    return false
end

local function EonEPGP_GetLootMethod()
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local method = C_PartyInfo.GetLootMethod()
        if type(method) == "table" then
            return method.lootMethod or method.method, method.masterLooterPartyID
        end
        return method, nil
    end

    if GetLootMethod then
        return GetLootMethod()
    end

    -- Fallback for clients where Master Looter API is removed/hidden
    return "master", 0
end

function EonEPGP_OnLootOpen()
    activeLoot = {}
    local numItems = GetNumLootItems()
    if numItems > 0 then
        local method, masterlooterPartyID = EonEPGP_GetLootMethod()
        local isMasterLooter = (method == "master" and (masterlooterPartyID == 0 or masterlooterPartyID == nil))
        if isMasterLooter then
            EonEPGP_HideAllItemRows()

            local displayCount = 0
            local minRarityThreshold = EonEPGP and EonEPGP.minRarity or defaults.minRarity

            for i = 1, numItems do
                local texture, name, qty, quality = GetLootSlotInfo(i)
                local isCoin = LootSlotIsCoin and LootSlotIsCoin(i)
                if not isCoin then
                    local link = GetLootSlotLink(i)
                    local isItemBoP = IsItemLinkBoP(link)

                    if isItemBoP or not (EonEPGP and EonEPGP.enableAutolootBoE) then
                        if quality and quality >= minRarityThreshold then
                            displayCount = displayCount + 1
                            CreateLootRow(i, name, texture, link, displayCount)
                            table.insert(activeLoot, { slot = displayCount, name = name, tex = texture, link = link })
                        end
                    elseif GetMasterLootCandidate and GiveMasterLoot then
                        for raidMemberIndex = 1, GetRaidCount() do
                            if GetMasterLootCandidate(raidMemberIndex) == UnitName("player") then
                                GiveMasterLoot(i, raidMemberIndex)
                            end
                        end
                    end
                end
            end
            if displayCount > 0 then
                EpgpLootInteractFrame:Show()
            end
        end
    end
end

function EonEPGP_HideAllItemRows()
    for _, frame in ipairs(lootRows) do
        frame:Hide()
    end
end

function EonEPGP_CloseItemFrame()
    EpgpLootInteractFrame:Hide()
    EonEPGP_HideAllItemRows()

    local shouldReload = defaults.reloadOnSave
    if EonEPGP and EonEPGP.reloadOnSave ~= nil then
        shouldReload = EonEPGP.reloadOnSave
    end

    if shouldReload then
        ReloadUI()
    end
end

function EonEPGP_ClearEntries()
    receivedBids = {}
    for _, rowFrame in pairs(bidFrames) do
        rowFrame:Hide()
    end
    EonEPGPFrame:Hide()
end

function EonEPGP_InitRaidRewardDropdown()
    if not EonEPGPRaidRewardDropdown or not UIDropDownMenu_Initialize then return end
    UIDropDownMenu_Initialize(EonEPGPRaidRewardDropdown, function(self, level)
        for _, rewardData in pairs(dbRaidRewards) do
            local info = UIDropDownMenu_CreateInfo()
            local text = rewardData.name .. " (" .. rewardData.value .. " EP)"
            local value = rewardData.id

            info.text = text
            info.value = value
            info.func = function()
                UIDropDownMenu_SetSelectedValue(EonEPGPRaidRewardDropdown, value)
                UIDropDownMenu_SetText(EonEPGPRaidRewardDropdown, text)
            end

            UIDropDownMenu_AddButton(info, level)
        end
    end)
end

function EonEPGP_OpenEpAwardFrame()
    EonEPGP_InitRaidRewardDropdown()

    local firstRewardKey, reward = next(dbRaidRewards)
    if firstRewardKey and reward then
        local displayText = reward.name .. " (" .. reward.value .. " EP)"
        UIDropDownMenu_SetSelectedValue(EonEPGPRaidRewardDropdown, reward.id)
        UIDropDownMenu_SetText(EonEPGPRaidRewardDropdown, displayText)
    else
        UIDropDownMenu_SetSelectedValue(EonEPGPRaidRewardDropdown, nil)
        UIDropDownMenu_SetText(EonEPGPRaidRewardDropdown, "No Rewards Found")
    end

    EonEPGPEpAwardFrame:Show()
end

function EonEPGP_AwardRaidReward()
    local selectedRewardId = UIDropDownMenu_GetSelectedValue(EonEPGPRaidRewardDropdown)
    if not selectedRewardId or not dbRaidRewards[selectedRewardId] then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r Please select a valid Raid Reward first.")
        return
    end

    local rewardData = dbRaidRewards[selectedRewardId]
    local epValue = rewardData.value
    local numRaidMembers = GetRaidCount()

    if numRaidMembers == 0 then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r You are not in a raid group.")
        return
    end

    local awardedCount = 0
    local raidMemberNames = {}
    local seenPlayers = {}

    for i = 1, numRaidMembers do
        local unitName = UnitName("raid" .. i)
        if unitName then
            table.insert(raidMemberNames, unitName)
            local lowerName = string.lower(unitName)
            local charData = dbCharacters[lowerName]

            if not charData then
                DEFAULT_CHAT_FRAME:AddMessage("|cffff0000Character in the raid encountered that does not exist in the EPGP system yet. Please export any stored changes to the website, add the new character/player, and re-import. NO EP WAS GIVEN OUT.|r")
                return
            end
            if seenPlayers[charData.playerId] then
                DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP] A player was found twice in the raid (meaning there are two characters in the raid mapping to the same player). EP will only be awarded ONCE per player. Duplicate character: " .. unitName .. ".|r")
            end
            seenPlayers[charData.playerId] = true
        end
    end

    for i = 1, numRaidMembers do
        local unitName = UnitName("raid" .. i)
        if unitName then
            local lowerName = string.lower(unitName)
            local charData = dbCharacters[lowerName]

            local playerData = dbPlayers[charData.playerId]
            if playerData then
                playerData.ep = (playerData.ep or 0) + epValue

                if playerData.gp and playerData.gp > 0 then
                    importResult[lowerName] = playerData.ep / playerData.gp
                end

                awardedCount = awardedCount + 1
            end
        end
    end

    local charListStr = table.concat(raidMemberNames, ",")
    local epEntry = "{EP}" .. selectedRewardId .. ";" .. charListStr

    local existingLog = (EonEPGPData and EonEPGPData.actionLog) or EonEPGPActionLog or ""
    if existingLog == "" then
        existingLog = epEntry
    else
        existingLog = existingLog .. epEntry
    end

    EonEPGPActionLog = existingLog
    if EonEPGPData then EonEPGPData.actionLog = existingLog end

    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[EonEPGP]|r Awarded " .. epValue .. " EP (" .. rewardData.name .. ") to " .. awardedCount .. " raid members.")
    SendChatMessage("Awarded " .. epValue .. " EP for " .. rewardData.name .. " to all raid members.", "RAID")
end

function EonEPGP_OnEvent(self, event, message, sender)
    if event ~= "CHAT_MSG_WHISPER" then return end
    if not message or not sender then return end

    local lowerMessage = string.lower(message)

    if lowerMessage == "prio" then
        local prioNotNil = GetPlayerPrio(sender)
        SendChatMessage("Prio for " .. sender .. ": " .. string.format("%.2f", prioNotNil), "WHISPER", nil, sender)
        return
    end

    if lowerMessage == "howto" then
        SendChatMessage("EPGP works by awarding items based on Prio. Prio is calculated by dividing your Effort Points (EP) by your Gear Points (GP).", "WHISPER", nil, sender)
        SendChatMessage("In order to bid you need to whisper MS LOW, MS MID or MS HIGH to me. Alternatively you can Whisper OS LOW, OS MID or OS HIGH for offspec bids.", "WHISPER", nil, sender)
        SendChatMessage("The highest prio in the highest bid category wins.", "WHISPER", nil, sender)
        return
    end

    for bidWhispered, rawBidValue in pairs(matchTable) do
        if string.find(lowerMessage, "^" .. bidWhispered) then
            local effectiveBid, costTier, isOS, changeReason = GetValidatedBid(sender, rawBidValue)

            if not effectiveBid then
                SendChatMessage("[EonEPGP] Your bid was rejected (" .. (changeReason or "Insufficient Prio") .. ").", "WHISPER", nil, sender)
                return
            end

            receivedBids[sender] = effectiveBid
            local calculatedPrio = GetPlayerPrio(sender)
            local prioDisplay = string.format("%.2f", calculatedPrio)

            local rowName = "BidRow" .. sender
            local row = bidFrames[sender] or CreateFrame("Frame", rowName, EonEPGPFrame, "RowTemplate")

            row.playerName = sender
            row.nameText = _G[rowName .. "Name"]
            row.bidText  = _G[rowName .. "Bid"]
            row.prioText = _G[rowName .. "Prio"]

            row.nameText:SetText(sender)
            row.bidText:SetText(effectiveBid .. ":")
            row.prioText:SetText(prioDisplay)

            bidFrames[sender] = row
            EonEPGP_UpdateWindow()

            if changeReason then
                SendChatMessage("[EonEPGP] Your bid was adjusted to " .. effectiveBid .. " (" .. changeReason .. ").", "WHISPER", nil, sender)
            else
                SendChatMessage("[EonEPGP] Your bid (" .. effectiveBid .. ") has been accepted.", "WHISPER", nil, sender)
            end
            return
        end
    end
end

function slashShowActionExport()
    local currentLog = (EonEPGPData and EonEPGPData.actionLog) or EonEPGPActionLog

    if not currentLog or currentLog == "" then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r No action export data available.")
        return
    end

    EonEPGPLastActionExport = currentLog
    if EonEPGPData then EonEPGPData.lastActionExport = currentLog end

    EonEPGPExportEditBox:SetText(currentLog)
    EonEPGPExportFrame:Show()
    EonEPGPExportEditBox:HighlightText()
    EonEPGPExportEditBox:SetFocus()

    EonEPGPActionLog = ""
    if EonEPGPData then EonEPGPData.actionLog = "" end
end

function slashShowLastActionExport()
    local lastLog = (EonEPGPData and EonEPGPData.lastActionExport) or EonEPGPLastActionExport

    if not lastLog or lastLog == "" then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[EonEPGP]|r No previous action export backup available.")
        return
    end

    EonEPGPExportEditBox:SetText(lastLog)
    EonEPGPExportFrame:Show()
    EonEPGPExportEditBox:HighlightText()
    EonEPGPExportEditBox:SetFocus()
end

function EonEPGP_OnExportFrameHide()
    if EonEPGPExportEditBox then
        EonEPGPExportEditBox:SetText("")
    end
end

local ShowHelp = function()
    DEFAULT_CHAT_FRAME:AddMessage("/pimp --- prio import using the import string supplied by the website.")
    DEFAULT_CHAT_FRAME:AddMessage("/pap --- print all prios of people currently in your raid")
    DEFAULT_CHAT_FRAME:AddMessage("/getRaidMembers --- print list of all Characters currently in raid")
    DEFAULT_CHAT_FRAME:AddMessage("/prio --- display window with prio of all people in raid (very scuffed)")
    DEFAULT_CHAT_FRAME:AddMessage("/gpexport --- shows you the gp export text window again if you closed it too early accidentally")
end

SLASH_EonEPGPHELP1 = "/EonEPGP"
SlashCmdList.EonEPGPHELP = ShowHelp

SLASH_PRIOIMPORT1 = "/pimp"
SlashCmdList.PRIOIMPORT = ShowImportField

SLASH_PRIOPRINT1 = "/pap"
SlashCmdList.PRIOPRINT = PrintAllPrios

SLASH_GETRAID1 = "/getRaidMembers"
SlashCmdList.GETRAID = ShowRaidMembers

SLASH_SHOWPRIO1 = "/prio"
SlashCmdList.SHOWPRIO = ShowPrio