-- Strict mock of the WoW Forever (1.60.1 / Midnight API) surface used by the addon.
-- Unknown widget methods raise, so typos are caught instead of silently ignored.
-- M holds the simulated world: the clock, the units and their auras, the
-- spells the player knows, and what the addon printed and played.
M = {
    printed = {}, errors = {}, sounds = {}, chat = {}, time = 1000, timers = {}, combat = false,
    units = {}, eventFrames = {}, allFrames = {}, known = {}, subcategories = {},
    aurasSecret = false,   -- C_Secrets says auras are secret now (combat restrictions)
}

-- Secret sentinel: any comparison, arithmetic or concatenation raises.
local function secretError() error("attempt to use a secret value", 2) end
SECRET = setmetatable({}, {
    __eq = secretError, __lt = secretError, __le = secretError, __concat = secretError,
    __add = secretError, __sub = secretError, __mul = secretError, __div = secretError,
    __index = secretError,
    __tostring = function() return "SECRET" end,
})
function issecretvalue(v) return rawequal(v, SECRET) end
function GetTime() return M.time end

function print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    M.printed[#M.printed + 1] = table.concat(parts, " ")
end
function geterrorhandler() return function(e) M.errors[#M.errors + 1] = tostring(e) end end

function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
tinsert = table.insert
function date(format) assert(format == "%Y-%m-%d %H:%M:%S") return "2026-10-03 12:00:00" end

-- Widgets ----------------------------------------------------------------------

local KNOWN_EVENTS = {}
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "UNIT_AURA", "UNIT_COMBAT", "SPELL_UPDATE_COOLDOWN",
    "PLAYER_TOTEM_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_SPELLCAST_SENT",
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "COMBAT_TEXT_UPDATE",
    "UNIT_HEALTH" }) do
    KNOWN_EVENTS[e] = true
end
-- Registering these is forbidden on Forever; the addon must never try.
local FORBIDDEN_EVENTS = { COMBAT_LOG_EVENT_UNFILTERED = true, COMBAT_LOG_EVENT = true }

-- Widget API methods are PascalCase; reading an unknown one is a typo in the
-- addon. Lowercase keys are plain data fields and may be nil.
local function Strict(class, kind)
    return {
        __index = function(_, k)
            local v = class[k]
            if v == nil and type(k) == "string" and k:match("^%u") then
                error(kind .. " has no method '" .. k .. "'", 2)
            end
            return v
        end,
    }
end

local Region = {}
function Region:SetSize(w, h) self.w, self.h = w, h end
function Region:SetWidth(w) self.w = w end
function Region:SetHeight(h) self.h = h end
function Region:GetWidth() return self.w or 0 end
function Region:SetPoint(...) self.points = self.points or {}; self.points[#self.points + 1] = { ... } end
function Region:ClearAllPoints() self.points = {} end
function Region:SetAllPoints(target) self.points = { { "ALL", target } } end
function Region:Show() self.shown = true end
function Region:Hide() self.shown = false end
function Region:SetShown(s) self.shown = not not s end
function Region:IsShown() return self.shown end

local FontString = setmetatable({}, { __index = Region })
function FontString:SetText(t) self.textValue = t end
function FontString:GetText() return self.textValue end
function FontString:SetFont(path, size, flags)
    assert(type(path) == "string" and type(size) == "number" and type(flags) == "string", "bad SetFont args")
    self.font = { path, size, flags }
    return true
end
function FontString:SetFontObject(o) self.fontObject = o end
function FontString:SetTextColor(r, g, b) self.color = { r, g, b } end
function FontString:SetJustifyH() end
function FontString:SetWordWrap(wrap) self.wordWrap = wrap end
function FontString:GetStringWidth() return #tostring(self.textValue or "") * 6 end
function FontString:GetStringHeight()
    return 12 * math.max(1, math.ceil(self:GetStringWidth() / (self.w or 400)))
end
function FontString:GetStringHeight() return 12 * math.ceil(#tostring(self.textValue or "") * 6 / (self.w or 400)) end

local Texture = setmetatable({}, { __index = Region })
function Texture:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function Texture:SetTexture(path) assert(path ~= nil, "SetTexture(nil)") self.path = path end
function Texture:SetTexCoord(...) self.texCoord = { ... } end
-- Atlases the client has (the ones the addon uses, from Blizzard's TotemFrame.xml).
M.atlases = { CircleMask = true, ["UI-HUD-UnitFrame-TotemFrame"] = true, ["common-dropdown-icon-play"] = true,
    ["auctionhouse-ui-row-highlight"] = true }
function Texture:SetAtlas(atlas) assert(M.atlases[atlas], "unknown atlas " .. tostring(atlas)) self.atlas = atlas end
-- Masks: a texture keeps the masks added to it; removing one it lacks raises.
function Texture:AddMaskTexture(mask)
    assert(mask.kind == "MaskTexture", "AddMaskTexture needs a mask")
    self.masks = self.masks or {}
    assert(not self.masks[mask], "mask added twice")
    self.masks[mask] = true
end
function Texture:RemoveMaskTexture(mask)
    assert(self.masks and self.masks[mask], "RemoveMaskTexture of a mask not added")
    self.masks[mask] = nil
end
function Texture:IsMasked() return self.masks ~= nil and next(self.masks) ~= nil end

local FontStringMeta, TextureMeta = Strict(FontString, "FontString"), Strict(Texture, "Texture")
-- A frame keeps its regions in order (parent.regions), for the tests.
local function NewRegion(kind, parent)
    local r = { kind = kind, parent = parent, shown = true }
    parent.regions = parent.regions or {}
    parent.regions[#parent.regions + 1] = r
    return setmetatable(r, kind == "FontString" and FontStringMeta or TextureMeta)
end

local Animation = {}
function Animation:SetFromAlpha(a) self.from = a end
function Animation:SetToAlpha(a) self.to = a end
function Animation:SetDuration(d) self.duration = d end
local AnimationMeta = Strict(Animation, "Animation")

local AnimationGroup = {}
function AnimationGroup:SetLooping(mode) assert(mode == "BOUNCE" or mode == "REPEAT" or mode == "NONE") self.looping = mode end
function AnimationGroup:CreateAnimation(kind) assert(kind == "Alpha") return setmetatable({}, AnimationMeta) end
function AnimationGroup:Play() self.playing = true end
function AnimationGroup:Stop() self.playing = false end
function AnimationGroup:IsPlaying() return self.playing == true end
local AnimationGroupMeta = Strict(AnimationGroup, "AnimationGroup")

local Frame = setmetatable({}, { __index = Region })
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
-- A hook runs after the script there was (a template's own).
function Frame:HookScript(name, fn)
    local before = self.scripts[name]
    self.scripts[name] = function(...)
        if before then before(...) end
        fn(...)
    end
end
-- Scroll boxes, with a linear view: every element gets a row, made once and
-- reused, as the view's frame pool does.
function Frame:SetDataProvider(provider, retain)
    assert(self.template == "WowScrollBoxList", "only a scroll box takes a data provider")
    assert(self.view, "the scroll box has no view")
    assert(type(provider) == "table" and provider.elements, "SetDataProvider takes a data provider")
    self.rows = self.rows or {}
    for i, element in ipairs(provider.elements) do
        local row = self.rows[i]
        if not row then
            row = CreateFrame(self.view.frameType, nil, self)
            self.rows[i] = row
        end
        row:Show()
        self.view.initializer(row, element)
    end
    for i = #provider.elements + 1, #self.rows do
        self.rows[i]:Hide()
    end
    self.count = #provider.elements
end
function Frame:RegisterEvent(event)
    if FORBIDDEN_EVENTS[event] then M.forbidden = event; error("ADDON_ACTION_FORBIDDEN") end
    if not KNOWN_EVENTS[event] then error("Attempt to register unknown event \"" .. event .. "\"") end
    M.eventFrames[self] = M.eventFrames[self] or {}
    M.eventFrames[self][event] = true
end
function Frame:RegisterUnitEvent(event, ...)
    self:RegisterEvent(event)
    local units = { ... }
    assert(#units >= 1 and #units <= 2, "RegisterUnitEvent takes one or two units")
    self.unitFilter = self.unitFilter or {}
    self.unitFilter[event] = {}
    for _, unit in ipairs(units) do self.unitFilter[event][unit] = true end
end
function Frame:UnregisterEvent(event) if M.eventFrames[self] then M.eventFrames[self][event] = nil end end
function Frame:UnregisterAllEvents() M.eventFrames[self] = nil; self.unitFilter = nil end
function Frame:SetFrameLevel(l) assert(type(l) == "number" and l >= 0 and l <= 10000, "bad frame level") self.level = l end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:GetChildren()
    local children = {}
    for _, f in ipairs(M.allFrames) do
        if f.parent == self then children[#children + 1] = f end
    end
    return unpack(children)
end
function Frame:CreateFontString(name, layer, template) return NewRegion("FontString", self) end
function Frame:CreateTexture(name, layer) return NewRegion("Texture", self) end
function Frame:CreateMaskTexture() return NewRegion("MaskTexture", self) end
function Frame:CreateAnimationGroup() return setmetatable({}, AnimationGroupMeta) end
function Frame:SetHitRectInsets(l, r, t, b) assert(type(r) == "number") end
function Frame:EnableMouseWheel() end
function Frame:Click() local s = self.scripts.OnClick if s then s(self, "LeftButton") end end
-- Build 70938's edit box took none of the probe's report, with no error: it
-- held a control byte (a CVar's "\2G"). So does this one, and the tests also
-- make it refuse a text longer than M.editBoxLimit or holding
-- M.editBoxRefuses, to see the probe cope.
function Frame:SetText(t)
    if self.kind == "EditBox" and (t:find("[%z\1-\9\11-\31\127]") or M.editBoxLimit and #t > M.editBoxLimit
        or M.editBoxRefuses and t:find(M.editBoxRefuses, 1, true)) then
        t = ""
    end
    self.textValue = t
end
function Frame:GetText() return self.textValue end
function Frame:GetFontString()
    local text = self.textValue or ""
    return { GetStringWidth = function() return #text * 6 end }
end
-- CheckButton
function Frame:SetChecked(c) self.checked = not not c end
function Frame:GetChecked() return self.checked end
-- Slider
function Frame:SetMinMaxValues(a, b) self.min, self.max = a, b end
function Frame:SetValueStep(s) self.step = s end
function Frame:SetObeyStepOnDrag() end
function Frame:SetValue(v, userInput)
    self.value = v
    local s = self.scripts.OnValueChanged
    if s then s(self, v, userInput or false) end
end
function Frame:GetValue() return self.value end
-- EditBox
function Frame:SetMultiLine(multi) self.multiLine = multi end
function Frame:SetAutoFocus() end
function Frame:SetFontObject(o) self.fontObject = o end
function Frame:SetMaxLetters() end
function Frame:SetMaxBytes() end
function Frame:SetFocus() self.focus = true end
function Frame:HighlightText() end
-- ScrollFrame
function Frame:SetScrollChild(child) self.scrollChild = child end
-- Movable frames: the position is a center (x, y) in screen pixels.
function Frame:SetMovable(movable) self.movable = movable end
function Frame:SetClampedToScreen() end
function Frame:SetClampRectInsets(l, r, t, b)
    assert(type(l) == "number" and type(r) == "number" and type(t) == "number" and type(b) == "number",
        "SetClampRectInsets takes four numbers")
    self.clampInsets = { l, r, t, b }
end
function Frame:SetUserPlaced(placed) self.userPlaced = placed end
function Frame:EnableMouse(enabled) self.mouse = enabled end
function Frame:SetMouseMotionEnabled(enabled) self.mouseMotion = enabled end
function Frame:SetMouseClickEnabled(enabled) self.mouseClick = enabled end
function Frame:SetScale(scale) assert(type(scale) == "number" and scale > 0, "bad scale") self.scale = scale end
function Frame:GetScale() return self.scale or 1 end
function Frame:GetEffectiveScale() return (self.scale or 1) * (self.parent and self.parent:GetEffectiveScale() or 1) end
function Frame:RegisterForDrag() end
function Frame:StartMoving() assert(self.movable, "StartMoving on a frame that is not movable") self.moving = true end
function Frame:StopMovingOrSizing() self.moving = false end
function Frame:GetCenter()
    if self.center then return self.center[1], self.center[2] end
    local p = self.points and self.points[1]
    assert(p and p[1] == "CENTER" and p[2] == UIParent and p[3] == "CENTER", "GetCenter needs a CENTER point on UIParent")
    return 960 + p[4], 540 + p[5]
end
function Frame:SetFrameStrata(strata) self.strata = strata end
function Frame:GetName() return self.name end
-- PortraitFrameTemplate
function Frame:SetPortraitToAsset(path) assert(self.template == "PortraitFrameTemplate") self.portrait = path end
function Frame:SetTitle(title) assert(self.template == "PortraitFrameTemplate") self.title = title end
-- Cooldown
function Frame:SetCooldown(start, duration)
    assert(self.kind == "Cooldown" and type(start) == "number" and type(duration) == "number", "bad SetCooldown")
    self.start, self.duration = start, duration
end
function Frame:Clear() assert(self.kind == "Cooldown") self.start, self.duration = nil, nil end
function Frame:SetReverse(r) assert(self.kind == "Cooldown") self.reverse = r end
function Frame:SetDrawEdge() assert(self.kind == "Cooldown") end
function Frame:SetDrawBling() assert(self.kind == "Cooldown") end
function Frame:SetHideCountdownNumbers(h) assert(self.kind == "Cooldown") self.hideNumbers = h end
function Frame:SetSwipeColor(r, g, b, a) assert(self.kind == "Cooldown") self.swipeColor = { r, g, b, a } end
function Frame:SetSwipeTexture(path) assert(self.kind == "Cooldown" and type(path) == "string") self.swipeTexture = path end
function Frame:SetTexCoordRange(low, high)
    assert(self.kind == "Cooldown" and type(low.x) == "number" and type(high.y) == "number", "bad SetTexCoordRange")
    self.texCoordRange = { low, high }
end
-- WowStyle1DropdownTemplate: SetupMenu builds the menu right away,
-- GenerateMenu again; the dropdown shows its selected radio's text.
function M.NewMenuDescription()
    local description = { entries = {} }
    function description:CreateRadio(text, isSelected, setSelected, data)
        local entry = { kind = "radio", text = text, isSelected = isSelected, setSelected = setSelected, data = data }
        function entry:SetTitleAndTextTooltip(title, tooltip)
            self.tooltipTitle, self.tooltip = title, tooltip
        end
        self.entries[#self.entries + 1] = entry
        return entry
    end
    return description
end
function Frame:SetupMenu(generator)
    assert(self.template == "WowStyle1DropdownTemplate" and type(generator) == "function", "bad SetupMenu")
    self.menuGenerator = generator
    self:GenerateMenu()
end
function Frame:GenerateMenu()
    local root = M.NewMenuDescription()
    self.menuGenerator(self, root)
    self.menu, self.selectedText = root.entries, nil
    for _, entry in ipairs(root.entries) do
        if entry.isSelected(entry.data) then
            self.selectedText = entry.text
        end
    end
end
-- Picks the entry of a dropdown's menu showing text, as a click on it does.
function M.Pick(dropdown, text)
    for _, entry in ipairs(dropdown.menu) do
        if entry.text == text then
            entry.setSelected(entry.data)
            dropdown:GenerateMenu()
            return
        end
    end
    error("no menu entry " .. tostring(text))
end
local FrameMeta = Strict(Frame, "Frame")

local templates = {
    UICheckButtonTemplate = function(f) f.Text = f:CreateFontString() end,
    UISliderTemplateWithLabels = function(f)
        f.Text, f.Low, f.High = f:CreateFontString(), f:CreateFontString(), f:CreateFontString()
    end,
    UIPanelButtonTemplate = function() end,
    DialogBorderTemplate = function() end,
    UIRadioButtonTemplate = function(f) f.text = f:CreateFontString() end,
    PortraitFrameTemplate = function() end,
    UIPanelScrollFrameTemplate = function() end,
    CooldownFrameTemplate = function(f) assert(f.kind == "Cooldown") end,
    WowStyle1DropdownTemplate = function(f) assert(f.kind == "DropdownButton") end,
    -- The game's search box: its instructions, and its own OnTextChanged.
    SearchBoxTemplate = function(f)
        assert(f.kind == "EditBox")
        f.Instructions = f:CreateFontString()
        f.scripts.OnTextChanged = function() end
    end,
    InputBoxTemplate = function(f) assert(f.kind == "EditBox") end,
    InsetFrameTemplate = function() end,
    WowScrollBoxList = function() end,
    MinimalScrollBar = function(f) assert(f.kind == "EventFrame") end,
}
function CreateDataProvider(elements)
    assert(type(elements) == "table", "CreateDataProvider takes a list")
    return { elements = elements }
end
function CreateScrollBoxListLinearView(top, bottom, left, right, spacing)
    for _, v in ipairs({ top, bottom, left, right, spacing }) do assert(type(v) == "number", "bad view padding") end
    local view = {}
    function view:SetElementExtent(extent) assert(type(extent) == "number" and extent > 0) self.extent = extent end
    function view:SetElementInitializer(frameType, initializer)
        assert(frameType == "Button" or frameType == "Frame", "unknown row type " .. tostring(frameType))
        assert(type(initializer) == "function")
        self.frameType, self.initializer = frameType, initializer
    end
    return view
end
ScrollUtil = {
    InitScrollBoxListWithScrollBar = function(scrollBox, scrollBar, view)
        assert(scrollBox.template == "WowScrollBoxList" and scrollBar.template == "MinimalScrollBar", "a scroll box and its bar")
        assert(view.extent and view.initializer, "the view is set up first")
        scrollBox.view = view
    end,
}
function CreateFrame(kind, name, parent, template)
    local f = setmetatable({ kind = kind, name = name, parent = parent, template = template, scripts = {}, shown = true }, FrameMeta)
    if name then _G[name] = f end
    if template then
        local init = templates[template]
        assert(init, "unknown template " .. tostring(template))
        init(f)
    end
    M.allFrames[#M.allFrames + 1] = f
    return f
end

-- A frame is drawn, and runs OnUpdate, only if it and its parents are shown.
function M.Visible(f)
    while f do
        if not f.shown then return false end
        f = f.parent
    end
    return true
end

-- Frames get an event in the order they were made, like in the game.
function M.Fire(event, ...)
    local unit = ...
    for _, frame in ipairs(M.allFrames) do
        local events = M.eventFrames[frame]
        local filter = frame.unitFilter and frame.unitFilter[event]
        if events and events[event] and frame.scripts.OnEvent and (not filter or filter[unit]) then
            frame.scripts.OnEvent(frame, event, ...)
        end
    end
end
-- Moves the clock on, running timers and the OnUpdate of shown frames every
-- step seconds. The step is a power of two, so the clock stays exact for
-- whole multiples of it.
function M.Advance(seconds, step)
    step = step or 1 / 16
    local target = M.time + seconds
    while M.time < target - 1e-9 do
        local delta = math.min(step, target - M.time)
        M.time = M.time + delta
        for i = #M.timers, 1, -1 do
            local t = M.timers[i]
            if t.at <= M.time then table.remove(M.timers, i); t.fn() end
        end
        for _, f in ipairs(M.allFrames) do
            local fn = f.scripts.OnUpdate
            if fn and M.Visible(f) then fn(f, delta) end
        end
    end
end

-- Globals and namespaces ------------------------------------------------------------

STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
SlashCmdList = {}
UIParent = CreateFrame("Frame", "UIParent")
UIParent.center = { 960, 540 }
UISpecialFrames = {}
ChatFontNormal = {}
-- The tooltip keeps its owner and lines, for the icon's tooltip.
GameTooltip = { lines = {} }
function GameTooltip:SetOwner(owner, anchor) self.owner, self.anchor, self.lines, self.shown = owner, anchor, {}, false end
function GameTooltip:SetText(text) self.lines = { text } end
function GameTooltip:AddLine(text) self.lines[#self.lines + 1] = text end
function GameTooltip:Show() self.shown = true end
function GameTooltip:Hide() self.shown, self.owner = false, nil end
function GameTooltip:IsOwned(frame) return self.owner == frame end
-- Build 70938's, from SoundKitConstants.lua.
SOUNDKIT = {
    RAID_WARNING = 8959, RAID_BOSS_EMOTE_WARNING = 12197, UI_RAID_BOSS_WHISPER_WARNING = 37666, READY_CHECK = 8960,
    ALARM_CLOCK_WARNING_1 = 18871, ALARM_CLOCK_WARNING_2 = 12867, ALARM_CLOCK_WARNING_3 = 12889, TELL_MESSAGE = 3081,
    UI_BNET_TOAST = 18019, UI_PET_BATTLES_TRAP_READY = 28814, MAP_PING = 3175, IG_QUEST_LIST_COMPLETE = 878,
    UI_AUTO_QUEST_COMPLETE = 23404, UI_WORLDQUEST_COMPLETE = 73277, IG_PVP_UPDATE = 4574, PVP_THROUGH_QUEUE = 8459,
    LFG_ROLE_CHECK = 17317, UI_BATTLEGROUND_COUNTDOWN_TIMER = 25477, UI_BATTLEGROUND_COUNTDOWN_FINISHED = 25478,
    UI_COUNTDOWN_TIMER = 158565, UI_COUNTDOWN_FINISHED = 158566, GM_CHAT_WARNING = 15273, UI_EPICLOOT_TOAST = 31578,
    UI_LEGENDARY_LOOT_TOAST = 63971, UI_RAID_BOSS_DEFEATED = 50111,
    -- More of the game's named sounds, for the sound library: one of a
    -- category each, one sharing MAP_PING's sound, one marked missing (0),
    -- and one the addon does not know.
    HOUSING_ROOM_ADDED = 286151, UI_TRANSMOG_APPLY = 62542, AMB_GLUESCREEN_HUMAN = 9903,
    UI_TEST_SAME_AS_PING = 3175, UI_GARRISON_MISSION_COMPLETE_ENCOUNTER_CHANCE = 0, UI_BRAND_NEW_SOUND = 999001,
}
-- Blizzard's player frame, and the texts the client translates.
PlayerFrame = CreateFrame("Frame", "PlayerFrame", UIParent)
SECOND_ONELETTER_ABBR = "%d s"
BUFF_DURATION_WARNING_TIME = 60
GameFontNormalSmall = { GetFont = function() return "Fonts\\FRIZQT__.TTF", 10, "" end }
SPELL_TIME_REMAINING_SEC = "%d |4second:seconds; remaining"
HUD_EDIT_MODE_PLAYER_FRAME_LABEL = "Player Frame"
ACCEPT, CANCEL = "Accept", "Cancel"
CONFIRM_POPUP_DONT_SHOW_AGAIN = "Don't show this again"
C_Texture = {
    GetAtlasInfo = function(atlas)
        if atlas == "CircleMask" then
            return { file = "Interface/Common/CommonMaskCircle", leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 }
        end
    end,
}
RESIST, IMMUNE = "Resist", "Immune"
CombatFeedbackText = { RESIST = RESIST, IMMUNE = IMMUNE }
-- Returns whether it will play, as the game does; M.silentSounds[id] will not.
M.silentSounds = {}
function PlaySound(id, channel)
    assert(type(id) == "number")
    if M.silentSounds[id] then
        return false
    end
    M.sounds[#M.sounds + 1] = id
    return true, #M.sounds
end
-- The user's sound files there, by path (M.files[path] = true). As in game
-- (2026-12-07), one there plays and gives true and a handle, one missing
-- nil; StopSound stops one, heard not at all.
M.files, M.filesPlayed, M.stopped = {}, {}, {}
function PlaySoundFile(path, channel)
    assert(type(path) == "string" and channel == "Master", "bad PlaySoundFile args")
    if not M.files[path] then
        return nil
    end
    M.filesPlayed[#M.filesPlayed + 1] = path
    return true, 1000 + #M.filesPlayed
end
function StopSound(handle)
    assert(type(handle) == "number", "StopSound takes a handle")
    M.stopped[#M.stopped + 1] = handle
end

C_Timer = { After = function(delay, fn) M.timers[#M.timers + 1] = { at = M.time + delay, fn = fn } end }
-- Metadata comes from the real TOC.
C_AddOns = {
    GetAddOnMetadata = function(name, field)
        assert(name == "HunterTrapTimer", "metadata of another addon")
        return SOURCES["HunterTrapTimer.toc"]:match("## " .. field .. ": ([^\r\n]+)")
    end,
}
C_CombatLog = { IsCombatLogRestricted = function() return true end }
function GetBuildInfo() return "1.60.1", "70205", "Oct 1 2026", 16001 end
function GetLocale() return M.locale or "enUS" end
function InCombatLockdown() return M.combat end
function UnitAffectingCombat(unit) return unit == "player" and M.combat or false end

Settings = {
    RegisterCanvasLayoutCategory = function(frame, name)
        local c = { frame = frame, name = name, GetID = function() return 1 end }
        M.mainCategory = c
        return c
    end,
    RegisterAddOnCategory = function(c) M.addonCategory = c end,
    RegisterCanvasLayoutSubcategory = function(parent, frame, name)
        assert(parent == M.mainCategory, "a subcategory of another category")
        local c = { frame = frame, name = name }
        M.subcategories[#M.subcategories + 1] = c
        return c
    end,
    OpenToCategory = function() M.openedOptions = true end,
}
SettingsPanel = { IsShown = function() return M.openedOptions == true end }

-- Units and spells ---------------------------------------------------------------

M.class = "HUNTER"
local CLASS_NAMES = { HUNTER = "Hunter", MAGE = "Mage" }
function UnitClass(unit) return CLASS_NAMES[M.class], M.class, 3 end
function UnitName(unit)
    if unit == "player" then return "Tester", nil end
    local u = M.units[unit]
    if u and u.secretName then return SECRET, nil end
    return u and u.name, nil
end
function UnitGUID(unit) local u = M.units[unit] return u and (u.secretGUID and SECRET or u.guid) end
function UnitCanAttack(_, unit) local u = M.units[unit] return u ~= nil and not u.friendly end
function UnitIsDead(unit) local u = M.units[unit] return u ~= nil and u.dead == true end
-- The hunter's groups: inGroup, a party (or raid) of their own; inRaid, a
-- raid; instanceGroup, a group the game made for an instance; and whether
-- they are in a dungeon, raid or battleground (inInstance).
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
function IsInGroup(category)
    if category == LE_PARTY_CATEGORY_HOME then return M.inGroup == true end
    if category == LE_PARTY_CATEGORY_INSTANCE then return M.instanceGroup == true end
    return M.inGroup == true or M.instanceGroup == true
end
function IsInRaid(category)
    assert(category == LE_PARTY_CATEGORY_HOME, "IsInRaid: which group")
    return M.inRaid == true
end
function IsInInstance() return M.inInstance == true, M.inInstance and "party" or "none" end
-- What the addon writes in chat: "PARTY: text".
local CHAT_TYPES = { SAY = true, PARTY = true, RAID = true, INSTANCE_CHAT = true }
C_ChatInfo = {
    SendChatMessage = function(message, chatType)
        assert(type(message) == "string" and CHAT_TYPES[chatType], "bad SendChatMessage")
        M.chat[#M.chat + 1] = chatType .. ": " .. message
    end,
}
-- A unit made with isPlayer or isPet is the player or the pet under another name.
function UnitIsUnit(a, b)
    if a == b then return true end
    local u = M.units[a]
    return u ~= nil and (b == "player" and u.isPlayer == true or b == "pet" and u.isPet == true)
end

M.spellNames = {
    [1499] = "Freezing Trap", [14310] = "Freezing Trap", [14311] = "Freezing Trap", [99001] = "Freezing Trap",
    [13795] = "Immolation Trap", [14302] = "Immolation Trap", [13809] = "Frost Trap", [13813] = "Explosive Trap",
    [3355] = "Freezing Trap Effect", [14309] = "Freezing Trap Effect", [13797] = "Immolation Trap Effect",
    [13810] = "Frost Trap Aura", [13812] = "Explosive Trap Effect",
    [75] = "Auto Shot", [14282] = "Arcane Shot", [3044] = "Arcane Shot", [17253] = "Bite", [16827] = "Claw",
    [2973] = "Raptor Strike", [14261] = "Raptor Strike", [1978] = "Serpent Sting", [13550] = "Serpent Sting",
    [26177] = "Charge", [1543] = "Flare",
}
C_Spell = {
    GetSpellName = function(id) return M.spellNames[id] end,
    GetSpellTexture = function(id) return M.spellNames[id] and ("icon:" .. id) or nil end,
    GetSpellSubtext = function(id) return ({ [1499] = "Rank 1", [14311] = "Rank 3" })[id] or "" end,
    GetSpellCooldown = function(id)
        if M.combat then return { startTime = SECRET, duration = SECRET, isEnabled = true, isActive = true, modRate = 1 } end
        return { startTime = 0, duration = 0, isEnabled = true, isActive = false, modRate = 1 }
    end,
}
-- Crowd control by the client's own list: Freezing Trap's effect, of the traps.
function C_Spell.IsSpellCrowdControl(id) return id == 3355 or id == 14308 or id == 14309 end
function IsPlayerSpell(id) return M.known[id] == true end
function GetNumTotemSlots() return 4 end
function GetTotemInfo(slot) return false, "", 0, 0, 0 end

-- A bitfield CVar's value is raw bytes, a control byte among them: build
-- 70938 gave "\2G" for nameplateEnemyNpcAuraDisplay. Its bits are read with
-- GetCVarBitfield, as Blizzard's nameplates do (M.cvarBits).
M.cvars = { nameplateEnemyNpcAuraDisplay = "\2G", nameplateShowAllPersonalAuras = "0", enableFloatingCombatText = "0",
    Sound_EnableAllSound = "1" }
M.cvarBits = { nameplateEnemyNpcAuraDisplay = { true, true, true } }
C_CVar = {
    GetCVar = function(name) return M.cvars[name] end,
    GetCVarBitfield = function(name, index)
        assert(type(index) == "number", "GetCVarBitfield needs an index")
        return M.cvarBits[name][index] or false
    end,
}
-- Blizzard's nameplates, by unit token (M.Plate).
M.plates = {}
C_NamePlate = { GetNamePlateForUnit = function(unit) return M.plates[unit] end }
-- A Blizzard nameplate for token whose aura lists show this many icons each
-- (nil: the list is hidden). Each list also holds a hidden icon, as one the
-- nameplate released.
function M.Plate(token, yours, crowdControl, buffs)
    local auras = CreateFrame("Frame")
    local function List(count)
        local list = CreateFrame("Frame", nil, auras)
        list.shown = count ~= nil
        for i = 1, (count or 0) + 1 do
            CreateFrame("Frame", nil, list).shown = i <= (count or 0)
        end
        return list
    end
    auras.DebuffListFrame, auras.CrowdControlListFrame, auras.BuffListFrame = List(yours), List(crowdControl), List(buffs)
    M.plates[token] = { UnitFrame = { AurasFrame = auras } }
end

-- M.units[token].auras = { { spellId, sourceUnit, isFromPlayerOrPlayerPet, duration, expirationTime, icon, name } }
-- An aura with secret = true reads as secret; while M.aurasSecret, every
-- query by spell ID finds nothing (RequiresNonSecretAura).
C_UnitAuras = {
    GetUnitAuraBySpellID = function(unit, spellID)
        assert(type(unit) == "string" and type(spellID) == "number", "bad GetUnitAuraBySpellID args")
        if M.aurasSecret then return nil end
        local u = M.units[unit]
        for _, aura in ipairs(u and u.auras or {}) do
            if aura.spellId == spellID then return aura.secret and SECRET or aura end
        end
    end,
    GetAuraDataByIndex = function(unit, index, filter)
        local u = M.units[unit]
        local aura = u and u.auras and u.auras[index]
        if aura and (aura.secret or M.aurasSecret) then return SECRET end
        return aura
    end,
    -- PLAYER: auras of the player's; CROWD_CONTROL: auras made with cc = true.
    GetUnitAuraInstanceIDs = function(unit, filter)
        if M.aurasSecret then error("Auras cannot be accessed when secret while tainted") end
        local ids = {}
        for _, aura in ipairs(M.units[unit] and M.units[unit].auras or {}) do
            if (not filter:find("PLAYER") or aura.isFromPlayerOrPlayerPet) and (not filter:find("CROWD_CONTROL") or aura.cc) then
                ids[#ids + 1] = aura.auraInstanceID
            end
        end
        return ids
    end,
    IsAuraFilteredOutByInstanceID = function(unit, id, filter)
        for _, aura in ipairs(M.units[unit].auras) do
            if aura.auraInstanceID == id then return filter:find("CROWD_CONTROL") ~= nil and not aura.cc end
        end
        return true
    end,
    GetAuraDuration = function() return {} end,
    GetPlayerAuraBySpellID = function(spellID)
        return C_UnitAuras.GetUnitAuraBySpellID("player", spellID)
    end,
}
-- What the combat text shows is secret; only its type is not. The client
-- sends it only about the unit SetActiveUnit set, none until then: Blizzard's
-- combat text, which sets it, loads only with "Show combat text" on, off here.
M.combatTextUnit = nil
C_CombatText = {
    GetCurrentEventInfo = function() return SECRET end,
    GetActiveUnit = function() return M.combatTextUnit end,
    SetActiveUnit = function(unit)
        assert(unit == "player" or unit == "vehicle" or M.units[unit], "SetActiveUnit: not a unit token")
        M.combatTextUnit = unit
    end,
}
C_Secrets = {
    HasSecretRestrictions = function() return true end,
    ShouldAurasBeSecret = function() return M.aurasSecret end,
    ShouldCooldownsBeSecret = function() return M.combat end,
    ShouldSpellAuraBeSecret = function() return M.aurasSecret end,
    ShouldSpellCooldownBeSecret = function() return M.combat end,
    GetSpellAuraSecrecy = function() return 1 end,
    GetSpellCastSecrecy = function() return 0 end,
    GetSpellCooldownSecrecy = function() return 1 end,
}

-- Test helpers -------------------------------------------------------------------

function M.AddUnit(token, u) u.auras = u.auras or {}; u.guid = u.guid or ("Creature-" .. token); M.units[token] = u end
-- An aura put on a unit now, by the player unless source says otherwise.
M.lastInstanceID = 0
function M.AddAura(token, spellID, duration, opts)
    opts = opts or {}
    M.lastInstanceID = M.lastInstanceID + 1
    local aura = {
        spellId = spellID, name = M.spellNames[spellID], icon = "icon:" .. spellID,
        sourceUnit = opts.source or "player", isFromPlayerOrPlayerPet = opts.source == nil or opts.fromPlayer == true,
        duration = duration, expirationTime = (opts.appliedAt or M.time) + duration, secret = opts.secret,
        auraInstanceID = M.lastInstanceID, cc = spellID == 3355 or spellID == 14308 or spellID == 14309,
    }
    table.insert(M.units[token].auras, aura)
    M.Fire("UNIT_AURA", token, { isFullUpdate = false, addedAuras = { aura } })
    return aura
end
function M.RemoveAura(token, spellID)
    local auras = M.units[token].auras
    for i = #auras, 1, -1 do
        if auras[i].spellId == spellID then table.remove(auras, i) end
    end
    M.Fire("UNIT_AURA", token, { isFullUpdate = false, removedAuraInstanceIDs = { 1 } })
end
-- An aura added to a unit in combat: the update lists it, but secret.
function M.HiddenAura(token)
    M.Fire("UNIT_AURA", token, { isFullUpdate = false, addedAuras = SECRET })
end
function M.Damage(token, amount)
    M.Fire("UNIT_COMBAT", token, "WOUND", "", amount or 50, 1)
end
-- The hunter casts a spell. As in the game (/htt probe, 2026-11-16), its
-- global cooldown fires SPELL_UPDATE_COOLDOWN with its ID just before
-- UNIT_SPELLCAST_SENT, and its own cooldown again once it went off.
function M.Cast(spellID)
    M.Fire("SPELL_UPDATE_COOLDOWN", spellID)
    M.Fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", spellID)
    M.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", spellID)
    M.Fire("SPELL_UPDATE_COOLDOWN", spellID)
end
-- A trap goes, sprung or run out: the client fires SPELL_UPDATE_COOLDOWN with
-- its spell ID. A Freezing Trap that catches an enemy gives the hunter an
-- aura first (the combat text's SPELL_AURA_START), and fires the event for
-- spell 1324500 too; opts.aura or opts.hold false leaves either out.
local FREEZING = { [1499] = true, [14310] = true, [14311] = true, [99001] = true }
-- The hunter's combat text, of the type kind: sent only about the active
-- unit, the hunter's.
function M.CombatText(kind)
    if M.combatTextUnit == "player" then
        M.Fire("COMBAT_TEXT_UPDATE", kind)
    end
end
function M.Spring(spellID, opts)
    opts = opts or {}
    if FREEZING[spellID] and opts.aura ~= false then
        M.CombatText("SPELL_AURA_START")
    end
    if FREEZING[spellID] and opts.hold ~= false then
        M.Fire("SPELL_UPDATE_COOLDOWN", 1324500)
    end
    M.Fire("SPELL_UPDATE_COOLDOWN", spellID)
end
-- An aura of the hunter's fades: the frozen enemy broke free, or not.
function M.AuraFades(harmful)
    M.CombatText(harmful and "SPELL_AURA_END_HARMFUL" or "SPELL_AURA_END")
end
