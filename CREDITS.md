# Credits

## Borrowing policy
We do not copy anyone's code, art or text without first checking that its license allows it.
If we do borrow, we **always** credit it: here, and in a comment at the spot it's used.
No license means all rights reserved, so we don't copy it. We read it to learn and write our own, or we ask the author.

Each borrowed item gets an entry like this:

```
### <what we took>
- Source:  <URL, exact file, commit/version>
- Author:  <name / handle>
- License: <SPDX id> (checked <date>)
- Used in: <our file(s)>
- Changes: <what we modified>
```

## Borrowed code
*None yet.*

## Tools and references (used while developing, not shipped)
- **Ketho/vscode-wow-api**: WoW API type annotations for lua-language-server. Ketho, MIT.
  https://github.com/Ketho/vscode-wow-api
- **Gethe/wow-ui-source** (`forever` branch): Blizzard's UI code, extracted. **Reference only:**
  we call Blizzard's public functions but never paste their code. https://github.com/Gethe/wow-ui-source
- **EllesmereUIFriends** by Ellesmere: its TOC notes on Battle.net whisper taint informed our
  "own window, don't change Blizzard's list" design. No code taken.
- **Battle.net region ID numbers** (1 NA, 2 KR, 3 EU, 4 TW, 5 CN): learned from the `regionNames` table in
  Blizzard's `Blizzard_FriendsFrame/Camelot/FriendsFrame.lua`. Only the ID facts are used; our table
  (`REGION_CODES` in Cache.lua) and its short codes are written by us.
- **Warcraft Wiki** (warcraft.wiki.gg): API documentation.
