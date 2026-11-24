# FriendLog roadmap

A better friends list for WoW Forever (Interface 16001, Retail/Midnight API).

**Core idea:** for offline friends, Blizzard's API returns almost nothing beyond a name, a note and
a rough "last online" time. Everything else (level, zone, faction, which character) is only
visible while the friend is online *and* you are logged in. So FriendLog records what it sees and
shows the recorded data later. The cache is the foundation and the rest of the features read from it.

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

## Phase 1: Cache (the foundation)  ← *next*
- Listen to `FRIENDLIST_UPDATE`, `BN_FRIEND_INFO_CHANGED`, `BN_FRIEND_ACCOUNT_ONLINE/OFFLINE`, `PLAYER_LOGIN`
- Store per **character**, so Phase 4 can show all of a friend's alts:
  name, realm, class, race, faction, level, zone, game/project, first seen, last seen
- Link characters to their Battle.net account (one account → many characters)
- Choose stable keys. Find out whether `bnetAccountID` is stable across sessions; if not, key by
  battleTag. Character key = GUID or Name-Realm.
- Schema version + migrations from day one (`FriendLogDB.schema`)

## Phase 2: Offline info in tooltips (first visible result)
- Add lines to Blizzard's friend tooltip without touching the list:
  *"Last seen 3d ago: Lv 42 Orc Shaman, Stranglethorn"*
- Hook with `hooksecurefunc` (only reads data, doesn't replace Blizzard's functions)

## Phase 3: Our own friends window
- Standalone frame using modern ScrollBox / DataProvider templates
- Sort and group by faction, game, online status, last seen, level; faction filter
- Friend groups are possible here because the list data is ours (EllesmereUI had to drop groups)
- Whisper/invite using the approach proven in the Phase 0 proof of concept

## Phase 4: Character profiles
- Click a friend to open a profile listing **every character we've seen them on**, each showing how it
  looked the last time we saw it: class, race, faction, level, realm, zone, last seen
- Account-level summary: main (most played), total characters, factions played
- Limit: we only know about characters they logged into while we were online

## Phase 5: Activity history ("what they did recently")
- Per-friend timeline shown inside the profile: level-ups, character switches, zone changes, sessions
- Patterns such as "usually on weekday evenings"
- Ring buffer per friend so SavedVariables stays small

## Backlog (add ideas freely)
- Notes and tags per friend / per character
- Alerts: "tell me when X logs in on their Paladin"
- Guild members as well as friends
- Share caches between friends who run FriendLog (`C_ChatInfo.SendAddonMessage`)
- Settings panel (`Settings` API)
- Publish on CurseForge (Forever flavor) once it works

## Known limits
- No data from while *you* were offline. We only see what happens while we're logged in.
- Gear and achievements need you to inspect the player in person (they have to be nearby).
- Midnight "secret values": the friend APIs don't return secret values today (checked in the Forever API
  docs, build 1.60.1.71037), but re-check after patches.
