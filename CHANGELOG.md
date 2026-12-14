# FrogInvite

## 0.3.0

The group finder only lists groups on your own layer, so an invite from someone on another layer never matched their listing. Nothing can search another layer, so FrogInvite now looks other ways:

- **Says when they're on another layer.** The invite tells the game when the inviter is on another layer, and the panel says so. The search button goes, as no search can find them, and the Who button (a /who reaches every layer) is what's left.
- **Their FrogInvite answers.** When the listing isn't in your results, FrogInvite quietly asks the inviter's own FrogInvite, which sends back what their group's listed for and who's in it (and its comment, where the game lets addons read it). A hidden addon whisper works from any layer. It only helps when they have FrogInvite too: anyone without it never sees the question. Your FrogInvite answers in turn when another player's asks: your group's listing and members, your zone if you lead the group, or that you aren't listed. Nothing more than the group finder and /who already show, and never to players on your ignore list.
- **Quick Join for friends and guild.** The game shares your friends' and guild members' groups through Quick Join on any layer, and the panel reads their listing from there (if Quick Join is on in this game).
- **What they said in chat.** Chat channels (LookingForGroup, General, Trade, World) reach every layer, and leaders often post there what the group's for. While you're not in a group, FrogInvite keeps each player's last channel line for up to 15 minutes (400 players at most), and when there's no listing the panel shows the inviter's ("Trade, 2m ago: LF1M tank Deadmines").
- **The right player.** Forever names have a surname, and two players can share a first name. The Who button now asks for the whole name, and answers and chat lines from a namesake are never taken for the inviter's.
- `/finvite <name> layer` shows the panel as if that player had invited you from another layer.
- **Hidden comments fit.** A listing comment the game hides from addons while chat is restricted still shows, now in three lines of room, without upsetting the panel's layout.
- **Another /who doesn't count.** If a different /who answers while the panel waits on its own, the panel keeps waiting instead of saying the inviter wasn't found.
- **Lighter.** The panel looks for the invite popup during its first 5 seconds only (not every fifth of a second for a minute), and group finder updates are read only while an invite is open.

## 0.2.0

- **Who they are to you.** The panel says when the inviter is a friend, in your guild or on your ignore list, and for friends and guild members it shows their level and zone straight away, with no /who to ask.
- **Whether the group suits you.** Its suggested levels next to yours (green when they fit), the roles it still wants, and how many of your friends and guild members are already in it.
- **Out of the way of other popups.** The panel sits beside the invite instead of under it, where the game puts the next popup (a summon, a ready check), so those are never covered.
- **Closes with the invite.** It closes once the invite goes, even when it couldn't find the invite at first (declining sends no event); it keeps looking for it while it's open.
- **The comment always shows.** While chat is restricted the game hides a listing's comment from addons; it's shown anyway now instead of disappearing.
- **Searches stay apart.** Results from the group finder's own searches (its Refresh button) no longer count as the panel's, and after a panel search the status line says your Looking For Group window now shows that category.
- **/who finds the right person.** It asks for the exact name, as the game's own name-click does, so a short name isn't lost among longer ones, and the answer no longer prints into chat.
- **Lighter.** It no longer reads every system chat line, redraws only when the inviter's own listing changes, and reads the guild roster once per panel rather than once per member.

- **The leader's zone in the group finder.** Each listing in the Looking For Group window shows where its leader is, after what it's listed for ("Hall of Thanes   Arathi Highlands"), so you can pick a group that's close by. The game gives the zone for the leader only, not the other members. `/finvite zones` turns it off and on.

## 0.1.3

- No errors from group finder results the game keeps secret while chat is restricted.
- Shared code (FrogLib 1.12.0): see its notes for the rest of what's fixed.

## 0.1.2

- A Forever update changed what the game sends with an invite, and an inviter who isn't in the group finder lost their class colour and their race and class (back only after the Who button). Both show straight away again.

## 0.1.1

- Not in the group finder? Their race and class show straight away (from the invite), and a Who button asks /who for their level, guild and zone (a /who, like a search, only goes out from a click).

## 0.1.0

- First version. When someone invites you to a group, a panel under the invite shows their group finder listing: what it's listed for (its activities), how long ago it was listed, its comment, and who's in it already, each with their level, class colour, role and zone, the leader marked.
- The inviter is matched against every member of every group in your group finder results, not only the leader, so an invite from anyone in a listed group finds it. Groups seen in searches over the last half hour are remembered too (without their comment once they've left your results).
- Not found? The panel's button searches the group finder, one category a click (the game only lets a search start from a click), starting with the category Blizzard's group finder has picked, and the panel looks again as each search's results come in. For a group seen before, the button refreshes its own category first.
- The panel goes with the invite popup: accepted, declined or timed out.
- The group type the leader picked (Learning, Relaxed, Competitive or Expert) as a coloured badge, and whether new players are welcome.
- A minimal dark look: a banner with the category's own group finder art, what the group's listed for and who invited you in their class colour; each member's row with their class and role icons, the leader's crown, level and zone; the open slots; the comment beside a gold bar; a flat button.
- The banner shows the dungeon's own painting (the Encounter Journal's), falling back to the group finder's art for the category.
- Zones: the listing only gives the leader's; members who are your friends or in your guild get theirs from those lists.
- The panel sits under whichever invite is on screen: the plain popup or the one with role buttons. A little bigger than the game's own text to start with; `/finvite scale 0.5` to `2` to change it.
- `/finvite <name>` shows the panel as if that player had invited you, to try it against your current results.
