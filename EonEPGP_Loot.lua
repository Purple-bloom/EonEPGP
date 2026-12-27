local _, ns = ...

local BID_WHISPER_MATCHES = {
    ["ms low"] = "MS LOW", ["low"] = "MS LOW", ["min"] = "MS LOW", ["ms min"] = "MS LOW",
    ["ms mid"] = "MS MID", ["mid"] = "MS MID", ["medium"] = "MS MID", ["med"] = "MS MID", ["ms med"] = "MS MID",
    ["ms high"] = "MS HIGH", ["high"] = "MS HIGH", ["max"] = "MS HIGH", ["ms max"] = "MS HIGH",
    ["os low"] = "OS LOW", ["os min"] = "OS LOW",
    ["os mid"] = "OS MID", ["os medium"] = "OS MID",
    ["os high"] = "OS HIGH", ["os max"] = "OS HIGH",
}

local receivedBids = {}
local bidFrames = {}
local lootRows = {}
local activeLoot = {}
local currentItemLink = nil
local currentItemName = nil

local scannerTooltip = CreateFrame("GameTooltip", "EonEPGPBoPScannerTooltip", nil, "GameTooltipTemplate")
scannerTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")

local function IsItemLinkBoP(itemLink)
    if not itemLink then return false end
    scannerTooltip:ClearLines()
    scannerTooltip:SetHyperlink(itemLink)
    for i = 1, scannerTooltip:NumLines() do
        local line = _G["EonEPGPBoPScannerTooltipTextLeft" .. i]
        if line and line:GetText() == ITEM_BIND_ON_PICKUP then
            return true
        end
    end
    return false
end

local function GetLootMethodSafe()
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local method = C_PartyInfo.GetLootMethod()
        if type(method) == "table" then
            return method.lootMethod or method.method, method.masterLooterPartyID
        end
        return method, nil
    end
    if GetLootMethod then return GetLootMethod() end
    return "master", 0
end

local function HideAllLootRows()
    for _, row in ipairs(lootRows) do
        row:Hide()
    end
end

local function CreateOrUpdateLootRow(slotIndex, itemName, itemTexture, itemLink, displayIndex)
    local row = lootRows[displayIndex]
    if not row then
        row = CreateFrame("Button", "EpgpLootRow" .. displayIndex, _G.EpgpLootInteractFrame, "EpgpLootItemTemplate")
        lootRows[displayIndex] = row
    end

    row:ClearAllPoints()
    if displayIndex == 1 then
        row:SetPoint("TOPLEFT", _G.EpgpLootInteractFrame, "TOPLEFT", 10, -35)
    else
        row:SetPoint("TOPLEFT", lootRows[displayIndex - 1], "BOTTOMLEFT", 0, -5)
    end

    row.itemSlot = slotIndex
    row.itemLink = itemLink
    row.itemName = itemName

    if row.Text then row.Text:SetText(itemLink or itemName) end
    if row.Icon then row.Icon:SetTexture(itemTexture) end
    row:Show()
end

local function RefreshBidWindow()
    local entries = {}
    for player, bidPriority in pairs(receivedBids) do
        table.insert(entries, {
            name = player,
            bidPriority = bidPriority,
            prio = ns.GetPlayerPrio(player),
        })
    end

    table.sort(entries, function(a, b)
        if a.bidPriority == b.bidPriority then
            return a.prio > b.prio
        end
        return ns.BID_PRIORITY_ORDER[a.bidPriority] < ns.BID_PRIORITY_ORDER[b.bidPriority]
    end)

    local rowY = -30
    for _, entry in ipairs(entries) do
        local row = bidFrames[entry.name]
        if row then
            row:SetPoint("TOPLEFT", _G.EonEPGPFrame, "TOPLEFT", 10, rowY)
            row:Show()
            rowY = rowY - 20
        end
    end

    if _G.EonEPGPFrame then _G.EonEPGPFrame:Show() end
end

local function RefreshLootList()
    HideAllLootRows()
    for i, item in ipairs(activeLoot) do
        CreateOrUpdateLootRow(item.slot, item.name, item.tex, item.link, i)
    end
    if _G.EpgpLootInteractFrame then _G.EpgpLootInteractFrame:Show() end
end

function EonEPGP_OnLoad(self)
    local frame = self or _G.EonEPGPFrame
    if frame then
        frame:RegisterEvent("CHAT_MSG_ADDON")
        frame:RegisterEvent("CHAT_MSG_WHISPER")
    end
end

function EonEPGP_StartBidding(_, link, name)
    SendChatMessage("BID NOW FOR " .. link, "RAID_WARNING", nil, nil)
    if _G.EonEPGPTitle then
        _G.EonEPGPTitle:SetText("Bidding: " .. link)
    end
    currentItemLink = link
    currentItemName = name
end

function EonEPGP_Award(playerName)
    local effectiveBid = receivedBids[playerName]
    if not effectiveBid then return end

    ns.AwardItemToPlayer(playerName, effectiveBid, currentItemLink, currentItemName)

    for i, item in ipairs(activeLoot) do
        if item.link == currentItemLink then
            table.remove(activeLoot, i)
            break
        end
    end

    EonEPGP_ClearEntries()
    RefreshLootList()
end

function EonEPGP_OnLootOpen()
    activeLoot = {}
    local numItems = GetNumLootItems()
    if numItems <= 0 then return end

    local method, masterLooterPartyID = GetLootMethodSafe()
    local isMasterLooter = (method == "master" and (masterLooterPartyID == 0 or masterLooterPartyID == nil))
    if not isMasterLooter then return end

    HideAllLootRows()
    local displayCount = 0
    local minRarity = (EonEPGP and EonEPGP.minRarity) or ns.DEFAULTS.minRarity
    local autolootBoE = EonEPGP and EonEPGP.enableAutolootBoE

    for i = 1, numItems do
        local texture, name, _, quality = GetLootSlotInfo(i)
        local isCoin = LootSlotIsCoin and LootSlotIsCoin(i)
        if not isCoin then
            local link = GetLootSlotLink(i)
            local isBoP = IsItemLinkBoP(link)
            if isBoP or not autolootBoE then
                if quality and quality >= minRarity then
                    displayCount = displayCount + 1
                    CreateOrUpdateLootRow(i, name, texture, link, displayCount)
                    table.insert(activeLoot, { slot = displayCount, name = name, tex = texture, link = link })
                end
            elseif GetMasterLootCandidate and GiveMasterLoot then
                for raidIndex = 1, ns.GetRaidCount() do
                    if GetMasterLootCandidate(raidIndex) == UnitName("player") then
                        GiveMasterLoot(i, raidIndex)
                    end
                end
            end
        end
    end

    if displayCount > 0 and _G.EpgpLootInteractFrame then
        _G.EpgpLootInteractFrame:Show()
    end
end

function EonEPGP_CloseItemFrame()
    if _G.EpgpLootInteractFrame then _G.EpgpLootInteractFrame:Hide() end
    HideAllLootRows()

    local shouldReload = (EonEPGP and EonEPGP.reloadOnSave ~= nil) and EonEPGP.reloadOnSave or ns.DEFAULTS.reloadOnSave
    if shouldReload then
        ReloadUI()
    end
end

function EonEPGP_ClearEntries()
    receivedBids = {}
    for _, row in pairs(bidFrames) do
        row:Hide()
    end
    if _G.EonEPGPFrame then _G.EonEPGPFrame:Hide() end
end

function Prio_Hide()
    if _G.PrioFrame then _G.PrioFrame:Hide() end
end

local function IsSecretString(val)
    if type(val) ~= "string" then
        return true
    end
    if issecretvalue and issecretvalue(val) then
        return true
    end
    if C_Secrets and C_Secrets.ShouldBeSecret then
        local ok, secret = pcall(C_Secrets.ShouldBeSecret, val)
        if ok and secret then
            return true
        end
    end
    return false
end

function EonEPGP_OnEvent(_, event, message, sender)
    if event ~= "CHAT_MSG_WHISPER" or not message or not sender then return end

    if IsSecretString(message) or IsSecretString(sender) then
        return
    end

    local okLower, lowerMsg = pcall(string.lower, message)
    if not okLower or type(lowerMsg) ~= "string" then
        ns.Print("Received a whisper that was marked as secret by the game. Could not process it.")
        return
    end

    local lowerMsg = string.lower(message)
    if lowerMsg == "prio" then
        SendChatMessage("Prio for " .. sender .. ": " .. string.format("%.2f", ns.GetPlayerPrio(sender)), "WHISPER", nil, sender)
        return
    end

    if lowerMsg == "howto" then
        SendChatMessage("EPGP works by awarding items based on Prio. Prio is calculated by dividing your Effort Points (EP) by your Gear Points (GP).", "WHISPER", nil, sender)
        SendChatMessage("In order to bid you need to whisper MS LOW, MS MID or MS HIGH to me. Alternatively you can Whisper OS LOW, OS MID or OS HIGH for offspec bids.", "WHISPER", nil, sender)
        SendChatMessage("The highest prio in the highest bid category wins.", "WHISPER", nil, sender)
        return
    end

    for whisperKey, rawBid in pairs(BID_WHISPER_MATCHES) do
        if string.find(lowerMsg, "^" .. whisperKey) then
            local effectiveBid, _, _, changeReason = ns.EvaluateBid(sender, rawBid)
            if not effectiveBid then
                SendChatMessage("[EonEPGP] Your bid was rejected (" .. (changeReason or "Insufficient Prio") .. ").", "WHISPER", nil, sender)
                return
            end

            receivedBids[sender] = effectiveBid
            local rowName = "BidRow" .. sender
            local row = bidFrames[sender] or CreateFrame("Frame", rowName, _G.EonEPGPFrame, "RowTemplate")
            row.playerName = sender

            local nameText = _G[rowName .. "Name"]
            local bidText  = _G[rowName .. "Bid"]
            local prioText = _G[rowName .. "Prio"]
            if nameText then nameText:SetText(sender) end
            if bidText  then bidText:SetText(effectiveBid .. ":") end
            if prioText then prioText:SetText(string.format("%.2f", ns.GetPlayerPrio(sender))) end

            bidFrames[sender] = row
            RefreshBidWindow()

            if changeReason then
                SendChatMessage("[EonEPGP] Your bid was adjusted to " .. effectiveBid .. " (" .. changeReason .. ").", "WHISPER", nil, sender)
            else
                SendChatMessage("[EonEPGP] Your bid (" .. effectiveBid .. ") has been accepted.", "WHISPER", nil, sender)
            end
            return
        end
    end
end