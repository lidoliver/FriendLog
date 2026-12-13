-- FriendLog: main window, styled like Blizzard's Forever social window but more compact.
-- Our own frames on purpose: changing Blizzard's list taints Battle.net whispers.

local _, ns = ...

local Window = {}
ns.Window = Window

local Friends = ns.Friends
local FOREVER, ELSEWHERE, OFFLINE = Friends.FOREVER, Friends.ELSEWHERE, Friends.OFFLINE

local WIDTH, HEIGHT = 385, 500
local CARD_HEIGHT, HEADER_HEIGHT = 48, 28

local FACTION_ICONS = {
    Alliance = "Interface\\FriendsFrame\\PlusManz-Alliance",
    Horde = "Interface\\FriendsFrame\\PlusManz-Horde",
}

local function Color(globalName, r, g, b, a)
    return _G[globalName] or CreateColor(r, g, b, a)
end
local BNET_NAME = Color("FRIENDS_BNET_NAME_COLOR", 0.510, 0.773, 1.0)
local WOW_NAME = Color("FRIENDS_WOW_NAME_COLOR", 0.996, 0.882, 0.361)
local GRAY = Color("FRIENDS_GRAY_COLOR", 0.486, 0.518, 0.541)
local DARK = Color("DARKGRAY_COLOR", 0.4, 0.4, 0.4)

local TABS = {
    { key = "friends", name = "Friends", atlas = "friends-icon-tab-friends" },
    { key = "allies", name = "Recent Allies", atlas = "friends-icon-tab-recentallies",
        available = function() return C_RecentAllies and C_RecentAllies.IsSystemEnabled() end },
    { key = "requests", name = "Friend Requests", atlas = "friends-icon-tab-friendRequest" },
    { key = "raid", name = "Raid", atlas = "friends-icon-tab-raid", external = true,
        available = function() return C_PartyInfo.IsRaidListEnabled() end },
}

local frame, scrollBox, search, filterDropdown, emptyText
local tabs = {}
local currentTab = "friends"
local searchText = ""
local selectedKey

---------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------
local function StatusTexture(entry)
    if entry.status == OFFLINE then return FRIENDS_TEXTURE_OFFLINE or "Interface\\FriendsFrame\\StatusIcon-Offline" end
    if entry.afk then return FRIENDS_TEXTURE_AFK or "Interface\\FriendsFrame\\StatusIcon-Away" end
    if entry.dnd then return FRIENDS_TEXTURE_DND or "Interface\\FriendsFrame\\StatusIcon-DnD" end
    return FRIENDS_TEXTURE_ONLINE or "Interface\\FriendsFrame\\StatusIcon-Online"
end

local function LastOnlineText(timestamp)
    if not timestamp then return FRIENDS_LIST_OFFLINE or "Offline" end
    if FriendsFrame_GetLastOnline and BNET_LAST_ONLINE_TIME then
        return BNET_LAST_ONLINE_TIME:format(FriendsFrame_GetLastOnline(timestamp))
    end
    return "Last online " .. ns.Cache.Ago(timestamp)
end
Window.LastOnlineText = LastOnlineText

---"Tynn Saft  Lvl 51  Shaman", like Blizzard's card; all gray when offline.
local function CharacterLine(c, online)
    if not (c and c.name) then return "" end
    local parts = {}
    local className = c.classFile and LOCALIZED_CLASS_NAMES_MALE[c.classFile]
    if online then
        parts[1] = NORMAL_FONT_COLOR:WrapTextInColorCode(c.name)
        if c.level then parts[#parts + 1] = HIGHLIGHT_FONT_COLOR:WrapTextInColorCode("Lvl " .. c.level) end
        if className then parts[#parts + 1] = C_ClassColor.GetClassColor(c.classFile):WrapTextInColorCode(className) end
    else
        parts[1] = c.name
        if c.level then parts[#parts + 1] = "Lvl " .. c.level end
        if className then parts[#parts + 1] = className end
    end
    local text = table.concat(parts, "  ")
    local region = ns.Cache.ForeignRegion(c)
    if region then text = text .. "  |cff999999[" .. region .. "]|r" end
    return online and text or DARK:WrapTextInColorCode(text)
end

local function PresenceText(entry)
    local info = entry.accountInfo
    if info and FriendsListUtil and FriendsListUtil.BuildLocationDisplayText then
        return FriendsListUtil.BuildLocationDisplayText(info)
    end
    local game = entry.game
    return game and game.richPresence ~= "" and game.richPresence or "Online"
end

function Window.NameText(entry)
    if entry.kind == "bnet" then
        local name = BNet_GetBNetAccountName(entry.accountInfo)
        return name, entry.status == OFFLINE and GRAY or BNET_NAME
    end
    return entry.name or "?", entry.status == OFFLINE and GRAY or WOW_NAME
end

local function KnownCharacters(entry)
    if entry.battleTag then
        local list = ns.Cache.CharactersOf(entry.battleTag)
        if #list > 0 then return list end
    end
    local c = entry.guid and ns.db.characters[entry.guid]
    return c and { { guid = entry.guid, c = c } } or {}
end
Window.KnownCharacters = KnownCharacters

---------------------------------------------------------------------------
-- Selection
---------------------------------------------------------------------------
local function RefreshHighlights()
    scrollBox:ForEachFrame(function(card)
        if card.entry and card.LockHighlight then
            if card.entry.key == selectedKey then card:LockHighlight() else card:UnlockHighlight() end
        end
    end)
end

-- Clicking the selected friend again closes the profile.
function Window.Select(entry)
    if selectedKey == entry.key and ns.Profile.IsShown() then
        selectedKey = nil
        ns.Profile.Hide()
    else
        selectedKey = entry.key
        ns.Profile.Show(entry)
    end
    RefreshHighlights()
end

---------------------------------------------------------------------------
-- Tooltips and menus
---------------------------------------------------------------------------
local MAX_TOOLTIP_LINES = 6

local function AddKnownCharacters(entry)
    local chars = KnownCharacters(entry)
    if #chars == 0 then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Characters seen", 1, 0.82, 0)
    for i = 1, math.min(#chars, MAX_TOOLTIP_LINES) do
        local known = chars[i]
        local when = ns.Cache.IsOnline(known.guid) and "|cff00ff00online|r" or ns.Cache.Ago(known.c.lastSeen)
        GameTooltip:AddDoubleLine(
            ("%s  |cffaaaaaa%s|r"):format(ns.Cache.ColoredName(known.c), ns.Cache.Summary(known.c)),
            when, 1, 1, 1, 0.7, 0.7, 0.7)
    end
    if #chars > MAX_TOOLTIP_LINES then
        GameTooltip:AddLine(("+ %d more"):format(#chars - MAX_TOOLTIP_LINES), GRAY:GetRGB())
    end
end

local function ShowFriendTooltip(card)
    local entry = card.entry
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    local name, color = Window.NameText(entry)
    GameTooltip:AddLine(name, color:GetRGB())
    if entry.battleTag then GameTooltip:AddLine(entry.battleTag, GRAY:GetRGB()) end
    if entry.isTitle then GameTooltip:AddLine("WoW friend", GRAY:GetRGB()) end
    if entry.status == OFFLINE then
        GameTooltip:AddLine(LastOnlineText(entry.lastOnline), 1, 1, 1)
    end
    if entry.broadcast then GameTooltip:AddLine(entry.broadcast, 0.9, 0.9, 0.9, true) end
    if entry.note then GameTooltip:AddLine("Note: " .. entry.note, 1, 0.82, 0, true) end
    AddKnownCharacters(entry)
    GameTooltip:Show()
end

local function ShowAllyTooltip(card)
    local entry = card.entry
    local c = entry.char
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.Cache.ColoredName(c))
    local summary = ns.Cache.Summary(c, true)
    if summary ~= "" then GameTooltip:AddLine(summary, 1, 1, 1) end
    if entry.interaction then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(entry.interaction.description, ns.Cache.Ago(entry.interaction.timestamp),
            1, 1, 1, 0.7, 0.7, 0.7)
    elseif c.lastInteraction then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(c.lastInteraction.text, ns.Cache.Ago(c.lastInteraction.time), 1, 1, 1, 0.7, 0.7, 0.7)
    end
    if entry.note then GameTooltip:AddLine("Note: " .. entry.note, 1, 0.82, 0, true) end
    if entry.remembered then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Blizzard's list has dropped this ally; FriendLog kept them.", GRAY:GetRGB())
    end
    GameTooltip:Show()
end

local function OpenMenu(card)
    local entry = card.entry
    MenuUtil.CreateContextMenu(card, function(_, root)
        root:CreateTitle((Window.NameText(entry)))
        root:CreateButton(WHISPER or "Whisper", function() Friends.Whisper(entry) end)
            :SetEnabled(Friends.CanWhisper(entry))
        root:CreateButton(INVITE or "Invite", function() Friends.Invite(entry) end)
            :SetEnabled(entry.canInvite == true)
        root:CreateButton("Profile", function() Window.Select(entry) end)
        if entry.kind == "ally" and entry.live then
            root:CreateButton(entry.pinned and "Unpin" or "Pin", function() Friends.SetPinned(entry, not entry.pinned) end)
        elseif entry.kind == "ally" and entry.remembered then
            root:CreateButton("Forget", function()
                entry.char.recentAlly = nil
                Window.Refresh()
            end)
        end
        if entry.kind == "bnet" or entry.kind == "wow" then
            root:CreateDivider()
            -- Next frame, so our menu is closed before Blizzard's opens.
            root:CreateButton("Blizzard options...", function()
                C_Timer.After(0, function() Friends.OpenBlizzardMenu(entry) end)
            end)
        end
    end)
end

---------------------------------------------------------------------------
-- Cards (pooled by the scroll box: built once, then refilled)
---------------------------------------------------------------------------
local function BuildCard(b)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    b.background = b:CreateTexture(nil, "BACKGROUND")
    b.background:SetPoint("TOPLEFT", 2, -1)
    b.background:SetPoint("BOTTOMRIGHT", -2, 1)

    b:SetHighlightAtlas("friends-card-selected", "ADD")
    b:GetHighlightTexture():SetAllPoints(b.background)

    b.status = b:CreateTexture(nil, "ARTWORK")
    b.status:SetSize(12, 12)
    b.status:SetPoint("TOPLEFT", 6, -5)

    b.party = CreateFrame("Button", nil, b)
    b.party:SetSize(28, 28)
    b.party:SetPoint("RIGHT", -6, 0)
    b.party:SetNormalAtlas("common-button-tertiary-square-normal")
    b.party:SetPushedAtlas("common-button-tertiary-square-pressed")
    b.party:SetHighlightAtlas("common-button-tertiary-square-normal", "ADD")
    b.party:SetMotionScriptsWhileDisabled(true)
    b.party.icon = b.party:CreateTexture(nil, "OVERLAY")
    b.party.icon:SetSize(18, 18)
    b.party.icon:SetPoint("CENTER")
    b.party:SetScript("OnClick", function() Friends.Invite(b.entry) end)
    b.party:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if b.entry.canInvite then
            GameTooltip:SetText(INVITE or "Invite")
        else
            GameTooltip:SetText(INVITE or "Invite", 0.5, 0.5, 0.5)
            GameTooltip:AddLine(b.entry.inviteReason or "Can't invite", 1, 0.3, 0.3, true)
        end
        GameTooltip:Show()
    end)
    b.party:SetScript("OnLeave", GameTooltip_Hide)

    b.gameIcon = b:CreateTexture(nil, "ARTWORK")
    b.gameIcon:SetSize(20, 20)
    b.gameIcon:SetPoint("RIGHT", b.party, "LEFT", -4, 0)

    b.faction = b:CreateTexture(nil, "ARTWORK")
    b.faction:SetSize(16, 16)
    b.faction:SetPoint("RIGHT", b.gameIcon, "LEFT", -2, 0)

    b.line1 = b:CreateFontString(nil, "ARTWORK", "FriendsFont_Normal")
    b.line1:SetPoint("TOPLEFT", 22, -4)
    b.line1:SetPoint("RIGHT", b.faction, "LEFT", -18, 0)
    b.line1:SetJustifyH("LEFT")
    b.line1:SetWordWrap(false)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(12, 12)

    b.line2 = b:CreateFontString(nil, "ARTWORK", "FriendsFont_Small")
    b.line2:SetPoint("TOPLEFT", b.line1, "BOTTOMLEFT", 0, -3)
    b.line2:SetPoint("RIGHT", b.faction, "LEFT", -4, 0)
    b.line2:SetJustifyH("LEFT")
    b.line2:SetWordWrap(false)

    b.line3 = b:CreateFontString(nil, "ARTWORK", "FriendsFont_Small")
    b.line3:SetPoint("TOPLEFT", b.line2, "BOTTOMLEFT", 0, -3)
    b.line3:SetPoint("RIGHT", b.faction, "LEFT", -4, 0)
    b.line3:SetJustifyH("LEFT")
    b.line3:SetWordWrap(false)
    b.line3:SetTextColor(GRAY:GetRGB())

    b:SetScript("OnClick", function(self, mouseButton)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        if mouseButton == "RightButton" then OpenMenu(self) else Window.Select(self.entry) end
    end)
    b:SetScript("OnDoubleClick", function(self)
        if Friends.CanWhisper(self.entry) then Friends.Whisper(self.entry) end
    end)
    b:SetScript("OnEnter", function(self)
        if self.entry.kind == "ally" then ShowAllyTooltip(self) else ShowFriendTooltip(self) end
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
end

local function SetLine1(b, text, color, iconAtlas)
    b.line1:SetText(text)
    b.line1:SetTextColor(color:GetRGB())
    b.icon:SetShown(iconAtlas ~= nil)
    if iconAtlas then
        b.icon:SetAtlas(iconAtlas)
        b.icon:ClearAllPoints()
        b.icon:SetPoint("LEFT", b.line1, "LEFT", math.min(b.line1:GetStringWidth(), b.line1:GetWidth()) + 3, 0)
    end
end

local function SetFaction(b, faction, dim)
    b.faction:SetShown(FACTION_ICONS[faction] ~= nil)
    if FACTION_ICONS[faction] then
        b.faction:SetTexture(FACTION_ICONS[faction])
        b.faction:SetAlpha(dim and 0.5 or 1)
    end
end

local function SetParty(b, entry)
    b.party:SetEnabled(entry.canInvite == true)
    local atlas = entry.inGroup and "friends-icon-friendsInGroup" or "friends-icon-friendsAvailable"
    b.party.icon:SetAtlas(entry.canInvite and atlas or (atlas .. "-dis"))
end

local function InitFriendCard(b, entry)
    if not b.line1 then BuildCard(b) end
    b.entry = entry
    local online = entry.status ~= OFFLINE

    local bg = not online and "friends-card-disabled"
        or ((entry.isTitle or entry.kind == "wow") and "friends-card-default" or "friends-card-battleNet")
    b.background:SetAtlas(bg)
    b.status:SetTexture(StatusTexture(entry))

    local name, color = Window.NameText(entry)
    SetLine1(b, name, color, entry.favorite and "friends-icon-favorites" or nil)

    if entry.status == FOREVER then
        b.line2:SetText(CharacterLine(entry.char, true))
        b.line3:SetText((entry.char and entry.char.zone) or entry.liveZone or "")
    elseif entry.status == ELSEWHERE then
        b.line2:SetText(PresenceText(entry))
        -- Our extra: the Forever character they were last on.
        b.line3:SetText(entry.char and ("Forever: " .. CharacterLine(entry.char, false)) or "")
    else
        local char = CharacterLine(entry.char, false)
        if char ~= "" then
            b.line2:SetText(char)
            b.line3:SetText(LastOnlineText(entry.lastOnline))
        else
            b.line2:SetText(DARK:WrapTextInColorCode(LastOnlineText(entry.lastOnline)))
            b.line3:SetText("")
        end
    end

    if entry.game then
        C_Texture.SetTitleIconTexture(b.gameIcon, entry.game.clientProgram, Enum.TitleIconVersion.Medium)
        b.gameIcon:Show()
    else
        b.gameIcon:Hide()
    end
    SetFaction(b, entry.status ~= ELSEWHERE and Friends.Faction(entry), not online)
    SetParty(b, entry)
    b:SetAlpha(1)

    if entry.key == selectedKey then b:LockHighlight() else b:UnlockHighlight() end
end

local function InitAllyCard(b, entry)
    if not b.line1 then BuildCard(b) end
    b.entry = entry
    local online = entry.status ~= OFFLINE
    local c = entry.char

    b.background:SetAtlas(online and "friends-card-default" or "friends-card-disabled")
    b.status:SetTexture(StatusTexture(entry))
    SetLine1(b, c.name or "?", online and WOW_NAME or GRAY, entry.pinned and "friends-icon-pinned" or nil)

    local summary = ns.Cache.Summary(c, true)
    local className = c.classFile and C_ClassColor.GetClassColor(c.classFile)
    b.line2:SetText(online and className and className:WrapTextInColorCode(summary) or DARK:WrapTextInColorCode(summary))

    if online then
        b.line3:SetText(entry.liveZone or c.zone or "")
    elseif entry.interaction then
        b.line3:SetText(("%s - %s"):format(entry.interaction.description, ns.Cache.Ago(entry.interaction.timestamp)))
    elseif c.lastInteraction then
        b.line3:SetText(("%s - %s"):format(c.lastInteraction.text, ns.Cache.Ago(c.lastInteraction.time)))
    else
        b.line3:SetText(LastOnlineText(entry.lastOnline))
    end

    b.gameIcon:Hide()
    SetFaction(b, c.faction, not online)
    SetParty(b, entry)
    b:SetAlpha(entry.remembered and 0.75 or 1)

    if entry.key == selectedKey then b:LockHighlight() else b:UnlockHighlight() end
end

local function InitRequestCard(f, request)
    if not f.line1 then
        f.background = f:CreateTexture(nil, "BACKGROUND")
        f.background:SetPoint("TOPLEFT", 2, -1)
        f.background:SetPoint("BOTTOMRIGHT", -2, 1)
        f.background:SetAtlas("friends-card-battleNet")

        f.decline = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.decline:SetSize(70, 22)
        f.decline:SetPoint("RIGHT", -8, 0)
        f.decline:SetText(DECLINE or "Decline")
        f.decline:SetScript("OnClick", function() BNDeclineFriendInvite(f.request.inviteID) end)

        f.accept = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.accept:SetSize(70, 22)
        f.accept:SetPoint("RIGHT", f.decline, "LEFT", -4, 0)
        f.accept:SetText(ACCEPT or "Accept")
        f.accept:SetScript("OnClick", function() BNAcceptFriendInvite(f.request.inviteID) end)

        f.line1 = f:CreateFontString(nil, "ARTWORK", "FriendsFont_Normal")
        f.line1:SetPoint("TOPLEFT", 10, -6)
        f.line1:SetPoint("RIGHT", f.accept, "LEFT", -6, 0)
        f.line1:SetJustifyH("LEFT")
        f.line1:SetWordWrap(false)
        f.line1:SetTextColor(BNET_NAME:GetRGB())

        f.line2 = f:CreateFontString(nil, "ARTWORK", "FriendsFont_Small")
        f.line2:SetPoint("TOPLEFT", f.line1, "BOTTOMLEFT", 0, -4)
        f.line2:SetPoint("RIGHT", f.accept, "LEFT", -6, 0)
        f.line2:SetJustifyH("LEFT")
        f.line2:SetTextColor(GRAY:GetRGB())
    end
    f.request = request
    f.line1:SetText(request.name)
    local kind = request.isTitle and "WoW friend request" or "Battle.net friend request"
    f.line2:SetText(request.time and request.time > 0 and (kind .. " - " .. ns.Cache.Ago(request.time)) or kind)
end

local function InitHeader(header, row)
    if not header.initialized then
        header.initialized = true
        header.CollapseButton:EnableMouse(false) -- the whole header toggles
        header:SetScript("OnClick", function(self)
            local collapsed = ns.db.settings.collapsed
            collapsed[self.row.key] = not collapsed[self.row.key] or nil
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            Window.Refresh()
        end)
        header:SetScript("OnEnter", function(self) self:CheckHighlightTitle(true) end)
        header:SetScript("OnLeave", function(self) self:CheckHighlightTitle(false) end)
    end
    header.row = row
    local count = row.online < row.count and ("%d/%d"):format(row.online, row.count) or tostring(row.count)
    header:SetHeaderText(("%s  |cff999999%s|r"):format(row.title, count))
    header.CollapseButton:UpdateCollapsedState(row.collapsed)
end

---------------------------------------------------------------------------
-- Filter dropdown (Friends tab)
---------------------------------------------------------------------------
local function IsDefaultFilter()
    local s = ns.db.settings
    return s.sort == "status" and s.group == "status" and s.faction == "all" and s.showOffline
end

local function SetupFilterMenu(_, root)
    local s = ns.db.settings
    local function radio(text, key, value)
        root:CreateRadio(text, function() return s[key] == value end, function()
            s[key] = value
            Window.Refresh()
        end)
    end

    root:CreateTitle("Sort by")
    for _, option in ipairs(Friends.SORT_OPTIONS) do radio(option.text, "sort", option.key) end
    root:CreateDivider()
    root:CreateTitle("Group by")
    for _, option in ipairs(Friends.GROUP_OPTIONS) do radio(option.text, "group", option.key) end
    root:CreateDivider()
    root:CreateTitle("Faction")
    radio(ALL or "All", "faction", "all")
    radio(FACTION_ALLIANCE or "Alliance", "faction", "Alliance")
    radio(FACTION_HORDE or "Horde", "faction", "Horde")
    root:CreateDivider()
    root:CreateCheckbox("Show offline friends", function() return s.showOffline end, function()
        s.showOffline = not s.showOffline
        Window.Refresh()
    end)
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------
local function OpenBlizzardRaidTab()
    if frame then frame:Hide() end
    if SocialUIControl and SocialUIControl.IsEnabled() then
        SocialUIControl.ToggleToTab(SocialUITabType.RaidList)
    else
        ToggleRaidFrame()
    end
end

function Window.SetTab(key)
    currentTab = key
    for _, tab in ipairs(tabs) do
        tab:SetChecked(tab.def.key == key)
    end
    filterDropdown:SetShown(key == "friends")
    search:SetShown(key ~= "requests")
    selectedKey = nil
    ns.Profile.Hide()
    scrollBox:ScrollToBegin()
    Window.Refresh()
end

local function BuildTabs()
    local previous
    for _, def in ipairs(TABS) do
        local tab = CreateFrame("Frame", nil, frame, "LargeSideTabButtonTemplate")
        tab.def = def
        tab.activeAtlas = def.atlas
        tab.inactiveAtlas = def.atlas .. "-inactive"
        tab.tooltipText = def.name
        if previous then
            tab:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
        else
            tab:SetPoint("TOPLEFT", frame, "TOPRIGHT", -2, -60)
        end
        tab:SetCustomOnMouseUpHandler(function(_, button, upInside)
            if button ~= "LeftButton" or upInside == false then return end
            if def.external then OpenBlizzardRaidTab() else Window.SetTab(def.key) end
        end)
        tab.count = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        tab.count:SetPoint("BOTTOM", -3, 5)
        tab:SetChecked(false)
        tabs[#tabs + 1] = tab
        previous = tab
    end
end

local function RefreshTabs()
    local previous
    for _, tab in ipairs(tabs) do
        local shown = not tab.def.available or tab.def.available()
        tab:SetShown(shown)
        if shown then
            tab:ClearAllPoints()
            if previous then
                tab:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
            else
                tab:SetPoint("TOPLEFT", frame, "TOPRIGHT", -2, -60)
            end
            previous = tab
        end
        if tab.def.key == "requests" then
            local count = BNGetNumFriendInvites()
            tab.count:SetText(count > 0 and count or "")
            tab:SetTabGlowAnimationPlaying(count > 0 and currentTab ~= "requests")
        end
    end
end

---Width of the tab strip, so the profile panel can sit past it.
function Window.TabWidth()
    return tabs[1] and tabs[1]:GetWidth() or 0
end

---------------------------------------------------------------------------
-- Building the window (once, the first time it opens)
---------------------------------------------------------------------------
local function SavePosition()
    local point, _, relativePoint, x, y = frame:GetPoint()
    ns.db.settings.point = { point, relativePoint, x, y }
end

local function Build()
    frame = CreateFrame("Frame", "FriendLogFrame", UIParent, "ButtonFrameTemplate")
    Window.frame = frame
    frame:SetSize(WIDTH, HEIGHT)
    local p = ns.db.settings.point
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
    end
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetDontSavePosition(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    frame:SetTitle("FriendLog")
    frame:SetPortraitToAsset("Interface\\FriendsFrame\\Battlenet-Portrait")
    frame:Hide()
    tinsert(UISpecialFrames, "FriendLogFrame")

    search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
    search:SetSize(170, 20)
    search:SetPoint("TOPLEFT", frame, "TOPLEFT", 70, -33)
    search:HookScript("OnTextChanged", function(self)
        searchText = self:GetText() or ""
        Window.Refresh()
    end)

    filterDropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1FilterDropdownTemplate")
    filterDropdown:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -33)
    filterDropdown:SetPoint("LEFT", search, "RIGHT", 10, 0)
    filterDropdown:SetupMenu(SetupFilterMenu)
    filterDropdown:SetIsDefaultCallback(IsDefaultFilter)
    filterDropdown:SetDefaultCallback(function()
        local s = ns.db.settings
        s.sort, s.group, s.faction, s.showOffline = "status", "status", "all", true
        Window.Refresh()
    end)

    scrollBox = CreateFrame("Frame", nil, frame.Inset, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 4, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", -22, 4)
    local scrollBar = CreateFrame("EventFrame", nil, frame.Inset, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -2)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 2)

    local view = CreateScrollBoxListLinearView()
    view:SetElementFactory(function(factory, row)
        if row.isHeader then
            factory("ListHeaderVisualTemplate", InitHeader)
        elseif row.kind == "request" then
            factory("Frame", InitRequestCard)
        elseif row.kind == "ally" then
            factory("Button", InitAllyCard)
        else
            factory("Button", InitFriendCard)
        end
    end)
    view:SetElementExtentCalculator(function(_, row)
        return row.isHeader and HEADER_HEIGHT or CARD_HEIGHT
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    emptyText = frame.Inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER")

    local addButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    addButton:SetSize(160, 22)
    addButton:SetPoint("BOTTOM", 0, 4)
    addButton:SetText(ADD_FRIEND or "Add Friend")
    addButton:SetScript("OnClick", function() AddFriendFrame_Show() end)

    BuildTabs()

    frame:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        C_FriendList.ShowFriends()
        ns.Cache.Scan() -- sends CACHE_UPDATED, which refreshes the list
    end)
    frame:SetScript("OnHide", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
        GameTooltip_Hide()
    end)

    Window.SetTab("friends")
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
local EMPTY = {
    friends = "No friends match.",
    allies = "No recent allies yet.",
    requests = "No friend requests.",
}

function Window.Refresh()
    if not (frame and frame:IsShown()) then return end
    RefreshTabs()

    -- Friend rows are built on every tab: the title shows the online count.
    local rows, online, total = Friends.BuildRows(currentTab == "friends" and searchText or "")
    if currentTab == "requests" then
        rows = Friends.Requests()
    elseif currentTab == "allies" then
        rows = Friends.Allies(searchText)
    end

    frame:SetTitle(("FriendLog  |cffffffff%d|r|cff999999 / %d online|r"):format(online, total))
    scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
    emptyText:SetText(#rows == 0 and EMPTY[currentTab] or "")

    if selectedKey and ns.Profile.IsShown() then
        for _, row in ipairs(rows) do
            if row.key == selectedKey then ns.Profile.Show(row) break end
        end
    end
    filterDropdown:ValidateResetState()
end

ns.Listen("CACHE_UPDATED", Window.Refresh)

function Window.Show()
    if not frame then Build() end
    frame:Show()
end

function Window.Toggle()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        Window.Show()
    end
end

---Open on a tab; pressing the same tab's key again closes the window.
function Window.ToggleTab(key)
    if frame and frame:IsShown() and currentTab == key then
        frame:Hide()
        return
    end
    Window.Show()
    Window.SetTab(key)
end

-- Keybinds (Bindings.xml) need a global to call.
BINDING_NAME_FRIENDLOG_TOGGLE = "Open / close FriendLog"
BINDING_NAME_FRIENDLOG_FRIENDS = "Friends"
BINDING_NAME_FRIENDLOG_ALLIES = "Recent Allies"
BINDING_NAME_FRIENDLOG_REQUESTS = "Friend Requests"
BINDING_NAME_FRIENDLOG_RAID = "Raid (Blizzard's window)"

FriendLog = {
    Toggle = function() Window.Toggle() end,
    ToggleTab = function(key) Window.ToggleTab(key) end,
    ToggleRaid = OpenBlizzardRaidTab,
}
