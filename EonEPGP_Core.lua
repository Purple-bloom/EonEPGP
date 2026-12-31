local addonName, ns = ...

ns.DEFAULTS = {
    minRarity = 4,           -- 4 = Epic (Default)
    enableAutolootBoE = true,
    enableAutolootBoP = false,
    minimapPos = 45          -- Default angle in degrees
}

ns.RARITY_LABELS = {
    [1] = "Common",
    [2] = "Uncommon",
    [3] = "Rare",
    [4] = "Epic",
    [5] = "Legendary"
}

ns.BID_PRIORITY_ORDER = {
    ["MS HIGH"] = 1,
    ["MS MID"] = 2,
    ["MS LOW"] = 3,
    ["OS HIGH"] = 4,
    ["OS MID"] = 5,
    ["OS LOW"] = 6,
}

ns.BID_TYPE_IDS = {
    ["MS LOW"] = 1, ["MS MID"] = 2, ["MS HIGH"] = 3,
    ["OS LOW"] = 4, ["OS MID"] = 5, ["OS HIGH"] = 6,
}

-- Shared runtime database references
ns.db = {
    settings = {},
    players = {},
    characters = {},
    raidRewards = {},
    bidPrios = {},
    prios = {},
}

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

function ns.getFullName(unit)
    local firstName, lastName = UnitName(unit)
    return firstName.." "..lastName
end

function ns.Print(msg, isError)
    local prefix = isError and "|cffff0000[EonEPGP]|r " or "|cff00ff00[EonEPGP]|r "
    DEFAULT_CHAT_FRAME:AddMessage(prefix .. tostring(msg))
end

function ns.GetRaidCount()
    if GetNumGroupMembers then
        return IsInRaid() and GetNumGroupMembers() or 0
    end
    return (GetNumRaidMembers and GetNumRaidMembers()) or 0
end

function ns.GetPlayerPrio(playerName)
    if not playerName then return 0 end
    return ns.db.prios[string.lower(playerName)] or 0
end

function ns.RecalculatePlayerPrio(lowerCharName, playerData)
    if not playerData then return end
    if playerData.gp and playerData.gp > 0 then
        ns.db.prios[lowerCharName] = (playerData.ep or 0) / playerData.gp
    else
        ns.db.prios[lowerCharName] = 0
    end
end

local COMM_PREFIX = "EonEPGP_LOG"
local MAX_CHUNK_SIZE = 240 -- Leaves room below the 255-byte addon message limit

local function BroadcastLogEntry(entry)
    if not IsInRaid() then return end

    local len = #entry
    for i = 1, len, MAX_CHUNK_SIZE do
        local chunk = string.sub(entry, i, i + MAX_CHUNK_SIZE - 1)
        C_ChatInfo.SendAddonMessage(COMM_PREFIX, chunk, "RAID")
    end
end

function ns.AppendActionLog(entry)
    if not entry or entry == "" then return end

    local existing = (EonEPGPData and EonEPGPData.actionLog) or EonEPGPActionLog or ""
    local updated = (existing == "") and entry or (existing .. entry)
    EonEPGPActionLog = updated
    if EonEPGPData then
        EonEPGPData.actionLog = updated
    end

    BroadcastLogEntry(entry)
end

function ns.BindDatabaseTables(wipePrios)
    if type(EonEPGPData) ~= "table" then EonEPGPData = {} end
    if type(EonEPGPPrios) ~= "table" then EonEPGPPrios = {} end

    EonEPGPData.settings = EonEPGPData.settings or {}
    EonEPGPData.players = EonEPGPData.players or {}
    EonEPGPData.characters = EonEPGPData.characters or {}
    EonEPGPData.raidRewards = EonEPGPData.raidRewards or {}
    EonEPGPData.bidPrios = EonEPGPData.bidPrios or {}

    if wipePrios then
        for k in pairs(EonEPGPPrios) do
            EonEPGPPrios[k] = nil
        end
    end

    ns.db.settings = EonEPGPData.settings
    ns.db.players = EonEPGPData.players
    ns.db.characters = EonEPGPData.characters
    ns.db.raidRewards = EonEPGPData.raidRewards
    ns.db.bidPrios = EonEPGPData.bidPrios
    ns.db.prios = EonEPGPPrios
end

function ns.ApplyTextBoxBackdrop(frame)
    if frame and frame.SetBackdrop then
        frame:SetBackdrop(TEXTBOX_BACKDROP)
        frame:SetBackdropColor(0, 0, 0, 0.6)
        frame:SetBackdropBorderColor(0.5, 0.5, 0.5, 0.8)
    end
end

function ns.ApplyBackdrops()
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

    ns.ApplyTextBoxBackdrop(_G.EonEPGPImportFrameTextBackground)
    ns.ApplyTextBoxBackdrop(_G.EonEPGPExportFrameTextBackground)
end

function ns.GetSortedRaidMembers()
    local members = {}
    for i = 1, ns.GetRaidCount() do
        local name = ns.getFullName("raid" .. i)
        if name and UnitIsConnected("raid" .. i) then
            table.insert(members, name)
        end
    end
    table.sort(members, function(a, b)
        return ns.GetPlayerPrio(a) > ns.GetPlayerPrio(b)
    end)
    return members
end

function ns.EvaluateBid(playerName, originalBid)
    if not originalBid then return nil, "INVALID", false, nil end

    local lowerName = string.lower(playerName)
    local charData = ns.db.characters[lowerName]
    local isAlt = charData and charData.isAlt or false
    local isOS = string.find(originalBid, "^OS") or isAlt

    local highThresh = ns.db.bidPrios.high or 0
    local midThresh  = ns.db.bidPrios.mid or 0
    local lowThresh  = ns.db.bidPrios.low or 0

    local currentPrio = ns.GetPlayerPrio(playerName)
    local prefix = isOS and "OS " or "MS "
    local changeReason = nil

    if isAlt and string.find(originalBid, "^MS") then
        changeReason = "Alt character (converted to OS)"
    end

    local function downgradeOrReject(tier)
        if tier == "HIGH" then
            if currentPrio >= highThresh then return prefix .. "HIGH", "HIGH", isOS, changeReason end
            if currentPrio >= midThresh then
                local reason = "Downgraded from "..originalBid.." to MID (Prio " .. string.format("%.2f", currentPrio) .. " < " .. highThresh .. ")"
                changeReason = changeReason and (changeReason .. " & " .. reason) or reason
                return prefix .. "MID", "MID", isOS, changeReason
            end
            return downgradeOrReject("MID")
        elseif tier == "MID" then
            if currentPrio >= midThresh then return prefix .. "MID", "MID", isOS, changeReason end
            if currentPrio >= lowThresh then
                local reason = "Downgraded from "..originalBid.." to LOW (Prio " .. string.format("%.2f", currentPrio) .. " < " .. midThresh .. ")"
                changeReason = changeReason and (changeReason .. " & " .. reason) or reason
                return prefix .. "LOW", "LOW", isOS, changeReason
            end
            return nil, "INVALID", isOS, "Insufficient Prio (" .. string.format("%.2f", currentPrio) .. " < " .. lowThresh .. ")"
        elseif tier == "LOW" then
            if currentPrio >= lowThresh then return prefix .. "LOW", "LOW", isOS, changeReason end
            return nil, "INVALID", isOS, "Insufficient Prio (" .. string.format("%.2f", currentPrio) .. " < " .. lowThresh .. ")"
        end
        return nil, "INVALID", isOS, "Invalid Bid"
    end

    if string.find(originalBid, "HIGH") then return downgradeOrReject("HIGH") end
    if string.find(originalBid, "MID")  then return downgradeOrReject("MID") end
    if string.find(originalBid, "LOW")  then return downgradeOrReject("LOW") end
    return nil, "INVALID", isOS, "Invalid Bid"
end

function ns.AwardItemToPlayer(playerName, effectiveBid, itemLink, itemName)
    if not effectiveBid then return end

    local safeLink = itemLink or "Unknown"
    local safeName = itemName or "Unknown"
    local prio = ns.GetPlayerPrio(playerName)

    SendChatMessage(
        playerName .. " receives " .. safeLink .. " for " .. effectiveBid .. " with a current prio of " .. string.format("%.2f", prio) .. ". ",
        "RAID_WARNING", nil, nil
    )

    local bidTypeId = ns.BID_TYPE_IDS[effectiveBid] or 1
    ns.AppendActionLog("{GP}" .. bidTypeId .. ";" .. playerName .. ";" .. safeName)

    local costTier = string.find(effectiveBid, "MID") and "mid"
        or (string.find(effectiveBid, "HIGH") and "high" or "low")
    local isOS = string.find(effectiveBid, "^OS") and true or false

    local lowerName = string.lower(playerName)
    local charData = ns.db.characters[lowerName]
    if charData and charData.playerId then
        local playerData = ns.db.players[charData.playerId]
        if playerData then
            local baseCost = ns.db.settings[costTier .. "cost"] or 0
            local finalCost = baseCost
            if isOS then
                local discount = ns.db.settings.offspecgpdiscount or 0
                finalCost = baseCost * (1 - (discount / 100))
            end

            playerData.gp = (playerData.gp or 0) + finalCost
            ns.RecalculatePlayerPrio(lowerName, playerData)

            local osTag = isOS and " [OS Discount Applied]" or ""
            ns.Print(playerName .. " awarded +" .. finalCost .. " GP (" .. costTier .. ")" .. osTag .. ". New GP: " .. playerData.gp)
        end
    end
end

function ns.AwardRaidReward(rewardId)
    local rewardData = rewardId and ns.db.raidRewards[rewardId]
    if not rewardData then
        ns.Print("Please select a valid Raid Reward first.", true)
        return
    end

    local raidCount = ns.GetRaidCount()
    if raidCount == 0 then
        ns.Print("You are not in a raid group.", true)
        return
    end

    local raidMemberNames = {}
    local seenPlayers = {}

    for i = 1, raidCount do
        local unitName = ns.getFullName("raid" .. i)
        if unitName then
            table.insert(raidMemberNames, unitName)
            local charData = ns.db.characters[string.lower(unitName)]
            if not charData then
                ns.Print("Character in the raid encountered that does not exist in the EPGP system yet. Please export any stored changes to the website, add the new character/player, and re-import. NO EP WAS GIVEN OUT.", true)
                return
            end
            if seenPlayers[charData.playerId] then
                ns.Print("A player was found twice in the raid. EP will only be awarded ONCE per player. Duplicate character: " .. unitName .. ".", true)
            end
            seenPlayers[charData.playerId] = true
        end
    end

    local awardedCount = 0
    for i = 1, raidCount do
        local unitName = ns.getFullName("raid" .. i)
        if unitName then
            local lowerName = string.lower(unitName)
            local charData = ns.db.characters[lowerName]
            local playerData = charData and ns.db.players[charData.playerId]
            if playerData then
                playerData.ep = (playerData.ep or 0) + rewardData.value
                ns.RecalculatePlayerPrio(lowerName, playerData)
                awardedCount = awardedCount + 1
            end
        end
    end

    ns.AppendActionLog("{EP}" .. rewardId .. ";" .. table.concat(raidMemberNames, ","))
    ns.Print("Awarded " .. rewardData.value .. " EP (" .. rewardData.name .. ") to " .. awardedCount .. " raid members.")
    SendChatMessage("Awarded " .. rewardData.value .. " EP for " .. rewardData.name .. " to all raid members.", "RAID")
end

-- Slash commands
local function PrintAllRaidPrios()
    local members = ns.GetSortedRaidMembers()
    local line = ""
    local maxLen, bufferLen = 256, 30
    for _, name in ipairs(members) do
        line = line .. "<" .. name .. ":" .. string.format("%.2f", ns.GetPlayerPrio(name)) .. "> "
        if string.len(line) >= maxLen - bufferLen then
            SendChatMessage(line, "RAID")
            line = ""
        end
    end
    if line ~= "" then
        SendChatMessage(line, "RAID")
    end
end

local function ShowRaidMembersPopup()
    local members = ns.GetSortedRaidMembers()
    table.sort(members)
    StaticPopupDialogs["EONEPGP_RAID_MEMBERS"] = {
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
    local dialog = StaticPopup_Show("EONEPGP_RAID_MEMBERS")
    if dialog then
        local text = table.concat(members, ", ")
        dialog.data = text
        local editBox = dialog.editBox or _G[dialog:GetName() .. "EditBox"]
        if editBox then editBox:SetText(text) end
    end
end

local function ShowPrioWindow()
    local members = ns.GetSortedRaidMembers()
    local lines = {}
    for _, name in ipairs(members) do
        table.insert(lines, name .. ": " .. string.format("%.2f", ns.GetPlayerPrio(name)))
    end
    if _G.PrioText and _G.PrioFrame then
        _G.PrioText:SetText(table.concat(lines, "\n"))
        _G.PrioFrame:Show()
    end
end

local function ShowHelp()
    DEFAULT_CHAT_FRAME:AddMessage("/pimp --- prio import using the import string supplied by the website.")
    DEFAULT_CHAT_FRAME:AddMessage("/pap --- print all prios of people currently in your raid")
    DEFAULT_CHAT_FRAME:AddMessage("/getRaidMembers --- print list of all Characters currently in raid")
    DEFAULT_CHAT_FRAME:AddMessage("/prio --- display window with prio of all people in raid (very scuffed)")
    DEFAULT_CHAT_FRAME:AddMessage("/gpexport --- shows you the gp export text window again if you closed it too early accidentally")
end

SLASH_EonEPGPHELP1 = "/EonEPGP"
SlashCmdList.EonEPGPHELP = ShowHelp

SLASH_PRIOIMPORT1 = "/pimp"
SlashCmdList.PRIOIMPORT = function()
    if _G.EonEPGPImportFrame and _G.EonEPGPImportEditBox then
        _G.EonEPGPImportFrame:Show()
        _G.EonEPGPImportEditBox:SetText("")
        _G.EonEPGPImportEditBox:HighlightText()
        _G.EonEPGPImportEditBox:SetFocus()
    end
end

SLASH_PRIOPRINT1 = "/pap"
SlashCmdList.PRIOPRINT = PrintAllRaidPrios

SLASH_GETRAID1 = "/getRaidMembers"
SlashCmdList.GETRAID = ShowRaidMembersPopup

SLASH_SHOWPRIO1 = "/prio"
SlashCmdList.SHOWPRIO = ShowPrioWindow

-- Initialization
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(_, _, loadedAddon)
    if loadedAddon ~= addonName then return end

    EonEPGP = EonEPGP or {}
    ns.BindDatabaseTables(false)

    EonEPGPData.actionLog = EonEPGPData.actionLog or EonEPGPActionLog or ""
    EonEPGPData.lastActionExport = EonEPGPData.lastActionExport or EonEPGPLastActionExport or ""
    EonEPGPActionLog = EonEPGPData.actionLog
    EonEPGPLastActionExport = EonEPGPData.lastActionExport

    for key, val in pairs(ns.DEFAULTS) do
        if EonEPGP[key] == nil then
            EonEPGP[key] = val
        end
    end

    ns.ApplyBackdrops()
    if ns.CreateMinimapButton then ns.CreateMinimapButton() end
    if ns.InitConfigUI then ns.InitConfigUI() end

    if _G.EonEPGPConfigFrame and ns.LoadConfigIntoUI then
        _G.EonEPGPConfigFrame:SetScript("OnShow", ns.LoadConfigIntoUI)
    end

    ns.Print("loaded.")
end)