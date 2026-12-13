# FriendLog roadmap

A better friends list for WoW Forever (Interface 16001, Retail/Midnight API).

**Core idea:** for offline friends, Blizzard's API returns almost nothing beyond a name, a note and
a rough "last online" time. Everything else (level, zone, faction, which character) is only
visible while the friend is online *and* you are logged in. So FriendLog records what it sees and
shows the recorded data later. The cache is the foundation and the rest of the features read from it.

**Look and feel:** FriendLog should look and work like Blizzard's own friends list (same frame style,
tabs, rows, icons, right-click menu, opened with the same key), plus more and better features.

**Design rule:** build our own window and don't change Blizzard's friends list. Modifying
Blizzard's list data taints Battle.net whispers in 12.x (found by EllesmereUIFriends; see their TOC notes).

---

## Phase 0: Dev setup + proof of concept ✅ (2026-11-24)
- [x] Repo, TOC (`## Interface: 16001`), Core.lua (events, SavedVariables, `/flog`)
- [x] Symlink into `_forever_/Interface/AddOns/FriendLog`
- [x] lua-language-server + Ketho's WoW API annotations (`.luarc.json`)
- [x] Install BugSack + BugGrabber (catch Lua errors in game): 0 errors after first session
- [x] In game: addon loads, `/flog count` works, SavedVariables round-trip (`FriendLogDB.schema = 1` written)
- [x] **Proof of concept:** `/flog spike`, then whisper + invite from our own buttons worked, with no errors.
      taint.log wasn't enabled for this test, so turn it on (`/console taintLog 1`) when building Phase 3's window.
      Keep Spike.lua's Whisper/Invite logic as the starting point for Phase 3, then delete the file.

## Phase 1: Cache (the foundation) ✅ (verified in game by 2026-12-10, 107 characters recorded)
- Listen to `FRIENDLIST_UPDATE`, `BN_FRIEND_INFO_CHANGED`, `BN_FRIEND_ACCOUNT_ONLINE/OFFLINE`, `PLAYER_LOGIN`
- Store per **character**, so Phase 4 can show all of a friend's alts:
  name, realm, class, race, faction, level, zone, game/project, first seen, last seen
- Link characters to their Battle.net account (one account → many characters)
- Keys: Battle.net friends by battleTag (`bnetAccountID` is described by Blizzard as an ID for the current session),
  characters by GUID (permanent)
- Debug commands: `/flog cache` (counts), `/flog who <name|BattleTag>` (everything recorded)
- Schema version + migrations from day one (`FriendLogDB.schema`)

## Phase 2: Offline info in tooltips (dropped: our window's tooltips do this instead)
- Add lines to Blizzard's friend tooltip without touching the list:
  *"Last seen 3d ago: Lv 42 Orc Shaman, Stranglethorn"*
- Hook with `hooksecurefunc` (only reads data, doesn't replace Blizzard's functions)

## Phase 3: Our own friends window, looking like Blizzard's  ← *current, needs in-game test*
Blizzard's Forever window is the new Social UI (`Blizzard_SocialUI`): side tabs, big cards. Ours copies the look, more compact.
- [x] Friends tab: compact cards (Blizzard's card art), Favorites group on top, offline friends show last character,
      search, sort/group/faction filter, double-click whisper, right-click menu (+ Blizzard's menu as fallback)
- [x] Invite button only clickable when it works: Blizzard's restriction check + same faction
- [ ] Ruleset: no known source yet (GUID realm numbers are shards, many per ruleset; GetRealmID() = 0). Check `/flog raw` output
- [x] Friend Requests tab (accept/decline), count on the tab
- [x] Recent Allies tab: Blizzard's list + allies it has forgotten ("Remembered by FriendLog"), pin/unpin
- [x] Raid tab opens Blizzard's window on its Raid tab (raid roster stays Blizzard's)
- [x] Keybind "Open / close FriendLog", `/flog` toggles the window
- [ ] Test with `/console taintLog 1`: whisper, invite, accept request, Blizzard menu, Raid tab hand-off
- [ ] Battle.net bar (own status / BattleTag / broadcast)?

## Phase 4: Character profiles  (first version: Profile.lua panel)
- Click a friend to open a profile listing **every character we've seen them on**, each showing how it
  looked the last time we saw it: class, race, faction, level, realm, zone, last seen
- Account-level summary: main (most played), total characters, factions played
- Limit: we only know about characters they logged into while we were online

## Phase 5: Activity history ("what they did recently")
- Per-friend timeline shown inside the profile: level-ups, character switches, zone changes, sessions
- Patterns such as "usually on weekday evenings"
- Ring buffer per friend so SavedVariables stays small

## Phase 6: Inspect memory (gear)
- When we inspect a friend's character (`INSPECT_READY`), save item links per slot + item level + time, keyed by GUID
- Show it in the profile: click a character → paperdoll-style slot grid, item tooltips via `GameTooltip:SetHyperlink`
- Maybe: auto-inspect friends who are nearby/grouped (`CanInspect` + `NotifyInspect`, throttled, never in combat)
- Store only links (strings), not full item data, so SavedVariables stays small

## Backlog (add ideas freely)
- Notes and tags per friend / per character
- Alerts: "tell me when X logs in on their Paladin"
- Guild members as well as friends
- Share caches between friends who run FriendLog (`C_ChatInfo.SendAddonMessage`)
- Settings panel (`Settings` API)
- Publish on CurseForge (Forever flavor) once it works

## Forever specifics
- **Names:** every character has `First Surname` (space separator, surname is mandatory), unique per
  **region** across all rulesets, so no `-Realm`.
  Stored as name + firstName + surname (split with Blizzard's `NameUtil.SplitPlayerNameIntoParts`).
- **Rulesets** replace realms. We expect a friend's `realmDisplayName` to be their ruleset; shown as `<PvP>`.
- **Regions:** Battle.net friends can be in another region (`regionID`, `isInCurrentRegion`). We can't invite
  them, and their characters are tagged `[NA]` etc.
- Hardcore characters that die can move to another ruleset, so a character's ruleset can change. We key on
  GUID and just update the ruleset field.
- **WoW-only friends are "title friends"** (2026-12-13): Battle.net entries with `friendLevel = Title` and no BattleTag;
  old character friends were converted to pinned recent allies (`isConvertedLegacyFriend`).
- **Ruleset is NOT the GUID realm number**: recent allies on one ruleset span 8+ realm numbers, and GetRealmID() returns 0.
- **Verified in game (2026-12):** `characterName` includes the surname. `realmDisplayName`/`realmName` are empty for
  Battle.net friends, so the ruleset isn't available from the friend API; ruleset sorting needs another source.

## Known limits
- No data from while *you* were offline. We only see what happens while we're logged in.
- Gear and achievements need you to inspect the player in person (they have to be nearby).
- Midnight "secret values": the friend APIs don't return secret values today (checked in the Forever API
  docs, build 1.60.1.71037), but re-check after patches.
