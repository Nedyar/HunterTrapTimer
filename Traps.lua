-- Traps.lua: which traps are down, how long they have left, and how long the
-- effect of one that sprang lasts.
--
-- WoW Forever closes the combat log to addons (even registering it is an
-- error), so a trap is seen through the hunter's own casts, which are never
-- secret: UNIT_SPELLCAST_SUCCEEDED for "player". An armed trap lasts 60
-- seconds unless something steps on it. A fire trap and a frost trap can be
-- down at once; they share their 30 second cooldown, and a new trap replaces
-- only the one of its own school (the user, at Forever's launch, 2026-11-10;
-- in the beta they had seen a new trap replace any old one).
--
-- When a trap goes, sprung or run out, the client fires SPELL_UPDATE_COOLDOWN
-- with the trap's spell ID, plain even in combat, however far the hunter is
-- (/htt probe, 2026-11-16: every trap, near and far, with enemy nameplates
-- off, and sprung after its cooldown was over). It fires as the trap is cast
-- too: once for the global cooldown, just before UNIT_SPELLCAST_SENT, and
-- once for the trap's own cooldown, as it goes down. Nothing else seen fired
-- it. So that event tells that a trap sprang, and which one (Gone). Before,
-- the addon guessed from auras turning up on enemies and from fire or frost
-- on them: that saw only enemies near the hunter, and in a group could take
-- a poison or a proc for the trap. The user had the guesses dropped
-- (2026-11-16). The trap's effect on an enemy, when it can be read (out of
-- combat), tells the same at once (OnAura).
--
-- A trap that sprang then shows its effect, as long as it lasts (the user
-- asked for each trap's, 2026-11-17; Traps.effects):
-- - Freezing Trap's freeze. The enemy stays frozen up to its rank's time,
--   less if it is hurt. As long as it is, the hunter has an aura of their
--   own: the combat text shows "<Freezing Trap>" as the trap springs, and
--   "<Freezing Trap> fades" as the enemy breaks free. Which aura is secret in
--   combat, but the type of COMBAT_TEXT_UPDATE is not: SPELL_AURA_START as
--   the trap springs, SPELL_AURA_END as the freeze ends, at any distance
--   (/htt probe and the user, 2026-11-16). The client sends it only once the
--   unit it is about is set (WatchCombatText). So the freeze lasts until the
--   first SPELL_AURA_END after it began, or its rank's whole time. Another of
--   the hunter's buffs that fades meanwhile ends it early too, which the
--   user accepted. The freeze took hold if, as
--   the trap sprang, that aura came, or the client fired
--   SPELL_UPDATE_COOLDOWN for FREEZE_TOOK_HOLD, as it did for every Freezing
--   Trap that caught an enemy.
-- - Immolation Trap's burn, on the enemy that got an aura as the trap sprang
--   (only enemies the hunter can see count: target, focus, mouseover,
--   nameplates). It lasts its whole time unless every enemy seen is seen to
--   die, or the hunter leaves combat: a burn keeps its enemy in combat while
--   it lasts, so out of it that enemy died or got away. That the burn was
--   dispelled cannot be told: then it runs its time out.
-- - Explosive Trap's fire and Frost Trap's ice, which stay on the ground
--   their whole time, whoever dies (the user, 2026-11-17).
-- Flare, no trap, shows among the effects too, as long as its light lasts
-- (the user, 2026-11-28; Traps.FLARE).
--
-- Each moment of a trap or a Flare (ns.MOMENTS: put down, about to run out,
-- run out, sprung, its effect ended early, about to end, ended) plays the
-- sound and tells the chat chosen for it (ns.Announce; the user,
-- 2026-12-07).
--
-- /htt probe (Probe.lua) shows what the client lets through.
local _, ns = ...
local Plain = ns.Plain

local Traps = {}
ns.Traps = Traps

Traps.ARMED_DURATION = 60
local TICK = 0.1

-- The traps that can be down at once, one of each school, in the order their
-- icons show.
Traps.SLOTS = { "fire", "frost" }

-- /htt test shows one trap of each school, running out at different times.
Traps.TEST_DURATIONS = { fire = 20, frost = 15 }

-- An aura found on an enemy belongs to the trap only if it was put there
-- after the trap went down (this much earlier still counts, for rounding).
local LEEWAY = 0.5

-- A trap's SPELL_UPDATE_COOLDOWN this soon after it went down is its cast's
-- own. The soonest a trap was seen to spring was 0.9 seconds after it.
local ARMING = 0.5
-- A trap's SPELL_UPDATE_COOLDOWN is taken for its going this long after it
-- came, unless a trap of its school was cast meanwhile (or just before):
-- then it was that cast's global cooldown. A cast that goes off replaces the
-- trap anyway; one that fails leaves it down. (Waiting 0.1 seconds was too
-- little: a second Freezing Trap put down on the first sounded its
-- springing, in game, 2026-12-07.) A Freezing Trap whose freeze took hold
-- is told at once (Update).
local CONFIRM = 0.4
-- One that comes this close to the end of the trap's 60 seconds is the trap
-- running out.
local LAST_MOMENT = 1.5

-- The client fires SPELL_UPDATE_COOLDOWN for this spell as a Freezing Trap
-- catches an enemy (/htt probe, 2026-11-16: every time, and never otherwise).
local FREEZE_TOOK_HOLD = 1324500
-- How close to the trap's going the signs of its effect come: that a freeze
-- took hold, and the auras that turn up on the enemies it caught (in the
-- same moment, in the probe).
local HOLD_WINDOW = 0.5
-- A SPELL_AURA_END this soon after the freeze began is not its end.
local FREEZE_SETTLE = 0.2
-- An effect told to end this close to its whole time ran its time (a freeze's
-- aura faded 0.1 seconds after its 10, in the probe).
local ON_TIME = 0.5
-- How long auras that turned up on enemies are kept, to find a burn's.
local KEEP_AURAS = 2

-- Forever kept Classic's spell IDs (wowhead Forever and wow-forever.gg, build
-- 1.60.1.70205). spells: the trap by rank; effects: the aura each rank puts on
-- the enemy; slot: the trap it replaces is the one in the same slot;
-- effect: what it does as it springs ("freeze", "burn", "flames" or "ice",
-- the last two on the ground); lasts: how
-- long, in seconds, by rank, the last for ranks past the list's (Classic's
-- times: the probe saw rank 1's freeze last 10 seconds, and Immolation
-- Trap's burn tick every 3 seconds). The effects on an enemy, the freeze and
-- the burn, can end early (ns.ROW_MOMENTS).
Traps.LIST = {
    {
        key = "immolation",
        slot = "fire",
        spells = { 13795, 14302, 14303, 14304, 14305 },
        effects = { 13797, 14298, 14299, 14300, 14301 },
        effect = "burn",
        lasts = { 15 },
    },
    {
        key = "freezing",
        slot = "frost",
        spells = { 1499, 14310, 14311 },
        effects = { 3355, 14308, 14309 },
        effect = "freeze",
        lasts = { 10, 15, 20 },
    },
    {
        key = "frost",
        slot = "frost",
        spells = { 13809 },
        effects = { 13810 },
        effect = "ice",
        lasts = { 30 },
    },
    {
        key = "explosive",
        slot = "fire",
        spells = { 13813, 14316, 14317 },
        effects = { 13812, 14314, 14315 },
        effect = "flames",
        lasts = { 20 },
    },
}

-- Flare: its light lasts 30 seconds, and its cooldown is 15, so two can be
-- lit at once (wowhead Forever, spell 1543, which lists no other rank; the
-- user, 2026-11-28). Cast, it shows as an effect of its own, its light,
-- with moments of its own (ns.ROW_MOMENTS.flare); slot: its icons'.
Traps.FLARE = {
    key = "flare",
    slot = "flare",
    spells = { 1543 },
    effect = "flare",
    lasts = { 30 },
}

local bySpell = {}  -- [spellID] = { trap = trap, rank = rank }
local byName = {}   -- [spell name] = trap, for ranks the list lacks
local byKey = {}    -- [key] = trap
local testTraps = {} -- [slot] = the trap /htt test shows there
for _, trap in ipairs(Traps.LIST) do
    byKey[trap.key] = trap
    testTraps[trap.slot] = testTraps[trap.slot] or trap
    for rank, spellID in ipairs(trap.spells) do
        bySpell[spellID] = { trap = trap, rank = rank }
    end
end

-- Traps.armed[slot] is the trap down in that slot: { trap, rank, spellID,
-- icon, start, duration, warned, test, goneAt }, or nil; goneAt: when its
-- SPELL_UPDATE_COOLDOWN came, waiting to be told (CONFIRM).
-- Traps.lastArmed[slot] is the last trap put down there, kept after it is
-- gone.
Traps.armed = {}
Traps.lastArmed = {}
-- Traps.effects lists the effects of the traps that sprang while they last,
-- oldest first: { kind (trap.effect), trap, rank, spellID (the effect's),
-- icon, start, duration, victims }. victims, of a burn: { guid, unit, dead }
-- for each enemy it caught that was seen. Effects of one school can last
-- side by side, and beside a new trap of it: Frost Trap's ice lasts 30
-- seconds, as long as the cooldown before the next trap, so two can be on
-- the ground (the user, 2026-11-17).
Traps.effects = {}

local lastSent = {}             -- [slot] = GetTime() of the hunter's last cast of a trap of that school
local auraStartAt = -math.huge  -- of the last SPELL_AURA_START combat text: the hunter got an aura
local auraEndAt = -math.huge    -- of the last SPELL_AURA_END combat text that ended no freeze
local tookHoldAt = -math.huge   -- of the last SPELL_UPDATE_COOLDOWN for FREEZE_TOOK_HOLD
local recentAuras = {}          -- { unit, guid, at } for each aura that turned up on an enemy lately
-- [slot] = { entry, at }: the trap a new one of its school replaced, and
-- when, not told to have sprung. A freeze taking hold within ARMING of that
-- is its (Traps.OnCooldown): the new one cannot spring that soon (the user,
-- 2026-12-07: a Freezing Trap caught an enemy as a second one went down, and
-- its freeze went untold).
local replaced = {}
local Gone  -- (below) tells a trap whose SPELL_UPDATE_COOLDOWN came went
-- A freeze followed on its enemy's nameplate (below, Claim):
local plateCC = {}             -- [nameplate token] = the crowd control icons it last showed
local rises = {}               -- { token, at }: a nameplate's first crowd control icon came
local plateEndAt = -math.huge  -- when a followed freeze last ended with its icon

-- The trap a spell puts down, and its rank (nil when only the name matched).
function Traps.Find(spellID)
    if not spellID then
        return
    end
    local known = bySpell[spellID]
    if known then
        return known.trap, known.rank
    end
    local name = Plain(C_Spell.GetSpellName(spellID))
    return name and byName[name], nil
end

-- The traps down, in the order of Traps.SLOTS.
function Traps.Armed()
    local list = {}
    for _, slot in ipairs(Traps.SLOTS) do
        list[#list + 1] = Traps.armed[slot]
    end
    return list
end

-- Runs Traps.Update while a trap is down or an effect lasts.
local ticker = CreateFrame("Frame")
ticker:Hide()
local sinceUpdate = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    sinceUpdate = sinceUpdate + elapsed
    if sinceUpdate >= TICK then
        sinceUpdate = 0
        Traps.Update()
    end
end)

local function Changed()
    ticker:SetShown(next(Traps.armed) ~= nil or next(Traps.effects) ~= nil)
    ns.Display.Refresh()
end

-- Puts trap down in its slot, replacing the one there. start: when it went
-- down, now unless given (a trap taken back after /reload). Returns its entry.
-- The one replaced, whose SPELL_UPDATE_COOLDOWN came, is told first; one not
-- told to have sprung is kept a moment (replaced).
function Traps.Arm(trap, rank, spellID, duration, start)
    local old = Traps.armed[trap.slot]
    if old and not old.test and not start then
        if old.goneAt then
            Gone(old)
        end
        if Traps.armed[trap.slot] == old then
            replaced[trap.slot] = { entry = old, at = GetTime() }
        end
    end
    local entry = {
        trap = trap, rank = rank, spellID = spellID,
        icon = Plain(C_Spell.GetSpellTexture(spellID)),
        start = start or GetTime(), duration = duration or Traps.ARMED_DURATION,
    }
    Traps.armed[trap.slot] = entry
    Traps.lastArmed[trap.slot] = entry
    ns.Log("armed: %s (spell %d), %d s", trap.key, spellID, entry.duration)
    Changed()
    return entry
end

-- Test traps, one of each school, to see the icons and the warning without
-- real ones.
function Traps.Test()
    for _, slot in ipairs(Traps.SLOTS) do
        local trap = testTraps[slot]
        Traps.Arm(trap, 1, trap.spells[1], Traps.TEST_DURATIONS[slot]).test = true
    end
end

-- /htt clear: drops the countdowns, should they ever go wrong, the effects'
-- too. Returns whether there was one.
function Traps.Clear()
    local armed = Traps.Armed()
    if #armed == 0 and not next(Traps.effects) then
        return false
    end
    for _, entry in ipairs(armed) do
        ns.Log("cleared: %s", entry.trap.key)
    end
    wipe(Traps.armed)
    wipe(Traps.effects)
    wipe(replaced)
    wipe(rises)
    Changed()
    return true
end

-- The enemies a burn that started at the time at caught: those an aura
-- turned up on then, each once (by GUID, or by unit when it is secret).
local function Victims(at)
    local victims, seen = {}, {}
    for _, aura in ipairs(recentAuras) do
        local key = aura.guid or aura.unit
        if math.abs(aura.at - at) <= HOLD_WINDOW and not seen[key] then
            seen[key] = true
            victims[#victims + 1] = { guid = aura.guid, unit = aura.unit, dead = false }
        end
    end
    return victims
end

-- Following a freeze by its enemy's nameplate (the user, 2026-12-07: a buff
-- of the hunter's fading must not end it). Blizzard's own nameplates show an
-- enemy's crowd control icons, and an addon can count them in combat (/htt
-- probe, 2026-11-16: a freeze's came as it took hold and went as the enemy
-- broke free, early or on time), though not tell one from another. A freeze
-- begun as a nameplate's first such icon came follows that nameplate while
-- it shows and that icon is its only one; else, or once that nameplate
-- goes, the freeze ends with an aura of the hunter's fading, as before
-- (plateCC, rises, plateEndAt, above).

-- The crowd control icons unit's Blizzard nameplate shows, or nil when it
-- has none or they cannot be read.
local function ShownCrowdControl(unit)
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
    if ns.IsSecret(plate) then
        return nil
    end
    local auras = plate and plate.UnitFrame and plate.UnitFrame.AurasFrame
    local list = auras and auras.CrowdControlListFrame
    if not list then
        return nil
    end
    local shown = list:IsShown()
    if ns.IsSecret(shown) then
        return nil
    elseif not shown then
        return 0
    end
    local count = 0
    for _, child in ipairs({ list:GetChildren() }) do
        local childShown = child:IsShown()
        if ns.IsSecret(childShown) then
            return nil
        elseif childShown then
            count = count + 1
        end
    end
    return count
end

-- Gives each freeze not followed yet, begun about when a nameplate's first
-- crowd control icon came, that nameplate: one each, the oldest first.
local function Claim()
    local now = GetTime()
    for i = #rises, 1, -1 do
        if now - rises[i].at > KEEP_AURAS then
            table.remove(rises, i)
        end
    end
    for _, effect in ipairs(Traps.effects) do
        if effect.kind == "freeze" and effect.plate == nil and not effect.unfollowed then
            for i, rise in ipairs(rises) do
                if math.abs(rise.at - effect.start) <= HOLD_WINDOW then
                    effect.plate = rise.token
                    table.remove(rises, i)
                    ns.Log("freeze followed on %s", rise.token)
                    break
                end
            end
        end
    end
end

-- entry's effect starts at the time at, lasting its rank's time unless left
-- is given (read from its aura). Kept only when effects are shown, or a
-- moment of it has a sound or a chat. Returns it, if kept.
local function StartEffect(entry, at, left)
    local trap, rank = entry.trap, entry.rank
    if not (ns.db.showEffects or ns.Announces(trap, "soon") or ns.Announces(trap, "early")
        or ns.Announces(trap, "ended")) then
        return
    end
    local effectID = trap.effects[rank or 1]
    local effect = {
        kind = trap.effect, trap = trap, rank = rank, spellID = effectID,
        icon = Plain(C_Spell.GetSpellTexture(effectID)) or entry.icon,
        start = at, duration = left or trap.lasts[rank] or trap.lasts[#trap.lasts],
    }
    if effect.kind == "burn" then
        effect.victims = Victims(at)
    end
    Traps.effects[#Traps.effects + 1] = effect
    if effect.kind == "freeze" then
        Claim()
    end
    ns.Log("%s: %.1f s%s", effect.kind, effect.duration,
        effect.victims and (", on %d enemies seen"):format(#effect.victims) or "")
    return effect
end

-- An effect is over (how it was told: why): a Flare's light has run out; a
-- trap's effect has ended, early if told by the enemy, not the clock, and
-- not ON_TIME from its end.
local function EndEffect(effect, why, early)
    for index, one in ipairs(Traps.effects) do
        if one == effect then
            table.remove(Traps.effects, index)
            break
        end
    end
    early = early and effect.start + effect.duration - GetTime() > ON_TIME or false
    ns.Log("%s over (%s)%s", effect.kind, why, early and ", early" or "")
    -- An effect's end told as its icon showed 0 (Update) is not told again.
    if not effect.endTold then
        ns.Announce(effect.kind == "flare" and "expired" or early and "early" or "ended", effect)
    end
    Changed()
end

-- The effects that test(effect) picks, as a list of their own: ending one
-- changes Traps.effects.
local function EffectsWhere(test)
    local picked = {}
    for _, effect in ipairs(Traps.effects) do
        if test(effect) then
            picked[#picked + 1] = effect
        end
    end
    return picked
end

-- Stops following the freeze on nameplate token: it goes on as before, an
-- aura of the hunter's fading ending it.
local function Unfollow(token)
    for _, effect in ipairs(Traps.effects) do
        if effect.plate == token then
            effect.plate, effect.unfollowed = nil, true
            ns.Log("freeze no longer followed on %s", token)
        end
    end
end

-- Reads nameplate token's crowd control icons: a first one coming may be a
-- freeze's (Claim); a freeze followed there ends as its icon goes, and is
-- followed no more should another come, or the icons not be read.
local function CheckPlate(token)
    local ok, count = pcall(ShownCrowdControl, token)
    count = ok and count or nil
    local before = plateCC[token]
    plateCC[token] = count
    if count == nil then
        Unfollow(token)
        return
    end
    if count == 1 and before == 0 then
        rises[#rises + 1] = { token = token, at = GetTime() }
        Claim()
    end
    local followed = EffectsWhere(function(effect)
        return effect.plate == token
    end)
    for _, effect in ipairs(followed) do
        if count == 0 then
            plateEndAt = GetTime()
            EndEffect(effect, "its icon on the enemy went", true)
        elseif count > 1 then
            Unfollow(token)
        end
    end
end

-- The tokens of the nameplates followed.
local function FollowedPlates()
    local tokens = {}
    for _, effect in ipairs(Traps.effects) do
        if effect.plate then
            tokens[effect.plate] = true
        end
    end
    return tokens
end

-- An aura of the hunter's faded at the time at. A freeze followed on a
-- nameplate whose icon went then was its; else it ends the freeze not
-- followed that is due to end first (of two, either may be first: the
-- earlier ending is the likelier), and one that ends none may be that of a
-- freeze not told yet (Gone).
local function AuraFaded(at)
    for token in pairs(FollowedPlates()) do
        CheckPlate(token)
    end
    if plateEndAt >= at - FREEZE_SETTLE then
        plateEndAt = -math.huge  -- one fade each
        return
    end
    local first
    for _, effect in ipairs(Traps.effects) do
        if effect.kind == "freeze" and effect.plate == nil and at - effect.start >= FREEZE_SETTLE
            and (not first or effect.start + effect.duration < first.start + first.duration) then
            first = effect
        end
    end
    if first then
        EndEffect(first, "an aura of yours faded", true)
    else
        auraEndAt = at
    end
end

-- entry sprang (how it was told: why) at the time at, so it is gone. landed:
-- its effect started (a freeze needs signs that it took hold); left: how
-- long it lasts, when read from its aura. Returns its effect, if kept.
local function Sprang(entry, why, at, landed, left)
    ns.Log("sprang (%s): %s", why, entry.trap.key)
    Traps.armed[entry.trap.slot] = nil
    ns.Announce("sprung", entry)
    local effect = landed and StartEffect(entry, at, left) or nil
    Changed()
    return effect
end

-- Enemies whose auras can be read: the target, focus, mouseover and nameplates.
local function IsWatched(unit)
    return unit == "target" or unit == "focus" or unit == "mouseover" or unit:find("^nameplate%d") ~= nil
end

-- The aura of one of the trap's effects on unit, if it can be read, the
-- hunter put it there, and not before the trap went down: its spell ID, and
-- the seconds it has left (nil when they cannot be read).
local function FindEffect(unit, trap, since)
    for _, effectID in ipairs(trap.effects) do
        local ok, aura = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, effectID)
        aura = ok and Plain(aura)
        if aura then
            -- isFromPlayerOrPlayerPet is true for any player's aura, a group
            -- member's too (/htt probe, 2026-10-04), so only the source tells.
            local mine = Plain(aura.sourceUnit) == "player"
            local expires, duration = Plain(aura.expirationTime), Plain(aura.duration)
            local applied = expires and duration and duration > 0 and expires - duration
            if mine and not (applied and applied < since - LEEWAY) then
                return effectID, applied and expires - GetTime() or nil
            end
        end
    end
end

-- Whether a UNIT_AURA update adds auras, whether they can be read or not.
local function AddsAuras(info)
    if ns.IsSecret(info) or type(info) ~= "table" then
        return false
    end
    local added = info.addedAuras
    return ns.IsSecret(added) or type(added) == "table" and #added > 0
end

-- An enemy's auras changed. One that turned up is kept a while, to find the
-- enemies a burn caught. A trap's effect on it, when it can be read, says
-- that trap sprang, and how long its effect lasts. Its nameplate's crowd
-- control icons are read a moment later, once Blizzard's nameplate has had
-- the news.
function Traps.OnAura(unit, info)
    unit = Plain(unit)
    if type(unit) ~= "string" or not IsWatched(unit) or Plain(UnitCanAttack("player", unit)) == false then
        return
    end
    if unit:find("^nameplate%d") then
        C_Timer.After(0, function()
            CheckPlate(unit)
        end)
    end
    local now = GetTime()
    if AddsAuras(info) then
        while recentAuras[1] and now - recentAuras[1].at > KEEP_AURAS do
            table.remove(recentAuras, 1)
        end
        recentAuras[#recentAuras + 1] = { unit = unit, guid = Plain(UnitGUID(unit)), at = now }
    end
    for _, entry in ipairs(Traps.Armed()) do
        if not entry.test then
            local effectID, left = FindEffect(unit, entry.trap, entry.start)
            if effectID then
                Sprang(entry, ("its effect %d on %s"):format(effectID, unit), now, true, left)
            end
        end
    end
end

-- NAME_PLATE_UNIT_ADDED: what crowd control icons the nameplate shows to
-- begin with, a moment later, once Blizzard's nameplate has it.
function Traps.OnPlateAdded(token)
    token = Plain(token)
    if type(token) == "string" then
        C_Timer.After(0, function()
            CheckPlate(token)
        end)
    end
end

-- NAME_PLATE_UNIT_REMOVED: a freeze followed there ends if its enemy died;
-- else it is followed no more (out of sight or reach).
function Traps.OnPlateRemoved(token)
    token = Plain(token)
    if type(token) ~= "string" then
        return
    end
    plateCC[token] = nil
    if Plain(UnitIsDead(token)) == true then
        local followed = EffectsWhere(function(effect)
            return effect.plate == token
        end)
        for _, effect in ipairs(followed) do
            EndEffect(effect, "its enemy died", true)
        end
    end
    Unfollow(token)
end

-- An enemy may have died (UNIT_HEALTH, or its nameplate going): a burn whose
-- every enemy seen has died is over.
function Traps.OnUnitChanged(unit)
    unit = Plain(unit)
    if type(unit) ~= "string" or not IsWatched(unit) or Plain(UnitIsDead(unit)) ~= true then
        return
    end
    local guid = Plain(UnitGUID(unit))
    local burns = EffectsWhere(function(effect)
        return effect.victims ~= nil and #effect.victims > 0
    end)
    for _, effect in ipairs(burns) do
        local alive = false
        for _, victim in ipairs(effect.victims) do
            if victim.guid and victim.guid == guid or not victim.guid and victim.unit == unit then
                victim.dead = true
            end
            alive = alive or not victim.dead
        end
        if not alive then
            EndEffect(effect, "the enemies it burned died", true)
        end
    end
end

-- PLAYER_REGEN_ENABLED: out of combat, the enemies a burn caught are dead or
-- gone.
function Traps.OnCombatEnded()
    local burns = EffectsWhere(function(effect)
        return effect.kind == "burn"
    end)
    for _, effect in ipairs(burns) do
        EndEffect(effect, "you left combat", true)
    end
end

-- SPELL_UPDATE_COOLDOWN: one with an armed trap's spell ID (the rank cast),
-- after its cast's own, says it went; it is told CONFIRM seconds later, in
-- Update.
function Traps.OnCooldown(spellID)
    spellID = Plain(spellID)
    if type(spellID) ~= "number" then
        return
    end
    local now = GetTime()
    if spellID == FREEZE_TOOK_HOLD then
        tookHoldAt = now
        -- A Freezing Trap just replaced caught an enemy.
        for slot, one in pairs(replaced) do
            if one.entry.trap.effect == "freeze" and now - one.at <= ARMING then
                replaced[slot] = nil
                ns.Log("sprang (its freeze took hold as a new one went down): %s", one.entry.trap.key)
                ns.Announce("sprung", one.entry)
                StartEffect(one.entry, now)
                Changed()
            end
        end
        return
    end
    for _, entry in pairs(Traps.armed) do
        if entry.spellID == spellID and not entry.test and not entry.goneAt and now - entry.start >= ARMING then
            entry.goneAt = now
        end
    end
end

-- UNIT_SPELLCAST_SENT for the hunter: a trap being cast.
function Traps.OnCastSent(spellID)
    local trap = Traps.Find(Plain(spellID))
    if trap then
        lastSent[trap.slot] = GetTime()
    end
end

-- A Flare was cast: its light lasts from now. Returns it.
function Traps.Flare(spellID)
    local flare = Traps.FLARE
    local effect = {
        kind = flare.effect, trap = flare, rank = 1, spellID = spellID,
        icon = Plain(C_Spell.GetSpellTexture(spellID)),
        start = GetTime(), duration = flare.lasts[1],
    }
    Traps.effects[#Traps.effects + 1] = effect
    ns.Log("flare: %d s", effect.duration)
    Changed()
    return effect
end

-- UNIT_SPELLCAST_SUCCEEDED for the hunter: a trap goes down, or a Flare is
-- lit.
function Traps.OnSpellCast(unit, spellID)
    if Plain(unit) ~= "player" then
        return
    end
    spellID = Plain(spellID)
    local trap, rank = Traps.Find(spellID)
    if trap then
        ns.Announce("placed", Traps.Arm(trap, rank, spellID))
    elseif spellID == Traps.FLARE.spells[1] then
        ns.Announce("placed", Traps.Flare(spellID))
    end
end

-- The client sends COMBAT_TEXT_UPDATE only about the unit
-- C_CombatText.SetActiveUnit set. Blizzard's combat text sets it, but the
-- game loads that only with "Show combat text" on (enableFloatingCombatText,
-- Blizzard_SettingsDefinitions_Frame): logged in with it off, no combat text
-- came at all (/htt probe, 2026-11-18), and the freeze ran its whole time.
-- So the addon sets it to the hunter when nothing has (Blizzard's own sets
-- "vehicle" in one, which is left alone).
local function WatchCombatText()
    local api = C_CombatText
    if not (api and api.GetActiveUnit and api.SetActiveUnit) then
        return
    end
    local ok, unit = pcall(api.GetActiveUnit)
    if ok and not ns.IsSecret(unit) and (unit == nil or unit == "") then
        ok = pcall(api.SetActiveUnit, "player")
        ns.Log("combat text set to the player%s", ok and "" or " (refused)")
    end
end

-- COMBAT_TEXT_UPDATE: its type only, what it shows is secret. The hunter got
-- an aura (SPELL_AURA_START), or one of theirs faded (SPELL_AURA_END), which
-- ends a freeze: of two, the one due to end first. One that ends none may
-- be that of a freeze not told yet (Gone).
function Traps.OnCombatText(kind)
    kind = Plain(kind)
    local now = GetTime()
    if kind == "SPELL_AURA_START" then
        auraStartAt = now
    elseif kind == "SPELL_AURA_END" then
        -- With a freeze followed, a moment later, once the nameplates have
        -- the news (AuraFaded).
        if next(FollowedPlates()) then
            C_Timer.After(0, function()
                AuraFaded(now)
            end)
        else
            AuraFaded(now)
        end
    end
end

-- Whether entry is a Freezing Trap with signs that its freeze took hold
-- about at (its SPELL_UPDATE_COOLDOWN's time): a new cast's global cooldown
-- has none.
local function Held(entry, at)
    return entry.trap.effect == "freeze"
        and (math.abs(tookHoldAt - at) <= HOLD_WINDOW or math.abs(auraStartAt - at) <= HOLD_WINDOW)
end

-- entry's SPELL_UPDATE_COOLDOWN came CONFIRM seconds ago, or its freeze took
-- hold: it went, unless a trap of its school was cast then. A Freezing Trap
-- with signs that its freeze took hold sprang, whenever that was (and if an
-- aura of the hunter's faded since, the enemy already broke free); else, at
-- its last moment, a trap ran out. A freeze that took hold (FREEZE_TOOK_HOLD,
-- never a cast's) says it sprang, a trap of its school cast then or not.
function Gone(entry)
    local at = entry.goneAt
    entry.goneAt = nil
    local slot = entry.trap.slot
    local caught = entry.trap.effect == "freeze" and math.abs(tookHoldAt - at) <= HOLD_WINDOW
    if not caught and (lastSent[slot] or -math.huge) >= at - CONFIRM then
        ns.Log("cooldown event of a new cast: %s stays", entry.trap.key)
        return
    end
    local freezing = entry.trap.effect == "freeze"
    if Held(entry, at) then
        local freeze = Sprang(entry, "its cooldown event", at, true)
        if freeze and freeze.plate == nil and auraEndAt - at >= FREEZE_SETTLE then
            EndEffect(freeze, "an aura of yours faded", true)
        end
    elseif entry.start + entry.duration - at <= LAST_MOMENT then
        ns.Log("ran out: %s", entry.trap.key)
        Traps.armed[slot] = nil
        ns.Announce("expired", entry)
    elseif Plain(UnitAffectingCombat("player")) ~= true then
        -- A trap that springs puts the hunter in combat at that very moment
        -- (/htt probe); out of combat it did not spring, but went: the game
        -- takes a trap away from a hunter gone too far (the user, in game,
        -- 2026-12-07: it sounded its springing). It is told as expired (the
        -- user, 2026-12-07).
        ns.Log("taken away, the hunter out of combat: %s", entry.trap.key)
        Traps.armed[slot] = nil
        ns.Announce("expired", entry)
        Changed()
    else
        Sprang(entry, "its cooldown event", at, not freezing)
    end
end

-- Whether one (a trap down or an effect), with left seconds, is within its
-- warning: the seconds its icon shows (ns.ShownSeconds) are the warning's
-- or fewer.
local function InWarning(one, left)
    return ns.db.warnSeconds > 0 and ns.ShownSeconds(one, left) <= ns.db.warnSeconds
end

-- A warning going on (one: a trap down or an effect, warned since before
-- one.beepAt, with left seconds): once a second from the warning on, with
-- each new second its icon shows down to 1, its sound again, if it repeats
-- (ns.Repeat; the user, 2026-12-07: only the warnings, which last; as many
-- sounds as the warning's seconds).
local function Repeat(one, moment, now, left)
    if one.beepAt and now >= one.beepAt and ns.ShownSeconds(one, left) >= 1 then
        while one.beepAt <= now do
            one.beepAt = one.beepAt + 1
        end
        ns.Repeat(moment, one)
    end
end

-- Tells the traps that went, ends those that have run out, starts their
-- warnings, ends the effects whose time is up, and starts the warnings of
-- those left: a Flare's light about to run out, a trap's effect about to
-- end. Warnings going on repeat their sounds.
function Traps.Update()
    local now = GetTime()
    for _, entry in ipairs(Traps.Armed()) do
        local left = entry.start + entry.duration - now
        -- A freeze that took hold tells at once that the trap sprang (the
        -- user, 2026-12-07: the sound with the springing).
        if entry.goneAt and (now - entry.goneAt >= CONFIRM or Held(entry, entry.goneAt)) then
            Gone(entry)
        elseif left <= 0 then
            ns.Log("ran out: %s", entry.trap.key)
            Traps.armed[entry.trap.slot] = nil
            ns.Announce("expired", entry)
        elseif not entry.warned and InWarning(entry, left) then
            entry.warned, entry.beepAt = true, now + 1
            ns.Announce("warn", entry)
        elseif entry.warned then
            Repeat(entry, "warn", now, left)
        end
    end
    local over = EffectsWhere(function(effect)
        return now >= effect.start + effect.duration
    end)
    for _, effect in ipairs(over) do
        EndEffect(effect, "its time is up")
    end
    for _, effect in ipairs(Traps.effects) do
        local moment = effect.kind == "flare" and "warn" or "soon"
        local left = effect.start + effect.duration - now
        if not effect.endTold and ns.ShownSeconds(effect, left) < 1 then
            -- An effect, or a Flare's light, ends as its icon shows 0, its
            -- last second (the user, 2026-12-07: its sound and chat with the
            -- 0).
            effect.endTold = true
            ns.Announce(effect.kind == "flare" and "expired" or "ended", effect)
        elseif not effect.warned and InWarning(effect, left) then
            effect.warned, effect.beepAt = true, now + 1
            ns.Announce(moment, effect)
        elseif effect.warned then
            Repeat(effect, moment, now, left)
        end
    end
    Changed()
end

-- /reload ---------------------------------------------------------------------

-- The traps stay in the world through a /reload, and GetTime() goes on, so
-- the armed traps are saved on the way out (PLAYER_LOGOUT) and taken back when
-- the interface comes back (PLAYER_ENTERING_WORLD with isReloadingUi). On a
-- real logout the traps go with the character, so a login never takes them
-- back. Effects are not kept.
function Traps.Save()
    local saved = {}
    for _, entry in ipairs(Traps.Armed()) do
        if not entry.test then
            saved[#saved + 1] = {
                key = entry.trap.key, rank = entry.rank, spellID = entry.spellID,
                start = entry.start, duration = entry.duration, warned = entry.warned,
            }
        end
    end
    ns.db.armed = #saved > 0 and saved or nil
end

function Traps.Restore(isReloadingUi)
    local saved = ns.db.armed
    ns.db.armed = nil
    if not isReloadingUi or type(saved) ~= "table" then
        return
    end
    -- Version 0.1 saved the one trap it knew.
    if saved.key ~= nil then
        saved = { saved }
    end
    local now = GetTime()
    for _, one in ipairs(saved) do
        local trap = type(one) == "table" and byKey[one.key]
        if trap and type(one.spellID) == "number" and type(one.start) == "number"
            and type(one.duration) == "number" and one.start <= now and now < one.start + one.duration then
            local entry = Traps.Arm(trap, type(one.rank) == "number" and one.rank or nil, one.spellID, one.duration,
                one.start)
            entry.warned = one.warned == true
            -- A warning going on keeps repeating, from a second on.
            entry.beepAt = entry.warned and now + 1 or nil
        end
    end
end

function Traps.Init()
    if not ns.isHunter then
        return
    end
    for _, trap in ipairs(Traps.LIST) do
        local name = Plain(C_Spell.GetSpellName(trap.spells[1]))
        if name then
            byName[name] = trap
        end
    end

    WatchCombatText()
    local events = CreateFrame("Frame")
    ns.RegisterUnitEvents(events, { "player" }, "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED")
    ns.RegisterEvents(events, "UNIT_AURA", "UNIT_HEALTH", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
        "SPELL_UPDATE_COOLDOWN", "COMBAT_TEXT_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT")
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "UNIT_SPELLCAST_SENT" then
            -- unit, target, castGUID, spellID
            Traps.OnCastSent((select(4, ...)))
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            local unit, _, spellID = ...
            Traps.OnSpellCast(unit, spellID)
        elseif event == "UNIT_AURA" then
            Traps.OnAura(...)
        elseif event == "NAME_PLATE_UNIT_ADDED" then
            Traps.OnPlateAdded((...))
        elseif event == "UNIT_HEALTH" or event == "NAME_PLATE_UNIT_REMOVED" then
            if next(Traps.effects) then
                Traps.OnUnitChanged((...))
            end
            if event == "NAME_PLATE_UNIT_REMOVED" then
                Traps.OnPlateRemoved((...))
            end
        elseif event == "SPELL_UPDATE_COOLDOWN" then
            Traps.OnCooldown((...))
        elseif event == "COMBAT_TEXT_UPDATE" then
            Traps.OnCombatText((...))
        elseif event == "PLAYER_REGEN_ENABLED" then
            Traps.OnCombatEnded()
        elseif event == "PLAYER_ENTERING_WORLD" then
            WatchCombatText()
            -- isInitialLogin, isReloadingUi
            Traps.Restore((select(2, ...)))
        else
            Traps.Save()
        end
    end)
end
