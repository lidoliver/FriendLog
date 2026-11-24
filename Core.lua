-- FriendLog: Core
-- Namespace, event dispatch, saved data and the /flog slash command.
-- Original code. Anything borrowed is credited in CREDITS.md and at the spot it's used.

local ADDON_NAME, ns = ...

ns.name = ADDON_NAME
ns.version = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "dev"

-- Bump this when the shape of FriendLogDB changes, and add a migration step.
local DB_SCHEMA = 1

---Print to chat with the addon's coloured prefix.
function ns.Print(...)
    print("|cff66ccffFriendLog|r", ...)
end

---------------------------------------------------------------------------
-- Events: one hidden frame receives every event and fans it out to the
-- functions registered with ns.On, so each file can listen independently.
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

---Run fn every time event fires. Several handlers per event are fine.
---@param event string
---@param fn function
function ns.On(event, fn)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        eventFrame:RegisterEvent(event)
    end
    list[#list + 1] = fn
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event]) do
        fn(...)
    end
end)

---------------------------------------------------------------------------
-- Saved data. WoW loads FriendLogDB from WTF/.../SavedVariables just before
-- ADDON_LOADED fires for us, and writes it back on logout or /reload.
---------------------------------------------------------------------------
ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    FriendLogDB = FriendLogDB or {}
    FriendLogDB.schema = FriendLogDB.schema or DB_SCHEMA
    ns.db = FriendLogDB
end)

ns.On("PLAYER_LOGIN", function()
    ns.Print(("v%s loaded. Type /flog for commands."):format(ns.version))
end)

---------------------------------------------------------------------------
-- Slash commands: other files add subcommands with ns.AddCommand.
---------------------------------------------------------------------------
local commands, commandOrder = {}, {}

---@param name string    subcommand typed after /flog
---@param help string    one line shown in /flog help
---@param fn fun(args: string)
function ns.AddCommand(name, help, fn)
    commands[name] = { help = help, fn = fn }
    commandOrder[#commandOrder + 1] = name
end

local function ShowHelp()
    ns.Print(("v%s commands:"):format(ns.version))
    for _, name in ipairs(commandOrder) do
        print(("  /flog %s  %s"):format(name, commands[name].help))
    end
end

SLASH_FRIENDLOG1 = "/flog"
SlashCmdList.FRIENDLOG = function(msg)
    local cmd, rest = strtrim(msg or ""):match("^(%S*)%s*(.*)$")
    local entry = commands[cmd:lower()]
    if entry then
        entry.fn(rest)
    else
        ShowHelp()
    end
end

ns.AddCommand("count", "count your friends (checks the friend APIs answer)", function()
    local bnTotal, bnOnline = BNGetNumFriends()
    local charTotal = C_FriendList.GetNumFriends()
    local charOnline = C_FriendList.GetNumOnlineFriends()
    ns.Print(("Battle.net friends: %d (%d online). Character friends: %d (%d online).")
        :format(bnTotal, bnOnline, charTotal, charOnline))
    ns.Print(("This client: WOW_PROJECT_ID %s, interface %s.")
        :format(tostring(WOW_PROJECT_ID), tostring((select(4, GetBuildInfo())))))
end)
