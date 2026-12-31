# OpenGroup

<img src="art/icon.png" width="128" alt="OpenGroup icon">

A group finder addon for WoW Forever that shows groups from every chat number, not just yours. It's made by the creator of [OpenMap](https://github.com/openmap-world/openmap).

In Forever, Trade and LookingForGroup chat are split by the number after the channel name (Trade - City 47, shown in OpenGroup as Chat 47), and the Group Finder only shows the players on your hidden server. OpenGroup users share their listings, their Group Finder and the useful Trade and LFG lines with each other through addon messages, so you can find and join groups everywhere.

OpenGroup is free and always will be. If you'd like to support it, you can buy me a coffee on [Ko-fi](https://ko-fi.com/jigrobbulus).

## Features

- Browse groups and players from every chat number, starting with your level, in columns you can sort, grouped by activity
- Search and filter by name, activity (short names like scholo or ubrs work), category, chat number or level
- See the game's Group Finder groups and LookingForGroup chat posts from every chat number where an OpenGroup player is, with each group's members and the roles it still needs
- World chat: Trade ads, crafters and group posts from every chat number, searchable for 3 hours
- Find players: a /who for the classes and levels you need, with one-click whispers
- A popup while you're listed when someone turns up who fits
- List your group, or yourself, for a dungeon, zone, quest or anything else, with a short note
- Set each open spot's role, class and level, and auto invite people who fit
- Your party sees your group's listing in their OpenGroup too
- A Whispers tab with your conversations, the people you know through OpenGroup first
- Right-click a player to whisper, invite, ask to join, add as a friend or ignore
- Shift-click a quest in your log to see who else is on it
- Warlock summons and battleground queue requests
- Post your listing in LookingForGroup chat, or tell your party, when you list (both optional)
- Minimap button, and a tab on the game's Group Finder

## How it works

OpenGroup talks to other players who have it installed over a hidden chat channel and with hidden addon whispers, which work across chat numbers and servers. It finds them through your friends list, guild, party, whispers, `/who` and LFG chat, and every user it finds tells it about a few more.

Each server's Group Finder groups are passed on too: one OpenGroup player per server sends what their Group Finder shows to OpenGroup players elsewhere every 90 seconds (the group leader's name, activity, size and the roles it needs).

Listings are re-sent every 90 seconds and expire 5 minutes after the last update. Other users can see your character name, level, class, chat number, what you listed for, your roles and your note.

Nothing is posted in public chat unless you leave "Post in LFG chat" ticked.

Useful LookingForGroup and Trade lines from your chat number (the poster's name and class, the line and its age) are passed on to OpenGroup players elsewhere, who are on the same realm and faction. Untick "Share LFG chat from my chat number" or "Share Trade chat from my chat number" in Settings to stop that.

## Reporting a problem

In game, open Settings and click Report a problem (or type /og bug). It gives you a link to copy into your browser that opens a report on GitHub with your version and game details filled in. No character names are included.

## Privacy

OpenGroup only talks to other players who run it, through the game's hidden addon messages. It has no internet access and sends nothing anywhere else. What other users can see is listed above. Players on your ignore list are hidden everywhere in OpenGroup, and their messages are ignored.

## Install

Install it from [CurseForge](https://www.curseforge.com/projects/1818236), or download the zip from the [releases](https://github.com/openmap-world/opengroup/releases) and copy the `OpenGroup` folder into `World of Warcraft\_forever_\Interface\AddOns`.

Type `/og` or click the minimap button to open it.

| Command | |
| --- | --- |
| `/og` | Open or close the window |
| `/og auto` | Turn auto invite on or off |
| `/og compact` | Turn compact rows on or off |
| `/og minimap` | Hide or show the minimap button |
| `/og channel` | Show how the hidden channel is doing; `/og channel off` leaves it |
| `/og status` | Show what OpenGroup can see, for bug reports |

## Bugs and feedback

This is a beta and it hasn't been tested with a lot of players yet. If something isn't working, please [open an issue](https://github.com/openmap-world/opengroup/issues) and include the output of `/og status`.

## Development

The addon is plain Lua with no libraries. The message format is described at the top of `OpenGroup/Proto.lua`.

The tests run outside the game:

```
python3 -m pip install lupa
python3 -I tools/test.py OpenGroup
python3 -I tools/ui_smoke.py OpenGroup
```

To work on it in game, link the folder into your AddOns folder (PowerShell, as administrator):

```
New-Item -ItemType SymbolicLink -Path "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\OpenGroup" -Target "$PWD\OpenGroup"
```

## About Claude

I'm using Claude (Anthropic's AI) as a coding partner: it helps write and review code and helps me run the open-source side (reviewing pull requests and so on).

## Licence

MIT, see [LICENSE](LICENSE). Dungeon entrances and boss names are from [OpenMap](https://github.com/openmap-world/openmap), MIT too.
