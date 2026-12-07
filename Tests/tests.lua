-- Behavioral tests for Hunter Trap Timer. run.lua runs them in Lua 5.1, the
-- game's Lua, against mock.lua, a strict stand-in for the WoW Forever API.
--
-- Each session starts a fresh game (NewSession: the mock and the addon's
-- files, loaded in the order of its TOC), logs in and plays a scenario: traps
-- put down, running out, springing on enemies whose auras can or cannot be
-- read, settings changed through the options page, and the probe.
local failures, passes = 0, 0
local ns
local function check(cond, message)
    if cond then
        passes = passes + 1
    else
        failures = failures + 1
        print_real("FAIL: " .. message)
    end
end
local function eq(actual, expected, message)
    check(actual == expected, message .. " (expected " .. tostring(expected) .. ", got " .. tostring(actual) .. ")")
end

-- The addon's files run with this environment: they read the globals as
-- usual, and any global they set other than ADDON_GLOBALS is a leak.
local ADDON_GLOBALS = { HunterTrapTimerDB = true, SLASH_HUNTERTRAPTIMER1 = true, SLASH_HUNTERTRAPTIMER2 = true }
local leaks, leaked = {}, {}
local ADDON_ENV = setmetatable({}, {
    __index = _G,
    __newindex = function(_, key, value)
        if not ADDON_GLOBALS[key] and not leaked[key] then
            leaked[key] = true
            leaks[#leaks + 1] = tostring(key)
        end
        _G[key] = value
    end,
})

-- opts: saved (the saved settings the client loads), class, known (spell IDs),
-- files (the user's sound files the game finds, "1.ogg"...), cvars.
local function NewSession(opts)
    opts = opts or {}
    assert(loadstring(SOURCES["mock.lua"], "@mock.lua"))()
    HunterTrapTimerDB = opts.saved
    M.class = opts.class or "HUNTER"
    M.locale = opts.locale
    for _, file in ipairs(opts.files or {}) do
        M.files["Interface\\AddOns\\HunterTrapTimer_Sounds\\" .. file] = true
    end
    for name, value in pairs(opts.cvars or {}) do
        M.cvars[name] = value
    end
    -- GetTime() goes on through a /reload.
    M.time = opts.time or M.time
    for _, spellID in ipairs(opts.known or { 1499, 14311, 13795, 13809, 13813 }) do
        M.known[spellID] = true
    end
    local ns = {}
    for _, file in ipairs(FILES) do
        local chunk = assert(loadstring(SOURCES[file], "@" .. file))
        setfenv(chunk, ADDON_ENV)
        chunk("HunterTrapTimer", ns)
    end
    M.Fire("ADDON_LOADED", "HunterTrapTimer")
    M.Fire("PLAYER_LOGIN")
    return ns
end

local function Slash(text)
    SlashCmdList.HUNTERTRAPTIMER(text)
end

-- The trap down in a slot ("fire" or "frost"): its key, or nil.
local function Key(slot)
    local entry = ns.Traps.armed[slot]
    return entry and entry.trap.key
end
local function NoTrap()
    return next(ns.Traps.armed) == nil
end

-- The row's icons, in its order (made as it needs them).
local function RowIcons()
    local list = {}
    for _, f in ipairs(M.allFrames) do
        if f.parent == HunterTrapTimerFrame and f.roundSweep then
            list[#list + 1] = f
        end
    end
    return list
end
-- The first icon on screen showing a slot's trap or effect ("fire" or
-- "frost"), else a stand-in that is not on screen. The icons are redrawn
-- first: between ticks they lag by up to one tick.
local OFF_SCREEN = { shown = false }
local function Icon(slot)
    ns.Display.Refresh()
    for _, f in ipairs(RowIcons()) do
        if f.slot == slot and M.Visible(f) then
            return f
        end
    end
    return OFF_SCREEN
end
-- The texts on the row's icons on screen, in its order: "60 s, 29 s".
local function RowTexts()
    ns.Display.Refresh()
    local texts = {}
    for _, f in ipairs(RowIcons()) do
        if M.Visible(f) then
            texts[#texts + 1] = tostring(f.text.textValue)
        end
    end
    return table.concat(texts, ", ")
end
-- The newest effect of a slot's trap that lasts, or nil.
local function Effect(slot)
    local found
    for _, effect in ipairs(ns.Traps.effects) do
        if effect.trap.slot == slot then
            found = effect
        end
    end
    return found
end
-- The text shown on a slot's icon now ("37 s" below it, 37 on it), or nil
-- when it is not on screen. The icons are redrawn first: between ticks they
-- lag by up to one tick.
local function IconLabel(slot)
    ns.Display.Refresh()
    local icon = Icon(slot)
    return icon and M.Visible(icon) and icon.text.textValue or nil
end
-- The seconds in that text.
local function IconText(slot)
    local label = IconLabel(slot)
    return label and tonumber(tostring(label):match("%d+")) or label
end
local function IconColor(slot)
    local color = Icon(slot).text.color
    return ("%g,%g,%g"):format(color[1], color[2], color[3])
end
local WHITE, RED, GOLD = "1,1,1", "1,0.25,0.25", "1,0.82,0"
-- How far left of the first place a slot's icon sits (0: in the first place).
local function IconShift(slot)
    ns.Display.Refresh()
    local point = Icon(slot).points[1]
    assert(point[1] == "CENTER" and point[2] == HunterTrapTimerFrame and point[3] == "CENTER" and point[5] == 0,
        "icons sit in a row from the first place")
    return -point[4]
end

-- The frames of a kind, or of a kind and template.
local function Frames(kind, template)
    local list = {}
    for _, f in ipairs(M.allFrames) do
        if f.kind == kind and (not template or f.template == template) then
            list[#list + 1] = f
        end
    end
    return list
end
-- The options page's radio button showing text.
local function Radio(text)
    for _, f in ipairs(Frames("CheckButton", "UIRadioButtonTemplate")) do
        if f.text.textValue == text then
            return f
        end
    end
end
local function Button(text)
    for _, f in ipairs(Frames("Button")) do
        if f.textValue == text then
            return f
        end
    end
end

local function ProbeText()
    Slash("probe")
    return HunterTrapTimerProbe.Edit.textValue
end
local function Has(text, part)
    return text:find(part, 1, true) ~= nil
end

local function NoErrors(when)
    eq(#M.errors, 0, "no errors " .. when .. ": " .. table.concat(M.errors, " | "))
end

---------------------------------------------------------------------------
-- Session 1: a trap put down and left to run out.
---------------------------------------------------------------------------
ns = NewSession()
NoErrors("during login")
eq(ns.db.iconSize, 37, "defaults loaded: a totem's size")
-- Every sound and every chat is off by default (the user, 2026-12-07).
local ROWS = { "immolation", "explosive", "freezing", "frost", "flare" }
local function AllOff(store)
    for _, row in ipairs(ROWS) do
        for moment, value in pairs(ns.db[store][row]) do
            if value ~= "none" then
                return row .. "." .. moment .. " = " .. value
            end
        end
    end
    return "all none"
end
-- A row's moments in a store, in the order of ns.MOMENTS.
local function Moments(store, row)
    local list = {}
    for _, moment in ipairs(ns.MOMENTS) do
        if ns.db[store][row][moment] then
            list[#list + 1] = moment
        end
    end
    return table.concat(list, " ")
end
eq(AllOff("sounds"), "all none", "every sound is off by default")
eq(AllOff("chats"), "all none", "and every chat")
eq(tostring(ns.db.sameSounds) .. " " .. tostring(ns.db.sameChats), "true true",
    "every trap the same, by default (the user, 2026-12-07)")
-- The tests choose each trap's own sounds and chats, until the pages'.
ns.db.sameSounds, ns.db.sameChats = false, false
eq(Moments("chats", "freezing"), "placed warn expired sprung early soon ended",
    "Freezing Trap has every moment")
eq(Moments("chats", "frost"), "placed warn expired sprung soon ended", "Frost Trap's ice cannot end early")
eq(Moments("chats", "flare"), "placed warn expired", "Flare has its cast, its warning and its end")
eq(Moments("sounds", "immolation"), "warn expired sprung early soon ended", "a trap put down has no sound")
eq(Moments("sounds", "flare"), "warn expired", "nor a Flare cast")
-- The scenarios below hear the sounds the addon had by default up to 0.4.0.
local function OldSounds()
    for _, key in ipairs({ "immolation", "explosive", "freezing", "frost" }) do
        local sounds = ns.db.sounds[key]
        sounds.warn, sounds.ended = "RAID_WARNING", "ALARM_CLOCK_WARNING_3"
        if sounds.early then
            sounds.early = "ALARM_CLOCK_WARNING_3"
        end
    end
end
OldSounds()
check(M.mainCategory and M.mainCategory.name == "Hunter Trap Timer", "settings category registered")
check(M.addonCategory == M.mainCategory, "registered as addon category")
eq(SLASH_HUNTERTRAPTIMER1, "/htt", "slash command")
eq(M.forbidden, nil, "the combat log is never registered")
check(not M.Visible(HunterTrapTimerFrame), "nothing shows before a trap is down")

M.Cast(1499)
eq(Key("frost"), "freezing", "Freezing Trap is armed")
eq(IconText("frost"), 60, "the icon counts from 60")
eq(IconText("fire"), nil, "no fire trap, no fire icon")
eq(IconShift("frost"), 0, "a lone trap's icon takes the first place")
local icon = Icon("frost")
eq(icon.texture.path, "icon:1499", "the trap's icon")
eq(icon.sweep.start, M.time, "the sweep starts now")
eq(icon.sweep.duration, 60, "the sweep lasts 60 seconds")
check(icon.sweep.reverse, "the lit part is the time left")
eq(IconColor("frost"), GOLD, "a full minute shows gold, as a totem's")

M.Advance(20)
eq(IconText("frost"), 40, "40 seconds left after 20")
eq(IconColor("frost"), WHITE, "under a minute, white, as a totem's")
M.Advance(29.875)
eq(#M.sounds, 0, "no warning with more than 10 seconds left")
check(not icon.flash:IsPlaying(), "no flash yet")
M.Advance(0.25)
eq(#M.sounds, 1, "the warning sound plays with 10 seconds left")
eq(IconColor("frost"), RED, "the seconds turn red")
check(icon.flash:IsPlaying(), "the icon flashes")
M.Advance(5)
eq(#M.sounds, 1, "the sound plays once")
M.Advance(5)
eq(Key("frost"), nil, "the trap ran out after 60 seconds")
check(not M.Visible(HunterTrapTimerFrame), "the icon is gone")
check(not icon.flash:IsPlaying(), "the flash stopped")

-- A fire trap and a frost trap can be down at once; a new trap replaces only
-- the one of its own school.
M.Cast(1499)
M.Advance(10)
M.Cast(13795)
eq(Key("fire"), "immolation", "Immolation Trap is armed")
eq(Key("frost"), "freezing", "beside Freezing Trap")
eq(IconText("fire"), 60, "each with its icon: the fire trap's")
eq(IconText("frost"), 50, "and the frost trap's, counting on")
eq(Icon("fire").texture.path, "icon:13795", "the fire trap shows its own icon")
eq(IconShift("fire"), 0, "the fire trap's icon comes first")
eq(IconShift("frost"), 37, "the frost trap's to its left, as far apart as totems")
M.Cast(13813)
eq(Key("fire"), "explosive", "Explosive Trap replaces Immolation Trap")
eq(IconText("fire"), 60, "and counts from 60")
eq(Icon("fire").texture.path, "icon:13813", "with its own icon")
eq(Key("frost"), "freezing", "the frost trap stays")
M.Cast(13809)
eq(Key("frost"), "frost", "Frost Trap replaces Freezing Trap")
eq(IconText("frost"), 60, "and counts from 60")
eq(Key("fire"), "explosive", "the fire trap stays")
-- When the first icon goes, the other one takes its place.
M.Advance(30)
M.Cast(1499)
M.Advance(30.125)
eq(Key("fire"), nil, "the fire trap ran out")
eq(IconText("frost"), 30, "the frost trap counts on")
eq(IconShift("frost"), 0, "and its icon moves to the first place")
M.Advance(30)
check(NoTrap(), "both ran out")

-- Each trap warns on its own.
local before = #M.sounds
M.Cast(1499)
M.Advance(5)
M.Cast(13795)
M.Advance(45.125)
eq(#M.sounds, before + 1, "the frost trap's warning")
eq(IconColor("frost"), RED, "its seconds turn red")
eq(IconColor("fire"), WHITE, "not the fire trap's")
check(not Icon("fire").flash:IsPlaying(), "nor does the fire trap's icon flash")
M.Advance(5)
eq(#M.sounds, before + 2, "then the fire trap's")
eq(IconColor("fire"), RED, "and its seconds turn red")
M.Advance(10)
check(NoTrap(), "both ran out")

-- Casts that are not traps, or cannot be read, change nothing.
M.Cast(13795)
M.Cast(75)
eq(Key("fire"), "immolation", "another spell changes nothing")
M.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", SECRET)
eq(Key("fire"), "immolation", "a secret spell ID changes nothing")
M.Fire("UNIT_SPELLCAST_SUCCEEDED", "pet", "Cast-3", 1499)
eq(Key("frost"), nil, "the pet's casts are not listened to")
NoErrors("with unreadable casts")

-- A rank the list lacks is still known by its name.
M.Cast(99001)
eq(Key("frost"), "freezing", "an unknown rank of Freezing Trap is found by name")
M.Advance(61)

-- /htt clear drops the countdowns, should they go wrong.
M.Cast(1499)
M.Cast(13795)
local sounds = #M.sounds
Slash("clear")
check(NoTrap(), "/htt clear drops both countdowns")
check(not M.Visible(HunterTrapTimerFrame), "and their icons")
eq(M.printed[#M.printed], "|cffabd473Hunter Trap Timer|r: countdown cleared.", "and says so")
M.Advance(61)
eq(#M.sounds, sounds, "a cleared trap gives no warning")
Slash("clear")
eq(M.printed[#M.printed], "|cffabd473Hunter Trap Timer|r: there is no countdown to clear.",
    "with no trap down, it says there is nothing to clear")
Slash("test")
Slash("clear")
check(NoTrap(), "it clears the test traps too")
NoErrors("clearing")

---------------------------------------------------------------------------
-- The trap springs, so it is gone: its icon goes. As a trap goes, sprung or
-- run out, the client fires SPELL_UPDATE_COOLDOWN with its spell ID, however
-- far the hunter is (M.Spring); it fires it as the trap is cast too (M.Cast).
-- The effects a trap shows once it sprang are set aside here, and tested
-- after.
---------------------------------------------------------------------------
M.AddUnit("nameplate1", { name = "Kobold" })
M.AddUnit("nameplate2", { name = "Gnoll" })
M.AddUnit("party1", { name = "Friend", friendly = true })
ns.db.showEffects = false
for _, sounds in pairs(ns.db.sounds) do
    sounds.ended = "none"
end

local function Sprang(slot, message)
    eq(Key(slot), nil, message)
    check(not M.Visible(Icon(slot)), message .. ": its icon is gone")
end

M.Cast(13809)
eq(Key("frost"), "frost", "the cast's own cooldown events leave the trap down")
M.Advance(5)
before = #M.sounds
M.Spring(13809)
eq(Key("frost"), "frost", "its cooldown event is told a moment later")
M.Advance(0.5)
Sprang("frost", "its cooldown event: the trap sprang")
M.Advance(60)
eq(#M.sounds, before, "no warning for a trap that sprang")

-- In combat, with no enemy in sight, and after its cooldown is over.
M.combat, M.aurasSecret = true, true
M.Cast(13813)
M.Advance(35)
M.Spring(13813)
M.Advance(0.5)
Sprang("fire", "a trap that springs after its cooldown, far away in combat")

-- With both down, the event tells which trap sprang.
M.Cast(13809)
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.Advance(0.5)
Sprang("fire", "with both traps down, the fire trap's event springs it")
eq(Key("frost"), "frost", "and not the frost trap")
eq(IconShift("frost"), 0, "whose icon moves to the first place")
M.Spring(13809)
M.Advance(0.5)
Sprang("frost", "then the frost trap's springs it")

-- Events that are not the trap's going.
M.Cast(13795)
M.Fire("SPELL_UPDATE_COOLDOWN", 13795)
M.Advance(0.375)
M.Fire("SPELL_UPDATE_COOLDOWN", 13795)
M.Advance(0.5)
eq(Key("fire"), "immolation", "events just after its cast are the cast's own")
M.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 13809)
M.Fire("SPELL_UPDATE_COOLDOWN", 13809)
M.Advance(0.5)
eq(Key("frost"), "frost", "even with no UNIT_SPELLCAST_SENT before them")
for _, other in ipairs({ 75, 1242139, 1324500, 13809, 13813, 14302 }) do
    M.Fire("SPELL_UPDATE_COOLDOWN", other)
end
M.Fire("SPELL_UPDATE_COOLDOWN", SECRET)
M.Fire("SPELL_UPDATE_COOLDOWN")
M.Advance(0.5)
eq(Key("fire"), "immolation", "another spell's event, another trap's or rank's, or a secret one, leave it down")
-- Cast again once its cooldown is over: the new cast's global cooldown comes
-- first. The trap stays though that cast fails...
M.Advance(30)
local first = ns.Traps.armed.fire
M.Fire("SPELL_UPDATE_COOLDOWN", 13795)
M.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 13795)
M.Fire("UNIT_SPELLCAST_FAILED", "player", "Cast-1", 13795)
M.Advance(0.5)
eq(ns.Traps.armed.fire, first, "a new cast's global cooldown is not the trap's going, though that cast failed")
-- ... and one that goes off replaces it.
M.Cast(13795)
M.Advance(0.5)
check(ns.Traps.armed.fire ~= first, "a new cast that goes off replaces it")
eq(IconText("fire"), 60, "counting from 60")
-- In its last moment, the event is the trap running out.
local notes = {}
ns.Log = function(text, ...)
    notes[#notes + 1] = text:format(...)
end
M.Advance(58.75)
M.Spring(13795)
M.Advance(0.5)
eq(Key("fire"), nil, "the trap is gone")
eq(notes[#notes], "ran out: immolation", "an event in its last moment is the trap running out")
M.Cast(13809)
M.Advance(60.125)
eq(notes[#notes], "ran out: frost", "a trap runs out after 60 seconds")
M.Spring(13809)
M.Advance(0.5)
eq(notes[#notes], "ran out: frost", "and its event after that changes nothing")
ns.Log = function() end
M.combat, M.aurasSecret = false, false
NoErrors("with cooldown events")

-- Its effect's aura, when it can be read, tells at once.
M.Cast(13809)
M.Advance(5)
M.AddAura("nameplate1", 13810, 10)
Sprang("frost", "Frost Trap's aura on an enemy: the trap sprang")
M.Spring(13809)
M.Advance(0.5)
check(NoTrap(), "and its cooldown event after it changes nothing")
M.RemoveAura("nameplate1", 13810)

-- Auras that are not this trap's.
M.Cast(1499)
M.AddAura("nameplate1", 3355, 20, { appliedAt = M.time - 5 })
check(Key("frost") ~= nil, "an aura from before the trap went down is not its effect")
M.RemoveAura("nameplate1", 3355)
M.AddAura("nameplate2", 3355, 10, { source = "nameplate3" })
check(Key("frost") ~= nil, "another hunter's freeze is not ours")
M.RemoveAura("nameplate2", 3355)
M.AddAura("nameplate2", 3355, 10, { source = "party1", fromPlayer = true })
check(Key("frost") ~= nil, "nor a group member's, though it is a player's")
M.RemoveAura("nameplate2", 3355)
M.AddAura("party1", 3355, 10)
check(Key("frost") ~= nil, "only enemies' auras are looked at")
M.RemoveAura("party1", 3355)
M.AddAura("nameplate1", 13797, 15)
check(Key("frost") ~= nil, "another trap's effect is not this trap's")
M.RemoveAura("nameplate1", 13797)

-- Auras that cannot be read, listed as readable; and, the guesses gone, an
-- aura that turns up on an enemy in combat says nothing.
M.aurasSecret = true
M.AddAura("nameplate1", 3355, 10)
check(Key("frost") ~= nil, "an aura the lookup cannot find is not noticed")
M.RemoveAura("nameplate1", 3355)
M.combat = true
M.HiddenAura("nameplate1")
M.Fire("UNIT_COMBAT", "nameplate1", "WOUND", "RESIST", SECRET, 16)
check(Key("frost") ~= nil, "nor an aura that cannot be read, or a frost resist")
M.combat, M.aurasSecret = false, false
M.Fire("UNIT_AURA", SECRET, SECRET)
M.Fire("UNIT_AURA", "nameplate1", SECRET)
check(Key("frost") ~= nil, "an update that cannot be read at all says nothing")
NoErrors("with secret auras")
M.Advance(61)

-- With both traps down, a readable aura tells which one sprang.
M.Cast(13809)
M.Cast(13795)
M.AddAura("nameplate1", 13810, 10)
Sprang("frost", "with both traps down, Frost Trap's aura springs the frost trap")
eq(Key("fire"), "immolation", "and not the fire trap")
M.RemoveAura("nameplate1", 13810)
M.Advance(2)
M.Cast(13809)
M.AddAura("nameplate2", 13797, 15)
Sprang("fire", "the burn's aura springs the fire trap")
eq(Key("frost"), "frost", "and not the frost trap")
M.RemoveAura("nameplate2", 13797)
M.Advance(61)

---------------------------------------------------------------------------
-- A trap that sprang shows its effect while it lasts. A Freezing Trap that
-- catches an enemy: its icon stays for the freeze, the seconds in ice blue,
-- until the enemy breaks free, with a sound of its own.
---------------------------------------------------------------------------
local ICE, FIRE = "0.5,0.8,1", "1,0.55,0.2"
local BREAK = SOUNDKIT.ALARM_CLOCK_WARNING_3
ns.db.showEffects = true
OldSounds()
-- The client sends the hunter's combat text only once its unit is set, which
-- Blizzard's combat text does only when "Show combat text" is on (/htt probe,
-- 2026-11-18): the addon sets it, and leaves Blizzard's "vehicle" alone.
eq(M.combatTextUnit, "player", "the addon has the client send the hunter's combat text")
M.combatTextUnit = "vehicle"
M.Fire("PLAYER_ENTERING_WORLD", false, false)
eq(M.combatTextUnit, "vehicle", "it leaves alone the unit Blizzard's combat text set")
M.combatTextUnit = nil
M.Fire("PLAYER_ENTERING_WORLD", false, false)
eq(M.combatTextUnit, "player", "and sets it again on entering the world, when none is set")
M.combat, M.aurasSecret = true, true
M.Cast(1499)
M.Advance(3)
before = #M.sounds
M.Spring(1499)
M.Advance(0.5)
eq(Key("frost"), nil, "the Freezing Trap sprang")
check(M.Visible(Icon("frost")), "its icon stays for the freeze")
eq(IconText("frost"), 9, "counting rank 1's 10 seconds, rounded down as the game's aura tooltips (9.5 left)")
eq(IconColor("frost"), ICE, "in ice blue")
icon = Icon("frost")
eq(icon.texture.path, "icon:3355", "with the freeze's icon")
eq(icon.sweep.duration, 10, "and its sweep")
check(not icon.flash:IsPlaying(), "it does not flash")
icon.scripts.OnEnter(icon)
eq(table.concat(GameTooltip.lines, " / "), "Freezing Trap Effect / Enemy frozen / 9 |4second:seconds; remaining",
    "its tooltip says the enemy is frozen")
icon.scripts.OnLeave(icon)
M.Advance(4)
M.AuraFades(true)
check(M.Visible(Icon("frost")), "a harmful aura fading on the hunter is not the freeze's end")
eq(#M.sounds, before, "and plays nothing")
M.AuraFades()
check(not M.Visible(Icon("frost")), "the hunter's aura fades: the enemy broke free, the icon goes")
eq(#M.sounds, before + 1, "a sound plays")
eq(M.sounds[#M.sounds], BREAK, "its own, not the warning's")
M.Advance(10)
eq(#M.sounds, before + 1, "once")
-- The enemy breaks free before the trap is told (CONFIRM): a sting's tick,
-- the pet. Its aura's fading still ends the freeze, once.
M.Cast(1499)
M.Advance(2)
before = #M.sounds
M.Spring(1499)
M.Advance(0.25)
M.AuraFades()
M.Advance(0.5)
eq(Key("frost"), nil, "the Freezing Trap sprang")
check(not M.Visible(Icon("frost")), "the enemy broke free before the trap was told: no freeze is shown")
eq(#M.sounds, before + 1, "its end's sound plays")
M.Advance(10)
eq(#M.sounds, before + 1, "once")
M.Cast(1499)
M.Advance(2)
M.AuraFades()
M.Advance(1)
M.Spring(1499)
M.Advance(0.0625)
M.AuraFades()
M.Advance(0.5)
eq(IconText("frost"), 9, "an aura that faded before the trap sprang, or as it did, does not end its freeze")
M.AuraFades()
check(not M.Visible(Icon("frost")), "its own aura's fading does")
-- A client that will not play that sound plays the warning's.
M.silentSounds[BREAK] = true
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
M.AuraFades()
eq(M.sounds[#M.sounds], SOUNDKIT.RAID_WARNING, "a client that will not play it plays the warning's sound instead")
M.silentSounds[BREAK] = nil

-- With no sign of its end, the freeze lasts its rank's whole time.
M.Cast(14311)
M.Advance(2)
M.Spring(14311)
M.Advance(0.5)
eq(IconText("frost"), 19, "rank 3 freezes for 20 seconds")
eq(Icon("frost").texture.path, "icon:14309", "with its rank's icon")
M.Advance(18.375)
eq(IconText("frost"), 1, "until its time is up")
before = #M.sounds
M.Advance(0.25)
eq(IconText("frost"), 0, "its last second shows 0")
eq(#M.sounds, before + 1, "and its end's sound comes with the 0 (the user, 2026-12-07)")
M.Advance(1)
check(not M.Visible(Icon("frost")), "then the enemy broke free")
eq(#M.sounds, before + 1, "its end told once")
-- A freeze that takes hold tells at once that the trap sprang (the user,
-- 2026-12-07: with the trap's springing).
ns.db.sounds.freezing.sprung, ns.db.sounds.immolation.sprung = "RAID_BOSS_EMOTE_WARNING", "RAID_BOSS_EMOTE_WARNING"
M.Cast(1499)
M.Advance(2)
before = #M.sounds
M.Spring(1499)
M.Advance(0.125)
eq(#M.sounds, before + 1, "a freeze taking hold, the trap's springing is heard at once")
eq(M.sounds[#M.sounds], SOUNDKIT.RAID_BOSS_EMOTE_WARNING, "its sound")
Slash("clear")
-- Without that sign, the cooldown event waits for a new cast to show.
M.Cast(1499)
M.Advance(2)
before = #M.sounds
M.Spring(1499, { aura = false, hold = false })
M.Advance(0.125)
eq(#M.sounds, before, "a freeze that took no hold waits")
M.Advance(0.375)
eq(#M.sounds, before + 1, "then springs")
Slash("clear")
M.Cast(13795)
M.Advance(2)
before = #M.sounds
M.CombatText("SPELL_AURA_START")
M.Spring(13795)
M.Advance(0.125)
eq(#M.sounds, before, "so does any other trap, a buff of the hunter's starting with it")
M.Advance(0.375)
eq(#M.sounds, before + 1, "and springs")
ns.db.sounds.freezing.sprung, ns.db.sounds.immolation.sprung = "none", "none"
Slash("clear")
-- A new cast's global cooldown is still told apart, its UNIT_SPELLCAST_SENT
-- 0.3 seconds after (a second Freezing Trap on the first sounded its
-- springing with less waiting, in game, 2026-12-07).
M.Cast(1499)
M.Advance(31)
local armed = ns.Traps.armed.frost
M.Fire("SPELL_UPDATE_COOLDOWN", 1499)
M.Advance(0.3125)
M.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 1499)
M.Fire("UNIT_SPELLCAST_FAILED", "player", "Cast-1", 1499)
M.Advance(0.5)
eq(ns.Traps.armed.frost, armed, "a new cast's global cooldown, its cast sent 0.3 seconds after, is not its going")
M.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-2", 1499)
M.Fire("UNIT_SPELLCAST_FAILED", "player", "Cast-2", 1499)
M.Advance(0.25)
M.Fire("SPELL_UPDATE_COOLDOWN", 1499)
M.Advance(0.5)
eq(ns.Traps.armed.frost, armed, "nor one that comes just after a cast of its school was sent")
Slash("clear")
-- A Freezing Trap that catches an enemy as a second one goes down: both
-- freezes are told (the user, 2026-12-07, in game: the first's went untold).
local function Freezes()
    local count = 0
    for _, effect in ipairs(ns.Traps.effects) do
        count = count + (effect.kind == "freeze" and 1 or 0)
    end
    return count
end
ns.db.sounds.freezing.sprung = "RAID_BOSS_EMOTE_WARNING"
M.Cast(1499)
M.Advance(31)
before = #M.sounds
-- The second cast's global cooldown and its sending, the first catching an
-- enemy, then the second going down.
M.Fire("SPELL_UPDATE_COOLDOWN", 1499)
M.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 1499)
M.Advance(0.125)
M.Spring(1499)
M.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 1499)
M.Fire("SPELL_UPDATE_COOLDOWN", 1499)
M.Advance(0.5)
eq(Freezes(), 1, "the first, catching an enemy as the second was cast, is told")
eq(#M.sounds, before + 1, "with its springing's sound")
local second = ns.Traps.armed.frost
check(second ~= nil and second.start == M.time - 0.5, "the second is down")
M.Advance(1)
M.Spring(1499)
M.Advance(0.5)
eq(Freezes(), 2, "and the second, catching another enemy, too")
eq(ns.Traps.armed.frost, nil, "nothing is left down")
Slash("clear")
-- The first catching an enemy just after the second went down.
M.Cast(1499)
M.Advance(31)
before = #M.sounds
M.Cast(1499)
second = ns.Traps.armed.frost
M.Advance(0.125)
M.Spring(1499)
M.Advance(0.5)
eq(Freezes(), 1, "a freeze taking hold just after the second went down is the first's")
eq(#M.sounds, before + 1, "told with its sound")
eq(ns.Traps.armed.frost, second, "the second stays down")
M.Advance(1)
M.Spring(1499)
M.Advance(0.5)
eq(Freezes(), 2, "the second's own, later, is its")
Slash("clear")
-- A trap put down on another with no enemy caught leaves no freeze.
M.Cast(1499)
M.Advance(31)
before = #M.sounds
M.Cast(1499)
M.Advance(2)
eq(Freezes() .. " " .. (#M.sounds - before), "0 0", "a trap merely replaced did not spring")
M.Spring(1499)
M.Advance(0.5)
eq(Freezes(), 1, "the second catching an enemy later is the second's alone")
Slash("clear")
M.Cast(1499)
M.Advance(31)
M.Cast(1499)
Slash("clear")
M.Fire("SPELL_UPDATE_COOLDOWN", 1324500)
M.Advance(0.5)
eq(Freezes(), 0, "/htt clear forgets a trap just replaced too")
-- A trap that goes with the hunter out of combat did not spring: the game
-- takes a trap away from a hunter gone too far (the user, in game,
-- 2026-12-07: it sounded its springing). A trap that springs puts the hunter
-- in combat at once. It is told as expired (the user, 2026-12-07).
local wasInCombat = M.combat
M.combat = false
ns.db.sounds.immolation.sprung, ns.db.sounds.freezing.sprung = "RAID_BOSS_EMOTE_WARNING", "RAID_BOSS_EMOTE_WARNING"
ns.db.sounds.immolation.expired, ns.db.sounds.freezing.expired = "READY_CHECK", "READY_CHECK"
ns.db.chats.immolation.sprung, ns.db.chats.immolation.expired = "party", "party"
M.inGroup = true
local farSaid = #M.chat
before = #M.sounds
M.Cast(13795)
M.Advance(10)
M.Fire("SPELL_UPDATE_COOLDOWN", 13795)
M.Advance(0.5)
eq(Key("fire"), nil, "a trap the game took away goes")
eq((#M.sounds - before) .. " " .. (#M.chat - farSaid), "1 1", "told once")
eq(M.sounds[#M.sounds] .. " " .. M.chat[#M.chat], SOUNDKIT.READY_CHECK .. " PARTY: Immolation Trap has expired",
    "as expired, not sprung")
eq(#ns.Traps.effects, 0, "and no effect")
M.Cast(1499)
M.Advance(10)
M.Fire("SPELL_UPDATE_COOLDOWN", 1499)
M.Advance(0.5)
eq(tostring(Key("frost")) .. " " .. (#M.sounds - before), "nil 2", "a Freezing Trap's too")
eq(M.sounds[#M.sounds], SOUNDKIT.READY_CHECK, "as expired")
ns.db.sounds.immolation.expired, ns.db.sounds.freezing.expired = "none", "none"
ns.db.chats.immolation.expired = "none"
before = #M.sounds
M.combat = true
M.Cast(13795)
M.Advance(10)
M.Spring(13795)
M.Advance(0.5)
eq(Key("fire"), nil, "in combat, a trap that goes ...")
eq((#M.sounds - before) .. " " .. M.chat[#M.chat], "1 PARTY: Immolation Trap has been triggered", "... sprang")
Slash("clear")
ns.db.sounds.immolation.sprung, ns.db.sounds.freezing.sprung = "none", "none"
ns.db.chats.immolation.sprung = "none"
M.inGroup, M.combat = false, wasInCombat
-- A freeze followed on its enemy's Blizzard nameplate: the crowd control
-- icon there, not the hunter's buffs, tells its end (the user, 2026-12-07).
local function FreezesOn()
    local list = {}
    for _, effect in ipairs(ns.Traps.effects) do
        if effect.kind == "freeze" then
            list[#list + 1] = tostring(effect.plate)
        end
    end
    return table.concat(list, " ")
end
-- token's nameplate shows count crowd control icons, as an aura of its
-- changes.
local function PlateCC(token, count)
    M.Plate(token, 0, count, nil)
    M.Fire("UNIT_AURA", token, { isFullUpdate = false, addedAuras = SECRET })
end
local function Freeze(token)
    M.Cast(1499)
    M.Advance(2)
    M.Spring(1499)
    if token then
        PlateCC(token, 1)
    end
    M.Advance(0.5)
end
ns.db.sounds.freezing.early, ns.db.sounds.freezing.ended = "TELL_MESSAGE", "READY_CHECK"
M.AddUnit("nameplate7", {})
M.AddUnit("nameplate8", {})
M.Plate("nameplate7", 0, 0, nil)
M.Plate("nameplate8", 0, 0, nil)
M.Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
M.Fire("NAME_PLATE_UNIT_ADDED", "nameplate8")
M.Advance(0.125)
Freeze("nameplate7")
eq(FreezesOn(), "nameplate7", "a freeze whose enemy's first crowd control icon came with it is followed there")
before = #M.sounds
M.AuraFades()
M.Advance(0.25)
eq(FreezesOn() .. " " .. (#M.sounds - before), "nameplate7 0", "a buff of the hunter's fading does not end it")
M.Advance(2)
PlateCC("nameplate7", 0)
M.AuraFades()
M.Advance(0.25)
eq(FreezesOn(), "", "its icon going does")
eq((#M.sounds - before) .. " " .. M.sounds[#M.sounds], "1 " .. SOUNDKIT.TELL_MESSAGE, "early, told once")
Slash("clear")
-- Its nameplate going out of sight, it ends as before, with a fade.
Freeze("nameplate7")
M.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
M.plates.nameplate7 = nil
M.Advance(0.125)
eq(FreezesOn(), "nil", "out of sight, it is followed no more")
M.AuraFades()
M.Advance(0.25)
eq(FreezesOn(), "", "and a fade ends it")
M.Plate("nameplate7", 0, 0, nil)
M.Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
M.Advance(0.125)
Slash("clear")
-- Its enemy dying, it ends.
Freeze("nameplate7")
M.units.nameplate7.dead = true
M.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
M.Advance(0.125)
eq(FreezesOn(), "", "its enemy dead, it is over")
M.units.nameplate7.dead = false
M.Plate("nameplate7", 0, 0, nil)
M.Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
M.Advance(0.125)
Slash("clear")
-- Another crowd control icon on its enemy: no longer told apart.
Freeze("nameplate7")
PlateCC("nameplate7", 2)
M.Advance(0.125)
eq(FreezesOn(), "nil", "another crowd control icon there, it is followed no more")
M.AuraFades()
M.Advance(0.25)
eq(FreezesOn(), "", "and a fade ends it")
PlateCC("nameplate7", 0)
M.Advance(0.125)
Slash("clear")
-- Two freezes, one followed: the followed one's end is not the other's.
Freeze("nameplate8")
M.Advance(3)
Freeze(nil)
eq(FreezesOn(), "nameplate8 nil", "a freeze with no icon seen is not followed")
PlateCC("nameplate7", 1)
M.Advance(0.25)
eq(FreezesOn(), "nameplate8 nil", "an icon coming on another enemy seconds later is not its")
PlateCC("nameplate7", 0)
M.Advance(0.125)
-- The hunter's aura fading as the nameplate has yet to show it.
M.AuraFades()
PlateCC("nameplate8", 0)
M.Advance(0.25)
eq(FreezesOn(), "nil", "the followed one's end, its icon gone and its aura faded, leaves the other")
M.AuraFades()
M.Advance(0.25)
eq(FreezesOn(), "", "which a fade then ends")
Slash("clear")
-- A freeze told late, a buff of the hunter's fading meanwhile: followed on
-- its nameplate, it goes on.
M.Cast(1499)
M.Advance(2)
M.Spring(1499, { aura = false, hold = false })
M.Advance(0.25)
M.Fire("SPELL_UPDATE_COOLDOWN", 1324500)
PlateCC("nameplate7", 1)
M.AuraFades()
M.Advance(0.25)
eq(FreezesOn(), "nameplate7", "a freeze told late, a buff having faded meanwhile, goes on followed")
PlateCC("nameplate7", 0)
M.Advance(0.125)
Slash("clear")
-- A nameplate never read: its icon is no news.
M.AddUnit("nameplate9", {})
Freeze("nameplate9")
eq(FreezesOn(), "nil", "an icon on a nameplate never read before does not follow the freeze")
Slash("clear")
ns.db.sounds.freezing.early, ns.db.sounds.freezing.ended = "ALARM_CLOCK_WARNING_3", "ALARM_CLOCK_WARNING_3"
for _, token in ipairs({ "nameplate7", "nameplate8", "nameplate9" }) do
    M.units[token], M.plates[token] = nil, nil
end
ns.db.sounds.freezing.sprung = "none"
Slash("clear")
M.Cast(99001)
M.Advance(2)
M.Spring(99001)
M.Advance(0.5)
eq(IconText("frost"), 19, "a rank found by name freezes for the longest time")
Slash("clear")

-- The freeze took hold if, as the trap sprang, the hunter got an aura or
-- spell 1324500's event came; with neither (an immune enemy), there is none.
M.Cast(1499)
M.Advance(2)
M.Spring(1499, { aura = false })
M.Advance(0.5)
check(M.Visible(Icon("frost")), "spell 1324500's event alone tells the freeze took hold")
Slash("clear")
M.Cast(1499)
M.Advance(2)
M.Spring(1499, { hold = false })
M.Advance(0.5)
check(M.Visible(Icon("frost")), "and so does the hunter's aura alone")
Slash("clear")
M.Cast(1499)
M.Advance(2)
M.CombatText("SPELL_AURA_START")
M.Advance(1)
M.Spring(1499, { aura = false, hold = false })
M.Advance(0.5)
Sprang("frost", "with no sign it took hold, or an aura a second before, no freeze")
M.Cast(1499)
M.Advance(59)
M.Spring(1499)
M.Advance(0.5)
check(M.Visible(Icon("frost")), "with the signs it took hold, a spring in the trap's last moment freezes too")
Slash("clear")

-- A new frost trap shows beside the freeze, which still ends with its sound.
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
M.Cast(13809)
eq(Key("frost"), "frost", "a new frost trap")
eq(RowTexts(), "60 s, 9 s", "shows first, beside the freeze")
before = #M.sounds
M.AuraFades()
eq(#M.sounds, before + 1, "the freeze still ends with its sound")
eq(RowTexts(), "60 s", "and the new trap stays")
Slash("clear")

-- The row grows as it needs to (the user's case, 2026-11-17): a Frost Trap,
-- an Immolation Trap 30 seconds later, the Frost Trap springs, and 30
-- seconds after the Immolation Trap a new Frost Trap.
M.Cast(13809)
M.Advance(30)
M.Cast(13795)
M.Advance(20)
M.Spring(13809)
M.Advance(0.5)
eq(RowTexts(), "40 s, 29 s", "the fire trap down, then Frost Trap's ice")
M.Advance(9.5)
M.Cast(13809)
eq(RowTexts(), "30 s, 60 s, 20 s", "a new frost trap makes three: the traps down first, then the ice")
local row = RowIcons()
eq(-row[3].points[1][4], 74, "the third place two steps left of the first")
eq(table.concat(HunterTrapTimerFrame.clampInsets, ","), "-74,0,0,0", "the whole row is kept on the screen")
eq(row[3].slot, "frost", "the ice, of the frost school")
eq(row[3].texture.path, "icon:13810", "with its icon")
Slash("unlock")
for _, f in ipairs(M.allFrames) do
    if f.parent == HunterTrapTimerFrame and not f.roundSweep then
        eq(f.points[1][2], row[3], "unlocked, the cover spans the whole row, to its third place")
    end
end
Slash("lock")
row[3].scripts.OnEnter(row[3])
eq(GameTooltip.lines[2], "Ice on the ground", "and its tooltip")
-- Its second Frost Trap springs: two ices on the ground, oldest first.
M.Advance(5)
M.Spring(13809)
M.Advance(0.5)
eq(RowTexts(), "25 s, 14 s, 29 s", "the second ice beside the first, oldest first")
eq(#ns.Traps.effects, 2, "two effects of one trap at once")
eq(GameTooltip.lines[2], "Ice on the ground", "the tooltip goes on with its icon's place")
row[3].scripts.OnLeave(row[3])
M.Advance(14.25)
eq(RowTexts(), "11 s, 0 s, 15 s", "an effect's last second reads 0, as the game's aura tooltips")
M.Advance(0.375)
eq(RowTexts(), "10 s, 14 s", "the first ice gone, the row closes up")
eq(table.concat(HunterTrapTimerFrame.clampInsets, ","), "-37,0,0,0", "and keeps what is left on the screen")
M.Advance(15.5)
eq(RowTexts(), "", "all gone")
check(not M.Visible(HunterTrapTimerFrame), "the row with them")

-- Two freezes at once (the second trap's cast after the cooldown, while the
-- first one's enemy is still frozen): an aura of the hunter's fading ends
-- the one due to end first.
M.Cast(1499)
M.Advance(25)
M.Spring(1499)
M.Advance(5)
M.Cast(14311)
M.Advance(2)
M.Spring(14311)
M.Advance(0.5)
eq(RowTexts(), "2 s, 19 s", "two freezes, oldest first")
M.AuraFades()
eq(RowTexts(), "19 s", "an aura fading ends the one due to end first")
Slash("clear")

-- Read out of combat, the freeze lasts as long as its aura.
M.combat, M.aurasSecret = false, false
M.Cast(1499)
M.Advance(2)
M.AddAura("nameplate1", 3355, 8)
eq(Key("frost"), nil, "the freeze's aura springs the trap at once")
eq(IconText("frost"), 8, "and the freeze lasts as long as the aura")
M.AuraFades()
check(M.Visible(Icon("frost")), "an aura of the hunter's fading as it began is not its end")
M.Spring(1499)
M.Advance(0.5)
eq(IconText("frost"), 7, "the trap's event after it changes nothing")
M.Advance(7.75)
check(not M.Visible(Icon("frost")), "then the enemy broke free")
M.RemoveAura("nameplate1", 3355)

-- Frost Trap's ice stays on the ground its 30 seconds, in combat or out.
M.combat, M.aurasSecret = true, true
M.Cast(13809)
M.Advance(2)
M.Spring(13809)
M.Advance(0.5)
eq(Key("frost"), nil, "Frost Trap sprang")
eq(IconText("frost"), 29, "its ice shows for 30 seconds")
eq(IconColor("frost"), ICE, "in ice blue")
icon = Icon("frost")
eq(icon.texture.path, "icon:13810", "with the ice's icon")
icon.scripts.OnEnter(icon)
eq(GameTooltip.lines[2], "Ice on the ground", "its tooltip says what it is")
icon.scripts.OnLeave(icon)
before = #M.sounds
M.Fire("PLAYER_REGEN_ENABLED")
M.AuraFades()
check(M.Visible(Icon("frost")), "leaving combat, or an aura of yours fading, leaves the ice")
M.Advance(29.25)
check(M.Visible(Icon("frost")), "it stays its 30 seconds")
M.Advance(0.375)
check(not M.Visible(Icon("frost")), "and goes then")
eq(#M.sounds, before + 1, "with its trap's sound")
eq(M.sounds[#M.sounds], BREAK, "the third alarm clock by default")

-- Immolation Trap's burn, on the enemies an aura turned up on as it sprang,
-- lasts until they are all seen to die.
M.AddUnit("target", { name = "Kobold", guid = M.units.nameplate1.guid })
M.AddUnit("nameplate4", { name = "Guard", friendly = true })
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.HiddenAura("nameplate1")
M.HiddenAura("target")
M.HiddenAura("nameplate4")
M.Advance(0.5)
eq(Key("fire"), nil, "Immolation Trap sprang")
eq(IconText("fire"), 14, "its burn shows for 15 seconds")
eq(IconColor("fire"), FIRE, "in orange")
icon = Icon("fire")
eq(icon.texture.path, "icon:13797", "with the burn's icon")
icon.scripts.OnEnter(icon)
eq(GameTooltip.lines[2], "Burning", "its tooltip says what it is")
icon.scripts.OnLeave(icon)
eq(#Effect("fire").victims, 1, "on one enemy, seen as the target too, and not on a friend")
M.Advance(3)
M.HiddenAura("nameplate2")
M.units.nameplate2.dead = true
M.Fire("UNIT_HEALTH", "nameplate2")
check(M.Visible(Icon("fire")), "another enemy that dies leaves the burn")
before = #M.sounds
M.units.nameplate1.dead, M.units.target.dead = true, true
M.Fire("UNIT_HEALTH", "target")
check(not M.Visible(Icon("fire")), "the enemy it burned died, seen as the target: the burn is over")
eq(#M.sounds, before + 1, "with its trap's sound")
eq(M.sounds[#M.sounds], BREAK, "the third alarm clock by default")
M.units.nameplate1.dead, M.units.nameplate2.dead, M.units.target.dead = false, false, false
-- An enemy's nameplate goes as it dies, or as it goes out of sight.
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.HiddenAura("nameplate1")
M.Advance(0.5)
M.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
check(M.Visible(Icon("fire")), "its nameplate going out of sight leaves the burn")
M.units.nameplate1.dead = true
M.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
check(not M.Visible(Icon("fire")), "its nameplate going as it died ends it")
M.units.nameplate1.dead = false
-- Every enemy an aura turned up on as it sprang counts, and must die; one
-- whose GUID is secret is told by its unit.
M.units.nameplate2.secretGUID = true
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.HiddenAura("nameplate1")
M.HiddenAura("nameplate2")
M.Advance(0.5)
eq(#Effect("fire").victims, 2, "every enemy an aura turned up on as it sprang counts")
M.units.nameplate1.dead = true
M.Fire("UNIT_HEALTH", "nameplate1")
check(M.Visible(Icon("fire")), "one of them dying leaves the burn")
M.units.nameplate2.dead = true
M.Fire("UNIT_HEALTH", "nameplate2")
check(not M.Visible(Icon("fire")), "both dead, it is over, the one with a secret GUID told by its unit")
M.units.nameplate1.dead, M.units.nameplate2.dead, M.units.nameplate2.secretGUID = false, false, nil

-- Explosive Trap's fire stays on the ground its 20 seconds, whoever dies.
M.Cast(13813)
M.Advance(2)
M.Spring(13813)
M.HiddenAura("nameplate1")
M.Advance(0.5)
eq(IconText("fire"), 19, "Explosive Trap's fire shows for 20 seconds (19.5 left, rounded down)")
eq(IconColor("fire"), FIRE, "in orange")
icon = Icon("fire")
eq(icon.texture.path, "icon:13812", "with the fire's icon")
icon.scripts.OnEnter(icon)
eq(GameTooltip.lines[2], "Fire on the ground", "its tooltip says what it is")
icon.scripts.OnLeave(icon)
eq(Effect("fire").victims, nil, "it keeps no enemies")
M.units.nameplate1.dead = true
M.Fire("UNIT_HEALTH", "nameplate1")
M.Fire("PLAYER_REGEN_ENABLED")
check(M.Visible(Icon("fire")), "an enemy dying, or leaving combat, leaves the fire")
M.units.nameplate1.dead = false
M.Advance(19.25)
check(M.Visible(Icon("fire")), "it stays its 20 seconds")
M.Advance(0.375)
check(not M.Visible(Icon("fire")), "and goes then")

-- Flare's light: an icon counts its 30 seconds; with its 15 second cooldown,
-- two can be lit at once (the user, 2026-11-28). It shows with the traps'
-- effects off, and goes with no sound.
local LIGHT = "1,0.9,0.5"
eq(RowTexts(), "", "nothing shows before the Flare")
before = #M.sounds
M.Cast(1543)
check(NoTrap(), "a Flare is no trap")
eq(RowTexts(), "30 s", "a Flare shows its 30 seconds")
eq(IconColor("flare"), LIGHT, "in pale yellow")
icon = Icon("flare")
eq(icon.texture.path, "icon:1543", "with Flare's icon")
eq(icon.sweep.duration, 30, "its sweep lasts 30 seconds")
icon.scripts.OnEnter(icon)
eq(table.concat(GameTooltip.lines, " / "), "Flare / 30 |4second:seconds; remaining",
    "its tooltip gives its name and the time left")
icon.scripts.OnLeave(icon)
M.Advance(15)
M.Cast(1543)
eq(RowTexts(), "15 s, 30 s", "a second Flare once the cooldown is over: two lit at once, the oldest first")
ns.db.showEffects = false
eq(RowTexts(), "15 s, 30 s", "they show with the traps' effects off")
M.Cast(1499)
eq(RowTexts(), "60 s, 15 s, 30 s", "a trap down comes first")
M.Advance(15.125)
eq(RowTexts(), "45 s, 14 s", "the first Flare goes after its 30 seconds")
eq(#M.sounds, before, "with no sound")
M.Advance(15)
eq(RowTexts(), "30 s", "and the second after its own")
eq(#ns.Traps.effects, 0, "no Flare is kept")
eq(#M.sounds, before, "silent by default, its warning and its end")
ns.db.showEffects = true
Slash("clear")
-- Its sounds, chosen on the Sounds page: one as its warning starts (with the
-- traps' seconds left), one as it runs out. Its warning is the sound only.
ns.db.sounds.flare.warn, ns.db.sounds.flare.expired = "UI_BNET_TOAST", "ALARM_CLOCK_WARNING_1"
before = #M.sounds
M.Cast(1543)
M.Advance(18.875)
eq(#M.sounds, before, "no warning while its icon shows more than 10 seconds")
M.Advance(0.25)
eq(IconText("flare"), 10, "its icon shows 10, its seconds rounded down")
eq(#M.sounds, before + 1, "and its warning's sound comes with it (the user, 2026-12-07)")
eq(M.sounds[#M.sounds], SOUNDKIT.UI_BNET_TOAST, "the one chosen")
eq(IconColor("flare"), LIGHT, "its seconds do not turn red")
check(not Icon("flare").flash:IsPlaying(), "nor does its icon flash")
M.Advance(1)
M.Advance(5)
eq(#M.sounds, before + 1, "the warning sounds once")
M.Advance(3.75)
eq(IconText("flare") .. " " .. (#M.sounds - before), "1 1", "its last but one second, nothing more")
M.Advance(0.25)
eq(IconText("flare") .. " " .. (#M.sounds - before), "0 2", "as it shows 0, its end's sound (the user, 2026-12-07)")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_1, "the one chosen")
M.Advance(1)
check(not M.Visible(Icon("flare")), "its light then goes out")
eq(#M.sounds, before + 2, "its end told once")
ns.db.warnSeconds = 0
M.Cast(1543)
M.Advance(30.125)
eq(#M.sounds, before + 3, "with the warning off, only its end sounds")
ns.db.warnSeconds = 10
ns.db.sounds.flare.warn, ns.db.sounds.flare.expired = "none", "none"
NoErrors("with Flares")

-- Each moment of a trap or a Flare plays its sound and is told in its chat,
-- one at most; none by default (the user, 2026-12-07). The warnings come
-- with the warning's seconds left.
local function LastChat(back)
    return M.chat[#M.chat - (back or 0)]
end
local chats, sounds = ns.db.chats, ns.db.sounds
local said = #M.chat
M.Cast(1499)
eq(#M.chat, said, "with no chat chosen, nothing is written")
Slash("clear")
-- A group's chat chosen goes, out of that group, to the next one the hunter
-- is in: /instance, then /raid, then /party; in none, nothing is written, in a
-- dungeon as outside (the user, 2026-12-07).
local function PlacedIn(chat)
    chats.freezing.placed = chat
    local before = #M.chat
    M.Cast(1499)
    Slash("clear")
    chats.freezing.placed = "none"
    eq(#M.chat - before <= 1, true, "once at most")
    return #M.chat > before and LastChat():match("^[^:]*") or "nothing"
end
local function Groups()
    return PlacedIn("party") .. " " .. PlacedIn("raid") .. " " .. PlacedIn("instance")
end
eq(Groups(), "nothing nothing nothing", "alone, no group's chat gets anything")
M.inInstance = true
eq(Groups(), "nothing nothing nothing", "alone in a dungeon either")
eq(PlacedIn("say"), "SAY", "Say, chosen, does there")
M.inInstance = false
eq(PlacedIn("say"), "nothing", "but not outside")
M.inGroup = true
eq(Groups(), "PARTY PARTY PARTY", "in a party, Raid and Instance go to Party")
eq(PlacedIn("say"), "nothing", "Say goes nowhere else")
M.inRaid = true
eq(Groups(), "PARTY RAID RAID", "in a raid, Party stays, Instance goes to Raid")
M.instanceGroup = true
eq(Groups(), "PARTY RAID INSTANCE_CHAT", "in an instance group too, each in its own")
M.inGroup, M.inRaid = false, false
eq(Groups(), "nothing nothing INSTANCE_CHAT", "in an instance group alone, Party and Raid get nothing")
M.instanceGroup = false
eq(PlacedIn("none"), "nothing", "and None, nothing")
M.inGroup = true
said = #M.chat
chats.freezing.placed = "party"
M.Cast(1499)
eq(LastChat(), "PARTY: Freezing Trap placed", "a trap put down")
eq(#M.chat, said + 1, "once")
chats.freezing.placed = "none"
-- The trap down about to run out, and running out.
chats.freezing.warn, chats.freezing.expired = "raid", "say"
sounds.freezing.expired = "READY_CHECK"
M.Advance(50.125)
eq(LastChat(), "PARTY: Freezing Trap is about to expire", "the warning, Raid chosen, in Party out of a raid")
Slash("clear")
M.inRaid = true
M.Cast(1499)
M.Advance(50.125)
eq(LastChat(), "RAID: Freezing Trap is about to expire", "in a raid, in Raid")
eq(M.sounds[#M.sounds], SOUNDKIT.RAID_WARNING, "with its sound")
M.Advance(10)
eq(Key("frost"), nil, "the trap ran out")
eq(M.sounds[#M.sounds], SOUNDKIT.READY_CHECK, "its running out has a sound of its own")
eq(#M.chat, said + 3, "but /say, outside dungeons, raids and battlegrounds, gets nothing")
M.inInstance = true
M.Cast(1499)
M.Advance(60.125)
eq(LastChat(), "SAY: Freezing Trap has expired", "inside, /say gets its running out")
eq(LastChat(1), "RAID: Freezing Trap is about to expire", "after its warning")
chats.freezing.warn, chats.freezing.expired, sounds.freezing.expired = "none", "none", "none"
-- The trap springing, its freeze about to end, and ending early or on time.
chats.freezing.sprung, chats.freezing.soon, chats.freezing.early, chats.freezing.ended =
    "instance", "party", "party", "raid"
sounds.freezing.sprung, sounds.freezing.soon = "RAID_BOSS_EMOTE_WARNING", "ALARM_CLOCK_WARNING_1"
said = #M.chat
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
eq(LastChat(1), "RAID: Freezing Trap has been triggered", "the trap springing, Instance chosen, in Raid out of an instance group")
eq(M.sounds[#M.sounds - 1], SOUNDKIT.RAID_BOSS_EMOTE_WARNING, "springing has a sound of its own")
eq(LastChat(), "PARTY: Freezing Trap Effect is about to end",
    "and the freeze of 10 seconds, within the warning's 10, is about to end at once")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_1, "with a sound of its own")
M.Advance(3)
M.AuraFades()
eq(LastChat(), "PARTY: Freezing Trap has been dispelled", "the enemy breaking free, a sudden end")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_3, "with its sound")
M.instanceGroup = true
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
eq(LastChat(1), "INSTANCE_CHAT: Freezing Trap has been triggered", "in an instance group, its chat")
M.Advance(10)
eq(LastChat(), "RAID: Freezing Trap Effect has ended", "the freeze running its time out, its end")
eq(#M.chat, said + 6, "each moment told once")
-- An effect a chat tells is kept, with the effects hidden and no sound.
ns.db.showEffects = false
for moment in pairs(sounds.freezing) do
    sounds.freezing[moment] = "none"
end
chats.freezing.sprung, chats.freezing.soon, chats.freezing.early = "none", "none", "none"
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
check(not M.Visible(Icon("frost")), "the freeze does not show")
M.Advance(10)
eq(LastChat(), "RAID: Freezing Trap Effect has ended", "but its end is told")
chats.freezing.ended, chats.freezing.soon = "none", "party"
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
eq(LastChat(), "PARTY: Freezing Trap Effect is about to end", "and so is its end coming")
M.Advance(10)
ns.db.showEffects = true
chats.freezing.soon = "none"
-- A trap whose cooldown event comes in its last moment ran out.
chats.freezing.expired = "party"
M.Cast(1499)
M.Advance(59)
M.Spring(1499, { aura = false, hold = false })
M.Advance(0.5)
eq(Key("frost"), nil, "a trap gone in its last moment")
eq(LastChat(), "PARTY: Freezing Trap has expired", "ran out")
chats.freezing.expired = "none"
OldSounds()
-- A Flare cast, about to go out, and gone out.
chats.flare.placed, chats.flare.warn, chats.flare.expired = "party", "raid", "instance"
M.Cast(1543)
eq(LastChat(), "PARTY: Flare launched", "a Flare cast")
M.Advance(20.125)
eq(LastChat(), "RAID: Flare is about to expire", "its light about to go out")
M.Advance(10)
eq(LastChat(), "INSTANCE_CHAT: Flare has expired", "and gone out")
chats.flare.placed, chats.flare.warn, chats.flare.expired = "none", "none", "none"
-- The test traps are not told.
chats.immolation.warn, chats.immolation.expired = "party", "party"
said = #M.chat
Slash("test")
M.Advance(21)
eq(#M.chat, said, "the test traps are told in no chat")
chats.immolation.warn, chats.immolation.expired = "none", "none"
-- With its box beside it ticked, a warning's sound (about to expire,
-- effect about to end) plays again every second till the time is up, its
-- chat once; each row its own (the user, 2026-12-07).
local function RepeatsOn()
    local on = {}
    for row, moments in pairs(ns.db.repeats) do
        for moment, value in pairs(moments) do
            if value then
                on[#on + 1] = row .. "." .. moment
            end
        end
    end
    return #on == 0 and "none" or table.concat(on, " ")
end
eq(RepeatsOn(), "none", "no warning repeats by default")
local function RepeatMoments(row)
    local list = {}
    for _, moment in ipairs(ns.MOMENTS) do
        if ns.db.repeats[row][moment] ~= nil then
            list[#list + 1] = moment
        end
    end
    return table.concat(list, " ")
end
eq(RepeatMoments("freezing") .. ", " .. RepeatMoments("frost") .. ", " .. RepeatMoments("flare"),
    "warn soon, warn soon, warn", "only the warnings can, Flare's light about to go out")
ns.db.repeats.freezing.warn, ns.db.repeats.freezing.soon, ns.db.repeats.flare.warn = true, true, true
chats.freezing.warn = "party"
M.inGroup = true
Slash("clear")
said, before = #M.chat, #M.sounds
M.Cast(1499)
M.Advance(50.125)
eq(#M.sounds, before + 1, "the warning sounds")
M.Advance(1)
eq(#M.sounds, before + 2, "and again a second later")
eq(M.sounds[#M.sounds], SOUNDKIT.RAID_WARNING, "the same sound")
M.Advance(8)
eq(#M.sounds, before + 10, "once a second, through its 10 seconds")
M.Advance(1)
eq(Key("frost"), nil, "till the trap runs out")
eq(#M.sounds, before + 10, "not as it runs out")
eq(#M.chat, said + 1, "its chat told once")
chats.freezing.warn = "none"
sounds.freezing.soon = "ALARM_CLOCK_WARNING_1"
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
local first = #M.sounds
eq(M.sounds[first], SOUNDKIT.ALARM_CLOCK_WARNING_1, "a freeze of 10 seconds is about to end at once")
M.Advance(3)
eq(#M.sounds, first + 3, "its sound every second")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_1, "the same")
M.AuraFades()
local broken = #M.sounds
M.Advance(3)
eq(#M.sounds, broken, "no more once the enemy breaks free")
sounds.freezing.soon = "none"
Slash("clear")
before = #M.sounds
M.Cast(13809)
M.Advance(50.125)
eq(#M.sounds, before + 1, "Frost Trap's warning sounds")
M.Advance(5)
eq(#M.sounds, before + 1, "once: its own box is not ticked")
Slash("clear")
sounds.flare.warn = "UI_BNET_TOAST"
before = #M.sounds
M.Cast(1543)
M.Advance(19.125)
eq(#M.sounds, before + 1, "Flare's light about to go out")
M.Advance(9)
eq(#M.sounds, before + 10, "every second")
M.Advance(1)
eq(#M.sounds, before + 10, "till it goes out, not with the 0 its icon shows last")
M.Advance(1)
-- With the warning at 5, the first sound as the icon shows 5, then 4, 3, 2
-- and 1: as many as the warning's seconds (the user, 2026-12-07).
ns.db.warnSeconds = 5
before = #M.sounds
M.Cast(1543)
M.Advance(23.875)
eq(IconText("flare") .. " " .. (#M.sounds - before), "6 0", "silent while its icon shows 6")
M.Advance(0.25)
eq(IconText("flare") .. " " .. (#M.sounds - before), "5 1", "its first sound with the 5")
M.Advance(5)
eq(#M.sounds - before, 5, "then with the 4, 3, 2 and 1")
M.Advance(1)
ns.db.warnSeconds = 10
sounds.flare.warn = "none"
ns.db.repeats.freezing.warn, ns.db.repeats.freezing.soon, ns.db.repeats.flare.warn = false, false, false
M.inGroup, M.inRaid, M.instanceGroup, M.inInstance = false, false, false, false
NoErrors("telling the chats")

-- With no enemy seen, it lasts until you leave combat, or its time is up.
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.Advance(0.5)
eq(#Effect("fire").victims, 0, "a burn far away has no enemy seen")
M.Advance(5)
check(M.Visible(Icon("fire")), "it lasts")
M.Fire("PLAYER_REGEN_ENABLED")
check(not M.Visible(Icon("fire")), "until you leave combat")
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.Advance(14.75)
check(M.Visible(Icon("fire")), "else it lasts its 15 seconds")
M.Advance(0.375)
check(not M.Visible(Icon("fire")), "and no more")
-- Read out of combat, a burn lasts as long as its aura.
M.combat, M.aurasSecret = false, false
M.Cast(13795)
M.Advance(2)
M.AddAura("nameplate1", 13797, 12)
eq(IconText("fire"), 12, "read out of combat, the burn lasts as long as its aura")
eq(#Effect("fire").victims, 1, "on the enemy it is on")
M.RemoveAura("nameplate1", 13797)
Slash("clear")

-- The options: effects not shown, and no sound.
M.combat, M.aurasSecret = true, true
ns.db.showEffects = false
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
Sprang("frost", "with effects not shown, the trap's icon goes")
before = #M.sounds
M.Advance(10)
eq(#M.sounds, before + 1, "the sound still plays as the enemy breaks free")
ns.db.sounds.immolation.ended, ns.db.sounds.immolation.early = "none", "none"
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.Advance(0.5)
eq(Effect("fire"), nil, "and a burn with no sound for its end is not kept")
ns.db.sounds.immolation.early = "ALARM_CLOCK_WARNING_2"
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.Advance(0.5)
check(Effect("fire") ~= nil and not M.Visible(Icon("fire")), "one with a sound for its early end is, though not shown")
M.Fire("PLAYER_REGEN_ENABLED")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_2, "and leaving combat before its time plays that sound")
ns.db.sounds.immolation.ended, ns.db.sounds.immolation.early = "ALARM_CLOCK_WARNING_2", "none"
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.Advance(0.5)
check(Effect("fire") ~= nil, "so is one with a sound only for its time running out")
before = #M.sounds
M.Fire("PLAYER_REGEN_ENABLED")
eq(#M.sounds, before, "which an early end does not play")
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.Advance(15)
eq(#M.sounds, before + 1, "but its time running out does")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_2, "that sound")
ns.db.sounds.immolation.ended, ns.db.sounds.immolation.early = "ALARM_CLOCK_WARNING_3", "ALARM_CLOCK_WARNING_3"
ns.db.sounds.freezing.ended, ns.db.sounds.freezing.early = "none", "none"
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
eq(Effect("frost"), nil, "with neither, no freeze is kept")
ns.db.showEffects = true
before = #M.sounds
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
check(M.Visible(Icon("frost")), "the freeze shown with no sound")
M.Advance(10)
eq(#M.sounds, before, "breaks free silently")
ns.db.sounds.freezing.ended, ns.db.sounds.freezing.early = "ALARM_CLOCK_WARNING_3", "ALARM_CLOCK_WARNING_3"

-- The freeze and the burn, on an enemy, can end early, with a sound of their
-- own (the user, 2026-11-18); run out, they play their end's.
local EARLY = SOUNDKIT.UI_BNET_TOAST
ns.db.sounds.freezing.early, ns.db.sounds.immolation.early = "UI_BNET_TOAST", "UI_BNET_TOAST"
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(3)
before = #M.sounds
M.AuraFades()
eq(M.sounds[#M.sounds], EARLY, "an enemy breaking free before the freeze's time plays its early sound")
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.25)
M.AuraFades()
M.Advance(0.5)
eq(M.sounds[#M.sounds], EARLY, "so does one breaking free before the trap was told")
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(10)
eq(M.sounds[#M.sounds], BREAK, "the freeze running its time plays its end's")
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(9.625)
M.AuraFades()
eq(M.sounds[#M.sounds], BREAK, "and so does its aura fading as its time is up")
eq(#M.sounds, before + 4, "each once")
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.HiddenAura("nameplate1")
M.Advance(5)
M.units.nameplate1.dead = true
M.Fire("UNIT_HEALTH", "nameplate1")
eq(M.sounds[#M.sounds], EARLY, "the enemy a burn burns dying before its time plays its early sound")
M.units.nameplate1.dead = false
M.Cast(13795)
M.Advance(2)
M.Spring(13795)
M.HiddenAura("nameplate1")
M.Advance(15)
eq(M.sounds[#M.sounds], BREAK, "the burn running its time plays its end's")
M.Cast(13809)
M.Advance(2)
M.Spring(13809)
M.Advance(2)
M.Fire("PLAYER_REGEN_ENABLED")
M.AuraFades()
M.Advance(28.5)
eq(M.sounds[#M.sounds], BREAK, "the ice on the ground has no early end")
ns.db.sounds.freezing.early, ns.db.sounds.immolation.early = "ALARM_CLOCK_WARNING_3", "ALARM_CLOCK_WARNING_3"

-- /htt clear clears a freeze too.
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
Slash("clear")
check(Effect("frost") == nil and not M.Visible(Icon("frost")), "/htt clear clears the freeze too")
eq(M.printed[#M.printed], "|cffabd473Hunter Trap Timer|r: countdown cleared.", "and says so")
M.combat, M.aurasSecret = false, false
NoErrors("with freezes")

---------------------------------------------------------------------------
-- The test traps, moving the icons, and the options.
---------------------------------------------------------------------------
before = #M.sounds
Slash("test")
check(ns.Traps.armed.fire and ns.Traps.armed.fire.test and ns.Traps.armed.frost and ns.Traps.armed.frost.test,
    "/htt test shows a test trap of each school")
eq(IconText("fire"), 20, "a fire one for 20 seconds")
eq(IconText("frost"), 15, "and a frost one for 15")
eq(Icon("fire").texture.path, "icon:13795", "Immolation Trap")
eq(Icon("frost").texture.path, "icon:1499", "and Freezing Trap")
M.AddAura("nameplate1", 3355, 10)
check(Key("frost") ~= nil, "a test trap never springs")
M.RemoveAura("nameplate1", 3355)
M.Advance(5.125)
eq(#M.sounds, before + 1, "its warning sounds too")
M.Advance(5)
eq(#M.sounds, before + 2, "and then the other's")
M.Advance(10)
check(NoTrap(), "the test traps run out")

Slash("unlock")
eq(ns.db.locked, false, "/htt unlock")
check(M.Visible(HunterTrapTimerFrame), "the icons show to be moved")
eq(IconText("fire"), 60, "as placeholders: the fire trap's")
eq(IconText("frost"), 60, "and the frost trap's")
eq(Icon("fire").texture.path, "Interface\\Icons\\Spell_Fire_FlameShock", "each with an icon of its school")
eq(IconShift("frost"), 37, "each where it will show")
local fireIcon, frostIcon = Icon("fire"), Icon("frost")
local cover
for _, f in ipairs(M.allFrames) do
    if f.parent == HunterTrapTimerFrame and not f.roundSweep then
        cover = f
    end
end
check(cover and M.Visible(cover), "a cover shows over them")
local coverFrom, coverTo = cover.points[1], cover.points[2]
check(coverFrom[1] == "TOPLEFT" and coverFrom[2] == frostIcon and coverTo[1] == "BOTTOMRIGHT"
    and coverTo[2] == HunterTrapTimerFrame, "from the frost trap's place, on the left, to the fire trap's")
eq(table.concat(HunterTrapTimerFrame.clampInsets, ","), "-37,0,0,0", "the whole row is kept on the screen")
check(fireIcon.mouseClick and frostIcon.mouseClick, "they take clicks, to be dragged")
frostIcon.scripts.OnDragStart(frostIcon)
check(HunterTrapTimerFrame.moving, "either drags them")
HunterTrapTimerFrame.center = { 1060, 640 }
frostIcon.scripts.OnDragStop(frostIcon)
HunterTrapTimerFrame.center = nil
check(not HunterTrapTimerFrame.moving, "letting go stops it")
eq(ns.db.x, 100, "the new position is saved (x)")
eq(ns.db.position, "free", "dragging frees the icons from the player frame")
eq(HunterTrapTimerFrame.userPlaced, false, "and leaves their place out of the client's layout cache")
eq(ns.db.y, 100, "the new position is saved (y)")
local point = HunterTrapTimerFrame.points[1]
check(point[1] == "CENTER" and point[4] == 100 and point[5] == 100, "and applied")
Slash("lock")
eq(ns.db.locked, true, "/htt lock")
check(not M.Visible(HunterTrapTimerFrame), "the placeholders go")
fireIcon.scripts.OnDragStart(fireIcon)
check(not HunterTrapTimerFrame.moving, "a locked icon cannot be dragged")
HunterTrapTimerFrame.center = { 0, 0 }
fireIcon.scripts.OnDragStop(fireIcon)
HunterTrapTimerFrame.center = nil
eq(ns.db.x, 100, "and letting go of it moves nothing")
check(not fireIcon.mouseClick and fireIcon.mouseMotion and not frostIcon.mouseClick and frostIcon.mouseMotion,
    "locked, clicks go through the icons, but the mouse still brings their tooltips")
check(not HunterTrapTimerFrame.mouseClick and not HunterTrapTimerFrame.mouseMotion and not HunterTrapTimerFrame.mouse,
    "the frame they hang from never takes the mouse")

local boxes, sliders = {}, Frames("Slider")
for _, f in ipairs(Frames("CheckButton", "UICheckButtonTemplate")) do
    if f.parent == M.mainCategory.frame then
        boxes[#boxes + 1] = f
    end
end
eq(#boxes, 3, "three checkboxes on the main page")
eq(boxes[3].Text.textValue, "Show how long its effect lasts", "the effects' checkbox")
boxes[3]:SetChecked(false)
boxes[3]:Click()
eq(ns.db.showEffects, false, "is bound to its setting")
boxes[3]:SetChecked(true)
boxes[3]:Click()
eq(ns.db.showEffects, true, "and turns it back on")

-- The sounds page, under the options: a sound for each moment.
eq(#M.subcategories, 3, "the options have three pages under them")
local soundsPage = M.subcategories[1]
eq(soundsPage.name, "Sounds", "for the sounds")
-- A page's two sets of tables: a row for each trap, or one for them all.
local function Tables(page)
    local list = {}
    for _, f in ipairs(Frames("Frame")) do
        if f.parent == page.frame then
            list[#list + 1] = f
        end
    end
    return list
end
-- The dropdowns of a set of tables.
local function Dropdowns(tables)
    local list = {}
    for _, f in ipairs(Frames("DropdownButton", "WowStyle1DropdownTemplate")) do
        if f.parent == tables then
            list[#list + 1] = f
        end
    end
    return list
end
-- The page's radio button showing text.
local function PageRadio(page, text)
    for _, f in ipairs(Frames("CheckButton", "UIRadioButtonTemplate")) do
        if f.parent == page.frame and f.text.textValue == text then
            return f
        end
    end
end
local soundTables = Tables(soundsPage)
eq(#soundTables, 2, "two sets of tables")
local dropdowns = Dropdowns(soundTables[1])
eq(#dropdowns, 24, "a dropdown for each moment of each trap and of Flare, but the trap put down")
-- The rows' names, the columns' titles, and where the dropdowns sit.
local function Texts(tables, x)
    local texts = {}
    for _, region in ipairs(tables.regions) do
        if region.kind == "FontString" and region.points and region.points[1][2] == x then
            texts[#texts + 1] = region.textValue
        end
    end
    return table.concat(texts, ", ")
end
local function Places(list, field)
    local places = {}
    for _, dropdown in ipairs(list) do
        places[#places + 1] = dropdown.points[1][field]
    end
    return table.concat(places, " ")
end
eq(Texts(soundTables[1], 20), "Immolation Trap, Explosive Trap, Freezing Trap, Frost Trap, Flare, Immolation Trap,"
    .. " Explosive Trap, Freezing Trap, Frost Trap", "two tables: the traps by school then Flare, then the traps")
eq(Texts(soundTables[1], 194) .. " / " .. Texts(soundTables[1], 349) .. " / " .. Texts(soundTables[1], 504),
    "About to expire, Dispelled / Expired, Effect about to end / Triggered, Effect ended", "a column for each moment")
eq(Places(dropdowns, 2), "190 345 500 190 345 500 190 345 500 190 345 500 190 345"
    .. " 190 345 500 345 500 190 345 500 345 500", "Flare has no springing, only two traps end early")
eq(Places(dropdowns, 3), "-40 -40 -40 -74 -74 -74 -108 -108 -108 -142 -142 -142 -176 -176"
    .. " -268 -268 -268 -302 -302 -336 -336 -336 -370 -370", "the second table below the first")
-- Beside each warning's sound, its repeat box (the user, 2026-12-07).
local function RepeatBoxes(tables)
    local list = {}
    for _, f in ipairs(Frames("CheckButton", "UICheckButtonTemplate")) do
        if f.parent == tables then
            list[#list + 1] = f
        end
    end
    return list
end
local repeatBoxes = RepeatBoxes(soundTables[1])
eq(#repeatBoxes, 9, "a repeat box beside each about to expire and each effect about to end")
eq(#RepeatBoxes(soundTables[2]), 3, "and in the one row's tables, Flare's apart")
eq(dropdowns[1].w .. " " .. dropdowns[2].w, "119 145", "its dropdown narrower, to make room")
eq(repeatBoxes[1].points[1][2] .. " " .. repeatBoxes[1].points[1][3], "311 -41", "at the end of its column")
eq(repeatBoxes[6].points[1][2] .. " " .. repeatBoxes[6].points[1][3], "466 -269", "the effect's in the middle one")
repeatBoxes[1].scripts.OnEnter(repeatBoxes[1])
eq(GameTooltip.lines[1] .. ": " .. GameTooltip.lines[2], "Repeat every second: The sound plays again with each new"
    .. " second the icon shows, down to 1.", "its tooltip")
repeatBoxes[1].scripts.OnLeave(repeatBoxes[1])
repeatBoxes[3]:SetChecked(true)
repeatBoxes[3]:Click()
eq(RepeatsOn(), "freezing.warn", "each row its own: Freezing Trap's")
repeatBoxes[3]:SetChecked(false)
repeatBoxes[3]:Click()
eq(RepeatsOn(), "none", "and off again")
-- Above the tables, each trap its own row or one for them all, Flare
-- always apart (the user, 2026-12-07); their tables below that choice.
local traps = PageRadio(soundsPage, "Individually")
local allSame = PageRadio(soundsPage, "All the same")
check(traps.checked, "each trap its own sounds, as the tests chose")
check(not allSame.checked, "not all the same")
eq(allSame.points[1][2].textValue, "Traps", "All the same first, after the choice's label (the user, 2026-12-07)")
eq(traps.points[1][2], allSame.text, "Individually after it")
local label = allSame.points[1][2].points[1]
eq(label[2].textValue .. " " .. label[3] .. " " .. label[5],
    "A sound for each moment of each trap and of Flare, none by default. The warnings come as many seconds before as"
    .. " the main page says. Choosing a sound plays it. BOTTOMLEFT -14", "which is below the page's text, however long")
eq(soundTables[1].points[1][2], allSame.points[1][2], "the tables below it")
check(soundTables[1].shown and not soundTables[2].shown, "a row for each trap shows, the other tables hide")
local sameDropdowns = Dropdowns(soundTables[2])
eq(Texts(soundTables[2], 20), "All traps, Flare, All traps", "the other tables: one row for every trap, Flare apart")
eq(#sameDropdowns, 8, "with every moment of a trap, and Flare's")
-- All the same, losing what was chosen for a trap, asks first (the user,
-- 2026-12-07).
local freezingOwn = ns.db.sounds.freezing.ended
check(ns.EachDiffers("sounds"), "the tests chose sounds for each trap")
allSame:Click()
local dialog = soundsPage.frame.confirm
check(dialog ~= nil and dialog.shown, "choosing All the same asks first")
eq(dialog.Text.textValue, "Every trap will have the sounds of the All traps row, and the sounds you chose for each"
    .. " trap will be lost.", "warning that they will be lost")
eq(dialog.Accept.textValue .. " " .. dialog.Cancel.textValue, "Accept Cancel", "with Accept and Cancel")
eq(dialog.strata, "FULLSCREEN_DIALOG", "over the options")
eq(ns.db.sameSounds, false, "nothing changes yet")
check(traps.checked and not allSame.checked, "the choice still shows Individually")
dialog.Cancel:Click()
check(not dialog.shown, "Cancel closes it")
eq(tostring(ns.db.sameSounds) .. " " .. ns.db.sounds.freezing.ended, "false " .. freezingOwn,
    "keeping each trap its own sounds")
allSame:Click()
soundsPage.frame.scripts.OnHide(soundsPage.frame)
check(not dialog.shown, "leaving the page closes it unanswered")
eq(ns.db.sameSounds, false, "changing nothing")
allSame:Click()
dialog.Accept:Click()
check(not dialog.shown, "Accept closes it")
eq(ns.db.sameSounds, true, "choosing All the same sets it")
check(not ns.EachDiffers("sounds"), "and gives every trap the one row's sounds")
eq(ns.db.sounds.frost.early, nil, "but for moments a trap has not")
PageRadio(soundsPage, "Individually"):Click()
eq(ns.db.sameSounds, false, "Individually")
repeatBoxes[8]:SetChecked(true)
repeatBoxes[8]:Click()
check(ns.EachDiffers("sounds"), "a trap's own repeat would be lost too")
allSame:Click()
check(dialog.shown, "so it asks")
dialog.Accept:Click()
eq(RepeatsOn(), "none", "and takes the one row's repeats")
local sameRepeats = RepeatBoxes(soundTables[2])
sameRepeats[1]:SetChecked(true)
sameRepeats[1]:Click()
eq(tostring(ns.db.repeats.immolation.warn) .. " " .. tostring(ns.db.repeats.frost.warn) .. " "
    .. tostring(ns.db.repeats.flare.warn), "true true false", "the one row's repeat sets every trap's, not Flare's")
sameRepeats[1]:SetChecked(false)
sameRepeats[1]:Click()
eq(RepeatsOn(), "none", "and off again")
PageRadio(soundsPage, "Individually"):Click()
allSame:Click()
check(not dialog.shown, "back to All the same with nothing to lose, it does not ask")
eq(ns.db.sameSounds, true, "and goes through")
check(PageRadio(soundsPage, "All the same").checked and not traps.checked, "and the choice shows it")
check(not soundTables[1].shown and soundTables[2].shown, "its tables show instead")
check(PageRadio(M.subcategories[3], "Individually").checked, "the chats keep theirs")
-- In order: all traps, Flare (about to expire, expired, sprung); then all
-- traps (sudden end, effect about to end, effect ended).
Slash("clear")
M.Pick(sameDropdowns[1], "Boss whisper")
eq(ns.db.sounds.traps.warn, "UI_RAID_BOSS_WHISPER_WARNING", "the one row has sounds of its own")
eq(ns.db.sounds.immolation.warn .. " " .. ns.db.sounds.frost.warn, "UI_RAID_BOSS_WHISPER_WARNING UI_RAID_BOSS_WHISPER_WARNING",
    "and sets every trap's own, in step (the user, 2026-12-07)")
check(ns.db.sounds.flare.warn ~= "UI_RAID_BOSS_WHISPER_WARNING", "but not Flare's")
before = #M.sounds
M.Cast(13795)
M.Advance(50.125)
eq(#M.sounds, before + 1, "every trap plays the one row's sound")
eq(M.sounds[#M.sounds], SOUNDKIT.UI_RAID_BOSS_WHISPER_WARNING, "that one")
Slash("clear")
M.Pick(sameDropdowns[4], "Whisper")
eq(ns.db.sounds.flare.warn, "TELL_MESSAGE", "Flare keeps its own")
before = #M.sounds
M.Cast(1543)
M.Advance(20.125)
eq(#M.sounds, before + 1, "and plays it")
eq(M.sounds[#M.sounds], SOUNDKIT.TELL_MESSAGE, "that one")
M.Advance(10)
M.Pick(sameDropdowns[1], "None")
M.Pick(sameDropdowns[4], "None")
-- An effect the one row's sound alone keeps, with the effects hidden (and
-- the trap's own row silent).
local trapSounds = ns.db.sounds.freezing
ns.db.sounds.freezing = { warn = "none", expired = "none", sprung = "none", early = "none", soon = "none",
    ended = "none" }
ns.db.showEffects = false
M.Pick(sameDropdowns[8], "Ready check")
eq(ns.db.sounds.traps.ended, "READY_CHECK", "the effect ended, last")
eq(ns.db.sounds.freezing.ended, "READY_CHECK", "in step")
ns.db.sounds.freezing.ended = "none" -- out of step, as nothing should leave it
before = #M.sounds
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
M.Advance(10)
eq(#M.sounds, before + 1, "an effect the one row's sound alone keeps is heard ending")
eq(M.sounds[#M.sounds], SOUNDKIT.READY_CHECK, "with that sound")
M.Pick(sameDropdowns[8], "None")
ns.db.showEffects = true
ns.db.sounds.freezing = trapSounds
PageRadio(soundsPage, "Individually"):Click()
eq(ns.db.sameSounds, false, "Individually gives each trap its own again")
check(soundTables[1].shown and not soundTables[2].shown, "with their tables")
OldSounds()
ns.Options.Refresh()
-- In order: Immolation, Explosive, Freezing, Frost, Flare (about to expire,
-- expired, sprung); then Immolation, Explosive, Freezing, Frost (sudden end,
-- effect about to end, effect ended).
local immolationWarn, freezingWarn, freezingEnded = dropdowns[1], dropdowns[7], dropdowns[22]
eq(immolationWarn.selectedText, "Raid warning", "each dropdown shows its sound")
eq(freezingEnded.selectedText, "Alarm clock 3", "an effect's end too")
eq(dropdowns[15].selectedText .. ", " .. dropdowns[20].selectedText, "Alarm clock 3, Alarm clock 3",
    "and a sudden end")
eq(dropdowns[13].selectedText .. ", " .. dropdowns[14].selectedText, "None, None", "Flare's are silent by default")
M.Pick(dropdowns[14], "Whisper")
eq(ns.db.sounds.flare.expired, "TELL_MESSAGE", "Flare's light going out has its own dropdown")
M.Pick(dropdowns[13], "Notification")
eq(ns.db.sounds.flare.warn, "UI_BNET_TOAST", "and its warning")
M.Pick(dropdowns[13], "None")
M.Pick(dropdowns[14], "None")
M.Pick(dropdowns[20], "Whisper")
eq(ns.db.sounds.freezing.early, "TELL_MESSAGE", "the sudden end's dropdown sets its sound")
M.Pick(dropdowns[20], "Alarm clock 3")
M.Pick(dropdowns[8], "Ready check")
eq(ns.db.sounds.freezing.expired, "READY_CHECK", "and so do the new moments': a trap running out")
M.Pick(dropdowns[9], "Boss emote")
eq(ns.db.sounds.freezing.sprung, "RAID_BOSS_EMOTE_WARNING", "springing")
M.Pick(dropdowns[21], "Alarm clock 1")
eq(ns.db.sounds.freezing.soon, "ALARM_CLOCK_WARNING_1", "and its effect about to end")
M.Pick(dropdowns[8], "None")
M.Pick(dropdowns[9], "None")
M.Pick(dropdowns[21], "None")

-- The chat page: one chat, or none, for each moment.
local chatPage = M.subcategories[3]
eq(chatPage.name, "Chat announcements", "and for the chats")
local chatTables = Tables(chatPage)
local chatDropdowns = Dropdowns(chatTables[1])
eq(#chatDropdowns, 29, "a dropdown for each moment of each trap and of Flare")
eq(Texts(chatTables[1], 194) .. " / " .. Texts(chatTables[1], 539), "Placed / launched, Dispelled / Triggered",
    "the trap put down first")
-- The chats too can be the same for every trap, Flare apart.
check(chatTables[1].shown and not chatTables[2].shown, "a row for each trap, as the tests chose")
local sameChats = Dropdowns(chatTables[2])
eq(Texts(chatTables[2], 20), "All traps, Flare, All traps", "or one for them all")
eq(#sameChats, 10, "with every moment of a trap, and Flare's")
PageRadio(chatPage, "All the same"):Click()
eq(ns.db.sameChats, true, "chosen")
check(not chatTables[1].shown and chatTables[2].shown, "its tables show")
M.inGroup = true
said = #M.chat
M.Pick(sameChats[1], "/party")
eq(ns.db.chats.traps.placed, "party", "the one row has chats of its own")
eq(ns.db.chats.immolation.placed .. " " .. ns.db.chats.frost.placed, "party party", "every trap's own in step")
eq(ns.db.chats.flare.placed, "none", "not Flare's")
M.Cast(1499)
eq(LastChat(), "PARTY: Freezing Trap placed", "every trap is told in it")
M.Cast(1543)
eq(#M.chat, said + 1, "Flare keeps its own, none")
Slash("clear")
M.Pick(sameChats[1], "None")
-- An effect the one row's chat tells is kept, with the effects hidden (and
-- the trap's own row silent).
local ownSounds = ns.db.sounds.freezing
ns.db.sounds.freezing = { warn = "none", expired = "none", sprung = "none", early = "none", soon = "none",
    ended = "none" }
ns.db.showEffects = false
M.Pick(sameChats[10], "/party")
eq(ns.db.chats.traps.ended, "party", "the effect ended, last")
eq(ns.db.chats.freezing.ended, "party", "in step")
ns.db.chats.freezing.ended = "none" -- out of step, as nothing should leave it
M.Cast(1499)
M.Advance(2)
M.Spring(1499)
M.Advance(0.5)
M.Advance(10)
eq(LastChat(), "PARTY: Freezing Trap Effect has ended", "its end is told")
M.Pick(sameChats[10], "None")
ns.db.showEffects = true
ns.db.sounds.freezing = ownSounds
M.inGroup = false
PageRadio(chatPage, "Individually"):Click()
eq(ns.db.sameChats, false, "and each trap its own again")
-- Each title explains its moment in a tooltip (the user, 2026-12-07).
local function TitleTips(tables)
    local tips = {}
    for _, f in ipairs(Frames("Frame")) do
        if f.parent == tables and f.scripts.OnEnter then
            f.scripts.OnEnter(f)
            eq(f.mouse, true, "a title's tooltip shows on the mouse over it")
            eq(f.points[1][2].textValue, GameTooltip.lines[1], "over its title, which heads it")
            eq(GameTooltip.anchor, "ANCHOR_TOPLEFT", "right above the title, not over the next one")
            tips[#tips + 1] = GameTooltip.lines[1] .. ": " .. GameTooltip.lines[2]
            f.scripts.OnLeave(f)
        end
    end
    return tips
end
local tips = TitleTips(chatTables[1])
eq(#tips, 7, "every title of the chat page")
eq(tips[1], "Placed / launched: When you put the trap down, or cast Flare.", "the trap put down")
eq(tips[2], "About to expire: When the trap, or Flare's light, is about to run out: as many seconds before as the"
    .. " warning on the main page says. Never with the warning off.", "about to expire")
eq(tips[3], "Expired: When the trap, or Flare's light, runs out of time, or the game takes the trap away from"
    .. " you gone too far.", "expired")
eq(tips[4], "Triggered: When something steps on the trap and it springs.", "triggered")
eq(tips[5], "Dispelled: When the trap's effect ends before its time: the frozen enemy breaks free, or the enemies it"
    .. " burns die or you leave combat.", "dispelled")
eq(tips[6], "Effect about to end: When the trap's effect is about to end: as many seconds before as the warning on"
    .. " the main page says. Never with the warning off.", "the effect about to end")
eq(tips[7], "Effect ended: When the trap's effect has lasted its whole time.", "and ended")
eq(#TitleTips(soundTables[1]), 6, "and of the sounds page")
eq(#TitleTips(chatTables[2]) + #TitleTips(soundTables[2]), 13, "with every trap the same too")
check(not GameTooltip.shown, "the tooltip goes as the mouse leaves")
eq(Places(chatDropdowns, 2), "190 305 420 535 190 305 420 535 190 305 420 535 190 305 420 535 190 305 420"
    .. " 190 305 420 305 420 190 305 420 305 420", "in narrower columns")
local chatNames = {}
for _, entry in ipairs(chatDropdowns[1].menu) do
    chatNames[#chatNames + 1] = entry.text
end
eq(table.concat(chatNames, ", "), "None, /say, /party, /raid, /instance",
    "the chats to choose from, one at most, by their commands")
eq(chatDropdowns[1].menu[2].tooltip, "Writes in /say only inside dungeons, raids and battlegrounds (a limitation"
    .. " of the game itself).", "Say tells where it writes, and why")
eq(chatDropdowns[1].menu[3].tooltip, nil, "the others need none")
eq(chatDropdowns[9].selectedText, "None", "none by default")
before = #M.sounds
M.Pick(chatDropdowns[9], "/party")
eq(ns.db.chats.freezing.placed, "party", "choosing a chat sets it")
eq(chatDropdowns[9].selectedText, "/party", "the dropdown shows it")
eq(#M.sounds, before, "and plays nothing")
M.Pick(chatDropdowns[9], "/raid")
eq(ns.db.chats.freezing.placed, "raid", "another one replaces it")
M.Pick(chatDropdowns[9], "None")
local names = {}
for _, entry in ipairs(immolationWarn.menu) do
    names[#names + 1] = entry.text
end
eq(table.concat(names, ", "), "None, Alarm clock 1, Alarm clock 2, Alarm clock 3, Battleground ready, Boss emote,"
    .. " Boss whisper, Countdown, Countdown end, Epic loot, GM chat, Legendary loot, Map ping, Notification, PvP warning,"
    .. " Quest complete, Quest complete (auto), Raid boss defeated, Raid warning, Ready check, Role check, Trap ready,"
    .. " Whisper, World quest complete", "the sounds to choose from: none, then the library's, by name")
-- The sounds added for the user to hear in game (2026-12-07), each its own.
for _, one in ipairs({ { "Trap ready", "UI_PET_BATTLES_TRAP_READY" }, { "Map ping", "MAP_PING" },
    { "Quest complete", "IG_QUEST_LIST_COMPLETE" }, { "Quest complete (auto)", "UI_AUTO_QUEST_COMPLETE" },
    { "World quest complete", "UI_WORLDQUEST_COMPLETE" }, { "PvP warning", "IG_PVP_UPDATE" },
    { "Battleground ready", "PVP_THROUGH_QUEUE" }, { "Role check", "LFG_ROLE_CHECK" },
    { "Countdown", "UI_COUNTDOWN_TIMER" }, { "Countdown end", "UI_COUNTDOWN_FINISHED" }, { "GM chat", "GM_CHAT_WARNING" },
    { "Epic loot", "UI_EPICLOOT_TOAST" }, { "Legendary loot", "UI_LEGENDARY_LOOT_TOAST" },
    { "Raid boss defeated", "UI_RAID_BOSS_DEFEATED" } }) do
    before = #M.sounds
    M.Pick(freezingWarn, one[1])
    eq(#M.sounds, before + 1, one[1] .. " plays")
    eq(M.sounds[#M.sounds], SOUNDKIT[one[2]], one[1] .. ", its own sound")
    eq(freezingWarn.selectedText, one[1], one[1] .. " shows")
end
before = #M.sounds
M.Pick(freezingWarn, "Alarm clock 3")
eq(ns.db.sounds.freezing.warn, "ALARM_CLOCK_WARNING_3", "choosing a sound sets it")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_3, "and plays it, to hear it")
eq(freezingWarn.selectedText, "Alarm clock 3", "the dropdown shows it")
M.Pick(immolationWarn, "None")
eq(#M.sounds, before + 1, "none plays nothing")
eq(#sliders, 2, "two sliders")
boxes[1]:SetChecked(false)
boxes[1]:Click()
eq(ns.db.locked, false, "the lock checkbox unlocks")
boxes[1]:SetChecked(true)
boxes[1]:Click()

sliders[1]:SetValue(64, true)
eq(ns.db.iconSize, 64, "the size slider")
M.Cast(1499)
M.Cast(13795)
eq(HunterTrapTimerFrame.w, 64, "the icons grow")
eq(Icon("frost").w, 64, "both of them")
eq(Icon("frost").text.font[2], 17, "and so do their seconds, in a totem's font")
eq(IconShift("frost"), 64, "and the space between them")
Slash("clear")
M.Cast(1499)

Button("Reset position"):Click()
eq(ns.db.x, 0, "Reset position puts the icon back (x)")
eq(ns.db.y, -150, "Reset position puts the icon back (y)")
eq(ns.db.position, "player", "under the player frame")
check(Radio("Under the Player Frame").checked, "and the option shows it")

sliders[2]:SetValue(0, true)
eq(ns.db.warnSeconds, 0, "the warning slider")
eq(sliders[2].Text.textValue, "Seconds left: |cffffffffOff|r", "0 turns the warning off")
before = #M.sounds
M.Advance(59)
eq(#M.sounds, before, "no warning sound")
eq(IconColor("frost"), WHITE, "no red")
check(not Icon("frost").flash:IsPlaying(), "no flash")
M.Advance(2)

sliders[2]:SetValue(10, true)
M.Cast(1499)
M.Cast(13795)
M.Advance(51)
eq(#M.sounds, before + 1, "each trap warns with its own sound: Freezing Trap's")
eq(M.sounds[#M.sounds], SOUNDKIT.ALARM_CLOCK_WARNING_3, "the one chosen for it")
check(Icon("fire").flash:IsPlaying(), "and Immolation Trap, with none, only flashes")
boxes[2]:SetChecked(false)
boxes[2]:Click()
M.Advance(1)
check(not Icon("frost").flash:IsPlaying(), "the flash checkbox")
M.Advance(10)

Button("Test"):Click()
check(ns.Traps.armed.frost and ns.Traps.armed.frost.test and ns.Traps.armed.fire.test, "the Test button")
M.Advance(21)

ns.db.chats.flare.placed = "say"
Slash("reset")
eq(AllOff("sounds") .. ", " .. AllOff("chats"), "all none, all none", "/htt reset turns every sound and chat off")
eq(ns.db.iconSize, 37, "including the size")
eq(sliders[1].value, 37, "and the options show it")
eq(freezingWarn.selectedText, "None", "the sounds too")
OldSounds()

-- By default the icon is a totem's: round, in a ring, the seconds below it,
-- under the player frame.
local anchorPoint = HunterTrapTimerFrame.points[1]
check(anchorPoint[1] == "CENTER" and anchorPoint[2] == PlayerFrame and anchorPoint[3] == "BOTTOM"
    and anchorPoint[4] == -46.5 and anchorPoint[5] == -6, "under the player's portrait, clear of the pet frame and the level circle")

-- At the player frame's scale, as totems are, even after Edit Mode resizes it.
PlayerFrame:SetScale(1.25)
ns.Display.Refresh()
eq(HunterTrapTimerFrame:GetScale(), 1.25, "the icon follows the player frame's scale")
-- Dragged from there, it is free where it was left, at the screen's scale.
Slash("unlock")
fireIcon.scripts.OnDragStart(fireIcon)
HunterTrapTimerFrame.center = { 848, 512 }
fireIcon.scripts.OnDragStop(fireIcon)
HunterTrapTimerFrame.center = nil
eq(ns.db.x .. "," .. ns.db.y, "100,100", "a scaled icon is saved where it is on the screen")
eq(HunterTrapTimerFrame:GetScale(), 1, "free, it has the screen's scale")
Slash("lock")
Button("Reset position"):Click()
eq(HunterTrapTimerFrame:GetScale(), 1.25, "back under the player frame, its scale again")
PlayerFrame:SetScale(1)
ns.Display.Refresh()

-- Each icon's tooltip, as a totem's: the trap, its rank and the time left.
M.Cast(1499)
M.Cast(13795)
frostIcon.scripts.OnEnter(frostIcon)
check(GameTooltip:IsOwned(frostIcon) and GameTooltip.shown, "the mouse over an icon shows its tooltip")
eq(table.concat(GameTooltip.lines, " / "), "Freezing Trap / Rank 1 / 60 |4second:seconds; remaining",
    "the trap's name, rank and time left")
M.Advance(10)
eq(GameTooltip.lines[3], "50 |4second:seconds; remaining", "counting down with the icon")
frostIcon.scripts.OnLeave(frostIcon)
check(not GameTooltip.shown, "and goes when the mouse leaves")
fireIcon.scripts.OnEnter(fireIcon)
eq(table.concat(GameTooltip.lines, " / "), "Immolation Trap / 50 |4second:seconds; remaining",
    "the other icon tells of its own trap")
Slash("clear")
check(not GameTooltip.shown, "or when the trap is gone")
Slash("unlock")
frostIcon.scripts.OnEnter(frostIcon)
eq(GameTooltip.lines[2], "Drag to move, then /htt lock", "unlocked with no trap, it says how to move the icons")
frostIcon.scripts.OnLeave(frostIcon)
Slash("lock")
M.Cast(1499)
M.Cast(13795)
local totem = Icon("frost")
check(totem.texture:IsMasked(), "the icon is cut round")
check(totem.ring.shown and totem.ring.atlas == "UI-HUD-UnitFrame-TotemFrame", "in a totem's ring")
check(not totem.edge.shown, "without the square edge")
eq(totem.sweep, totem.roundSweep, "with the round sweep")
eq(totem.roundSweep.swipeTexture, "Interface/Common/CommonMaskCircle", "drawn with the circle")
eq(totem.texture.w, 22, "the icon is a totem's 22 pixels")
eq(IconLabel("frost"), "60 s", "the seconds below, as a totem's")
eq(totem.text.points[1][1] .. " " .. totem.text.points[1][3], "TOP BOTTOM", "below the icon")

-- Square, the seconds on it, and back; the second icon keeps clear of the
-- first one.
Radio("Square"):Click()
eq(ns.db.shape, "square", "the shape option")
check(not totem.texture:IsMasked(), "a square icon is not cut")
check(not totem.ring.shown and totem.edge.shown, "and has the square edge")
eq(totem.sweep, totem.squareSweep, "and the square sweep")
check(not totem.roundSweep.shown, "the round sweep is hidden")
eq(totem.squareSweep.duration, 60, "the sweep is set again on the new shape")
eq(IconShift("frost"), 45, "square, the second icon clears the first one's edge")
eq(HunterTrapTimerFrame.clampInsets[1], -45, "and the row kept on the screen grows with it")
Radio("On the icon"):Click()
eq(ns.db.seconds, "center", "the seconds option")
eq(IconLabel("frost"), 60, "on the icon, just the number")
eq(totem.text.points[1][1], "CENTER", "in its middle")
eq(IconShift("frost"), 45, "the seconds on it change nothing")
Radio("Round, like a totem"):Click()
check(totem.texture:IsMasked() and totem.sweep == totem.roundSweep, "round again")
eq(IconShift("frost"), 37, "round again, as far apart as totems")
Radio("Below the icon"):Click()
eq(IconShift("frost"), 37, "and so with the seconds below, as it began")
Radio("Free"):Click()
eq(HunterTrapTimerFrame.points[1][2], UIParent, "free: where it was left on the screen")
Radio("Under the Player Frame"):Click()
eq(HunterTrapTimerFrame.points[1][2], PlayerFrame, "and back under the player frame")
M.Advance(61)
NoErrors("changing the icon")

Slash("")
M.Advance(0.5)
check(M.openedOptions, "/htt opens the options")
for _, line in ipairs(M.printed) do
    check(not line:find("open the game menu", 1, true), "the options opened: " .. line)
end
NoErrors("in the options")

---------------------------------------------------------------------------
-- The probe.
---------------------------------------------------------------------------
-- Recorded on demand only: until /htt probe log, it listens to nothing.
local function ProbeListens()
    for _, f in ipairs(M.allFrames) do
        local events = M.eventFrames[f]
        if events and events.PLAYER_REGEN_DISABLED then
            return true
        end
    end
    return false
end
check(not ProbeListens(), "the probe listens to no event before recording")
M.Cast(1499)
M.Fire("PLAYER_REGEN_DISABLED")
check(Has(ProbeText(), "(0 lines):\n  empty"), "nothing is logged before recording")
M.Advance(61)

before = #M.printed
Slash("probe log")
check(ProbeListens(), "/htt probe log starts recording")
check(M.printed[before + 1]:find("probe recording", 1, true) ~= nil, "and says so")
M.AddUnit("target", { name = "Kobold", auras = {} })
M.Cast(1499)
-- Blizzard's nameplate, already showing the freeze among crowd control.
M.Plate("nameplate1", 0, 1, nil)
M.AddAura("nameplate1", 3355, 10)
M.Fire("UNIT_COMBAT", "nameplate1", "WOUND", "", SECRET, 16)
M.Fire("UNIT_AURA", "nameplate1", SECRET)
M.Fire("UNIT_AURA", "nameplate1", SECRET)
M.Fire("UNIT_AURA", "nameplate1", SECRET)
M.Fire("SPELL_UPDATE_COOLDOWN", 1499)
M.Fire("SPELL_UPDATE_COOLDOWN", 1324500, 1324500, 0, 0)
M.AddUnit("player", { name = "Hunter", auras = { { spellId = 1324500, sourceUnit = "player", isFromPlayerOrPlayerPet = true,
    duration = 10, expirationTime = GetTime() + 10 } } })
M.Fire("UNIT_AURA", "player", { addedAuras = { SECRET } })
M.CombatText("SPELL_AURA_START")
M.Fire("PLAYER_TOTEM_UPDATE", 1)
M.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate2")
M.Cast(1499)
M.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-11", SECRET)
M.HiddenAura("nameplate2")
M.Advance(1.625)
M.HiddenAura("nameplate2")
M.Advance(1.625)
M.Spring(1499)
M.Advance(0.5)
M.Cast(13795)
M.Cast(1499)
M.HiddenAura("nameplate2")
local text = ProbeText()
check(HunterTrapTimerProbe:IsShown(), "/htt probe opens its window")
check(HunterTrapTimerProbe.onCloseCallback() == false and not HunterTrapTimerProbe:IsShown(),
    "its close button hides it itself (HideUIPanel will not in combat)")
ProbeText()
check(Has(text, "Hunter Trap Timer " .. C_AddOns.GetAddOnMetadata("HunterTrapTimer", "Version") .. " - probe"),
    "the report's title")
check(Has(text, "Combat log restricted: true"), "the combat log answer")
check(Has(text, "Combat text about: player (show combat text: 0)."), "which unit the combat text is about, and the option")
check(Has(text, "Armed: fire: immolation (spell 13795), 60.0 s left; frost: freezing (spell 1499), 60.0 s left."),
    "the traps down, by school")
check(Has(text, "1499 Freezing Trap: 0, 1, false; enabled true, active false"), "the trap spells known")
check(Has(text, "effect 3355 Freezing Trap Effect: 1, false"), "and their effects")
check(not Has(text, "14310 Freezing Trap"), "not the ranks unknown")
check(Has(text, "still recording"), "the report says it is still recording")
check(Has(text, "UNIT_SPELLCAST_SUCCEEDED player: 1499 Freezing Trap"), "the cast is logged")
check(Has(text, "addon: armed: freezing (spell 1499), 60 s"), "the addon's own notes")
check(Has(text, "UNIT_AURA nameplate1 (Kobold): added: 3355 Freezing Trap Effect, from player, by a player true"), "the aura is logged")
check(Has(text, "UNIT_SPELLCAST_SUCCEEDED party1 (Friend): secret"), "the group's casts are logged")
check(Has(text, "addon: sprang (its effect 3355 on nameplate1): freezing"), "a spring told by its effect is logged")
check(Has(text, "addon: sprang (its cooldown event): freezing"), "and one told by its cooldown event")
check(Has(text, "addon: freeze: 10.0 s"), "and the freeze")
check(Has(text, "Effects: freezing's freeze, 6.3 s left; freezing's freeze, 9.5 s left."),
    "the report tells the effects, oldest first")
check(Has(text, "UNIT_COMBAT nameplate1 (Kobold): WOUND  secret, school 16"), "damage is logged, its amount secret")
local _, plateLines = text:gsub("plate nameplate1 %(Kobold%): yours 0, crowd control 1, buffs hidden", "")
eq(plateLines, 1, "the icons on Blizzard's nameplate are logged a moment after an aura, once while they stay the same")
check(Has(text, "plate nameplate2 (Gnoll): no nameplate"), "and so is a unit with no nameplate")
check(Has(text, "effect 3355 Freezing Trap Effect: 1, false, true;"), "whether a trap's effect is crowd control")
check(Has(text, "Nameplate auras: enemy lists (nameplateEnemyNpcAuraDisplay) debuffs true, crowd control true, buffs true;"
    .. " all your debuffs 0 (nameplateShowAllPersonalAuras); the target's nameplate: no nameplate."), "the nameplate settings, bit by bit")
check(not Has(text, "Note: the window refused"), "the whole report goes in")
M.Plate("target", 2, 0, 1)
check(Has(ProbeText(), "the target's nameplate: yours 2, crowd control 0, buffs 1."), "and the target's icons")
M.plates.target = nil
check(Has(text, "payload secret; trap effects: 3355 found") and Has(text, "(x3)"), "repeats fold into one line")
check(Has(text, "SPELL_UPDATE_COOLDOWN 1499 Freezing Trap (base nil, category nil, recovery category nil); trap 1499: enabled true"),
    "cooldowns are logged")
check(Has(text, "SPELL_UPDATE_COOLDOWN 1324500 nil (base 1324500, category 0, recovery category 0); trap 1499:"),
    "with all the event says")
check(Has(text, "UNIT_AURA player: added: secret aura; 1324500 nil on you: found, from player, by a player true, duration 10, 10.0 s left"),
    "the hunter's own auras, and the one that may come with a freeze")
check(Has(text, "COMBAT_TEXT_UPDATE SPELL_AURA_START: secret"), "the combat text's type")
check(Has(text, "PLAYER_TOTEM_UPDATE 1: false, , 0, 0, 0"), "totems are logged")
check(Has(text, "NAME_PLATE_UNIT_REMOVED nameplate2 (Gnoll): dead false"), "nameplates going are logged")
check(Has(text, "Target: Kobold; yours: none; yours cc: none; its harmful auras:\n  none"), "the target's auras")
check(Has(text, "yours cc: " .. M.lastInstanceID .. " (cc filtered out false, duration table)"),
    "the hunter's crowd control on an enemy, by instance ID")
M.Advance(10)
check(Has(ProbeText(), "addon: freeze over (its time is up)"), "and its end")

M.combat, M.aurasSecret = true, true
M.units.target.auras = { { spellId = 3355 } }
text = ProbeText()
check(Has(text, "In combat: true"), "in combat")
check(Has(text, "enabled true, active true, start secret, duration secret"), "secret cooldowns")
check(Has(text, "  1: secret"), "secret target auras")
check(Has(text, "yours: error: Auras cannot be accessed when secret while tainted"), "errors are shown")
M.combat, M.aurasSecret = false, false
M.units.target.auras = {}
NoErrors("in the probe")

Slash("probe clear")
check(Has(ProbeText(), "(0 lines, still recording):\n  empty"), "/htt probe clear empties the log")
for _ = 1, 250 do
    M.Fire("PLAYER_REGEN_DISABLED")
    M.Fire("PLAYER_REGEN_ENABLED")
end
check(Has(ProbeText(), "(400 lines, still recording)"), "the log keeps the last 400 lines")

-- Enemies are only logged around a trap.
M.Advance(61)
Slash("probe clear")
M.Fire("UNIT_AURA", "nameplate2", {})
check(Has(ProbeText(), "(0 lines, still recording)"), "nothing logged long after the last trap")

-- Run again, /htt probe log stops and shows the report.
HunterTrapTimerProbe:Hide()
Slash("probe log")
check(HunterTrapTimerProbe:IsShown(), "stopping shows the report")
text = HunterTrapTimerProbe.Edit.textValue
check(Has(text, "recording stopped") and not Has(text, "still recording"), "the log ends where recording stopped")
check(not ProbeListens(), "and the probe listens to nothing again")
M.Cast(1499)
check(not Has(ProbeText(), "armed: freezing"), "nothing more is logged")

-- An edit box that takes no text past some length: the oldest log lines are
-- left out until the report goes in.
Slash("probe log")
for _ = 1, 30 do
    M.Cast(1499)
    M.Advance(1)
end
Slash("probe log")
local whole = ProbeText()
local printedBefore = #M.printed
M.editBoxLimit = #whole - 200
text = ProbeText()
check(text ~= "" and #text <= M.editBoxLimit, "a report too long for the window is cut to fit")
check(Has(text, "left out: the window would not take them all)"), "leaving out the oldest log lines")
local note = ("the window refused the whole report (%d bytes) with no error; it takes its first %d bytes, ending \"%s\", before \"%s\"; %d bytes of plain x it refuses too; a two-line text it takes")
    :format(#whole, #whole - 200, whole:sub(#whole - 239, #whole - 200):gsub("\n", "\\10"),
        (whole:sub(#whole - 199, #whole - 190):gsub("\n", "\\10")), #whole - 199)
check(Has(text, "\nNote: " .. note .. "; 0 lines it refused on their own are shown escaped.\n"), "and says why, under the title")
check(Has(text, "Hunter Trap Timer ") and Has(text, "recording stopped"), "keeping the report's head and the newest lines")
eq(M.printed[printedBefore + 1], "|cffabd473Hunter Trap Timer|r: probe: " .. note .. "; it refused 0 lines on their own; the report then went in.",
    "and in the chat")
M.editBoxLimit = 10
eq(ProbeText(), "", "a window that takes nothing does not hang the probe")
check(Has(M.printed[#M.printed], "it still took none of the report."), "and says so")
M.editBoxLimit = nil

-- A line the window will not take is shown escaped (| and other bytes as
-- \ddd), and the rest goes in whole.
M.AddUnit("target", { name = "K\195\179bold|x", auras = {} })
M.editBoxRefuses = "|x"
text = ProbeText()
check(Has(text, "\n[refused: Target: K\\195\\179bold\\124x; yours: "), "a line the window refuses is marked, its other bytes and | as \\ddd")
check(Has(text, "Target: K\\195\\179bold\\124\", before \"x; yours: \"; ") and Has(text, "bytes of plain x it takes;"),
    "the note shows the refused byte that stops it")
check(Has(text, "1 lines it refused on their own are shown escaped") and Has(text, "recording stopped")
    and not Has(text, "left out:"), "and the rest goes in, the whole log too")
check(Has(M.printed[#M.printed], "it refused 1 lines on their own, the first: [refused: Target: K\\195\\179bold"),
    "the chat says which")
M.editBoxRefuses = nil
M.AddUnit("target", { name = "Ko\2bold", auras = {} })
text = ProbeText()
check(Has(text, "Target: Ko\\2bold; yours: ") and not Has(text, "Note: the window refused"),
    "a value's control bytes are shown as \\ddd, so the window takes the report")
M.AddUnit("target", { name = "Kobold", auras = {} })
M.Advance(61)
NoErrors("at the end of session 1")

---------------------------------------------------------------------------
-- Session 2: bad saved settings.
---------------------------------------------------------------------------
ns = NewSession({ saved = { iconSize = 1000, warnSeconds = -3, x = "a", y = 1e9, locked = "yes", showEffect = 0 / 0,
    warnFlash = false, version = 99 } })
NoErrors("with bad settings")
eq(ns.db.iconSize, 96, "the size is capped")
eq(ns.db.warnSeconds, 0, "the warning is at least 0")
eq(ns.db.x, 0, "a bad x is replaced")
eq(ns.db.y, 4000, "a far y is brought back")
eq(ns.db.locked, true, "a bad lock is replaced")
eq(ns.db.showEffect, nil, "the old effect setting is dropped")
eq(ns.db.warnFlash, false, "good settings are kept")
eq(ns.db.version, 3, "the version is set")
ns = NewSession({ saved = { version = 3, sounds = { freezing = { warn = "alarm1", ended = "loud", early = "MAP_PING" },
    frost = "x", explosive = { ended = 7 } } } })
eq(ns.db.sounds.freezing.warn .. " " .. ns.db.sounds.freezing.ended .. " " .. ns.db.sounds.freezing.early,
    "ALARM_CLOCK_WARNING_1 none MAP_PING",
    "a trap's sound kept, by the game's name for it (up to 0.5, a key of the addon's own), an unknown one none")
eq(ns.db.sounds.frost.warn .. " " .. ns.db.sounds.explosive.ended .. " " .. ns.db.sounds.immolation.warn,
    "none none none", "bad or missing traps get none")
eq(ns.db.sounds.freezing.sprung .. " " .. ns.db.sounds.flare.warn .. " " .. ns.db.sounds.flare.expired,
    "none none none", "settings from before a moment had sounds leave it silent")
-- Up to 0.4.0 a Flare's light going out was its "ended".
ns = NewSession({ saved = { version = 3, sounds = { flare = { warn = "toast", ended = "whisper" } } } })
eq(ns.db.sounds.flare.warn .. " " .. ns.db.sounds.flare.expired, "UI_BNET_TOAST TELL_MESSAGE",
    "a Flare's sounds are kept, its end as its light going out")
eq(ns.db.sounds.flare.ended, nil, "under that name only")
-- Saved chats: a known one is kept, an unknown one is none.
ns = NewSession({ saved = { version = 3, chats = { freezing = { placed = "party", warn = "shout" },
    flare = { sprung = "raid", expired = "instance" }, frost = 3 } } })
eq(ns.db.chats.freezing.placed .. " " .. ns.db.chats.freezing.warn, "party none",
    "a known chat is kept, an unknown one is none")
eq(ns.db.chats.flare.expired, "instance", "of Flare too")
eq(ns.db.chats.flare.sprung, nil, "but not a moment Flare does not have")
eq(ns.db.chats.frost.placed, "none", "and a bad trap's chats are none")
-- Before 0.3.1 one sound played at every end: an early end keeps it.
ns = NewSession({ saved = { version = 3, sounds = { freezing = { ended = "UI_BNET_TOAST" }, immolation = { ended = "x" },
    frost = { ended = "TELL_MESSAGE", early = "UI_BNET_TOAST" } } } })
eq(ns.db.sounds.freezing.early, "UI_BNET_TOAST", "an early end keeps the sound chosen for the effect's end")
eq(ns.db.sounds.immolation.early, "none", "or none, when that one is unknown")
eq(ns.db.sounds.frost.early, nil, "an effect on the ground has no early end")
ns = NewSession({ saved = { version = 3, sounds = { freezing = { ended = "UI_BNET_TOAST", early = "TELL_MESSAGE" } } } })
eq(ns.db.sounds.freezing.early, "TELL_MESSAGE", "a chosen early sound is kept")
-- Up to version 2 one checkbox turned every warning's sound on or off.
ns = NewSession({ saved = { version = 2, warnSound = false } })
eq(ns.db.sounds.immolation.warn .. " " .. ns.db.sounds.frost.warn, "none none", "warnings without sound stay so")
eq(ns.db.sounds.freezing.ended, "none", "an effect's end, which version 2 did not have, is silent")
eq(ns.db.warnSound, nil, "the old setting is dropped")
ns = NewSession({ saved = { version = 2, warnSound = true } })
eq(ns.db.sounds.immolation.warn, "RAID_WARNING", "warnings with sound keep the raid warning")
eq(ns.db.sounds.flare.warn, "none", "but Flare, which came later, has none")
eq(ns.db.sounds.traps.warn, "RAID_WARNING", "and so does the row for every trap")
ns = NewSession({ saved = { version = 3, sameSounds = "yes", sameChats = true,
    sounds = { traps = { warn = "UI_BNET_TOAST", early = "bogus" } }, chats = { traps = { placed = "raid" } } } })
eq(tostring(ns.db.sameSounds) .. " " .. tostring(ns.db.sameChats), "false true", "every trap the same, saved")
eq(ns.db.sounds.traps.warn .. " " .. ns.db.sounds.traps.early, "UI_BNET_TOAST none", "the one row's sounds, saved")
eq(ns.db.chats.traps.placed .. " " .. ns.db.chats.traps.ended, "raid none", "and its chats")
ns = NewSession({ saved = { version = 3, sounds = { frost = { warn = "countdownEnd", expired = "trapReady" } } } })
eq(ns.db.sounds.frost.warn .. " " .. ns.db.sounds.frost.expired, "UI_COUNTDOWN_FINISHED UI_PET_BATTLES_TRAP_READY",
    "0.5's last sounds, saved")
eq(tostring(ns.db.sameSounds) .. " " .. tostring(ns.db.sameChats), "false true",
    "sounds saved before every trap could have the same stay each trap's own, and keep playing")
ns = NewSession({ saved = { version = 3, chats = { freezing = { placed = "party" } } } })
eq(tostring(ns.db.sameSounds) .. " " .. tostring(ns.db.sameChats), "true false", "and so do chats")
eq(ns.db.chats.freezing.placed, "party", "kept")
ns = NewSession({ saved = { version = 2, warnSound = false } })
eq(tostring(ns.db.sameSounds) .. " " .. tostring(ns.db.sameChats), "true true",
    "but with none saved, all the same")
ns = NewSession({ saved = { version = 3, sameSounds = true, sameChats = false,
    sounds = { traps = { warn = "UI_BNET_TOAST" }, freezing = { warn = "ALARM_CLOCK_WARNING_1" } },
    chats = { traps = { placed = "raid" }, freezing = { placed = "party" } } } })
eq(ns.db.sounds.freezing.warn .. " " .. ns.db.sounds.explosive.warn, "UI_BNET_TOAST UI_BNET_TOAST",
    "all the same saved: every trap's own sounds are the one row's")
eq(ns.db.chats.freezing.placed .. " " .. ns.db.chats.explosive.placed, "party none", "each its own chats saved: kept")
ns = NewSession({ saved = { version = 3, sameSounds = false, warnRepeat = true,
    repeats = { freezing = { warn = true, soon = "yes", ended = true }, flare = { warn = true, soon = true } } } })
eq(tostring(ns.db.repeats.freezing.warn) .. " " .. tostring(ns.db.repeats.freezing.soon) .. " "
    .. tostring(ns.db.repeats.freezing.ended) .. " " .. tostring(ns.db.repeats.flare.soon), "true false nil nil",
    "saved repeats: on only if saved on, and only the warnings'")
eq(ns.db.warnRepeat, nil, "a test build's one box for every warning is dropped")
ns = NewSession({ saved = { version = 3, sameSounds = true, repeats = { traps = { soon = true } } } })
eq(tostring(ns.db.repeats.immolation.soon) .. " " .. tostring(ns.db.repeats.frost.soon), "true true",
    "all the same saved: every trap's repeats are the one row's")
ns = NewSession({ saved = { iconSize = 0 / 0 } })
eq(ns.db.iconSize, 37, "NaN is replaced")
ns = NewSession({ saved = { position = "left", shape = "star", seconds = 3 } })
eq(ns.db.position .. " " .. ns.db.shape .. " " .. ns.db.seconds, "player round below", "bad choices are replaced")

-- Version 1's square icon, free on the screen, moves to the totem's look
-- and place, unless it was moved or resized by hand.
ns = NewSession({ saved = { version = 1, iconSize = 48, x = 0, y = -150 } })
eq(ns.db.iconSize, 37, "version 1's default size becomes a totem's")
eq(ns.db.position, "player", "and its default place the player frame")
eq(ns.db.shape, "round", "and it is round")
ns = NewSession({ saved = { version = 1, iconSize = 64, x = 200, y = 10 } })
eq(ns.db.iconSize, 64, "a size of one's own is kept")
eq(ns.db.position, "free", "a moved icon stays where it was")
eq(HunterTrapTimerFrame.points[1][4], 200, "at its place")
ns = NewSession({ saved = { version = 2, iconSize = 48 } })
eq(ns.db.iconSize, 48, "from version 2 on, 48 is the player's own size")
NoErrors("moving the settings on")

---------------------------------------------------------------------------
-- Session 2b: a /reload keeps the armed traps; a new login does not.
---------------------------------------------------------------------------
-- Puts traps down (spells, in turn, seconds apart), lets seconds pass, and
-- leaves the game (PLAYER_LOGOUT, as on a /reload or a logout); then comes
-- back after a pause.
local function LeaveAndCome(spells, seconds, reloading, pause)
    ns = NewSession()
    M.Fire("PLAYER_ENTERING_WORLD", true, false)
    if spells then
        for index, spellID in ipairs(spells) do
            if index > 1 then
                M.Advance(10)
            end
            M.Cast(spellID)
        end
    else
        Slash("test")
    end
    M.Advance(seconds)
    M.Fire("PLAYER_LOGOUT")
    local saved, clock = HunterTrapTimerDB, M.time
    ns = NewSession({ saved = saved, time = clock + (pause or 2) })
    M.Fire("PLAYER_ENTERING_WORLD", not reloading, reloading)
end

LeaveAndCome({ 1499 }, 20, true)
eq(Key("frost"), "freezing", "after a /reload the trap is armed again")
eq(IconText("frost"), 38, "with the time it has left")
eq(Icon("frost").sweep.duration, 60, "and its whole sweep")
eq(ns.db.armed, nil, "the saved trap is cleared once taken back")
ns.db.sounds.traps.warn = "RAID_WARNING"
M.Advance(28.125)
eq(#M.sounds, 1, "its warning still comes")
M.Advance(10)
check(NoTrap(), "and it runs out on time")
NoErrors("after a /reload")

-- A warning going on through a /reload keeps repeating.
LeaveAndCome({ 1499 }, 55, true)
ns.db.repeats.traps.warn, ns.db.sounds.traps.warn = true, "RAID_WARNING"
-- (The repeats go with the sounds' all the same, whatever the chats'.)
ns.db.sameChats = false
before = #M.sounds
M.Advance(1.125)
eq(#M.sounds, before + 1, "a warning going on through a /reload keeps repeating")
M.Advance(5)

LeaveAndCome({ 1499, 13795 }, 5, true)
eq(Key("frost"), "freezing", "a /reload keeps both traps: the frost one")
eq(Key("fire"), "immolation", "and the fire one")
eq(IconText("frost"), 43, "each with the time it has left")
eq(IconText("fire"), 53, "the fire one too")
eq(IconShift("frost"), 37, "in their places")

LeaveAndCome({ 1499 }, 50, true)
M.Advance(1)
check(Key("frost") ~= nil, "a trap with 8 seconds left is taken back")
eq(#M.sounds, 0, "a warning given before the /reload is not given again")
M.Advance(8)

LeaveAndCome({ 1499, 13795 }, 5, false)
check(NoTrap(), "after a login the traps are gone with the character")
eq(ns.db.armed, nil, "and the saved traps are cleared")

LeaveAndCome({ 1499, 13795 }, 45, true, 10)
eq(Key("frost"), nil, "a trap that ran out during the /reload is not taken back")
eq(Key("fire"), "immolation", "but one that did not is")
ns = NewSession()
M.Fire("PLAYER_ENTERING_WORLD", true, false)
M.Cast(1499)
Slash("clear")
M.Fire("PLAYER_LOGOUT")
eq(HunterTrapTimerDB.armed, nil, "a cleared trap is not saved for the /reload")
LeaveAndCome(nil, 5, true)
check(NoTrap(), "nor test traps")

-- Version 0.1 saved one trap, as it was.
ns = NewSession({ time = 5000, saved = { armed = { key = "freezing", rank = 1, spellID = 1499, start = 4990, duration = 60 } } })
M.Fire("PLAYER_ENTERING_WORLD", false, true)
eq(Key("frost"), "freezing", "the trap version 0.1 saved is taken back")
eq(IconText("frost"), 50, "with the time it has left")

-- Saved data that is not a trap is dropped.
ns = NewSession({ saved = { armed = { key = "net", spellID = 1499, start = M.time, duration = 60 } } })
M.Fire("PLAYER_ENTERING_WORLD", false, true)
check(NoTrap(), "an unknown trap is not taken back")
ns = NewSession({ saved = { armed = { key = "freezing", spellID = "x", start = M.time, duration = 60 } } })
M.Fire("PLAYER_ENTERING_WORLD", false, true)
check(NoTrap(), "nor one with a bad spell")
ns = NewSession({ saved = { armed = { "freezing", 7, { key = "fire" } } } })
M.Fire("PLAYER_ENTERING_WORLD", false, true)
check(NoTrap(), "nor a list of things that are not traps")
NoErrors("with bad saved traps")

---------------------------------------------------------------------------
-- Session 3: not a hunter.
---------------------------------------------------------------------------
ns = NewSession({ class = "MAGE", known = {} })
M.Cast(1499)
check(NoTrap(), "other classes never see a trap")
check(Has(ProbeText(), "Trap spells you know"), "the probe still answers")
Slash("test")
eq(IconText("fire"), 20, "the test traps still show")
eq(IconText("frost"), 15, "both of them")
NoErrors("for a mage")

---------------------------------------------------------------------------
-- Session 4: every client language.
---------------------------------------------------------------------------
-- KEYS: the texts the code looks up in its translations (from run.lua).
local isKey = {}
for _, key in ipairs(KEYS) do
    isKey[key] = true
end
local function Specs(text)
    local out = {}
    for spec in text:gmatch("%%[-0-9.]*[sd%%]") do
        out[#out + 1] = spec
    end
    return table.concat(out, " ")
end
check(#KEYS >= 20, "the texts the code translates were found: " .. #KEYS)
for _, locale in ipairs({ "deDE", "esES", "esMX", "frFR", "itIT", "koKR", "ptBR", "ruRU", "zhCN", "zhTW" }) do
    ns = NewSession({ locale = locale })
    local L = ns.L
    -- Complete, no stale keys, same placeholders.
    local missing, badSpecs, stale = {}, {}, {}
    for _, key in ipairs(KEYS) do
        local text = rawget(L, key)
        if text == nil then
            missing[#missing + 1] = key
        elseif Specs(text) ~= Specs(key) then
            badSpecs[#badSpecs + 1] = key .. " => " .. text
        end
    end
    for key in pairs(L) do
        if not isKey[key] then
            stale[#stale + 1] = key
        end
    end
    eq(#missing, 0, locale .. ": every text translated" .. (missing[1] and (" (missing: " .. missing[1] .. ")") or ""))
    eq(#badSpecs, 0, locale .. ": placeholders kept" .. (badSpecs[1] and (" (" .. badSpecs[1] .. ")") or ""))
    eq(#stale, 0, locale .. ": no unused texts" .. (stale[1] and (" (" .. stale[1] .. ")") or ""))
    -- The options page, the icon and the commands work in this language.
    eq(Frames("CheckButton", "UICheckButtonTemplate")[1].Text.textValue, L["Lock the icon"], locale .. ": options page translated")
    eq(Frames("Slider")[2].Text.textValue, L["Seconds left"] .. ": |cffffffff" .. L["%d s"]:format(10) .. "|r",
        locale .. ": seconds in the client's language")
    local before = #M.printed
    Slash("help")
    Slash("unlock")
    eq(#M.printed, before + 6, locale .. ": help and unlock printed")
    eq(M.printed[#M.printed], "|cffabd473Hunter Trap Timer|r: " .. L["icon unlocked: drag it where you want it, then /htt lock."],
        locale .. ": unlock message translated")
    check(M.Visible(HunterTrapTimerFrame), locale .. ": the icon shows unlocked")
    NoErrors("in " .. locale)
end
-- The clients without a file of their own.
ns = NewSession({ locale = "enGB" })
eq(rawget(ns.L, "Icon"), nil, "enGB uses the English texts")
ns = NewSession({ locale = "ptPT" })
eq(ns.L["Icon"], "Ícone", "ptPT uses the Brazilian Portuguese texts")

---------------------------------------------------------------------------
-- The sound library (the user, 2026-12-07).
---------------------------------------------------------------------------
ns = NewSession()
-- The names and categories read from the game's sound names.
local namedSounds, badNames = 0, {}
for key, entry in pairs(ns.SOUND_NAMES) do
    namedSounds = namedSounds + 1
    if not (key:match("^[%u%d_]+$") and type(entry[1]) == "string" and entry[2] ~= "" and entry[3] ~= "") then
        badNames[#badNames + 1] = key
    end
end
eq(namedSounds, 857, "a name for each of build 70938's named sounds")
eq(#badNames, 0, "each with its category, and its name in English and in Spanish")
eq(ns.SoundName("UI_EPICLOOT_TOAST"), "Epic loot", "the first sounds keep their translated names")
eq(ns.SoundName("UI_BATTLEGROUND_COUNTDOWN_TIMER"), "Battleground countdown tick", "the others are in English")
eq(ns.SoundName("UI_BRAND_NEW_SOUND"), "Ui brand new sound", "one the addon does not know, in its own words")
eq(ns.SoundCategory("HOUSING_ROOM_ADDED") .. " " .. ns.SoundCategory("UI_BRAND_NEW_SOUND"), "housing other",
    "each with its category")
local spanish = NewSession({ locale = "esES" })
eq(spanish.SoundName("UI_BATTLEGROUND_COUNTDOWN_TIMER"), "Tic de la cuenta atrás del campo de batalla",
    "in Spanish for Spanish clients")
eq(spanish.SoundName("UI_EPICLOOT_TOAST"), "Botín épico", "the first ones as translated")
local spanishPage = M.subcategories[2].frame
spanishPage.lists[1].search:SetText("botin")
spanishPage.lists[1].search.scripts.OnTextChanged(spanishPage.lists[1].search)
local found = {}
for i = 1, spanishPage.lists[1].scrollBox.count do
    found[i] = spanishPage.lists[1].scrollBox.rows[i].key
end
eq(table.concat(found, " "), "UI_EPICLOOT_TOAST UI_LEGENDARY_LOOT_TOAST", "searched without its accents")
ns = NewSession()
eq(table.concat(ns.db.library, " "), table.concat(ns.DEFAULT_LIBRARY, " "), "the library begins with 0.5's sounds")
eq(#ns.AllSounds(), 29, "the game's named sounds, each once: not one sharing another's sound, nor one marked missing")
-- The page, after the sounds'.
eq(M.subcategories[2].name, "Sound library", "a page for the sound library, after the sounds'")
local libraryPage = M.subcategories[2].frame
local mine, own, game = libraryPage.lists[1], libraryPage.lists[2], libraryPage.lists[3]
local function Listed(list)
    local keys = {}
    for i = 1, list.scrollBox.count do
        keys[i] = list.scrollBox.rows[i].key
    end
    return table.concat(keys, " ")
end
local function RowOf(list, key)
    for i = 1, list.scrollBox.count do
        if list.scrollBox.rows[i].key == key then
            return list.scrollBox.rows[i]
        end
    end
end
eq(mine.scrollBox.count, 23, "your library: its sounds")
eq(mine.scrollBox.rows[1].Name.textValue, "Alarm clock 1  |cff808080(ALARM_CLOCK_WARNING_1)|r",
    "by name, each with its SOUNDKIT name after it, in grey")
eq(mine.scrollBox.rows[1].Action.textValue .. " " .. mine.scrollBox.rows[1].Rename.textValue, "Remove Rename",
    "to rename or remove")
eq(Listed(game), "UI_BATTLEGROUND_COUNTDOWN_FINISHED UI_BATTLEGROUND_COUNTDOWN_TIMER AMB_GLUESCREEN_HUMAN"
    .. " HOUSING_ROOM_ADDED UI_TRANSMOG_APPLY UI_BRAND_NEW_SOUND", "the game's sounds not in it, by name")
eq(game.scrollBox.rows[1].Action.textValue, "Add", "to add")
local row = RowOf(game, "UI_TRANSMOG_APPLY")
row.scripts.OnEnter(row)
eq(GameTooltip.lines[1] .. " / " .. GameTooltip.lines[2], "Transmogrification applied / UI_TRANSMOG_APPLY",
    "a row's tooltip shows its whole name")
check(row.Lit.shown and row.Lit.atlas == "auctionhouse-ui-row-highlight",
    "and the row lights up, as the auction house's rows (the user, 2026-12-07)")
row.scripts.OnLeave(row)
check(not row.Lit.shown, "unlit as the mouse leaves it")
for _, button in ipairs({ row.Play, row.Rename, row.Action }) do
    button.scripts.OnEnter(button)
    check(row.Lit.shown, "lit while the mouse is over one of its buttons: " .. tostring(button.textValue or "play"))
    button.scripts.OnLeave(button)
    check(not row.Lit.shown, "and unlit as it leaves it")
end
-- Heard as it is: one the client will not play plays nothing in its place.
before = #M.sounds
M.silentSounds[SOUNDKIT.UI_TRANSMOG_APPLY] = true
row.Play:Click()
eq(#M.sounds, before, "a sound the client will not play is heard as silence, not the raid warning")
M.silentSounds[SOUNDKIT.UI_TRANSMOG_APPLY] = nil
RowOf(game, "UI_BATTLEGROUND_COUNTDOWN_TIMER").Play:Click()
eq(M.sounds[#M.sounds], SOUNDKIT.UI_BATTLEGROUND_COUNTDOWN_TIMER, "the play button plays it")
-- Added, removed.
RowOf(game, "UI_BATTLEGROUND_COUNTDOWN_TIMER").Action:Click()
check(ns.InLibrary("UI_BATTLEGROUND_COUNTDOWN_TIMER"), "added to the library")
check(RowOf(mine, "UI_BATTLEGROUND_COUNTDOWN_TIMER") ~= nil and RowOf(game, "UI_BATTLEGROUND_COUNTDOWN_TIMER") == nil,
    "it moves to your library")
local choices = {}
for _, f in ipairs(Frames("DropdownButton", "WowStyle1DropdownTemplate")) do
    if f.parent and f.parent.parent == M.subcategories[1].frame then
        for _, entry in ipairs(f.menu) do
            choices[entry.text] = true
        end
        break
    end
end
check(choices["Battleground countdown tick"], "and the Sounds page offers it")
RowOf(mine, "UI_BATTLEGROUND_COUNTDOWN_TIMER").Action:Click()
check(not ns.InLibrary("UI_BATTLEGROUND_COUNTDOWN_TIMER") and RowOf(game, "UI_BATTLEGROUND_COUNTDOWN_TIMER") ~= nil,
    "a sound no moment has is removed at once")
-- One chosen for a moment: warned first, then those moments have none.
ns.db.sounds.freezing.warn, ns.db.sounds.flare.expired = "MAP_PING", "MAP_PING"
ns.Options.Refresh()
RowOf(mine, "MAP_PING").Action:Click()
local dialog = libraryPage.confirm
check(dialog ~= nil and dialog.shown, "removing a sound chosen for a moment asks first")
eq(dialog.Text.textValue, "This sound is chosen on the Sounds page: removing it leaves those moments with no sound.",
    "warning that those moments are left with none")
dialog.Cancel:Click()
check(ns.InLibrary("MAP_PING") and ns.db.sounds.freezing.warn == "MAP_PING", "Cancel keeps it")
RowOf(mine, "MAP_PING").Action:Click()
dialog.Accept:Click()
check(not ns.InLibrary("MAP_PING"), "Accept removes it")
eq(ns.db.sounds.freezing.warn .. " " .. ns.db.sounds.flare.expired, "none none", "and its moments have none")
RowOf(game, "MAP_PING").Action:Click()
-- A name of your own, for any sound.
RowOf(game, "HOUSING_ROOM_ADDED").Rename:Click()
local rename = libraryPage.rename
check(rename.shown, "Rename asks a name")
eq(rename.Text.textValue .. " / " .. rename.Edit.textValue, "Name for HOUSING_ROOM_ADDED / Room added",
    "its own to begin with")
eq(rename.Accept.textValue .. " " .. rename.Default.textValue .. " " .. rename.Cancel.textValue,
    "Accept Default name Cancel", "with Accept, Default name and Cancel")
rename.Edit:SetText("  Cozy room ")
rename.Edit.scripts.OnEnterPressed(rename.Edit)
check(not rename.shown, "Enter accepts it")
eq(ns.db.soundNames.HOUSING_ROOM_ADDED, "Cozy room", "a sound not in the library gets it")
eq(RowOf(game, "HOUSING_ROOM_ADDED").Name.textValue, "Cozy room  |cff808080(HOUSING_ROOM_ADDED)|r", "shown")
RowOf(mine, "RAID_WARNING").Rename:Click()
rename.Edit:SetText("Big alarm")
rename.Accept:Click()
eq(ns.SoundName("RAID_WARNING"), "Big alarm", "so does one in the library")
local renamed = false
for _, f in ipairs(Frames("DropdownButton", "WowStyle1DropdownTemplate")) do
    for _, entry in ipairs(f.parent and f.parent.parent == M.subcategories[1].frame and f.menu or {}) do
        renamed = renamed or entry.text == "Big alarm"
    end
end
check(renamed, "named so on the Sounds page")
RowOf(mine, "RAID_WARNING").Rename:Click()
rename.Default:Click()
eq(ns.SoundName("RAID_WARNING") .. " " .. tostring(ns.db.soundNames.RAID_WARNING), "Raid warning nil",
    "Default name gives it back its own")
RowOf(game, "HOUSING_ROOM_ADDED").Rename:Click()
rename.Edit:SetText("   ")
rename.Accept:Click()
eq(ns.db.soundNames.HOUSING_ROOM_ADDED, nil, "and so does a blank one")
RowOf(game, "HOUSING_ROOM_ADDED").Rename:Click()
rename.Edit.scripts.OnEscapePressed(rename.Edit)
check(not rename.shown, "Esc cancels")
RowOf(game, "HOUSING_ROOM_ADDED").Rename:Click()
libraryPage.scripts.OnHide(libraryPage)
check(not rename.shown, "leaving the page closes it unanswered")
-- Search and filter.
local function Search(list, text)
    list.search:SetText(text)
    list.search.scripts.OnTextChanged(list.search)
end
Search(mine, "ping")
eq(Listed(mine), "MAP_PING", "searched by name")
Search(mine, "raid_boss")
eq(Listed(mine), "RAID_BOSS_EMOTE_WARNING UI_RAID_BOSS_WHISPER_WARNING UI_RAID_BOSS_DEFEATED",
    "or by SOUNDKIT name")
Search(mine, "")
eq(mine.scrollBox.count, 23, "all of them again")
local categories = {}
for _, entry in ipairs(game.filter.menu) do
    categories[#categories + 1] = entry.text
end
eq(table.concat(categories, ", "), "All categories, Appearance and collections, Housing, Login screen, Other, PvP",
    "a filter by the categories of the sounds listed")
M.Pick(game.filter, "Housing")
eq(Listed(game), "HOUSING_ROOM_ADDED", "filtered")
check(not libraryPage.lists[3].empty.shown, "a list with sounds says nothing")
Search(game, "zzz")
eq(game.scrollBox.count, 0, "searched within the filter")
check(game.empty.shown, "an empty list says so")
Search(game, "")
M.Pick(game.filter, "All categories")
eq(game.scrollBox.count, 6, "all of them again")
-- The user's own sound files (the user, 2026-12-07), between the two:
-- none yet, the list tells how to add some.
local FOLDER = "Interface\\AddOns\\HunterTrapTimer_Sounds\\"
eq(own.scrollBox.count, 0, "no files of your own yet")
check(own.help.shown and not own.empty.shown, "the list of your own tells how to add some")
eq(own.help.textValue, "Put your own sounds here: .ogg or .mp3 files named 1 to 20 (1.ogg, 2.mp3…) in the folder"
    .. " World of Warcraft\\_forever_\\Interface\\AddOns\\HunterTrapTimer_Sounds, then reload the interface (/reload):"
    .. " the game finds them only on logging in or reloading. To remove one, delete its file and restart the game: a"
    .. " /reload is not enough, as the game keeps the files it found until then. Sounds under two seconds suit warnings"
    .. " best (under one second if you will repeat them for the countdowns).",
    "where, how named, in what format, how to remove them (the user, 2026-12-07)")
eq(tostring(own.search) .. " " .. tostring(own.filter), "nil nil", "no search box nor filter for a few")
-- Files there: found as the page shows, each tried and stopped at once.
M.files[FOLDER .. "1.ogg"], M.files[FOLDER .. "1.mp3"], M.files[FOLDER .. "20.mp3"] = true, true, true
M.files[FOLDER .. "21.ogg"], M.files[FOLDER .. "2.wav"] = true, true
local stoppedBefore = #M.stopped
libraryPage:OnRefresh()
eq(Listed(own), "file:1.mp3 file:1.ogg file:20.mp3", "found: 1 to 20, .ogg or .mp3")
eq(#M.stopped - stoppedBefore, 3, "each stopped at once, heard not at all")
check(not own.help.shown and not own.empty.shown, "the list shows them")
eq(own.scrollBox.rows[1].Name.textValue, "Own sound 1  |cff808080(1.mp3)|r", "named by number, its file after it")
own.scrollBox.rows[2].Play:Click()
eq(M.filesPlayed[#M.filesPlayed], FOLDER .. "1.ogg", "heard")
RowOf(own, "file:20.mp3").Action:Click()
check(ns.InLibrary("file:20.mp3") and RowOf(mine, "file:20.mp3") ~= nil and RowOf(own, "file:20.mp3") == nil,
    "added to the library, it leaves this list")
local libraryCategories = {}
for _, entry in ipairs(mine.filter.menu) do
    libraryCategories[entry.text] = true
end
check(libraryCategories["Your own sounds"], "a category of their own in the library")
ns.PlaySound("file:20.mp3")
eq(M.filesPlayed[#M.filesPlayed], FOLDER .. "20.mp3", "a moment plays it")
ns.PlaySound("file:5.ogg")
eq(M.sounds[#M.sounds], SOUNDKIT.RAID_WARNING, "one not there gives the raid warning")
RowOf(mine, "file:20.mp3").Action:Click()
check(not ns.InLibrary("file:20.mp3") and RowOf(own, "file:20.mp3") ~= nil, "taken out, it comes back to this list")
RowOf(own, "file:1.ogg").Action:Click()
RowOf(own, "file:1.mp3").Action:Click()
RowOf(own, "file:20.mp3").Action:Click()
check(not own.help.shown and own.empty.shown, "all in the library: No sounds, not how to add some")
for _, key in ipairs({ "file:1.ogg", "file:1.mp3", "file:20.mp3" }) do
    ns.RemoveFromLibrary(key)
end
ns.Options.Refresh()
-- Saved: the library and the names.
ns = NewSession({ saved = { version = 3, library = { "file:3.ogg", "file:99.ogg", "file:3.wav", "file:x.mp3" },
    soundNames = { ["file:3.ogg"] = "Mine" } } })
eq(table.concat(ns.db.library, " ") .. " " .. ns.SoundName("file:3.ogg"), "file:3.ogg Mine",
    "your own files saved, 1 to 20, .ogg or .mp3, with their names")
ns = NewSession({ saved = { version = 3, library = { "MAP_PING", "bogus", "MAP_PING", "alarm1", 7 },
    sounds = { frost = { warn = "UI_TRANSMOG_APPLY" } },
    soundNames = { MAP_PING = "  Ping!  ", bogus = "x", READY_CHECK = "   ", RAID_WARNING = 5 } } })
eq(table.concat(ns.db.library, " "), "MAP_PING ALARM_CLOCK_WARNING_1 UI_TRANSMOG_APPLY",
    "the saved library: the game's sounds once each, old keys turned into them, a sound chosen added")
local savedNames = {}
for key, name in pairs(ns.db.soundNames) do
    savedNames[#savedNames + 1] = key .. "=" .. name
end
eq(table.concat(savedNames, " "), "MAP_PING=Ping!", "the names of your own: of the game's sounds, trimmed, not blank")
Slash("reset")
eq(table.concat(ns.db.library, " ") .. " " .. tostring(next(ns.db.soundNames)),
    table.concat(ns.DEFAULT_LIBRARY, " ") .. " nil", "/htt reset gives back the first library, and no names")
-- Your own files gone (the user, 2026-12-07): those in the library the game
-- did not find are told on logging in, with Remove and Cancel; those kept
-- are marked in red in the library.
local function MissingSaved()
    return { version = 3, sameSounds = false, library = { "MAP_PING", "file:1.ogg", "file:2.mp3", "file:3.ogg" },
        soundNames = { ["file:2.mp3"] = "Bell" },
        sounds = { flare = { warn = "file:1.ogg", expired = "MAP_PING" },
            frost = { warn = "file:2.mp3", expired = "file:3.ogg" } } }
end
ns = NewSession({ saved = MissingSaved(), files = { "3.ogg" } })
local missing = ns.Options.missing
check(missing ~= nil and missing.shown, "told on logging in")
eq(missing.Text.textValue, "These sounds of your own were not found: Own sound 1 (1.ogg), Bell (2.mp3). Remove them"
    .. " from your library, and from the traps and the Flare that play them?", "which ones, by name and file")
eq(missing.Remove.textValue .. ", " .. missing.Quiet.textValue .. ", " .. missing.Cancel.textValue,
    "Remove, Don't show this again, Cancel",
    "to remove them or not (Cancel, not Accept, as it asks), or hear no more of them (the user, 2026-12-07)")
eq(missing.h, missing.Text:GetStringHeight() + 110, "as tall as its text needs")
local missingList = M.subcategories[2].frame.lists[1]
eq(RowOf(missingList, "file:1.ogg").Name.textValue, "Own sound 1  |cff808080(1.ogg)|r  |cffff4040not found|r",
    "one not found marked in red, after its file")
eq(RowOf(missingList, "file:3.ogg").Name.textValue, "Own sound 3  |cff808080(3.ogg)|r", "one found is not")
missing.Cancel:Click()
check(not missing.shown, "Cancel closes it")
check(ns.InLibrary("file:1.ogg") and ns.InLibrary("file:2.mp3") and ns.db.sounds.flare.warn == "file:1.ogg",
    "and keeps them, where they were chosen too")
eq(RowOf(missingList, "file:2.mp3").Name.textValue, "Bell  |cff808080(2.mp3)|r  |cffff4040not found|r",
    "still marked")
ns = NewSession({ saved = ns.db, files = { "3.ogg" } })
missing = ns.Options.missing
check(missing ~= nil and missing.shown, "told again on the next login, while still missing")
missing.Remove:Click()
check(not missing.shown, "Remove closes it")
eq(table.concat(ns.db.library, " "), "MAP_PING file:3.ogg", "and takes them out of the library")
eq(table.concat({ ns.db.sounds.flare.warn, ns.db.sounds.frost.warn, ns.db.sounds.frost.expired,
    ns.db.sounds.flare.expired }, " "), "none none file:3.ogg MAP_PING",
    "and off the moments that played them, the others kept")
check(RowOf(M.subcategories[2].frame.lists[1], "file:1.ogg") == nil, "the list shows it gone")
ns = NewSession({ saved = ns.db, files = { "3.ogg" } })
check(ns.Options.missing == nil, "then nothing to tell")
ns = NewSession({ saved = MissingSaved(), files = { "1.ogg", "2.mp3", "3.ogg" } })
check(ns.Options.missing == nil, "nothing told with every one found")
ns = NewSession({ saved = MissingSaved(), cvars = { Sound_EnableAllSound = "0" } })
check(ns.Options.missing == nil, "nor with the game's sound off, when files may play nothing")
eq(RowOf(M.subcategories[2].frame.lists[1], "file:1.ogg").Name.textValue, "Own sound 1  |cff808080(1.ogg)|r",
    "nor marked then")
ns = NewSession({ saved = MissingSaved(), class = "MAGE" })
check(ns.Options.missing == nil, "nor told on a character not a hunter")
-- Don't show this again (the user, 2026-12-07): those are told no more, and
-- stay marked; one missing later is told, alone.
local MISSING_TEXT = "These sounds of your own were not found: %s. Remove them from your library, and from the"
    .. " traps and the Flare that play them?"
ns = NewSession({ saved = MissingSaved(), files = { "3.ogg" } })
ns.Options.missing.Quiet:Click()
check(not ns.Options.missing.shown, "Don't show this again closes it")
check(ns.InLibrary("file:1.ogg") and ns.InLibrary("file:2.mp3") and ns.db.sounds.flare.warn == "file:1.ogg",
    "and keeps them, where they were chosen too")
ns = NewSession({ saved = ns.db, files = { "3.ogg" } })
check(ns.Options.missing == nil, "not told again")
eq(RowOf(M.subcategories[2].frame.lists[1], "file:1.ogg").Name.textValue,
    "Own sound 1  |cff808080(1.ogg)|r  |cffff4040not found|r", "still marked in red")
ns = NewSession({ saved = ns.db, cvars = { Sound_EnableAllSound = "0" } })
ns = NewSession({ saved = ns.db })
eq(ns.Options.missing.Text.textValue, MISSING_TEXT:format("Own sound 3 (3.ogg)"),
    "one missing later told alone; the others not, a login with the game's sound off between")
ns.Options.missing.Remove:Click()
eq(table.concat(ns.db.library, " "), "MAP_PING file:1.ogg file:2.mp3", "Remove takes out only those told")
ns = NewSession({ saved = ns.db, files = { "1.ogg" } })
check(ns.Options.missing == nil and not ns.db.quietMissing["file:1.ogg"] and ns.db.quietMissing["file:2.mp3"],
    "one found again is no longer kept quiet")
ns = NewSession({ saved = ns.db })
eq(ns.Options.missing.Text.textValue, MISSING_TEXT:format("Own sound 1 (1.ogg)"), "so told should it go missing again")
ns.Options.missing.Remove:Click()
ns = NewSession({ saved = ns.db })
check(ns.Options.missing == nil and ns.db.quietMissing["file:2.mp3"] == true, "the one still quiet stays so")
local quietSaved = { quietMissing = { ["file:1.ogg"] = true, ["file:2.mp3"] = "yes", ["file:x.ogg"] = true,
    MAP_PING = true } }
ns.Sanitize(quietSaved)
eq(next(quietSaved.quietMissing) .. " " .. tostring(next(quietSaved.quietMissing, "file:1.ogg")), "file:1.ogg nil",
    "saved, the files of your own kept quiet")
Slash("reset")
eq(next(ns.db.quietMissing), nil, "/htt reset forgets them")
NoErrors("with the sound library")

---------------------------------------------------------------------------
-- Release files.
---------------------------------------------------------------------------
-- The changelog's newest entry is the version in the TOC.
local tocVersion = SOURCES["HunterTrapTimer.toc"]:match("## Version: ([%d%.]+)")
check(tocVersion ~= nil, "the TOC has a version")
eq(SOURCES["CHANGELOG.md"]:match("\n## ([%d%.]+)"), tocVersion, "the changelog's newest entry matches the TOC version")
-- The packager names the folder after package-as; the game needs it to match the TOC.
eq(SOURCES[".pkgmeta"]:match("package%-as: (%S+)"), "HunterTrapTimer", "packaged under the TOC's folder name")
check(SOURCES[".pkgmeta"]:find("\nignore:\n    %- Tests\n") ~= nil, "the tests are left out of the package")

eq(#leaks, 0, "no leaked globals: " .. table.concat(leaks, ", "))

print_real(("%d passed, %d failed"):format(passes, failures))
return failures
