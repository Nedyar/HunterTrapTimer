-- Hunter Trap Timer: shows how long the hunter's traps stay armed.
-- Core.lua holds the settings, the shared helpers, the startup and the slash
-- commands.
local ADDON_NAME, ns = ...
local L = ns.L

-- WoW Forever runs the Midnight addon API, where some results are "secret":
-- using one in a condition, or even comparing it with nil, raises an error.
-- Anything that might be secret goes through Plain() before it is looked at.
local issecretvalue = issecretvalue or function() return false end
ns.IsSecret = issecretvalue

function ns.Plain(value)
    if issecretvalue(value) then
        return nil
    end
    return value
end

function ns.Print(message, ...)
    if select("#", ...) > 0 then
        message = message:format(...)
    end
    print("|cffabd473Hunter Trap Timer|r: " .. message)
end

-- What the addon notices, for the /htt probe log. Probe.lua replaces it while
-- recording; otherwise it does nothing.
function ns.Log() end

-- RegisterEvent raises for an event this client does not have, which would
-- abort the rest of the file, so every registration is wrapped.
function ns.RegisterEvents(frame, ...)
    for i = 1, select("#", ...) do
        pcall(frame.RegisterEvent, frame, (select(i, ...)))
    end
end

function ns.RegisterUnitEvents(frame, units, ...)
    for i = 1, select("#", ...) do
        pcall(frame.RegisterUnitEvent, frame, (select(i, ...)), unpack(units))
    end
end

-- Settings -----------------------------------------------------------------

-- By default the icon looks and sits like a shaman's totem (see Display.lua).
ns.DEFAULTS = {
    version = 3,
    position = "player", -- "player": under the player frame, where totems show; "free": at x, y
    x = 0,               -- when free, where the icon's center is, from the center of the screen
    y = -150,
    locked = true,       -- unlocked, the icon shows and can be dragged (which frees it)
    shape = "round",     -- "round", like a totem, or "square"
    seconds = "below",   -- the seconds left "below" the icon, like a totem's, or on its "center"
    iconSize = 37,       -- a totem button's size
    warnSeconds = 10,    -- the warning starts with this many seconds left (0: no warning)
    warnFlash = true,    -- the icon flashes during the warning
    showEffects = true,  -- a trap that sprang shows its effect while it lasts: the freeze, the burn, the fire, the ice
    sameSounds = true,   -- every trap takes the sounds of the "traps" row, not its own (Flare keeps its own)
    sameChats = true,    -- and so with the chats
    -- sounds and chats: each row's sound and chat for each of its moments
    -- (ns.ROW_MOMENTS), set apart as tables; repeats: whether each row's
    -- warnings' sounds (ns.REPEAT_MOMENTS) repeat every second
}

-- The moments whose sounds can repeat every second while they last: the
-- warnings (the user, 2026-12-07: only those; a box beside each, each row
-- its own).
ns.REPEAT_MOMENTS = { warn = true, soon = true }

-- The moments of a trap, or of Flare, in the order the options show them
-- (the user, 2026-12-07): the trap put down or Flare cast (placed, told in
-- a chat only), the warning before the trap down or Flare's light runs out
-- (warn), that running out (expired), and, of a trap, its springing
-- (sprung), its effect ending early as the enemy breaks free or dies
-- (early, Freezing and Immolation Trap only), the warning before its effect
-- runs out (soon), and that end (ended). The warnings come as many seconds
-- before as warnSeconds says.
ns.MOMENTS = { "placed", "warn", "expired", "sprung", "early", "soon", "ended" }
local TRAP_MOMENTS = { placed = true, warn = true, expired = true, sprung = true, soon = true, ended = true }
local ON_ENEMY_MOMENTS = { placed = true, warn = true, expired = true, sprung = true, early = true, soon = true,
    ended = true }
-- The rows of the options, by the keys of Traps.LIST and Traps.FLARE: the
-- traps by school, then Flare; and the moments each has.
ns.ROWS = { "immolation", "explosive", "freezing", "frost", "flare" }
ns.ROW_MOMENTS = {
    immolation = ON_ENEMY_MOMENTS,
    explosive = TRAP_MOMENTS,
    freezing = ON_ENEMY_MOMENTS,
    frost = TRAP_MOMENTS,
    flare = { placed = true, warn = true, expired = true },
    -- With every trap the same, one row for them all, with every moment a
    -- trap has; Flare always apart (the user, 2026-12-07).
    traps = ON_ENEMY_MOMENTS,
}
ns.SAME_ROWS = { "traps", "flare" }
local TRAP_ROWS = { "immolation", "explosive", "freezing", "frost" }
local SAVED_ROWS = { "immolation", "explosive", "freezing", "frost", "flare", "traps" }

-- The row whose sounds, repeats or chats (store: "sounds", "repeats" or
-- "chats") a trap, or Flare (by its key), takes: with every trap the same,
-- the traps' row. The repeats go with the sounds.
function ns.RowFor(store, key)
    local same = ns.db[store == "chats" and "sameChats" or "sameSounds"]
    return same and key ~= "flare" and "traps" or key
end

-- Gives every trap the traps' row's sound, repeat or chat (rows: db.sounds,
-- db.repeats or db.chats) for each of its moments.
local function CopyTraps(rows)
    for moment, key in pairs(rows.traps) do
        for _, trap in ipairs(TRAP_ROWS) do
            if rows[trap][moment] ~= nil then
                rows[trap][moment] = key
            end
        end
    end
end

-- Sets one moment of a row's sounds, repeats or chats (store: "sounds",
-- "repeats" or "chats"). The traps' row sets every
-- trap's too, so each trap's keeps in step with all the same (the user,
-- 2026-12-07).
function ns.SetMoment(store, row, moment, key)
    ns.db[store][row][moment] = key
    if row == "traps" then
        CopyTraps(ns.db[store])
    end
end

-- Whether any trap's own differs from the traps' row's in rows.
local function Differs(rows)
    for _, trap in ipairs(TRAP_ROWS) do
        for moment, key in pairs(rows[trap]) do
            if key ~= rows.traps[moment] then
                return true
            end
        end
    end
    return false
end

-- Whether any trap's own sound (or its repeat) or chat (store: "sounds" or
-- "chats") differs from the traps' row's: what giving every trap the same
-- would lose.
function ns.EachDiffers(store)
    return Differs(ns.db[store]) or store == "sounds" and Differs(ns.db.repeats)
end

-- Gives every trap the traps' row's sounds and their repeats, or chats.
function ns.MakeAllSame(store)
    CopyTraps(ns.db[store])
    if store == "sounds" then
        CopyTraps(ns.db.repeats)
    end
end

-- The whole seconds an icon shows for left (seconds) of entry, a trap down
-- or an effect: a trap's rounded up, as Blizzard's totems' (TotemFrame.lua);
-- an effect's down, as the game's aura tooltips, which the user compares
-- them with (screenshots, 2026-11-17: rounded up, the freeze read one second
-- more than the enemy's aura). The warnings go by them too (the user,
-- 2026-12-07: the first sound on the 5 shown, with the warning at 5).
function ns.ShownSeconds(entry, left)
    return entry.kind and math.floor(left) or math.ceil(left)
end

-- Whether a moment can play a sound: all but the trap put down.
function ns.HasSound(moment)
    return moment ~= "placed"
end

-- The chats a moment can be told in, in the order the options list them:
-- none, or one (the user, 2026-12-07: one at most).
ns.CHATS = {
    { key = "none" },
    { key = "say", type = "SAY" },
    { key = "party", type = "PARTY" },
    { key = "raid", type = "RAID" },
    { key = "instance", type = "INSTANCE_CHAT" },
}
local chatByKey = {}
for _, chat in ipairs(ns.CHATS) do
    chatByKey[chat.key] = chat
end
ns.chatByKey = chatByKey

-- The sounds a trap can play, in the order the options list them: none, or
-- one of the game's own (SOUNDKIT names, all in build 70938's
-- SoundKitConstants.lua).
ns.SOUNDS = {
    { key = "none" },
    { key = "raidWarning", kit = "RAID_WARNING" },
    { key = "bossEmote", kit = "RAID_BOSS_EMOTE_WARNING" },
    { key = "bossWhisper", kit = "UI_RAID_BOSS_WHISPER_WARNING" },
    { key = "readyCheck", kit = "READY_CHECK" },
    { key = "alarm1", kit = "ALARM_CLOCK_WARNING_1" },
    { key = "alarm2", kit = "ALARM_CLOCK_WARNING_2" },
    { key = "alarm3", kit = "ALARM_CLOCK_WARNING_3" },
    { key = "whisper", kit = "TELL_MESSAGE" },
    { key = "toast", kit = "UI_BNET_TOAST" },
    -- Added for the user to hear in game (2026-12-07); one the client does
    -- not have gives the raid warning (ns.PlaySound).
    { key = "trapReady", kit = "UI_PET_BATTLES_TRAP_READY" },
    { key = "mapPing", kit = "MAP_PING" },
    { key = "questComplete", kit = "IG_QUEST_LIST_COMPLETE" },
    { key = "autoQuest", kit = "UI_AUTO_QUEST_COMPLETE" },
    { key = "worldQuest", kit = "UI_WORLDQUEST_COMPLETE" },
    { key = "pvpWarning", kit = "IG_PVP_UPDATE" },
    { key = "pvpQueue", kit = "PVP_THROUGH_QUEUE" },
    { key = "roleCheck", kit = "LFG_ROLE_CHECK" },
    { key = "countdown", kit = "UI_COUNTDOWN_TIMER" },
    { key = "countdownEnd", kit = "UI_COUNTDOWN_FINISHED" },
    { key = "gmChat", kit = "GM_CHAT_WARNING" },
    { key = "epicLoot", kit = "UI_EPICLOOT_TOAST" },
    { key = "legendaryLoot", kit = "UI_LEGENDARY_LOOT_TOAST" },
    { key = "bossDefeated", kit = "UI_RAID_BOSS_DEFEATED" },
}
local soundByKey = {}
for _, sound in ipairs(ns.SOUNDS) do
    soundByKey[sound.key] = sound
end

-- Plays one of ns.SOUNDS. One the client will not play gives the raid
-- warning instead.
function ns.PlaySound(key)
    local sound = soundByKey[key]
    if not (sound and sound.kit) then
        return
    end
    local kit = SOUNDKIT[sound.kit]
    if not (kit and PlaySound(kit, "Master")) and sound.kit ~= "RAID_WARNING" then
        PlaySound(SOUNDKIT.RAID_WARNING, "Master")
    end
end

-- Minimum, maximum and step of the numeric settings.
ns.LIMITS = {
    iconSize = { 20, 96, 1 },
    warnSeconds = { 0, 30, 1 },
}

-- The values the other settings can take.
local CHOICES = {
    position = { player = true, free = true },
    shape = { round = true, square = true },
    seconds = { below = true, center = true },
}

-- Version 1 had a square icon of 48 pixels, free on the screen.
local V1_ICON_SIZE = 48

-- How far from the center of the screen the icon may be saved.
local MAX_OFFSET = 4000

local function Clamp(value, low, high)
    return math.min(math.max(value, low), high)
end

-- Rounds value to the nearest step inside [low, high].
function ns.Snap(value, low, high, step)
    value = low + math.floor((value - low) / step + 0.5) * step
    return Clamp(math.floor(value * 100 + 0.5) / 100, low, high)
end

local function IsNumber(value)
    -- NaN is the one number not equal to itself.
    return type(value) == "number" and value == value
end

-- One row's saved table, or an empty one.
local function SavedRow(saved, row)
    return type(saved) == "table" and type(saved[row]) == "table" and saved[row] or {}
end

-- Each row's sound for each of its moments, from saved ones; any missing or
-- unknown one is none, as every sound is by default (the user, 2026-12-07:
-- the sounds chosen before stay). version: of the saved settings;
-- warnSound: up to version 2, whether the warning had its sound.
local function SanitizeSounds(saved, version, warnSound)
    local sounds = {}
    for _, row in ipairs(SAVED_ROWS) do
        local one = SavedRow(saved, row)
        local function Saved(...)
            for i = 1, select("#", ...) do
                local key = select(i, ...)
                if soundByKey[key] then
                    return key
                end
            end
            return "none"
        end
        sounds[row] = {}
        for moment in pairs(ns.ROW_MOMENTS[row]) do
            if ns.HasSound(moment) then
                sounds[row][moment] = Saved(one[moment])
            end
        end
        if row == "flare" then
            -- Up to 0.4.0, its light going out was its "ended".
            sounds[row].expired = Saved(one.expired, one.ended)
        elseif sounds[row].early then
            -- Settings from before 0.3.1 had one sound for every end: an
            -- early one keeps it.
            sounds[row].early = Saved(one.early, one.ended)
        end
        -- Up to version 2 one checkbox turned the raid warning on or off (new
        -- settings, empty, have none); Flare came later.
        if version < 3 and row ~= "flare" then
            sounds[row].warn = warnSound and "raidWarning" or "none"
        end
    end
    return sounds
end

-- Each row's chat for each of its moments, from saved ones; any missing or
-- unknown one is none, as every chat is by default (the user, 2026-12-07).
local function SanitizeChats(saved)
    local chats = {}
    for _, row in ipairs(SAVED_ROWS) do
        local one = SavedRow(saved, row)
        chats[row] = {}
        for moment in pairs(ns.ROW_MOMENTS[row]) do
            chats[row][moment] = chatByKey[one[moment]] and one[moment] or "none"
        end
    end
    return chats
end

-- Whether each row's warnings' sounds repeat, from saved ones; off unless
-- saved on.
local function SanitizeRepeats(saved)
    local repeats = {}
    for _, row in ipairs(SAVED_ROWS) do
        local one = SavedRow(saved, row)
        repeats[row] = {}
        for moment in pairs(ns.REPEAT_MOMENTS) do
            if ns.ROW_MOMENTS[row][moment] then
                repeats[row][moment] = one[moment] == true
            end
        end
    end
    return repeats
end

-- Replaces missing or invalid values with the defaults. Runs on the saved
-- settings.
function ns.Sanitize(db)
    local version = IsNumber(db.version) and db.version or 1
    -- Sounds (or chats) saved before every trap could have the same were
    -- each trap's own: they stay so, and keep playing.
    if type(db.sameSounds) ~= "boolean" and type(db.sounds) == "table" then
        db.sameSounds = false
    end
    if type(db.sameChats) ~= "boolean" and type(db.chats) == "table" then
        db.sameChats = false
    end
    for key, default in pairs(ns.DEFAULTS) do
        local value, limits = db[key], ns.LIMITS[key]
        if limits then
            db[key] = IsNumber(value) and ns.Snap(value, limits[1], limits[2], limits[3]) or default
        elseif CHOICES[key] then
            if not CHOICES[key][value] then
                db[key] = default
            end
        elseif type(default) == "number" then
            db[key] = IsNumber(value) and Clamp(value, -MAX_OFFSET, MAX_OFFSET) or default
        elseif type(default) == "boolean" and type(value) ~= "boolean" then
            db[key] = default
        end
    end
    -- The effect's countdown, and its setting, are gone.
    db.showEffect = nil
    db.sounds = SanitizeSounds(db.sounds, version, db.warnSound)
    db.chats = SanitizeChats(db.chats)
    db.repeats = SanitizeRepeats(db.repeats)
    -- (warnRepeat: a test build's one box for every warning.)
    db.warnRepeat = nil
    -- With all the same, each trap's are the traps' row's.
    if db.sameSounds then
        CopyTraps(db.sounds)
        CopyTraps(db.repeats)
    end
    if db.sameChats then
        CopyTraps(db.chats)
    end
    -- (freezeSound: a test build's, before sounds were chosen per trap.)
    db.warnSound, db.freezeSound = nil, nil
    -- From version 1 the icon moves to the totem's look and place, unless it
    -- was given another size or moved by hand: then it keeps them.
    if version < 2 then
        if db.iconSize == V1_ICON_SIZE then
            db.iconSize = ns.DEFAULTS.iconSize
        end
        if db.x ~= ns.DEFAULTS.x or db.y ~= ns.DEFAULTS.y then
            db.position = "free"
        end
    end
    db.version = ns.DEFAULTS.version
end

-- Every settings change ends here.
function ns.SettingsChanged()
    ns.Display.ApplySettings()
end

function ns.ResetSettings()
    wipe(ns.db)
    for key, value in pairs(ns.DEFAULTS) do
        ns.db[key] = value
    end
    ns.db.sounds = SanitizeSounds(nil, ns.DEFAULTS.version)
    ns.db.chats = SanitizeChats()
    ns.db.repeats = SanitizeRepeats()
    ns.SettingsChanged()
    ns.Options.Refresh()
end

-- Startup ------------------------------------------------------------------

local events = CreateFrame("Frame")
ns.RegisterEvents(events, "ADDON_LOADED", "PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == ADDON_NAME then
        self:UnregisterEvent("ADDON_LOADED")
        if type(HunterTrapTimerDB) ~= "table" then
            HunterTrapTimerDB = {}
        end
        ns.Sanitize(HunterTrapTimerDB)
        ns.db = HunterTrapTimerDB
    elseif event == "PLAYER_LOGIN" then
        ns.isHunter = select(2, UnitClass("player")) == "HUNTER"
        -- Each part starts on its own, so a failure in one (reported as a normal
        -- Lua error) does not stop the others.
        for _, init in ipairs({ ns.Traps.Init, ns.Display.Init, ns.Options.Init }) do
            xpcall(init, geterrorhandler())
        end
    end
end)

-- Slash commands -------------------------------------------------------------

local function SetLocked(locked)
    ns.db.locked = locked
    ns.SettingsChanged()
    ns.Options.Refresh()
end

SLASH_HUNTERTRAPTIMER1 = "/htt"
SLASH_HUNTERTRAPTIMER2 = "/huntertraptimer"
SlashCmdList.HUNTERTRAPTIMER = function(message)
    local command, rest = strtrim(message or ""):match("^(%S*)%s*(.-)$")
    command = command:lower()
    if command == "" or command == "options" then
        ns.Options.Open()
    elseif command == "unlock" then
        SetLocked(false)
        ns.Print(L["icon unlocked: drag it where you want it, then /htt lock."])
    elseif command == "lock" then
        SetLocked(true)
        ns.Print(L["icon locked."])
    elseif command == "test" then
        ns.Traps.Test()
    elseif command == "clear" then
        if ns.Traps.Clear() then
            ns.Print(L["countdown cleared."])
        else
            ns.Print(L["there is no countdown to clear."])
        end
    elseif command == "probe" then
        -- A diagnostic for what WoW Forever lets the addon see; see Probe.lua.
        ns.Probe.Command(rest:lower())
    elseif command == "reset" then
        ns.ResetSettings()
        ns.Print(L["settings reset to the defaults."])
    else
        ns.Print(L["/htt - open the options"])
        ns.Print(L["/htt unlock, /htt lock - move the icon"])
        ns.Print(L["/htt test - show test traps"])
        ns.Print(L["/htt clear - clear the countdown, should it go wrong"])
        ns.Print(L["/htt reset - restore the default settings"])
    end
end
