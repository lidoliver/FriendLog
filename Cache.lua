-- FriendLog: Cache (Phase 1)
-- Records what we can see about friends while they're online, so we still know
-- it after they log off. Blizzard's API gives almost nothing for offline friends;
-- this file is the reason FriendLog can show more.
-- Original code. Anything borrowed is credited in CREDITS.md and at the spot it's used.

local _, ns = ...

local Cache = {}
ns.Cache = Cache

local SCAN_DELAY = 1     -- seconds: friend events come in bursts; scan once per burst
local TICK_INTERVAL = 60 -- seconds: refresh "last seen" for friends who are just sitting online

-- Battle.net "clients" that are launchers/apps, not games someone is playing.
local NOT_A_GAME = { [BNET_CLIENT_APP] = true, [BNET_CLIENT_CLNT] = true, BSAp = true }

-- Session-only state (not saved).
local onlineGuids = {}  -- characters seen online in the latest scan
local lastScanTime

---------------------------------------------------------------------------
-- Race -> faction, for character friends (Battle.net gives faction directly).
-- Built once from the game's own race data. Races that exist on both sides
-- (Pandaren, Dracthyr, Earthen...) share one name, so they map to false = unknown.
---------------------------------------------------------------------------
local raceFaction

local function FactionForRace(englishRace)
    if not raceFaction then
        raceFaction = {}
        for raceID = 1, 100 do
            local race = C_CreatureInfo.GetRaceInfo(raceID)
            local faction = race and C_CreatureInfo.GetFactionInfo(raceID)
            local tag = faction and faction.groupTag
            if race and (tag == "Alliance" or tag == "Horde") then
                local known = raceFaction[race.clientFileString]
                if known == nil then
                    raceFaction[race.clientFileString] = tag
                elseif known ~= tag then
                    raceFaction[race.clientFileString] = false
                end
            end
        end
    end
    return raceFaction[englishRace] or nil
end

---------------------------------------------------------------------------
-- Writing records
---------------------------------------------------------------------------

---Get or create the saved record for a character.
local function CharacterRecord(guid, now)
    local c = ns.db.characters[guid]
    if not c then
        c = { firstSeen = now }
        ns.db.characters[guid] = c
    end
    return c
end

---Copy fields onto a record, skipping nil/empty values so a blank zone
---(loading screen) doesn't overwrite the last good one.
local function Merge(record, fields)
    for key, value in pairs(fields) do
        if value ~= nil and value ~= "" then
            record[key] = value
        end
    end
end

---Every Forever character is "First Surname". Store the parts as well, using
---Blizzard's own splitter (NameUtil, Camelot) so we follow their rules.
---If an API hands us only one part, surname stays nil = "not known yet".
local function AddNameParts(fields)
    if fields.name and NameUtil and NameUtil.SplitPlayerNameIntoParts then
        local first, surname = NameUtil.SplitPlayerNameIntoParts(fields.name)
        fields.firstName = first or fields.name
        fields.surname = surname
    end
    return fields
end

---A character is online right now: update everything we know about it.
local function SeeCharacter(guid, fields, now)
    local c = CharacterRecord(guid, now)
    Merge(c, AddNameParts(fields))
    c.lastSeen = now
    onlineGuids[guid] = true
    return c
end

local function AccountRecord(battleTag, now)
    local a = ns.db.accounts[battleTag]
    if not a then
        a = { firstSeen = now, characters = {} }
        ns.db.accounts[battleTag] = a
    end
    return a
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
local function ScanBattleNet(now)
    for i = 1, BNGetNumFriends() do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        if info then
            -- Forever's WoW-only ("title") friends have no BattleTag: their characters
            -- are still recorded by GUID, just without an account record.
            local hasTag = info.battleTag and info.battleTag ~= ""
            local account = hasTag and AccountRecord(info.battleTag, now) or nil
            if account and info.lastOnlineTime and info.lastOnlineTime > 0 then
                account.blizzardLastOnline = info.lastOnlineTime
            end
            ---@diagnostic disable-next-line: undefined-field -- Forever field, missing from Ketho's annotations
            local isTitle = info.friendLevel == Enum.BattleNetFriendLevel.Title or nil

            -- A friend can be in several games at once (e.g. Forever + the app).
            for g = 1, C_BattleNet.GetFriendNumGameAccounts(i) do
                local game = C_BattleNet.GetFriendGameAccountInfo(i, g)
                if game and game.isOnline then
                    if account then account.lastOnline = now end
                    if game.clientProgram == BNET_CLIENT_WOW and game.playerGuid and game.characterName then
                        SeeCharacter(game.playerGuid, {
                            name = game.characterName,
                            region = game.regionID,
                            ---@diagnostic disable-next-line: undefined-field -- in Forever's BNetGameAccountInfo, missing from Ketho's annotations
                            classFile = game.classFilename,
                            race = game.raceName,
                            faction = game.factionName,
                            level = (game.characterLevel or 0) > 0 and game.characterLevel or nil,
                            zone = game.areaName,
                            project = game.wowProjectID,
                            battleTag = hasTag and info.battleTag or nil,
                            titleFriend = isTitle,
                        }, now)
                        if account then
                            account.characters[game.playerGuid] = true
                            account.lastCharacter = game.playerGuid
                        end
                    elseif account and not NOT_A_GAME[game.clientProgram] then
                        account.lastGame = {
                            client = game.clientProgram,
                            presence = game.richPresence,
                            time = now,
                        }
                    end
                end
            end
        end
    end
end

local function NewestInteraction(interactions)
    local newest
    for _, interaction in ipairs(interactions or {}) do
        if not newest or interaction.timestamp > newest.timestamp then newest = interaction end
    end
    return newest
end

-- Blizzard forgets recent allies after a while; we keep them.
local function ScanRecentAllies(now)
    if not (C_RecentAllies and C_RecentAllies.IsSystemEnabled() and C_RecentAllies.IsRecentAllyDataReady()) then
        return
    end
    for _, ally in ipairs(C_RecentAllies.GetRecentAllies()) do
        local cd, state = ally.characterData, ally.stateData
        local classInfo = C_CreatureInfo.GetClassInfo(cd.classID)
        local raceInfo = C_CreatureInfo.GetRaceInfo(cd.raceID)
        local factionInfo = C_CreatureInfo.GetFactionInfo(cd.raceID)
        local faction = factionInfo and factionInfo.groupTag
        local fields = {
            name = cd.name,
            level = cd.level > 0 and cd.level or nil,
            classFile = classInfo and classInfo.classFile,
            race = raceInfo and raceInfo.raceName,
            faction = (faction == "Alliance" or faction == "Horde") and faction or nil,
            region = GetCurrentRegion(),
            project = WOW_PROJECT_ID,
            recentAlly = true,
        }
        local interaction = NewestInteraction(ally.interactionData.interactions)
        if interaction then
            fields.lastInteraction = { text = interaction.description, time = interaction.timestamp,
                place = interaction.contextData and interaction.contextData.locationName }
        end
        if state.isOnline then
            fields.zone = state.currentLocation
            SeeCharacter(cd.guid, fields, now)
        else
            Merge(CharacterRecord(cd.guid, now), AddNameParts(fields))
        end
    end
end

local function ScanCharacterFriends(now)
    for i = 1, C_FriendList.GetNumFriends() do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.guid then
            if info.connected then
                -- The friend list only has a localized class name; ask the GUID
                -- for class file, race and realm. It may return nothing.
                local _, classFile, race, englishRace, _, name, realm = GetPlayerInfoByGUID(info.guid)
                SeeCharacter(info.guid, {
                    name = info.name ~= "" and info.name or name, -- same name Blizzard's list shows
                    -- "" means "same realm/ruleset as you".
                    realm = (realm and realm ~= "") and realm or GetRealmName(),
                    realmID = (realm == nil or realm == "") and GetRealmID() or nil,
                    region = GetCurrentRegion(),
                    classFile = classFile,
                    race = race,
                    faction = englishRace and FactionForRace(englishRace),
                    level = info.level > 0 and info.level or nil,
                    zone = info.area,
                    project = WOW_PROJECT_ID,
                    characterFriend = true,
                }, now)
            else
                -- Offline: keep the name so they show up, but don't touch lastSeen.
                local c = CharacterRecord(info.guid, now)
                Merge(c, { name = c.name or info.name, characterFriend = true })
            end
        end
    end
end

function Cache.Scan()
    if not ns.db then return end
    local now = time()
    wipe(onlineGuids)
    ScanBattleNet(now)
    ScanCharacterFriends(now)
    ScanRecentAllies(now)
    lastScanTime = now
    ns.Send("CACHE_UPDATED")
end

-- Several events usually fire together; collapse them into one scan.
local scanQueued = false
function Cache.RequestScan()
    if scanQueued then return end
    scanQueued = true
    C_Timer.After(SCAN_DELAY, function()
        scanQueued = false
        Cache.Scan()
    end)
end

for _, event in ipairs({
    "FRIENDLIST_UPDATE",
    "BN_FRIEND_INFO_CHANGED",
    "BN_FRIEND_ACCOUNT_ONLINE",
    "BN_FRIEND_ACCOUNT_OFFLINE",
    "BN_CONNECTED",
    "BN_FRIEND_INVITE_ADDED",
    "BN_FRIEND_INVITE_REMOVED",
    "BN_FRIEND_INVITE_LIST_INITIALIZED",
    "RECENT_ALLIES_DATA_READY",
    "RECENT_ALLIES_CACHE_UPDATE",
    "RECENT_ALLY_DATA_UPDATED",
}) do
    ns.On(event, Cache.RequestScan)
end

ns.On("PLAYER_LOGIN", function()
    C_FriendList.ShowFriends()
    Cache.RequestScan()
    C_Timer.NewTicker(TICK_INTERVAL, Cache.RequestScan)
end)

-- Friends who are online when we log out were seen right up to now.
ns.On("PLAYER_LOGOUT", function()
    local now = time()
    for guid in pairs(onlineGuids) do
        ns.db.characters[guid].lastSeen = now
    end
end)

---------------------------------------------------------------------------
-- Reading helpers (used by the commands now, and by tooltips/UI later)
---------------------------------------------------------------------------
local PROJECT_NAMES = { [1] = "Retail", [2] = "Classic Era" }

-- Battle.net region IDs. The numbers come from Blizzard's Camelot FriendsFrame.lua
-- (its regionNames table); see CREDITS.md. Short codes are our own.
local REGION_CODES = { [1] = "NA", [2] = "KR", [3] = "EU", [4] = "TW", [5] = "CN" }

---@param guid string?
function Cache.IsOnline(guid)
    return guid ~= nil and onlineGuids[guid] == true
end

---"NA", "EU"... or nil when it's our own region.
function Cache.ForeignRegion(c)
    if c.region and c.region ~= GetCurrentRegion() then
        return REGION_CODES[c.region] or ("region " .. c.region)
    end
end

---"Lv 60 Gnome Priest"
---@param c table
---@param withRace boolean?
function Cache.Summary(c, withRace)
    local parts = {}
    if c.level then parts[#parts + 1] = "Lv " .. c.level end
    if withRace and c.race then parts[#parts + 1] = c.race end
    local className = c.classFile and LOCALIZED_CLASS_NAMES_MALE[c.classFile]
    if className then parts[#parts + 1] = className end
    return table.concat(parts, " ")
end

function Cache.ColoredName(c)
    local color = c.classFile and C_ClassColor.GetClassColor(c.classFile)
    return color and color:WrapTextInColorCode(c.name or "?") or (c.name or "?")
end

---Online first, then newest first.
---@param battleTag string?
---@return { guid: string, c: table }[]
function Cache.CharactersOf(battleTag)
    local list = {}
    local account = battleTag and ns.db.accounts[battleTag]
    if account then
        for guid in pairs(account.characters) do
            local c = ns.db.characters[guid]
            if c then list[#list + 1] = { guid = guid, c = c } end
        end
    end
    table.sort(list, function(a, b)
        local aOnline, bOnline = onlineGuids[a.guid] and 1 or 0, onlineGuids[b.guid] and 1 or 0
        if aOnline ~= bOnline then return aOnline > bOnline end
        return (a.c.lastSeen or 0) > (b.c.lastSeen or 0)
    end)
    return list
end

---"5m ago", "3h ago", "2d ago"
function Cache.Ago(timestamp)
    if not timestamp then return "never" end
    local seconds = time() - timestamp
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return ("%dm ago"):format(seconds / 60) end
    if seconds < 86400 then return ("%dh ago"):format(seconds / 3600) end
    return ("%dd ago"):format(seconds / 86400)
end

---One line describing a character the way we last saw it.
---@param guid string
---@param c table  the saved character record
function Cache.Describe(guid, c)
    local color = c.classFile and C_ClassColor.GetClassColor(c.classFile)
    local name = c.name or "?"
    if color then name = color:WrapTextInColorCode(name) end
    -- Forever: names are unique per region across all rulesets, so instead of
    -- "Name-Realm" we show the ruleset as a tag: "John Smith <PvP>".
    -- Other WoW versions (e.g. a friend on Retail) keep the usual "-Realm".
    if c.realm then
        if c.project == WOW_PROJECT_ID and RegionalUniqueNamesEnabled() then
            name = ("%s |cff999999<%s>|r"):format(name, c.realm)
        else
            name = name .. "-" .. c.realm
        end
    end

    local parts = {}
    if c.level then parts[#parts + 1] = "Lv " .. c.level end
    if c.race then parts[#parts + 1] = c.race end
    local className = c.classFile and LOCALIZED_CLASS_NAMES_MALE[c.classFile]
    if className then parts[#parts + 1] = className end
    if c.faction then parts[#parts + 1] = "(" .. c.faction .. ")" end
    if c.region and c.region ~= GetCurrentRegion() then
        parts[#parts + 1] = "[" .. (REGION_CODES[c.region] or ("region " .. c.region)) .. "]"
    end
    if c.project and c.project ~= WOW_PROJECT_ID then
        parts[#parts + 1] = "[" .. (PROJECT_NAMES[c.project] or ("project " .. c.project)) .. "]"
    end

    return ("%s: %s, %s, %s%s"):format(
        name,
        #parts > 0 and table.concat(parts, " ") or "details unknown",
        c.zone or "zone unknown",
        onlineGuids[guid] and "|cff00ff00online now|r" or ("seen " .. Cache.Ago(c.lastSeen)),
        c.characterFriend and " (character friend)" or "")
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
ns.AddCommand("cache", "show what the cache has recorded so far", function()
    Cache.Scan()
    local accounts, characters, online = 0, 0, 0
    for _ in pairs(ns.db.accounts) do accounts = accounts + 1 end
    for _ in pairs(ns.db.characters) do characters = characters + 1 end
    for _ in pairs(onlineGuids) do online = online + 1 end
    ns.Print(("Cache: %d Battle.net friends, %d characters (%d online now). Last scan %s.")
        :format(accounts, characters, online, lastScanTime and date("%H:%M:%S", lastScanTime) or "never"))
end)

ns.AddCommand("who", "<name or BattleTag>: everything we've recorded about a friend", function(query)
    query = strtrim(query or ""):lower()
    if query == "" then
        ns.Print("Usage: /flog who <character name or BattleTag>")
        return
    end

    local found = 0
    for tag, account in pairs(ns.db.accounts) do
        if tag:lower():find(query, 1, true) then
            found = found + 1
            ns.Print(("%s: online on Battle.net %s (Blizzard says %s)%s")
                :format(tag, Cache.Ago(account.lastOnline), Cache.Ago(account.blizzardLastOnline),
                    account.lastGame and (", last other game: " .. account.lastGame.client .. " "
                        .. Cache.Ago(account.lastGame.time)) or ""))
            for guid in pairs(account.characters) do
                print("   " .. Cache.Describe(guid, ns.db.characters[guid]))
            end
        end
    end
    for guid, c in pairs(ns.db.characters) do
        if c.name and c.name:lower():find(query, 1, true) then
            found = found + 1
            print("  " .. Cache.Describe(guid, c))
        end
    end
    if found == 0 then
        ns.Print(("Nothing recorded for \"%s\" yet."):format(query))
    end
end)
