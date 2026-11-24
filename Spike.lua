-- FriendLog: Phase 0 spike (temporary, delete once Phase 0 is signed off)
--
-- Question: can buttons in OUR OWN frame whisper and invite friends without
-- tainting Blizzard's chat and invite code?
-- EllesmereUIFriends found that modifying Blizzard's friends list tainted
-- Battle.net whispers, so the design of the whole addon depends on this answer.
-- The calls below are the same public functions Blizzard's own Forever friends
-- frame uses (ChatFrameUtil.SendTell / SendBNetTell, C_BattleNet.InviteFriend,
-- C_PartyInfo.InviteUnit). We call them; we don't copy Blizzard's code.

local _, ns = ...

local MAX_ROWS = 15
local ROW_HEIGHT = 24

local frame -- built the first time /flog spike runs

---Friends who are online in WoW right now, Battle.net first.
local function CollectOnlineFriends()
    local list = {}

    for i = 1, BNGetNumFriends() do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        local game = info and info.gameAccountInfo
        if info and game and game.isOnline and game.clientProgram == BNET_CLIENT_WOW and game.characterName then
            list[#list + 1] = {
                kind = "bnet",
                label = ("%s: %s-%s (project %s)"):format(info.accountName, game.characterName,
                    game.realmName or "?", tostring(game.wowProjectID)),
                accountName = info.accountName,
                gameAccountID = game.gameAccountID,
            }
        end
    end

    for i = 1, C_FriendList.GetNumFriends() do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.connected then
            list[#list + 1] = {
                kind = "char",
                label = ("%s (character friend)"):format(info.name),
                name = info.name,
            }
        end
    end

    return list
end

local function Whisper(entry)
    ns.Print("spike: whisper", entry.label)
    if entry.kind == "bnet" then
        ChatFrameUtil.SendBNetTell(entry.accountName)
    else
        ChatFrameUtil.SendTell(entry.name)
    end
end

local function Invite(entry)
    ns.Print("spike: invite", entry.label)
    if entry.kind == "bnet" then
        C_BattleNet.InviteFriend(entry.gameAccountID)
    else
        C_PartyInfo.InviteUnit(entry.name)
    end
end

local function Refresh()
    if not (frame and frame:IsShown()) then return end
    local list = CollectOnlineFriends()
    for i, row in ipairs(frame.rows) do
        row.entry = list[i]
        if row.entry then
            row.text:SetText(row.entry.label)
            row:Show()
        else
            row:Hide()
        end
    end
    frame.empty:SetShown(#list == 0)
end

local function CreateSpikeFrame()
    local f = CreateFrame("Frame", "FriendLogSpikeFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(500, 50 + MAX_ROWS * ROW_HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "FriendLogSpikeFrame") -- Escape closes it

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.title:SetPoint("CENTER", f.TitleBg, "CENTER")
    f.title:SetText("FriendLog: Phase 0 spike")

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER")
    f.empty:SetText("No friends online in WoW right now.")

    f.rows = {}
    for i = 1, MAX_ROWS do
        local row = CreateFrame("Frame", nil, f)
        row:SetSize(f:GetWidth() - 28, ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 14, -30 - (i - 1) * ROW_HEIGHT)

        row.invite = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.invite:SetSize(64, 20)
        row.invite:SetPoint("RIGHT")
        row.invite:SetText("Invite")
        row.invite:SetScript("OnClick", function() Invite(row.entry) end)

        row.whisper = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.whisper:SetSize(70, 20)
        row.whisper:SetPoint("RIGHT", row.invite, "LEFT", -4, 0)
        row.whisper:SetText("Whisper")
        row.whisper:SetScript("OnClick", function() Whisper(row.entry) end)

        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT")
        row.text:SetPoint("RIGHT", row.whisper, "LEFT", -6, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)

        f.rows[i] = row
    end

    f:SetScript("OnShow", function()
        C_FriendList.ShowFriends() -- ask the server for fresh data; FRIENDLIST_UPDATE follows
        Refresh()
    end)
    return f
end

ns.On("FRIENDLIST_UPDATE", Refresh)
ns.On("BN_FRIEND_INFO_CHANGED", Refresh)

ns.AddCommand("spike", "open the Phase 0 whisper/invite test window", function()
    frame = frame or CreateSpikeFrame()
    frame:Show()
    Refresh()
end)
