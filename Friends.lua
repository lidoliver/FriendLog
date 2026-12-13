-- FriendLog: list data for the window (live API for online friends, cache for offline ones)

local _, ns = ...

local Friends = {}
ns.Friends = Friends

local FOREVER, ELSEWHERE, OFFLINE = 1, 2, 3
Friends.FOREVER, Friends.ELSEWHERE, Friends.OFFLINE = FOREVER, ELSEWHERE, OFFLINE

local STATUS_TITLES = {
    [FOREVER] = "Playing Forever",
    [ELSEWHERE] = "Online elsewhere",
    [OFFLINE] = "Offline",
}
local FACTION_ORDER = { Alliance = 1, Horde = 2 }

local function InGroup(guid)
    return guid ~= nil and C_PartyInfo.IsGUIDInGroup(guid)
end

local function IsForeverCharacter(game)
    return game and game.clientProgram == BNET_CLIENT_WOW and game.wowProjectID == WOW_PROJECT_ID
        and game.characterName and game.characterName ~= ""
end

-- Blizzard's "best" game account isn't always the Forever one (e.g. Forever + the app).
local function ForeverGameAccount(index)
    for g = 1, C_BattleNet.GetFriendNumGameAccounts(index) do
        local game = C_BattleNet.GetFriendGameAccountInfo(index, g)
        if game and game.isOnline and IsForeverCharacter(game) and game.playerGuid then
            return game
        end
    end
end

-- Character data straight from Blizzard, shaped like a cache record.
local function LiveCharacter(game)
    return {
        name = game.characterName,
        level = (game.characterLevel or 0) > 0 and game.characterLevel or nil,
        ---@diagnostic disable-next-line: undefined-field -- in Forever's BNetGameAccountInfo, missing from Ketho's annotations
        classFile = game.classFilename ~= "" and game.classFilename or nil,
        race = game.raceName,
        faction = game.factionName,
        zone = game.areaName,
        region = game.regionID,
    }
end

---Can I invite this character to my group? Blizzard's own check (region, game version,
---cross-faction rules) plus same faction. Ruleset isn't checked: no API tells us a friend's ruleset.
---@return boolean ok, string? reason
local function InviteState(guid, faction, friendIndex)
    if InGroup(guid) then return false, "Already in your group" end
    if faction and faction ~= UnitFactionGroup("player") then return false, "Different faction" end
    if friendIndex and FriendsListUtil and FriendsListUtil.GetBattleNetFriendPartyInviteRestriction then
        local restriction = FriendsListUtil.GetBattleNetFriendPartyInviteRestriction(friendIndex)
        if restriction ~= BattleNetFriendPartyInviteRestrictionType.None then
            return false, FriendsListUtil.GetBattleNetFriendPartyInviteRestrictionText(restriction)
        end
    end
    return true
end

local function BattleNetEntry(index)
    local info = C_BattleNet.GetFriendAccountInfo(index)
    if not info then return end
    local best = info.gameAccountInfo
    local forever = ForeverGameAccount(index)
    local hasTag = info.battleTag and info.battleTag ~= ""

    local entry = {
        kind = "bnet",
        index = index,
        key = hasTag and ("bnet:" .. info.battleTag) or ("bnet#" .. info.bnetAccountID),
        battleTag = hasTag and info.battleTag or nil,
        ---@diagnostic disable-next-line: undefined-field -- Forever field, missing from Ketho's annotations
        isTitle = info.friendLevel == Enum.BattleNetFriendLevel.Title,
        accountInfo = info,
        favorite = info.isFavorite,
        note = info.note ~= "" and info.note or nil,
        broadcast = info.customMessage ~= "" and info.customMessage or nil,
        afk = info.isAFK or (best and best.isGameAFK),
        dnd = info.isDND or (best and best.isGameBusy),
    }

    if forever then
        entry.status = FOREVER
        entry.game = forever
        entry.guid = forever.playerGuid
        entry.char = LiveCharacter(forever)
        entry.canInvite, entry.inviteReason = InviteState(forever.playerGuid, forever.factionName, index)
        entry.inGroup = InGroup(forever.playerGuid)
    else
        entry.status = (best and best.isOnline) and ELSEWHERE or OFFLINE
        entry.game = entry.status == ELSEWHERE and best or nil
        entry.inviteReason = entry.status == ELSEWHERE and "Not playing Forever" or "Offline"
        -- Title friends keep their character info while offline; others come from the cache.
        if IsForeverCharacter(best) and not best.isOnline then
            entry.guid = best.playerGuid
            entry.char = LiveCharacter(best)
        elseif hasTag then
            local newest = ns.Cache.CharactersOf(info.battleTag)[1]
            if newest then entry.guid, entry.char = newest.guid, newest.c end
        end
        if entry.guid and not entry.char then entry.char = ns.db.characters[entry.guid] end
    end

    if entry.status ~= OFFLINE then
        entry.lastOnline = time()
    elseif info.lastOnlineTime and info.lastOnlineTime > 0 then
        entry.lastOnline = info.lastOnlineTime -- covers time we weren't logged in, so it wins
    else
        local account = hasTag and ns.db.accounts[info.battleTag]
        entry.lastOnline = (account and account.lastOnline) or (entry.char and entry.char.lastSeen)
    end

    entry.sortName = (hasTag and info.battleTag or (entry.char and entry.char.name) or ""):lower()
    return entry
end

-- Old-style character friends (Forever converts most of these into pinned recent allies).
local function CharacterFriendEntry(index)
    local info = C_FriendList.GetFriendInfoByIndex(index)
    if not (info and info.name) then return end
    local cached = info.guid and ns.db.characters[info.guid]
    local entry = {
        kind = "wow",
        index = index,
        key = "wow:" .. (info.guid or info.name),
        name = info.name,
        guid = info.guid,
        char = cached or { name = info.name },
        note = info.notes ~= "" and info.notes or nil,
        afk = info.afk,
        dnd = info.dnd,
        status = info.connected and FOREVER or OFFLINE,
    }
    if info.connected then
        entry.char.level = info.level > 0 and info.level or entry.char.level
        entry.liveZone = info.area
        entry.canInvite, entry.inviteReason = InviteState(info.guid, entry.char.faction)
        entry.inGroup = InGroup(info.guid)
    else
        entry.inviteReason = "Offline"
    end
    entry.lastOnline = info.connected and time() or (cached and cached.lastSeen)
    entry.sortName = info.name:lower()
    return entry
end

function Friends.All()
    local list = {}
    for i = 1, BNGetNumFriends() do
        list[#list + 1] = BattleNetEntry(i)
    end
    for i = 1, C_FriendList.GetNumFriends() do
        list[#list + 1] = CharacterFriendEntry(i)
    end
    return list
end

function Friends.Faction(entry)
    return entry.char and entry.char.faction or nil
end

local function Level(entry)
    return entry.char and entry.char.level or 0
end

-- Battle.net account names are protected strings: we can display them but not read them,
-- so search uses BattleTag, note, character names and zone instead.
local function Matches(entry, text)
    local function has(s) return s and s:lower():find(text, 1, true) end
    if has(entry.battleTag) or has(entry.name) or has(entry.note) then return true end
    if entry.char and (has(entry.char.name) or has(entry.char.zone)) then return true end
    for _, known in ipairs(entry.battleTag and ns.Cache.CharactersOf(entry.battleTag) or {}) do
        if has(known.c.name) then return true end
    end
    return false
end
Friends.Matches = Matches

local SORTS = {
    status = function(a, b)
        if a.status ~= b.status then return a.status < b.status end
        if a.status == OFFLINE then
            return (a.lastOnline or 0) > (b.lastOnline or 0)
        end
        return a.sortName < b.sortName
    end,
    name = function(a, b) return a.sortName < b.sortName end,
    lastSeen = function(a, b)
        if (a.lastOnline or 0) ~= (b.lastOnline or 0) then return (a.lastOnline or 0) > (b.lastOnline or 0) end
        return a.sortName < b.sortName
    end,
    level = function(a, b)
        local la, lb = Level(a), Level(b)
        if la ~= lb then return la > lb end
        return a.sortName < b.sortName
    end,
}
Friends.SORT_OPTIONS = {
    { key = "status", text = "Status" },
    { key = "lastSeen", text = "Last seen" },
    { key = "name", text = "Name" },
    { key = "level", text = "Level" },
}
Friends.GROUP_OPTIONS = {
    { key = "status", text = "Online status" },
    { key = "faction", text = "Faction" },
    { key = "none", text = "No groups" },
}

-- Favorites always get their own group on top, like Blizzard's list.
local GROUPERS = {
    status = function(entry) return "status:" .. entry.status, STATUS_TITLES[entry.status], entry.status end,
    faction = function(entry)
        local faction = Friends.Faction(entry)
        return "faction:" .. (faction or "?"), faction or "Faction unknown", FACTION_ORDER[faction] or 3
    end,
    none = function() return "friends", "Friends", 1 end,
}

---Group rows into headers + entries.
---@param entries table[]
---@param grouper fun(entry): string, string, number
---@param sorter function
local function Grouped(entries, grouper, sorter)
    local collapsed = ns.db.settings.collapsed
    local groups, order = {}, {}
    for _, entry in ipairs(entries) do
        local key, title, rank = grouper(entry)
        local group = groups[key]
        if not group then
            group = { key = key, title = title, rank = rank, entries = {}, online = 0 }
            groups[key] = group
            order[#order + 1] = group
        end
        table.insert(group.entries, entry)
        if entry.status ~= OFFLINE then group.online = group.online + 1 end
    end
    table.sort(order, function(a, b) return a.rank < b.rank end)

    local rows = {}
    for _, group in ipairs(order) do
        table.sort(group.entries, sorter)
        rows[#rows + 1] = {
            isHeader = true,
            key = group.key,
            title = group.title,
            online = group.online,
            count = #group.entries,
            collapsed = collapsed[group.key],
        }
        if not collapsed[group.key] then
            for _, entry in ipairs(group.entries) do
                rows[#rows + 1] = entry
            end
        end
    end
    return rows
end
Friends.Grouped = Grouped

---@param search string?
---@return table rows, number online, number total
function Friends.BuildRows(search)
    local s = ns.db.settings
    search = strtrim(search or ""):lower()
    local sorter = SORTS[s.sort] or SORTS.status
    local grouper = GROUPERS[s.group] or GROUPERS.status

    local kept = {}
    local online, total = 0, 0
    for _, entry in ipairs(Friends.All()) do
        total = total + 1
        if entry.status ~= OFFLINE then online = online + 1 end
        if (s.showOffline or entry.status ~= OFFLINE)
            and (s.faction == "all" or Friends.Faction(entry) == s.faction)
            and (search == "" or Matches(entry, search)) then
            kept[#kept + 1] = entry
        end
    end

    local function withFavorites(entry)
        if entry.favorite then return "favorites", "Favorites", 0 end
        return grouper(entry)
    end
    return Grouped(kept, withFavorites, sorter), online, total
end

---------------------------------------------------------------------------
-- Friend requests
---------------------------------------------------------------------------
function Friends.Requests()
    local list = {}
    for i = 1, BNGetNumFriendInvites() do
        local info = C_BattleNet.GetFriendInviteInfo(i)
        if info then
            list[#list + 1] = {
                kind = "request",
                key = "request:" .. info.inviteID,
                inviteID = info.inviteID,
                name = info.accountName,
                time = info.creationTimestamp,
                ---@diagnostic disable-next-line: undefined-field -- Forever field, missing from Ketho's annotations
                isTitle = info.friendLevel == Enum.BattleNetFriendLevel.Title,
            }
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Recent allies: Blizzard's list plus the ones it has forgotten but we remember
---------------------------------------------------------------------------
local ALLY_GROUPS = {
    online = { "Online", 1 },
    recent = { "Recent allies", 2 },
    remembered = { "Remembered by FriendLog", 3 },
    saved = { "Saved by FriendLog", 3 },
}

local function NewestInteraction(interactions)
    local newest
    for _, interaction in ipairs(interactions or {}) do
        if not newest or interaction.timestamp > newest.timestamp then newest = interaction end
    end
    return newest
end

local function AllyEntry(guid, c)
    return {
        kind = "ally",
        key = "ally:" .. guid,
        guid = guid,
        name = c.name,
        fullName = c.name,
        char = c,
        status = OFFLINE,
        sortName = (c.name or ""):lower(),
        lastOnline = c.lastSeen,
    }
end

---@param search string?
function Friends.Allies(search)
    search = strtrim(search or ""):lower()
    local entries, seen = {}, {}
    -- Addons can't request this data (protected); Blizzard loads it when its own Recent Allies tab opens.
    local ready = C_RecentAllies and C_RecentAllies.IsSystemEnabled() and C_RecentAllies.IsRecentAllyDataReady()

    if ready then
        for _, ally in ipairs(C_RecentAllies.GetRecentAllies()) do
            local cd, state = ally.characterData, ally.stateData
            local c = ns.db.characters[cd.guid] or { name = cd.name, level = cd.level }
            local entry = AllyEntry(cd.guid, c)
            entry.fullName = cd.fullName
            entry.live = true
            entry.status = state.isOnline and FOREVER or OFFLINE
            entry.afk, entry.dnd = state.isAFK, state.isDND
            entry.pinned = state.pinExpirationDate ~= nil
            entry.note = ally.interactionData.note
            entry.interaction = NewestInteraction(ally.interactionData.interactions)
            entry.liveZone = state.currentLocation
            if state.isOnline then
                entry.lastOnline = time()
                entry.canInvite, entry.inviteReason = InviteState(cd.guid, c.faction)
                entry.inGroup = InGroup(cd.guid)
            else
                entry.inviteReason = "Offline"
            end
            entry.group = state.isOnline and "online" or "recent"
            seen[cd.guid] = true
            entries[#entries + 1] = entry
        end
    end

    for guid, c in pairs(ns.db.characters) do
        if c.recentAlly and not seen[guid] then
            local entry = AllyEntry(guid, c)
            entry.remembered = ready
            entry.inviteReason = ready and "Not in Blizzard's list any more" or "Online status not loaded"
            entry.group = ready and "remembered" or "saved"
            entries[#entries + 1] = entry
        end
    end

    local kept = {}
    for _, entry in ipairs(entries) do
        if search == "" or Matches(entry, search) then kept[#kept + 1] = entry end
    end
    local function grouper(entry)
        local g = ALLY_GROUPS[entry.group]
        return "ally:" .. entry.group, g[1], g[2]
    end
    local function sorter(a, b)
        if (a.pinned and 1 or 0) ~= (b.pinned and 1 or 0) then return a.pinned == true end
        local ta = a.interaction and a.interaction.timestamp or a.lastOnline or 0
        local tb = b.interaction and b.interaction.timestamp or b.lastOnline or 0
        if ta ~= tb then return ta > tb end
        return a.sortName < b.sortName
    end
    return Grouped(kept, grouper, sorter)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
function Friends.CanWhisper(entry)
    return entry.status ~= OFFLINE
end

function Friends.Whisper(entry)
    if entry.kind == "bnet" then
        ChatFrameUtil.SendBNetTell(entry.accountInfo.accountName)
    else
        ChatFrameUtil.SendTell(entry.fullName or entry.name)
    end
end

function Friends.Invite(entry)
    if not entry.canInvite then return end
    if entry.kind == "bnet" then
        FriendsListUtil.InviteOrRequestToJoin(entry.game.playerGuid, entry.game.gameAccountID)
    else
        C_PartyInfo.InviteUnit(entry.fullName or entry.name)
    end
end

function Friends.SetPinned(entry, pinned)
    C_RecentAllies.SetRecentAllyPinned(entry.guid, pinned)
end

-- Blizzard's own menu: set note, favourite, remove friend...
function Friends.OpenBlizzardMenu(entry)
    if entry.kind == "bnet" then
        local info = entry.accountInfo
        FriendsFrame_ShowBNDropdown(info.accountName, entry.status ~= OFFLINE, nil, nil, nil, 1,
            info.bnetAccountID, nil, nil, nil, nil, info.battleTag)
    elseif entry.kind == "wow" then
        FriendsFrame_ShowDropdown(entry.name, entry.status ~= OFFLINE, nil, nil, nil, 1,
            nil, nil, nil, nil, entry.guid)
    end
end

---------------------------------------------------------------------------
-- /flog raw: dump everything Blizzard returns for a friend (for finding new fields)
---------------------------------------------------------------------------
local function PrintFields(label, t)
    local keys = {}
    for k, v in pairs(t) do
        if type(v) ~= "table" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    print("|cffffd200" .. label .. "|r")
    for _, k in ipairs(keys) do
        print(("  %s = %s"):format(k, tostring(t[k])))
    end
end

ns.AddCommand("raw", "<BattleTag or character name>: print every field Blizzard gives for that friend", function(query)
    query = strtrim(query or ""):lower()
    if query == "" then
        ns.Print("Usage: /flog raw <BattleTag or character name>")
        return
    end
    local found = false
    for i = 1, BNGetNumFriends() do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        local match = (info and info.battleTag and info.battleTag:lower():find(query, 1, true)) ~= nil
        for g = 1, C_BattleNet.GetFriendNumGameAccounts(i) do
            local game = C_BattleNet.GetFriendGameAccountInfo(i, g)
            if game and game.characterName and game.characterName:lower():find(query, 1, true) then match = true end
        end
        if match then
            found = true
            PrintFields("Account " .. i, info)
            for g = 1, C_BattleNet.GetFriendNumGameAccounts(i) do
                PrintFields("  Game account " .. g, C_BattleNet.GetFriendGameAccountInfo(i, g) or {})
            end
        end
    end
    if not found then ns.Print(("No Battle.net friend matches \"%s\" (try their BattleTag or character name)."):format(query)) end
end)
