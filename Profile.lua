-- FriendLog: profile panel next to the window (every character we've seen a friend on)

local _, ns = ...

local Profile = {}
ns.Profile = Profile

local WIDTH = 300
local ROW_HEIGHT = 40
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local FACTION_ICONS = {
    Alliance = "Interface\\FriendsFrame\\PlusManz-Alliance",
    Horde = "Interface\\FriendsFrame\\PlusManz-Horde",
}

local panel, scrollBox, emptyText

local function FormatDate(format, timestamp)
    return timestamp and tostring(date(format, timestamp)) or "?"
end

local function ShowCharacterTooltip(row)
    local known = row.known
    local c = known.c
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.Cache.ColoredName(c))
    local summary = ns.Cache.Summary(c, true)
    if summary ~= "" then GameTooltip:AddLine(summary, 1, 1, 1) end
    if c.faction then GameTooltip:AddLine(c.faction, 1, 1, 1) end
    if c.zone then GameTooltip:AddLine(c.zone, 1, 1, 1) end
    local region = ns.Cache.ForeignRegion(c)
    if region then GameTooltip:AddLine("Region: " .. region, 1, 1, 1) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("First seen", FormatDate("%d %b %Y", c.firstSeen), 0.7, 0.7, 0.7, 1, 1, 1)
    GameTooltip:AddDoubleLine("Last seen",
        ns.Cache.IsOnline(known.guid) and "online now" or FormatDate("%d %b %Y %H:%M", c.lastSeen),
        0.7, 0.7, 0.7, 1, 1, 1)
    GameTooltip:Show()
end

local function BuildCharacterRow(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", 4, 0)

    row.when = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.when:SetPoint("TOPRIGHT", -6, -6)
    row.when:SetJustifyH("RIGHT")

    row.faction = row:CreateTexture(nil, "ARTWORK")
    row.faction:SetSize(16, 16)
    row.faction:SetPoint("BOTTOMRIGHT", -6, 4)

    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.name:SetPoint("RIGHT", row.when, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.info = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.info:SetPoint("RIGHT", row.faction, "LEFT", -4, 0)
    row.info:SetJustifyH("LEFT")
    row.info:SetWordWrap(false)

    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
    row.highlight:SetBlendMode("ADD")
    row.highlight:SetAlpha(0.5)

    row:EnableMouse(true)
    row:SetScript("OnEnter", ShowCharacterTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

local function InitCharacterRow(row, known)
    if not row.name then BuildCharacterRow(row) end
    row.known = known
    local c = known.c

    local atlas = c.classFile and GetClassAtlas and GetClassAtlas(c.classFile)
    if atlas then row.icon:SetAtlas(atlas) else row.icon:SetTexture(UNKNOWN_ICON) end

    local name = ns.Cache.ColoredName(c)
    local region = ns.Cache.ForeignRegion(c)
    if region then name = name .. " |cff999999[" .. region .. "]|r" end
    row.name:SetText(name)

    local parts = {}
    local summary = ns.Cache.Summary(c, true)
    if summary ~= "" then parts[#parts + 1] = summary end
    if c.zone then parts[#parts + 1] = c.zone end
    row.info:SetText(table.concat(parts, " - "))

    if ns.Cache.IsOnline(known.guid) then
        row.when:SetText("|cff00ff00online|r")
    else
        row.when:SetText(ns.Cache.Ago(c.lastSeen))
    end

    row.faction:SetShown(FACTION_ICONS[c.faction] ~= nil)
    if FACTION_ICONS[c.faction] then row.faction:SetTexture(FACTION_ICONS[c.faction]) end
end

local function Build()
    local window = ns.Window.frame
    panel = CreateFrame("Frame", "FriendLogProfileFrame", window, "ButtonFrameTemplate")
    panel:SetSize(WIDTH, window:GetHeight())
    panel:SetPoint("TOPLEFT", window, "TOPRIGHT", ns.Window.TabWidth() - 2, 0)
    ButtonFrameTemplate_HidePortrait(panel)
    ButtonFrameTemplate_HideButtonBar(panel)
    panel:EnableMouse(true)
    panel:Hide()

    panel.tag = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    panel.tag:SetPoint("TOPLEFT", 14, -32)
    panel.tag:SetPoint("RIGHT", -14, 0)
    panel.tag:SetJustifyH("LEFT")

    panel.status = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    panel.status:SetPoint("TOPLEFT", panel.tag, "BOTTOMLEFT", 0, -6)
    panel.status:SetPoint("RIGHT", -14, 0)
    panel.status:SetJustifyH("LEFT")

    panel.note = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    panel.note:SetPoint("TOPLEFT", panel.status, "BOTTOMLEFT", 0, -4)
    panel.note:SetPoint("RIGHT", -14, 0)
    panel.note:SetJustifyH("LEFT")
    panel.note:SetWordWrap(false)

    panel.tracked = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    panel.tracked:SetPoint("TOPLEFT", panel.note, "BOTTOMLEFT", 0, -4)
    panel.tracked:SetPoint("RIGHT", -14, 0)
    panel.tracked:SetJustifyH("LEFT")

    panel.Inset:ClearAllPoints()
    panel.Inset:SetPoint("TOPLEFT", 9, -104)
    panel.Inset:SetPoint("BOTTOMRIGHT", -6, 6)

    scrollBox = CreateFrame("Frame", nil, panel.Inset, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 4, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", -22, 4)
    local scrollBar = CreateFrame("EventFrame", nil, panel.Inset, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -2)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 2)

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Frame", InitCharacterRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    emptyText = panel.Inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("TOPLEFT", 16, -16)
    emptyText:SetPoint("RIGHT", -16, 0)
    emptyText:SetJustifyH("LEFT")
    emptyText:SetSpacing(3)
    emptyText:SetText("No Forever characters seen for this friend yet.\n\n"
        .. "FriendLog records them while you're both online.")

    panel:SetScript("OnHide", GameTooltip_Hide)
end

function Profile.Show(entry)
    if not panel then Build() end
    local Friends = ns.Friends

    if entry.kind == "bnet" then
        panel:SetTitle((BNet_GetBNetAccountName(entry.accountInfo)))
        panel.tag:SetText(entry.battleTag or (entry.isTitle and "WoW friend") or "")
    else
        panel:SetTitle(entry.name or "?")
        local tags = { wow = "Character friend", ally = entry.remembered and "Recent ally (remembered by FriendLog)" or "Recent ally" }
        panel.tag:SetText(tags[entry.kind] or "")
    end

    if entry.status == Friends.FOREVER then
        local c = entry.char
        panel.status:SetText("|cff00ff00Online|r: playing " .. (c and ns.Cache.ColoredName(c) or "Forever"))
    elseif entry.status == Friends.ELSEWHERE then
        local game = entry.game
        panel.status:SetText("|cff00ff00Online|r: " .. ((game.richPresence ~= "" and game.richPresence) or game.clientProgram or ""))
    else
        panel.status:SetText(ns.Window.LastOnlineText(entry.lastOnline))
    end

    panel.note:SetText(entry.note and ("Note: " .. entry.note) or "")

    local chars = ns.Window.KnownCharacters(entry)
    local account = entry.battleTag and ns.db.accounts[entry.battleTag]
    local since = (account and account.firstSeen) or (entry.char and entry.char.firstSeen)
    if #chars > 0 then
        panel.tracked:SetText(("%d character%s seen%s"):format(#chars, #chars == 1 and "" or "s",
            since and (" since " .. FormatDate("%d %b %Y", since)) or ""))
    else
        panel.tracked:SetText("")
    end

    scrollBox:SetDataProvider(CreateDataProvider(chars), ScrollBoxConstants.RetainScrollPosition)
    emptyText:SetShown(#chars == 0)
    panel:Show()
end

function Profile.Hide()
    if panel then panel:Hide() end
end

function Profile.IsShown()
    return panel ~= nil and panel:IsShown()
end
