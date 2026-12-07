-- Announce.lua: the moments of a trap, or of Flare (ns.MOMENTS): the sound
-- chosen for each on the options' Sounds page, and the chat chosen for it on
-- the Chat page, which tells it there: the trap's own, or with every trap
-- the same, the traps' row's (ns.RowFor). Every sound and chat is off by
-- default, and a moment goes to one chat at most (the user, 2026-12-07).
local _, ns = ...
local L = ns.L
local Plain = ns.Plain

-- What a moment says in its chat, of the trap or of Flare (%s, the client's
-- name for it), or, as its effect is about to end or ends, of that effect
-- (its spell's name).
local MESSAGES = {
    warn = L["%s is about to expire"],
    expired = L["%s has expired"],
    sprung = L["%s has been triggered"],
    early = L["%s has been dispelled"],
    soon = L["%s is about to end"],
    ended = L["%s has ended"],
}

local function Message(moment, entry)
    if moment == "placed" then
        return entry.trap == ns.Traps.FLARE and L["%s launched"] or L["%s placed"]
    end
    return MESSAGES[moment]
end

local function Name(moment, entry)
    local spellID = (moment == "soon" or moment == "ended") and entry.spellID or entry.trap.spells[1]
    return Plain(C_Spell.GetSpellName(spellID)) or entry.trap.key
end

-- The groups' chats, the widest first: the instance group's (Dungeon Finder,
-- battlegrounds, arenas: warcraft.wiki.gg, API SendChatMessage), the raid's,
-- the party's.
local GROUPS = { "instance", "raid", "party" }

-- Whether the player is in the group of one of GROUPS.
local function InGroupOf(chat)
    if chat == "party" then
        return Plain(IsInGroup(LE_PARTY_CATEGORY_HOME)) == true
    elseif chat == "raid" then
        return Plain(IsInRaid(LE_PARTY_CATEGORY_HOME)) == true
    end
    return Plain(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) == true
end

-- The chat a moment told in chosen is written in now, or nil. A group's
-- chat goes, with the player out of that group, to the next one of GROUPS
-- the player is in (the user, 2026-12-07: Raid chosen, in a party only, is
-- told in Party); in none, nothing is written, in a dungeon as outside (the
-- user, 2026-12-07). Say is written in only when chosen, and outside
-- dungeons, raids and battlegrounds not even then: there the client lets
-- addons write in it only on a key press or a click (warcraft.wiki.gg, API
-- C_ChatInfo.SendChatMessage), which an announcement is not.
local function ChatFor(chosen)
    if chosen == "say" then
        return Plain((IsInInstance())) == true and "say" or nil
    end
    local from = false
    for _, chat in ipairs(GROUPS) do
        from = from or chat == chosen
        if from and InGroupOf(chat) then
            return chat
        end
    end
    return nil
end

local function Write(chat, text)
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    local ok = pcall(send, text, ns.chatByKey[chat].type)
    ns.Log("told in %s: %s%s", chat, text, ok and "" or " (refused)")
end

-- entry (a trap down, or an effect: a trap's or a Flare's light) is at a
-- moment: its sound plays, and its chat tells it, but not of a test trap.
local function Sound(moment, entry)
    local sound = ns.db.sounds[ns.RowFor("sounds", entry.trap.key)][moment]
    if sound then
        ns.PlaySound(sound)
    end
end

function ns.Announce(moment, entry)
    Sound(moment, entry)
    local chat = not entry.test and ChatFor(ns.db.chats[ns.RowFor("chats", entry.trap.key)][moment])
    if chat then
        Write(chat, Message(moment, entry):format(Name(moment, entry)))
    end
end

-- A warning going on (warn, soon), a second on: its sound again if its box
-- beside it says so, but not its chat (the user, 2026-12-07).
function ns.Repeat(moment, entry)
    if ns.db.repeats[ns.RowFor("repeats", entry.trap.key)][moment] then
        Sound(moment, entry)
    end
end

-- Whether a moment of trap has a sound or a chat.
function ns.Announces(trap, moment)
    local sound = ns.db.sounds[ns.RowFor("sounds", trap.key)][moment]
    local chat = ns.db.chats[ns.RowFor("chats", trap.key)][moment]
    return sound ~= nil and sound ~= "none" or chat ~= nil and chat ~= "none"
end
