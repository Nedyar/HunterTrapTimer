-- Options.lua: the settings page under Options > AddOns > Hunter Trap Timer.
local _, ns = ...
local L = ns.L

local Options = {}
ns.Options = Options

local refreshers = {}   -- functions that copy the settings into the widgets
local category

function Options.Refresh()
    for _, refresh in ipairs(refreshers) do
        refresh()
    end
end

local function Set(key, value)
    ns.db[key] = value
    ns.SettingsChanged()
end

-- Buttons grow to fit their text, which is longer in some languages.
local function FitButton(button, minWidth)
    button:SetWidth(math.max(minWidth, math.ceil(button:GetFontString():GetStringWidth()) + 24))
end

-- anchor: where the tooltip goes (GameTooltip:SetOwner), to the right of the
-- widget if not given.
local function SetTooltip(widget, title, text, anchor)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        if text then
            GameTooltip:AddLine(text, 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- Widgets ---------------------------------------------------------------------

local function CreateHeader(page, text, x, y, width)
    local label = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("TOPLEFT", x, y)
    label:SetText(text)
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetSize(width, 1)
    line:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
end

-- A checkbox bound to a boolean setting.
local function CreateOption(page, x, y, key, label, tooltip)
    local box = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    box:SetSize(24, 24)
    box:SetPoint("TOPLEFT", x, y)
    box.Text:SetFontObject("GameFontHighlight")
    box.Text:SetText(label)
    -- Clicking the label toggles the box too.
    box:SetHitRectInsets(0, -(box.Text:GetStringWidth() + 4), 0, 0)
    box:SetScript("OnClick", function(self)
        Set(key, self:GetChecked() and true or false)
    end)
    if tooltip then
        SetTooltip(box, label, tooltip)
    end
    refreshers[#refreshers + 1] = function()
        box:SetChecked(ns.db[key])
    end
end

local function CreateSlider(page, x, y, width, key, label, format)
    local low, high, step = unpack(ns.LIMITS[key])
    local slider = CreateFrame("Slider", nil, page, "UISliderTemplateWithLabels")
    slider:SetPoint("TOPLEFT", x, y)
    slider:SetSize(width, 17)
    slider:SetMinMaxValues(low, high)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    slider.Low:SetText(format(low))
    slider.High:SetText(format(high))
    local function ShowValue(value)
        slider.Text:SetText(("%s: |cffffffff%s|r"):format(label, format(value)))
    end
    slider:SetScript("OnValueChanged", function(_, value, userInput)
        value = ns.Snap(value, low, high, step)
        ShowValue(value)
        if userInput and value ~= ns.db[key] then
            Set(key, value)
        end
    end)
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(self, delta)
        local value = ns.Snap(ns.db[key] + delta * step, low, high, step)
        if value ~= ns.db[key] then
            self:SetValue(value)
            Set(key, value)
        end
    end)
    refreshers[#refreshers + 1] = function()
        slider:SetValue(ns.db[key])
        ShowValue(ns.db[key])
    end
end

-- A label followed by radio buttons on one line, bound to a setting; onPick,
-- if given, follows a choice. ask(value, apply), if given, decides whether a
-- choice goes through: it calls apply() for it to. Returns the label, which
-- the buttons follow.
local function CreateChoice(page, x, y, key, label, choices, onPick, ask)
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    title:SetPoint("TOPLEFT", x, y)
    title:SetText(label)
    local buttons = {}
    local function Refresh()
        for _, button in ipairs(buttons) do
            button:SetChecked(ns.db[key] == button.value)
        end
    end
    for i, choice in ipairs(choices) do
        local button = CreateFrame("CheckButton", nil, page, "UIRadioButtonTemplate")
        if i == 1 then
            button:SetPoint("LEFT", title, "RIGHT", 10, 0)
        else
            button:SetPoint("LEFT", buttons[i - 1].text, "RIGHT", 14, 0)
        end
        button.text:SetFontObject("GameFontHighlightSmall")
        button.text:SetText(choice.text)
        button:SetHitRectInsets(0, -(button.text:GetStringWidth() + 5), 0, 0)
        button.value = choice.value
        button:SetScript("OnClick", function(self)
            local function Apply()
                Set(key, self.value)
                Refresh()
                if onPick then
                    onPick(self.value)
                end
            end
            if ask then
                -- The buttons show the setting until the choice goes through.
                Refresh()
                ask(self.value, Apply)
            else
                Apply()
            end
        end)
        if choice.tooltip then
            SetTooltip(button, choice.text, choice.tooltip)
        end
        buttons[i] = button
    end
    refreshers[#refreshers + 1] = Refresh
    return title
end

local function CreateButton(page, text, onClick)
    local button = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    button:SetHeight(22)
    button:SetText(text)
    FitButton(button, 120)
    button:SetScript("OnClick", onClick)
    return button
end

local function Seconds(value)
    if value == 0 then
        return L["Off"]
    end
    return L["%d s"]:format(value)
end

-- The page ------------------------------------------------------------------

local function CreatePage()
    local page = CreateFrame("Frame")
    page:Hide()
    -- Called by the settings panel whenever it shows the page.
    function page:OnRefresh()
        Options.Refresh()
    end

    local heading = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 16, -16)
    heading:SetText("Hunter Trap Timer")
    local intro = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    intro:SetWidth(620)
    intro:SetJustifyH("LEFT")
    intro:SetText(L["Shows how long your traps stay armed: 60 seconds, unless something steps on them. WoW Forever hides the combat log from addons, but the game still tells them when your trap springs, however far away you are."])

    CreateHeader(page, L["Icon"], 16, -110, 620)
    CreateOption(page, 16, -134, "locked", L["Lock the icon"],
        L["Unlocked, the icon stays on screen and can be dragged with the mouse."])
    -- The player frame's name is the client's own, as Edit Mode shows it.
    local playerFrame = HUD_EDIT_MODE_PLAYER_FRAME_LABEL or "Player Frame"
    CreateChoice(page, 20, -170, "position", L["Position"], {
        { value = "player", text = L["Under the %s"]:format(playerFrame),
            tooltip = L["Under your portrait, clear of your pet's frame. It follows the %s when Edit Mode moves it."]:format(playerFrame) },
        { value = "free", text = L["Free"],
            tooltip = L["Where you drag it while the icon is unlocked."] },
    })
    CreateChoice(page, 20, -196, "shape", L["Shape"], {
        { value = "round", text = L["Round, like a totem"] },
        { value = "square", text = L["Square"] },
    })
    CreateChoice(page, 20, -222, "seconds", L["Seconds"], {
        { value = "below", text = L["Below the icon"] },
        { value = "center", text = L["On the icon"] },
    })
    CreateSlider(page, 24, -262, 220, "iconSize", L["Icon size"], function(value)
        return ("%d"):format(value)
    end)
    local test = CreateButton(page, L["Test"], function()
        ns.Traps.Test()
    end)
    test:SetPoint("TOPLEFT", 20, -300)
    SetTooltip(test, L["Test"], L["Shows a fire trap and a frost trap that run out in 20 and 15 seconds."])
    local center = CreateButton(page, L["Reset position"], function()
        ns.db.position, ns.db.x, ns.db.y = ns.DEFAULTS.position, ns.DEFAULTS.x, ns.DEFAULTS.y
        ns.SettingsChanged()
        Options.Refresh()
    end)
    center:SetPoint("LEFT", test, "RIGHT", 8, 0)

    CreateHeader(page, L["Warning before it runs out"], 16, -350, 620)
    CreateSlider(page, 24, -394, 220, "warnSeconds", L["Seconds left"], Seconds)
    CreateOption(page, 16, -432, "warnFlash", L["Flash the icon"])

    CreateHeader(page, L["After a trap springs"], 16, -472, 620)
    CreateOption(page, 16, -496, "showEffects", L["Show how long its effect lasts"],
        L["The trap's icon stays and counts down its effect, however far away you are: Freezing Trap's freeze until the enemy breaks free, Immolation Trap's burn until the enemy it burns dies or you leave combat, and the fire of Explosive Trap and the ice of Frost Trap for their 20 and 30 seconds. Another of your buffs fading during a freeze ends it early, as the game does not tell them apart."])

    -- The sounds and the chats have pages of their own (CreateMomentsPage).
    local hint = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 16, -540)
    hint:SetText(L["Each trap's sounds and chat announcements are on the pages under this one."])

    return page
end

-- The sounds page -----------------------------------------------------------

-- The sounds' names in the options, but the alarm clocks'.
local SOUND_NAMES = {
    raidWarning = L["Raid warning"],
    bossEmote = L["Boss emote"],
    bossWhisper = L["Boss whisper"],
    readyCheck = L["Ready check"],
    whisper = L["Whisper"],
    toast = L["Notification"],
    trapReady = L["Trap ready"],
    mapPing = L["Map ping"],
    questComplete = L["Quest complete"],
    autoQuest = L["Quest complete (auto)"],
    worldQuest = L["World quest complete"],
    pvpWarning = L["PvP warning"],
    pvpQueue = L["Battleground ready"],
    roleCheck = L["Role check"],
    countdown = L["Countdown"],
    countdownEnd = L["Countdown end"],
    gmChat = L["GM chat"],
    epicLoot = L["Epic loot"],
    legendaryLoot = L["Legendary loot"],
    bossDefeated = L["Raid boss defeated"],
}

-- A sound's name in the options.
local function SoundName(key)
    if key:find("^alarm%d$") then
        return L["Alarm clock %d"]:format(tonumber(key:match("%d")))
    end
    return SOUND_NAMES[key] or L["None"]
end

-- The sounds to choose from: { key, text }.
local function SoundChoices()
    local choices = {}
    for _, sound in ipairs(ns.SOUNDS) do
        choices[#choices + 1] = { key = sound.key, text = SoundName(sound.key) }
    end
    return choices
end

-- The chats to choose from: { key, text, tooltip }, by the game's own slash
-- commands for them (the user, 2026-12-07; GlobalStrings: SLASH_SAY*,
-- SLASH_PARTY*, SLASH_RAID*, SLASH_INSTANCE_CHAT*).
local function ChatChoices()
    return {
        { key = "none", text = L["None"] },
        { key = "say", text = L["/say"], tooltip = L["Writes in /say only inside dungeons, raids and battlegrounds (a limitation of the game itself)."] },
        { key = "party", text = L["/party"] },
        { key = "raid", text = L["/raid"] },
        { key = "instance", text = L["/instance"] },
    }
end

-- A moment's title, at the top of its column, as its chat message says it
-- (the user, 2026-12-07).
local function MomentTitle(moment)
    if moment == "placed" then
        return L["Placed / launched"]
    elseif moment == "warn" then
        return L["About to expire"]
    elseif moment == "expired" then
        return L["Expired"]
    elseif moment == "sprung" then
        return L["Triggered"]
    elseif moment == "early" then
        return L["Dispelled"]
    elseif moment == "soon" then
        return L["Effect about to end"]
    end
    return L["Effect ended"]
end

-- What the moment is, in its title's tooltip (the user, 2026-12-07).
local function MomentTooltip(moment)
    if moment == "placed" then
        return L["When you put the trap down, or cast Flare."]
    elseif moment == "warn" then
        return L["When the trap, or Flare's light, is about to run out: as many seconds before as the warning on the main page says. Never with the warning off."]
    elseif moment == "expired" then
        return L["When the trap, or Flare's light, runs out of time, or the game takes the trap away from you gone too far."]
    elseif moment == "sprung" then
        return L["When something steps on the trap and it springs."]
    elseif moment == "early" then
        return L["When the trap's effect ends before its time: the frozen enemy breaks free, or the enemies it burns die or you leave combat."]
    elseif moment == "soon" then
        return L["When the trap's effect is about to end: as many seconds before as the warning on the main page says. Never with the warning off."]
    end
    return L["When the trap's effect has lasted its whole time."]
end

-- A column's title, with its tooltip right above it, from its left edge (to
-- its right, it stood over the next column's title: the user, 2026-12-07).
local function CreateMomentTitle(page, x, y, width, moment)
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", x, y)
    title:SetWidth(width)
    title:SetJustifyH("LEFT")
    title:SetText(MomentTitle(moment))
    local hover = CreateFrame("Frame", nil, page)
    hover:SetPoint("TOPLEFT", title, "TOPLEFT")
    hover:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT")
    hover:EnableMouse(true)
    SetTooltip(hover, MomentTitle(moment), MomentTooltip(moment), "ANCHOR_TOPLEFT")
    return hover
end

-- A dropdown bound to one moment of a row in ns.db[store] ("sounds" or
-- "chats"), out of choices; onPick(key) follows a choice.
local function CreateMomentChoice(page, x, y, width, store, row, moment, choices, onPick)
    local dropdown = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
    dropdown:SetWidth(width)
    dropdown:SetPoint("TOPLEFT", x, y)
    dropdown:SetupMenu(function(_, root)
        local function IsSelected(key)
            return ns.db[store][row][moment] == key
        end
        local function SetSelected(key)
            ns.SetMoment(store, row, moment, key)
            if onPick then
                onPick(key)
            end
        end
        for _, choice in ipairs(choices) do
            local entry = root:CreateRadio(choice.text, IsSelected, SetSelected, choice.key)
            if choice.tooltip and entry.SetTitleAndTextTooltip then
                entry:SetTitleAndTextTooltip(choice.text, choice.tooltip)
            end
        end
    end)
    refreshers[#refreshers + 1] = function()
        dropdown:GenerateMenu()
    end
    return dropdown
end

-- A box beside a warning's sound, at x, y: whether it repeats with each new
-- second the icon shows (the user, 2026-12-07: beside the sounds it applies
-- to, each row its own).
local function CreateRepeatBox(parent, x, y, row, moment)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(24, 24)
    box:SetPoint("TOPLEFT", x, y)
    box:SetScript("OnClick", function(self)
        ns.SetMoment("repeats", row, moment, self:GetChecked() and true or false)
        Options.Refresh()
    end)
    SetTooltip(box, L["Repeat every second"],
        L["The sound plays again with each new second the icon shows, down to 1."])
    refreshers[#refreshers + 1] = function()
        box:SetChecked(ns.db.repeats[row][moment])
    end
end

-- The rows' names, as the client gives them, but the traps' row's.
local function RowName(row)
    if row == "traps" then
        return L["All traps"]
    end
    local trap = ns.Traps.FLARE.key == row and ns.Traps.FLARE or nil
    for _, one in ipairs(ns.Traps.LIST) do
        trap = one.key == row and one or trap
    end
    return ns.Plain(C_Spell.GetSpellName(trap.spells[1])) or row
end

-- Tables, one per block of moments: a row for each of rows (ns.ROW_MOMENTS
-- keys) that has one of them, a column for each (the user, 2026-12-07: rows
-- the traps, columns the moments; seven columns of dropdowns are too wide
-- for the page, so they go in two tables). They are in a frame of their
-- own, its top left corner below anchor and at the page's left edge. opts:
-- as CreateMomentsPage's.
local function CreateTables(page, opts, rows, anchor)
    local tables = CreateFrame("Frame", nil, page)
    tables:SetSize(640, 420)
    tables:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -20, -16)
    local y = 0
    for _, moments in ipairs(opts.blocks) do
        for column, moment in ipairs(moments) do
            CreateMomentTitle(tables, 190 + (column - 1) * opts.step + 4, y, opts.width - 4, moment)
        end
        y = y - 40
        for _, row in ipairs(rows) do
            local has = ns.ROW_MOMENTS[row]
            local any = false
            for _, moment in ipairs(moments) do
                any = any or has[moment] == true
            end
            if any then
                local name = tables:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
                name:SetPoint("TOPLEFT", 20, y - 6)
                name:SetWidth(166)
                name:SetJustifyH("LEFT")
                name:SetText(RowName(row))
                for column, moment in ipairs(moments) do
                    if has[moment] then
                        -- A warning's sound has its repeat box at the end of
                        -- its column.
                        local x = 190 + (column - 1) * opts.step
                        local repeats = opts.repeats and ns.REPEAT_MOMENTS[moment]
                        CreateMomentChoice(tables, x, y, repeats and opts.width - 26 or opts.width, opts.store,
                            row, moment, opts.choices, opts.onPick)
                        if repeats then
                            CreateRepeatBox(tables, x + opts.width - 24, y - 1, row, moment)
                        end
                    end
                end
                y = y - 34
            end
        end
        y = y - 18
    end
    return tables
end

-- Asks text over a page, with Accept and Cancel; onAccept follows Accept.
-- The dialog is the addon's own frame in the game's dialog border, not one
-- of the game's popups, which an addon would taint. It goes, unanswered,
-- with its page.
local function Confirm(page, text, onAccept)
    local dialog = page.confirm
    if not dialog then
        dialog = CreateFrame("Frame", nil, page)
        dialog:SetSize(380, 140)
        dialog:SetPoint("CENTER")
        dialog:SetFrameStrata("FULLSCREEN_DIALOG")
        dialog:EnableMouse(true)
        dialog.Border = CreateFrame("Frame", nil, dialog, "DialogBorderTemplate")
        dialog.Border:SetAllPoints()
        dialog.Text = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        dialog.Text:SetPoint("TOP", 0, -26)
        dialog.Text:SetWidth(340)
        dialog.Accept = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Accept:SetSize(120, 22)
        dialog.Accept:SetPoint("BOTTOM", -64, 20)
        dialog.Accept:SetText(ACCEPT)
        dialog.Cancel = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Cancel:SetSize(120, 22)
        dialog.Cancel:SetPoint("BOTTOM", 64, 20)
        dialog.Cancel:SetText(CANCEL)
        dialog.Cancel:SetScript("OnClick", function()
            dialog:Hide()
        end)
        page:SetScript("OnHide", function()
            dialog:Hide()
        end)
        page.confirm = dialog
    end
    dialog.Text:SetText(text)
    dialog.Accept:SetScript("OnClick", function()
        dialog:Hide()
        onAccept()
    end)
    dialog:Show()
end

-- A page of moments. opts: name, intro, store, same (the setting that gives
-- every trap the traps' row), repeats (the warnings' sounds have their
-- repeat boxes), lose (the warning that each trap's own will be lost),
-- blocks (lists of moments), choices, onPick, width and step (of the
-- columns).
local function CreateMomentsPage(opts)
    local page = CreateFrame("Frame")
    page:Hide()
    function page:OnRefresh()
        Options.Refresh()
    end

    local heading = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 16, -16)
    heading:SetText(opts.name)
    local intro = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    intro:SetWidth(620)
    intro:SetJustifyH("LEFT")
    intro:SetText(opts.intro)

    -- Above the tables, whether each trap has its own row or all of them
    -- one; Flare keeps its own either way (the user, 2026-12-07). Each way
    -- has its tables, and the other's hide. All the same gives every trap
    -- the one row's; should that lose what was chosen for a trap, it asks
    -- first (the user, 2026-12-07).
    local function Ask(value, apply)
        if value and ns.EachDiffers(opts.store) then
            Confirm(page, opts.lose, function()
                ns.MakeAllSame(opts.store)
                apply()
            end)
        else
            apply()
        end
    end
    local same = CreateChoice(page, 0, 0, opts.same, L["Traps"], {
        { value = true, text = L["All the same"], tooltip = L["One row for every trap. Flare keeps its own."] },
        { value = false, text = L["Individually"], tooltip = L["A row for each trap."] },
    }, Options.Refresh, Ask)
    same:ClearAllPoints()
    same:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 4, -14)
    local each = CreateTables(page, opts, ns.ROWS, same)
    local all = CreateTables(page, opts, ns.SAME_ROWS, same)
    refreshers[#refreshers + 1] = function()
        each:SetShown(not ns.db[opts.same])
        all:SetShown(ns.db[opts.same])
    end
    return page
end

-- The sounds page: a sound for every moment but the trap put down.
local function CreateSoundsPage()
    return CreateMomentsPage({
        name = L["Sounds"],
        intro = L["A sound for each moment of each trap and of Flare, none by default. The warnings come as many seconds before as the main page says. Choosing a sound plays it."],
        store = "sounds",
        same = "sameSounds",
        repeats = true,
        lose = L["Every trap will have the sounds of the All traps row, and the sounds you chose for each trap will be lost."],
        blocks = { { "warn", "expired", "sprung" }, { "early", "soon", "ended" } },
        choices = SoundChoices(),
        onPick = ns.PlaySound,
        width = 145,
        step = 155,
    })
end

-- The chat page: one chat, or none, for every moment.
local function CreateChatPage()
    return CreateMomentsPage({
        name = L["Chat announcements"],
        intro = L["Tells each moment of each trap and of Flare in the chat you choose, none by default. If you are not in the group of the chat you chose, it goes to the next one you are in: /instance, then /raid, then /party; in none, nothing is written."],
        store = "chats",
        same = "sameChats",
        lose = L["Every trap will have the chat announcements of the All traps row, and the ones you chose for each trap will be lost."],
        blocks = { { "placed", "warn", "expired", "sprung" }, { "early", "soon", "ended" } },
        choices = ChatChoices(),
        width = 110,
        step = 115,
    })
end

-- Setup -----------------------------------------------------------------------

function Options.Init()
    category = Settings.RegisterCanvasLayoutCategory(CreatePage(), "Hunter Trap Timer")
    Settings.RegisterAddOnCategory(category)
    Settings.RegisterCanvasLayoutSubcategory(category, CreateSoundsPage(), L["Sounds"])
    Settings.RegisterCanvasLayoutSubcategory(category, CreateChatPage(), L["Chat announcements"])
    Options.Refresh()
end

function Options.Open()
    -- Settings.OpenToCategory goes through a restricted call on this client, and
    -- the panel opens from an event, so success is checked a moment later.
    local ok = category and pcall(Settings.OpenToCategory, category:GetID())
    C_Timer.After(0.3, function()
        if not ok or not SettingsPanel:IsShown() then
            ns.Print(L["open the game menu, then Options > AddOns > Hunter Trap Timer."])
        end
    end)
end
