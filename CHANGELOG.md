# Changelog

## 0.6.0

- **A library of sounds**: a new page under the options, Sound library. On top, your library: the sounds the Sounds page offers, the 23 it had to begin with. Below, every named sound of the game's (857), each with its category and a name read from its own (in English, or in Spanish on a Spanish client), its game name beside it. Hear any of them, add them to your library or take them out (a sound chosen for a moment asks first, and leaves that moment with no sound), and give any of them a name of your own. Both lists have a search box and a filter by category, and a row lights up while the mouse is over it or its buttons.
- **Your own sound files**: between the two lists, the sounds of your own: .ogg or .mp3 files named 1 to 20 (1.ogg, 2.mp3…) in `Interface\AddOns\HunterTrapTimer_Sounds`, a folder of their own so that updating the addon leaves them. Hear them, give them a name, and add them to your library; taken out of it, they come back to this list. With none there yet, the list tells where to put them and how to name them. To remove one, delete its file and restart the game: a /reload is not enough. A file of your library that the game no longer finds is told as a hunter of yours logs in: Remove takes it out of your library and leaves the moments that played it with no sound; Cancel keeps it, marked "not found" in red in the library, and it is told again next time; Don't show this again keeps it so, and it is told no more (another one missing later is, and so is this one should it be found and then go missing again). Not with the game's sound off, as no file may play then.
- The sounds you had chosen stay, now saved by the game's own names for them.

## 0.5.2

- **A freeze followed on its enemy's nameplate**: while the frozen enemy's nameplate shows, Freezing Trap's freeze is followed by its crowd control icon there, so a buff of yours fading no longer ends its countdown; the icon going does, as the enemy breaks free or the freeze runs out. With the nameplate out of sight, enemy nameplates off, or another crowd control icon on that enemy, the freeze ends as before, with the first aura of yours that fades.

## 0.5.1

- **Two Freezing Traps catching enemies almost at once are both told**: a Freezing Trap that caught an enemy as a second one went down was taken for the second's cast, so its springing and its freeze went untold, and only the second's freeze showed. The game's sign that a freeze took hold, never a cast's, now tells it.
- **A trap taken away is told as expired, not sprung**: going too far from a trap, the game takes it away, and that was told as its springing. A trap that springs puts you in combat at once, so one that goes while you are out of combat is now told as expired. In combat the two still cannot be told apart.

## 0.5.0

- **Announcements in chat**: a new page under the options, Chat announcements, tells each moment of each trap and of Flare in the chat you choose for it (/say, /party, /raid or /instance, each named by the game's own command for it, one at most): a trap put down or a Flare cast, about to expire, expired, and, of a trap, sprung, its sudden end (Freezing Trap's freeze broken, Immolation Trap's burn over early), its effect about to end, and its effect ended. The warnings start as the icon shows the warning's seconds. All are off by default. A group's chat goes, if you are not in that group, to the next one you are in, from /instance to /raid to /party; in none, nothing is written. /say is written in only inside dungeons, raids and battlegrounds, as the game lets addons write in it elsewhere only as you press a key or click. Each column's title explains its moment in a tooltip. Test traps are never announced.
- **A sound for every moment**: the Sounds page has the same moments, but the trap put down, in two tables: about to expire, expired and sprung; then the sudden end, the effect about to end and the effect ended. Expired, sprung and the effect about to end are new. Every sound is off by default now; the sounds you had chosen stay.
- **Fourteen more of the game's sounds to choose from**: trap ready, map ping, quest complete (and its automatic one), world quest complete, PvP warning, battleground ready, role check, the countdown and its end, GM chat, epic loot, legendary loot and raid boss defeated.
- **Warnings that repeat, if you like**: on the Sounds page, a box beside each warning's sound (about to expire, effect about to end), on every row, plays it again with each new second the icon shows, down to 1 (its chat is told once). All are off by default.
- **A Flare's and an effect's warnings come with the warning's seconds on the icon**: their seconds are rounded down, as the game's aura tooltips, so with the warning at 5 their warning came as the icon already showed 4. It now comes with the 5, as a trap's does.
- **A Freezing Trap springing and an effect ending, told on the dot**: a Freezing Trap whose freeze takes hold is told at once, not almost half a second later (other traps still wait that long, to tell their going from a new cast of them); a trap's effect, or a Flare's light, running its time out is told as its icon shows 0, in its last second. Their chats come with them.
- **Every trap the same, or each its own**: above the tables of both pages, Traps: All the same (one row for every trap, by default) or Individually (a row for each trap). All the same sets every trap's own too, so Individually starts from them; going to All the same asks first when it would lose what you chose for a trap. Flare keeps its own row either way. If you had chosen sounds before, they stay each trap's own and keep playing.

## 0.4.0

- **Flare's light in the row of icons**: a Flare you cast shows an icon counting down its 30 seconds, its seconds in pale yellow. Its cooldown being 15 seconds, two can be lit at once, each with its icon. It shows even with the traps' effects turned off.
- **Flare's sounds**: the Sounds page has a row for Flare, with a sound for the warning before its light runs out (as many seconds before as the traps') and one for when it does. Both are off by default.

## 0.3.1

- **Every effect keeps its own icon**: a new trap no longer hides the effect of the last one of its school (Explosive Trap's fire, say, while a new fire trap is down), and two effects of one trap at once each show (two of Frost Trap's ices on the ground). The row of icons grows as it needs to: the traps down first, then the effects, oldest first.
- **Freezing Trap's freeze ends when the enemy breaks free, with the game's combat text off too**: logged in with "Show combat text" off, the game told addons nothing of the hunter's auras, so the freeze ran its whole time. The addon now asks for that news itself. An enemy that breaks free the moment it is caught (a sting's tick, your pet) ends the freeze as well.
- **A sound for an effect that ends early**: Freezing Trap's freeze and Immolation Trap's burn can end before their time, as the enemy breaks free or dies; the Sounds page now has a sound for that, apart from the one for their time running out. It starts as the sound you had chosen for the effect's end.

## 0.3.0

- **Notices every trap that springs, however far away you are**: the game tells addons when a trap goes, and which one, even when the enemy is out of sight, with enemy nameplates off, or in combat. A trap that sprang while you were away no longer keeps its countdown and its warning.
- **No more guessing**: an aura or fire on an enemy no longer counts as your trap, so in a group a teammate's poison or proc is never taken for it, and with both traps down the right one goes at once.
- **How long a trap's effect lasts**: once a trap springs, its icon stays and counts down its effect, however far away you are, its seconds rounded as the game's aura tooltips round them. Freezing Trap's freeze (seconds in ice blue) lasts until the enemy breaks free. Immolation Trap's burn (in orange) lasts until the enemy it burns is seen to die, or you leave combat. Explosive Trap's fire (in orange) and Frost Trap's ice (in ice blue) stay on the ground their 20 and 30 seconds. Another of your buffs fading during a freeze ends its countdown early, as the game does not tell them apart. The countdown can be turned off in the options.
- **A sound of your choice for each trap**: on the new Sounds page of the options, each trap has a sound for the warning before it runs out and one for when its effect ends, out of nine of the game's sounds or none; choosing one plays it. By default the warnings keep the raid warning, and every effect's end plays the third alarm clock. If you had turned the warning's sound off, all the warnings stay silent.
- `/htt probe` logs what the game tells of traps and freezes, and its window closes in combat too.

## 0.2.0

- **A fire trap and a frost trap at once**: WoW Forever lets you have one of each down, so each gets its own icon, the frost trap's to the left of the fire trap's, under your level. A new trap replaces only the one of its own school. The icons sit a little lower than before, clear of the level circle.
- **Each trap springs on its own**: with both down, an aura that could be either trap's is taken for the frost trap's unless fire follows within 4 seconds (Immolation Trap burns some 3 seconds after it springs). Enemies slowed on Frost Trap's ice, or burned by Explosive Trap, do not spring your other trap.
- Each trap warns on its own, both survive a /reload, and `/htt clear` clears both.
- `/htt test` shows a test trap of each school.

## 0.1.1

- **The icon no longer covers your pet's frame**: by default it now sits under your portrait, clear of it.

## 0.1.0 - First release

- **Countdown for your armed trap**: an icon with a clock sweep and the seconds left of its 60, for Immolation, Freezing, Frost and Explosive Trap. A new trap replaces the old one.
- **Warning before it runs out**: the seconds turn red, the icon flashes and a sound plays, 10 seconds before by default (adjustable, or off).
- **Notices when the trap springs, even in combat**, and the icon goes: by a new aura on an enemy that nothing else explains (a spell of yours, your pet's or your group's), or by fire damage, a resist or an immunity of the trap's school on an enemy.
- **Keeps the countdown through a /reload**, and `/htt clear` clears it should it ever go wrong.
- **Shown like a totem** by default: a round icon in a totem's ring, the seconds below it, under the player frame, with a tooltip giving the trap's name, rank and time left.
- **Options**: round or square, the seconds below or on the icon, under the player frame or anywhere you drag it, its size, and the warning. `/htt test` shows a test trap.
- **Translated into every client language**: English, German, Spanish, French, Italian, Korean, Portuguese, Russian and Chinese.
