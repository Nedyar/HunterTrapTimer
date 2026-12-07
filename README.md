<p align="center"><img src=".github/logo.png" alt="Hunter Trap Timer logo" width="160"></p>

# Hunter Trap Timer

An addon for WoW Forever (the `_forever_` client, 1.60.x) that shows how
long your hunter traps stay armed before they vanish.

- **Countdown for your armed traps.** When you put down an Immolation,
  Freezing, Frost or Explosive Trap, an icon shows it with a clock sweep and
  the seconds left: an armed trap lasts 60 seconds unless something steps on
  it. A fire trap (Immolation, Explosive) and a frost trap (Freezing, Frost)
  can be down at once, each with its icon; a new trap replaces only the one
  of its own school.
- **Shown like a totem.** By default the icon looks like a shaman's
  totem: round, in a totem's ring, with the seconds below it. It sits under
  your portrait, clear of your pet's frame, at the player frame's scale
  (following it when Edit Mode moves or resizes it). The icons make a row
  leftwards, as totems do: first the traps down, the fire trap's then the
  frost trap's (under your level), then each effect that lasts, oldest
  first, so the row grows as it needs to. Its tooltip, as a totem's, gives
  the trap's name, rank and time left. The options make the icons square,
  put the seconds on them, resize them, or free them to be dragged
  anywhere.
- **Warning before it runs out.** With 10 seconds left (adjustable, or off)
  the seconds turn red, the icon flashes and the trap's sound plays. On the
  Sounds page, a box beside each warning's sound (about to expire, effect
  about to end) plays it again with each new second the icon shows.
- **Notices when a trap springs, however far away you are.** A trap that
  springs is gone, so its icon goes, even with the enemy out of sight or
  enemy nameplates off.
- **How long its effect lasts.** Once a trap springs, an icon counts down
  its effect, beside any new trap and any other effect (two of Frost Trap's
  ices can be on the ground at once): Freezing Trap's freeze (the seconds in ice blue)
  until the enemy breaks free; Immolation Trap's burn (in orange) until the
  enemy it burns dies or you leave combat; Explosive Trap's fire (in orange)
  and Frost Trap's ice (in ice blue) for the 20 and 30 seconds they stay on
  the ground. Its seconds are rounded down, as the game's aura tooltips
  round them (the armed trap's are rounded up, as a totem's). The countdown
  can be turned off in the options.
- **Flare's light too.** A Flare you cast shows among the effects, counting
  down its 30 seconds, its seconds in pale yellow; with its 15 second
  cooldown, two can be lit at once. It shows even with the traps' effects
  turned off.
- **A sound and a chat for each moment.** Each trap, and Flare, has its
  moments: put down (or cast), about to expire, expired, and, of a trap,
  sprung, a sudden end (Freezing Trap's freeze broken, Immolation Trap's
  burn over early), its effect about to end, and its effect ended. The
  warnings start as the icon shows the warning's seconds, and an effect's
  or a Flare's end as its icon shows 0, in its last second. On the options'
  Sounds page each moment but the first can play a sound of your library
  (below); choosing one plays it. On the Chat announcements page each moment
  can be told in /say, /party, /raid or /instance, one at most (each named
  by the game's own command for it, in its language): a group's chat
  goes, if you are not in that group, to the next one you are in, from
  /instance to /raid to /party, and in none nothing is written. /say is
  written in only inside dungeons, raids and battlegrounds (the game lets addons
  write in it elsewhere only as you press a key or click). Each column's
  title explains its moment in a tooltip. Above the tables, each page gives
  every trap the same sounds or chats, in one row that sets every trap's
  (by default), or each trap its own row; going back to the one row asks
  first when it would lose what was chosen for a trap, and Flare keeps its
  own row either way (sounds chosen before version 0.5 stay each trap's
  own). Everything is off by default;
  test traps are never announced.
- **A library of the game's sounds.** The options' Sound library page holds
  your library, the sounds the Sounds page offers (23 to begin with), and
  below it every named sound of the game's (857 in build 70938), each with
  a category and a name read from its own, in English or, on a Spanish
  client, in Spanish, its game name beside it. Hear any of them, add them
  to your library or take them out (one chosen for a moment asks first,
  and leaves that moment with no sound), and give any of them a name of
  your own. Both lists have a search box and a filter by category. Between
  them, your own sound files: .ogg or .mp3 files named 1 to 20 (`1.ogg`,
  `2.mp3`…) in `Interface\AddOns\HunterTrapTimer_Sounds\`, a folder of
  their own so that updating the addon leaves them. An addon cannot list a
  folder's files, so it tries each of those names as the page shows (one
  there plays and is stopped at once, heard not at all); the game finds
  them only on logging in or reloading, and keeps those it found until it
  restarts, so removing one takes deleting its file and restarting the
  game. With none there, the list tells how to add and remove them. A file
  of the library that the game no longer finds is told as a hunter logs
  in: Remove takes it out of the library and leaves the moments that
  played it with no sound; Cancel keeps it, marked "not found" in red in
  the list, and it is told again next time; Don't show this again keeps it
  so, and it is told no more (another one missing later is, and so is this
  one should it be found and then go missing again). Nothing is told with
  the game's sound off, as no file may play then.
- **Keeps the countdowns through a `/reload`.** The traps stay in the world
  when you reload the interface, and so do their countdowns.
- **Every client language.** The texts are in English, German, Spanish (EU
  and Latin America), French, Italian, Korean, Portuguese (Brazil, also used
  by Portugal's client), Russian and Chinese (simplified and traditional).

## Installing

1. Copy the `HunterTrapTimer` folder into
   `World of Warcraft\_forever_\Interface\AddOns\`.
2. Put a trap down, or try `/htt test`. To move the icons, `/htt unlock`,
   drag them, then `/htt lock`; **Reset position** in the options puts them
   back under the player frame.
3. The options are under the game menu: Options > AddOns > Hunter Trap Timer
   (or `/htt`).

The settings are shared by all the characters of your account. The game
saves them in `HunterTrapTimerDB`.

## Commands

| Command | What it does |
|---|---|
| `/htt` | Open the options |
| `/htt unlock`, `/htt lock` | Show the icons to drag them, and lock them again |
| `/htt test` | Show a test trap of each school, running out in 20 and 15 seconds |
| `/htt clear` | Clear the countdowns, should they ever go wrong |
| `/htt reset` | Restore the default settings |
| `/htt probe` | A report on what the client lets the addon see, in a window you can copy (`/htt probe log` records the trap's events until you run it again) |

`/huntertraptimer` works as well as `/htt`.

## How it knows a trap sprang

WoW Forever runs the Midnight addon API. Addons cannot read the combat log
at all, and in combat the auras on enemies are secret. A trap that springs
puts you in combat at that very moment, so its effect can seldom be read
(when it can, the addon uses it). These do come through:

- **Casts.** Putting a trap down is always seen, so the 60 second countdown
  is exact.
- **The trap's cooldown event.** When a trap goes, sprung or run out, the
  game updates that trap spell's cooldown (`SPELL_UPDATE_COOLDOWN`, with the
  trap's spell ID), in combat too and however far away you are. It does so
  as the trap is cast as well, once for the global cooldown just before the
  cast and once as the trap goes down: those are told apart by the cast
  around them. One in the trap's last moment is the trap running out. The
  spell ID says which trap it was, so with both traps down the right one
  goes. One that comes with the hunter out of combat is not a springing,
  as a trap that springs puts the hunter in combat at once: the game takes
  a trap away from a hunter gone too far, and that is told as expired.
- **A freeze taking hold.** As a Freezing Trap catches an enemy, the game
  updates the cooldown of spell 1324500, which no cast does. So a Freezing
  Trap that catches an enemy as a new one goes down is told too, apart from
  the new one.

Until version 0.2 the addon guessed instead, from auras turning up on
enemies and fire or frost on them. That saw only enemies near you, and in a
group could take a teammate's poison or proc for your trap.

## How long its effect lasts

Each effect lasts its rank's whole time unless the addon sees it end:

- **Freezing Trap's freeze** (10, 15 or 20 seconds). While an enemy is
  frozen in your Freezing Trap, you have an aura of your own (the combat text
  shows "<Freezing Trap>", and "<Freezing Trap> fades" as the enemy breaks
  free). Which aura is secret in combat, but the kind of combat text is not,
  so the freeze ends at the first aura of yours that fades after it began.
  The game sends that combat text to addons only once it is told whose to
  send, which its own combat text does only with "Show combat text" on; so
  the addon tells it, the hunter's, when nothing has. Another of your buffs fading meanwhile
  ends it early, as the game does not tell them apart. The freeze counts as
  having taken hold if, as the trap sprang, that aura came or the game
  updated the cooldown of spell 1324500, as it does whenever a Freezing Trap
  catches an enemy; an enemy immune to it gets no freeze.
  While the frozen enemy's nameplate shows, though, the freeze is followed
  there: Blizzard's nameplate shows it among the enemy's crowd control
  icons, which an addon can count in combat too. A freeze that began as a
  nameplate's first such icon came ends as that icon goes, and your buffs
  fading do not end it. With the nameplate out of sight, the enemy's
  nameplates off, or another crowd control icon on it, it ends as above.
- **Immolation Trap's burn** (15 seconds). The enemy it burns is the one
  you can see (your target, focus, mouseover, nameplates) that gained an
  aura as the trap sprang; should several, all of them count. The burn is
  over once every one of them is seen to die, or when you leave combat: a
  burn keeps its enemy in combat with you while it lasts. A burn that is
  dispelled cannot be told, so it runs its time out.
- **Explosive Trap's fire** (20 seconds) **and Frost Trap's ice** (30) stay
  on the ground their whole time, whoever dies.

## Files

| File | Purpose |
|---|---|
| `Locales\` | Translations, one file per language; the English text is the key |
| `Core.lua` | Settings, shared helpers, startup, slash commands |
| `SoundNames.lua` | The game's named sounds: each one's category, and its name in English and in Spanish |
| `Announce.lua` | Each moment's sound and chat announcement |
| `Traps.lua` | The traps, their casts, and noticing when one springs |
| `Display.lua` | The icons, their sweeps, seconds and warnings |
| `Options.lua` | The settings page |
| `Probe.lua` | `/htt probe`, the report for the addon's author (in English) |
| `Tests\` | Offline tests (not loaded by the game) |
| `.github\logo.png` | The project logo (not part of the addon) |
| `CHANGELOG.md` | Release notes, shown on CurseForge for each file |
| `.pkgmeta` | How CurseForge packages a release |

## Tests

The tests run the real addon files, loaded in the order of the TOC, against
a strict stand-in for the WoW Forever API: a virtual clock, enemies whose
auras can or cannot be read, the hunter's and the pet's casts, damage and
deaths, and the settings page. They need a Lua 5.1 interpreter, the game's
Lua:

```
lua5.1 Tests\run.lua [path to HunterTrapTimer]
```

The path defaults to the folder that holds `Tests`. The tests put traps
down, one or one of each school, and let them run out or spring, told by
the game's cooldown events (sprung far away, after the cooldown, in the
trap's last moment, around a new cast of it) or by an effect that can be
read; then each trap's effect and its end (a freeze broken or run out, a
burn's enemies dying or the hunter leaving combat, the fire's and the ice's time), Flares
lit one after another; each
moment's sound and chat, chosen on their pages (a group's chat falling to the next group, none alone, nor Say outdoors), the titles' tooltips;
they cover the warning, a `/reload` and a new login, moving the icon, the sound library, the
options, the saved settings, the probe, and every client language, which must translate
exactly the texts the code uses, with the same placeholders. They also fail
if the addon sets a global other than its saved settings and slash commands.

## Releasing

CurseForge packages every tagged commit pushed to this repository.

1. Raise `## Version` in `HunterTrapTimer.toc` and add that version's entry
   at the top of `CHANGELOG.md`. The tests check that both match.
2. Commit, tag the commit `v<version>` and push the tag:
   `git push origin v<version>`. A tag containing `beta` or `alpha` makes a
   beta or alpha file instead of a release.
3. CurseForge builds the zip as `.pkgmeta` says: the `HunterTrapTimer`
   folder without the tests, with `CHANGELOG.md` as the file's changelog.

## License

MIT, see [LICENSE](LICENSE).
