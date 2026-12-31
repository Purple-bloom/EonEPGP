local _, ns = ...

local function GetMinimapRadius()
    local width = (Minimap and Minimap:GetWidth()) or 140
    return (width * 0.5) + 10
end

local function SetMinimapButtonAngle(btn, angle)
    if not btn or not Minimap then return end
    local deg = tonumber(angle) or (EonEPGP and EonEPGP.minimapPos) or ns.DEFAULTS.minimapPos
    local radius = GetMinimapRadius()
    local rad = math.rad(deg)

    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

function ns.CreateMinimapButton()
    if _G.EonEPGPMinimapButton then return _G.EonEPGPMinimapButton end

    local btn = CreateFrame("Button", "EonEPGPMinimapButton", Minimap)
    btn:SetSize(33, 33)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
    btn:SetMovable(true)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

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

    SetMinimapButtonAngle(btn, EonEPGP and EonEPGP.minimapPos or ns.DEFAULTS.minimapPos)

    btn:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        self:SetScript("OnUpdate", function(frame)
            local xmin, ymin = Minimap:GetCenter()
            if not xmin or not ymin then return end
            local scale = Minimap:GetEffectiveScale() or 1
            local xpos, ypos = GetCursorPosition()
            local angle = math.deg(math.atan2((ypos / scale) - ymin, (xpos / scale) - xmin))
            if angle < 0 then angle = angle + 360 end
            EonEPGP.minimapPos = angle
            SetMinimapButtonAngle(frame, angle)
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
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    btn:SetScript("OnClick", function(_, button)
        if button ~= "LeftButton" then return end
        local cfg = _G.EonEPGPConfigFrame
        if not cfg then
            ns.Print("Config frame not found (check XML/Lua load errors).", true)
            return
        end
        if cfg:IsShown() then cfg:Hide() else cfg:Show() end
    end)

    return btn
end

function ns.InitConfigUI()
    local dropdown = _G.EonEPGPRarityDropdown
    if not dropdown or not UIDropDownMenu_Initialize then return end

    UIDropDownMenu_Initialize(dropdown, function(self, level)
        for value = 1, 5 do
            local info = UIDropDownMenu_CreateInfo()
            info.text = ns.RARITY_LABELS[value]
            info.value = value
            info.func = function(button)
                UIDropDownMenu_SetSelectedValue(dropdown, button.value)
                UIDropDownMenu_SetText(dropdown, ns.RARITY_LABELS[button.value])
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
end

function ns.LoadConfigIntoUI()
    local dropdown = _G.EonEPGPRarityDropdown
    if not dropdown then return end

    local rarity = EonEPGP.minRarity or ns.DEFAULTS.minRarity
    UIDropDownMenu_SetSelectedValue(dropdown, rarity)
    UIDropDownMenu_SetText(dropdown, ns.RARITY_LABELS[rarity])

    if _G.EonEPGPAutolootCheck then
        _G.EonEPGPAutolootCheck:SetChecked(EonEPGP.enableAutolootBoE)
    end
    if _G.EonEPGPAutolootBoPCheck then
        _G.EonEPGPAutolootBoPCheck:SetChecked(EonEPGP.enableAutolootBoP)
    end
end

function EonEPGP_SaveConfig()
    EonEPGP.minRarity = UIDropDownMenu_GetSelectedValue(_G.EonEPGPRarityDropdown) or ns.DEFAULTS.minRarity
    EonEPGP.enableAutolootBoE = _G.EonEPGPAutolootCheck and _G.EonEPGPAutolootCheck:GetChecked() and true or false
    EonEPGP.enableAutolootBoP = _G.EonEPGPAutolootBoPCheck and _G.EonEPGPAutolootBoPCheck:GetChecked() and true or false
    ns.Print("Settings saved successfully.")
    if _G.EonEPGPConfigFrame then _G.EonEPGPConfigFrame:Hide() end
end

function EonEPGP_ImportFromString(input)
    if not input or input == "" then
        ns.Print("Import failed: Text box was empty!", true)
        return
    end

    input = string.gsub(input, "[\r\n]", "")
    ns.BindDatabaseTables(true)

    local sections = {
        settings   = string.match(input, "{SETTINGS}([^{}]+)") or "",
        players    = string.match(input, "{PLAYERS}([^{}]+)") or "",
        characters = string.match(input, "{CHARACTERS}([^{}]+)") or "",
        rewards    = string.match(input, "{RAIDREWARDS}([^{}]+)") or "",
    }

    local missing = false
    for label, content in pairs(sections) do
        if content == "" then
            ns.Print("Import failed: Missing " .. label .. " section.", true)
            missing = true
        end
    end
    if missing then return end

    for entry in string.gmatch(sections.settings, "([^;]+)") do
        local key, val = string.match(entry, "([^:]+):(%d+%.?%d*)")
        if key and val then
            local numVal = tonumber(val)
            ns.db.settings[key] = numVal
            if key == "lowminimumprio" then ns.db.bidPrios.low = numVal
            elseif key == "midminimumprio" then ns.db.bidPrios.mid = numVal
            elseif key == "highminimumprio" then ns.db.bidPrios.high = numVal
            end
        end
    end

    local playerCount = 0
    for entry in string.gmatch(sections.players, "([^;]+)") do
        local pID, epVal, gpVal = string.match(entry, "(%d+):EP:(%d+%.?%d*),GP:(%d+%.?%d*)")
        if pID and epVal and gpVal then
            local numericID = tonumber(pID)
            ns.db.players[numericID] = { id = numericID, ep = tonumber(epVal), gp = tonumber(gpVal) }
            playerCount = playerCount + 1
        end
    end

    local charCount = 0
    for entry in string.gmatch(sections.characters, "([^;]+)") do
        local pID, charList = string.match(entry, "(%d+):(.+)")
        if pID and charList then
            local numericID = tonumber(pID)
            local playerData = ns.db.players[numericID]
            for singleChar in string.gmatch(charList, "([^,]+)") do
                local charName, roleType = string.match(singleChar, "^(.-)%-([^-]+)$")
                if charName and roleType then
                    charName = string.match(charName, "^%s*(.-)%s*$")
                    roleType = string.gsub(roleType, "%s+", "")
                    local lowerName = string.lower(charName)
                    ns.db.characters[lowerName] = {
                        name = charName,
                        playerId = numericID,
                        isAlt = (string.lower(roleType) ~= "main"),
                        role = roleType,
                    }
                    ns.RecalculatePlayerPrio(lowerName, playerData)
                    charCount = charCount + 1
                end
            end
        end
    end

    for entry in string.gmatch(sections.rewards, "([^;]+)") do
        local rID, rewardName, val = string.match(entry, "(%d+):(.+)[:,-](%d+)")
        if rID and rewardName and val then
            local numericID = tonumber(rID)
            ns.db.raidRewards[numericID] = { id = numericID, name = rewardName, value = tonumber(val) }
        end
    end

    ns.Print("Import Complete! Loaded " .. charCount .. " characters across " .. playerCount .. " player profiles.")
    if ns.GetRaidCount() > 0 then
        SendChatMessage("New data imported. Whisper \"prio\" to get a reply with your prio.", "RAID")
    end
end

function EonEPGP_ExecuteImport()
    if _G.EonEPGPImportEditBox then
        EonEPGP_ImportFromString(_G.EonEPGPImportEditBox:GetText())
        _G.EonEPGPImportEditBox:SetText("")
        _G.EonEPGPImportEditBox:ClearFocus()
    end
    if _G.EonEPGPImportFrame then _G.EonEPGPImportFrame:Hide() end
end

function EonEPGP_ResetData()
    ns.BindDatabaseTables(true)
    for k in pairs(ns.db.settings) do ns.db.settings[k] = nil end
    for k in pairs(ns.db.players) do ns.db.players[k] = nil end
    for k in pairs(ns.db.characters) do ns.db.characters[k] = nil end
    for k in pairs(ns.db.raidRewards) do ns.db.raidRewards[k] = nil end
    for k in pairs(ns.db.bidPrios) do ns.db.bidPrios[k] = nil end
    ns.Print("Reset all data. There are no more characters, raidrewards or website settings loaded.")
end

function EonEPGP_PresenceCheck()
    local count = ns.GetRaidCount()
    if count == 0 then
        ns.Print("Presence check failed: You are not in a raid group.", true)
        return
    end

    local missing = {}
    for i = 1, count do
        local name, lastname = UnitName("raid" .. i)
        name = name.." "..lastname
        if name then
            local charData = ns.db.characters[string.lower(name)]
            if not charData or not charData.playerId then
                table.insert(missing, name)
            end
        end
    end

    if #missing > 0 then
        ns.Print("The following characters are not in the system: " .. table.concat(missing, ", "), true)
    else
        ns.Print("All characters are present in the system.")
    end
end

function EonEPGP_InitRaidRewardDropdown()
    local dropdown = _G.EonEPGPRaidRewardDropdown
    if not dropdown or not UIDropDownMenu_Initialize then return end

    UIDropDownMenu_Initialize(dropdown, function(_, level)
        for _, rewardData in pairs(ns.db.raidRewards) do
            local info = UIDropDownMenu_CreateInfo()
            local label = rewardData.name .. " (" .. rewardData.value .. " EP)"
            info.text = label
            info.value = rewardData.id
            info.func = function()
                UIDropDownMenu_SetSelectedValue(dropdown, rewardData.id)
                UIDropDownMenu_SetText(dropdown, label)
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
end

function EonEPGP_OpenEpAwardFrame()
    EonEPGP_InitRaidRewardDropdown()
    local dropdown = _G.EonEPGPRaidRewardDropdown
    local _, firstReward = next(ns.db.raidRewards)
    if dropdown then
        if firstReward then
            UIDropDownMenu_SetSelectedValue(dropdown, firstReward.id)
            UIDropDownMenu_SetText(dropdown, firstReward.name .. " (" .. firstReward.value .. " EP)")
        else
            UIDropDownMenu_SetSelectedValue(dropdown, nil)
            UIDropDownMenu_SetText(dropdown, "No Rewards Found")
        end
    end
    if _G.EonEPGPEpAwardFrame then _G.EonEPGPEpAwardFrame:Show() end
end

function EonEPGP_AwardRaidReward()
    local selectedId = _G.EonEPGPRaidRewardDropdown and UIDropDownMenu_GetSelectedValue(_G.EonEPGPRaidRewardDropdown)
    ns.AwardRaidReward(selectedId)
end

local function OpenExportBox(text)
    if not _G.EonEPGPExportEditBox or not _G.EonEPGPExportFrame then return end
    _G.EonEPGPExportEditBox:SetText(text)
    _G.EonEPGPExportFrame:Show()
    _G.EonEPGPExportEditBox:HighlightText()
    _G.EonEPGPExportEditBox:SetFocus()
end

function EonEPGP_ShowActionExport()
    local currentLog = (EonEPGPData and EonEPGPData.actionLog) or EonEPGPActionLog
    if not currentLog or currentLog == "" then
        ns.Print("No action export data available.", true)
        return
    end
    EonEPGPLastActionExport = currentLog
    if EonEPGPData then EonEPGPData.lastActionExport = currentLog end
    OpenExportBox(currentLog)
    EonEPGPActionLog = ""
    if EonEPGPData then EonEPGPData.actionLog = "" end
end

function EonEPGP_ShowLastActionExport()
    local lastLog = (EonEPGPData and EonEPGPData.lastActionExport) or EonEPGPLastActionExport
    if not lastLog or lastLog == "" then
        ns.Print("No previous action export backup available.", true)
        return
    end
    OpenExportBox(lastLog)
end

function EonEPGP_OnExportFrameHide()
    if _G.EonEPGPExportEditBox then
        _G.EonEPGPExportEditBox:SetText("")
    end
end

function EonEPGP_ResetRaidExportBackup()
    if not IsInRaid() then
        ns.Print("Reset raid export backup failed: You are not in a raid group.", true)
        return
    end

    local prefix = "EonEPGP_LOG"
    local message = "RESET LOG"

    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        C_ChatInfo.SendAddonMessage(prefix, message, "RAID")
    elseif SendAddonMessage then
        SendAddonMessage(prefix, message, "RAID")
    else
        ns.Print("Reset raid export backup failed: Addon messaging API unavailable.", true)
        return
    end

    ns.Print("Sent raid export backup reset request.")
end