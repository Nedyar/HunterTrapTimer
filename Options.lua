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

-- Letters that sort as others, so that names sort as read.
local FOLD = {
    ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
    ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ñ"] = "n",
}

-- A text in lower case, with FOLD's letters folded: for sorting and searching.
local function Folded(text)
    text = text:lower()
    for from, to in pairs(FOLD) do
        text = text:gsub(from, to)
    end
    return text
end

-- Sorts a list of sounds by their names, as read; returns it.
local function SortSounds(list)
    local keys = {}
    for _, key in ipairs(list) do
        keys[key] = Folded(ns.SoundName(key))
    end
    table.sort(list, function(a, b)
        if keys[a] ~= keys[b] then
            return keys[a] < keys[b]
        end
        return a < b
    end)
    return list
end

-- A copy of a list.
local function Copied(list)
    local copy = {}
    for i, value in ipairs(list) do
        copy[i] = value
    end
    return copy
end

-- The sounds to choose from: none, then the user's library, by name.
local function SoundChoices()
    local choices = { { key = "none", text = L["None"] } }
    for _, key in ipairs(SortSounds(Copied(ns.db.library))) do
        choices[#choices + 1] = { key = key, text = ns.SoundName(key) }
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
-- "chats"), out of choices (a list, or a function giving it as the menu is
-- made); onPick(key) follows a choice. A long menu scrolls.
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
        if root.SetScrollMode then
            root:SetScrollMode(400)
        end
        for _, choice in ipairs(type(choices) == "function" and choices() or choices) do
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

-- A dialog over a page: the addon's own frame in the game's dialog border,
-- not one of the game's popups, which an addon would taint. It goes,
-- unanswered, with its page. Its text on top; Cancel closes it.
local function CreateDialog(page, width, height)
    local dialog = CreateFrame("Frame", nil, page)
    dialog:SetSize(width, height)
    dialog:SetPoint("CENTER")
    dialog:SetFrameStrata("FULLSCREEN_DIALOG")
    dialog:EnableMouse(true)
    dialog.Border = CreateFrame("Frame", nil, dialog, "DialogBorderTemplate")
    dialog.Border:SetAllPoints()
    dialog.Text = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    dialog.Text:SetPoint("TOP", 0, -26)
    dialog.Text:SetWidth(width - 40)
    dialog.Cancel = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
    dialog.Cancel:SetSize(120, 22)
    dialog.Cancel:SetText(CANCEL)
    dialog.Cancel:SetScript("OnClick", function()
        dialog:Hide()
    end)
    if not page.dialogs then
        page.dialogs = {}
        page:SetScript("OnHide", function()
            for _, one in ipairs(page.dialogs) do
                one:Hide()
            end
        end)
    end
    page.dialogs[#page.dialogs + 1] = dialog
    return dialog
end

-- Asks text over a page, with Accept and Cancel; onAccept follows Accept.
local function Confirm(page, text, onAccept)
    local dialog = page.confirm
    if not dialog then
        dialog = CreateDialog(page, 380, 140)
        dialog.Accept = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Accept:SetSize(120, 22)
        dialog.Accept:SetPoint("BOTTOM", -64, 20)
        dialog.Accept:SetText(ACCEPT)
        dialog.Cancel:SetPoint("BOTTOM", 64, 20)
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
        choices = SoundChoices,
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

-- The sound library page ----------------------------------------------------

local ROW_HEIGHT = 22

-- The sounds' categories (ns.SoundCategory), by their names.
local CATEGORY_NAMES = {
    alerts = L["Alerts"], interface = L["Interface"], loot = L["Loot and rewards"], quests = L["Quests"],
    pvp = L["PvP"], groups = L["Groups and dungeons"], professions = L["Professions"],
    talents = L["Talents and abilities"], appearance = L["Appearance and collections"], housing = L["Housing"],
    shop = L["Shop"], tradingPost = L["Trading Post"], garrison = L["Garrison"], legion = L["Legion"],
    bfa = L["Battle for Azeroth"], shadowlands = L["Shadowlands"], login = L["Login screen"], music = L["Music"],
    voice = L["Voice chat"], petBattles = L["Pet battles"], other = L["Other"], custom = L["Your own sounds"],
}

-- The categories of sounds, by their names, as read.
local function CategoriesOf(sounds)
    local categories, seen = {}, {}
    for _, key in ipairs(sounds) do
        local category = ns.SoundCategory(key)
        if not seen[category] then
            seen[category] = true
            categories[#categories + 1] = category
        end
    end
    table.sort(categories, function(a, b)
        return Folded(CATEGORY_NAMES[a]) < Folded(CATEGORY_NAMES[b])
    end)
    return categories
end

-- Asks a name of the user's own for a sound (the user, 2026-12-07: any
-- sound, in the library or not), its own name to begin with; onDone follows
-- Accept, or Default, which gives it back its own.
local function AskName(page, key, onDone)
    local dialog = page.rename
    if not dialog then
        dialog = CreateDialog(page, 420, 150)
        dialog.Edit = CreateFrame("EditBox", nil, dialog, "InputBoxTemplate")
        dialog.Edit:SetSize(320, 22)
        dialog.Edit:SetPoint("TOP", dialog.Text, "BOTTOM", 0, -12)
        dialog.Edit:SetAutoFocus(false)
        dialog.Edit:SetMaxLetters(ns.MAX_SOUND_NAME)
        dialog.Accept = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Accept:SetSize(120, 22)
        dialog.Accept:SetPoint("BOTTOM", -126, 20)
        dialog.Accept:SetText(ACCEPT)
        dialog.Default = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Default:SetSize(120, 22)
        dialog.Default:SetPoint("BOTTOM", 0, 20)
        dialog.Default:SetText(L["Default name"])
        dialog.Cancel:SetPoint("BOTTOM", 126, 20)
        dialog.Edit:SetScript("OnEnterPressed", function()
            dialog.Accept:Click()
        end)
        dialog.Edit:SetScript("OnEscapePressed", function()
            dialog:Hide()
        end)
        page.rename = dialog
    end
    dialog.Text:SetText(L["Name for %s"]:format(key))
    dialog.Edit:SetText(ns.SoundName(key))
    dialog.Accept:SetScript("OnClick", function()
        dialog:Hide()
        ns.SetSoundName(key, dialog.Edit:GetText())
        onDone()
    end)
    dialog.Default:SetScript("OnClick", function()
        dialog:Hide()
        ns.SetSoundName(key, nil)
        onDone()
    end)
    dialog:Show()
    dialog.Edit:SetFocus()
    dialog.Edit:HighlightText()
end

-- The rows of the sound lists made up, which the scroll boxes reuse.
local madeRows = setmetatable({}, { __mode = "k" })

-- Fills a row of a sound list with a sound: a button to hear it, its name
-- and its SOUNDKIT name (grey), then Rename and Add or Remove (inLibrary).
local function ShowSoundRow(page, row, key, inLibrary)
    if not madeRows[row] then
        madeRows[row] = true
        row.Play = CreateFrame("Button", nil, row)
        row.Play:SetSize(18, 18)
        row.Play:SetPoint("LEFT", 4, 0)
        local icon = row.Play:CreateTexture(nil, "ARTWORK")
        icon:SetAtlas("common-dropdown-icon-play")
        icon:SetAllPoints()
        row.Play:SetScript("OnClick", function()
            ns.PlaySound(row.key, true)
        end)
        SetTooltip(row.Play, L["Play"])
        row.Action = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.Action:SetSize(90, 20)
        row.Action:SetPoint("RIGHT", -2, 0)
        row.Rename = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.Rename:SetSize(90, 20)
        row.Rename:SetPoint("RIGHT", row.Action, "LEFT", -4, 0)
        row.Rename:SetText(L["Rename"])
        row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.Name:SetPoint("LEFT", row.Play, "RIGHT", 6, 0)
        row.Name:SetPoint("RIGHT", row.Rename, "LEFT", -6, 0)
        row.Name:SetJustifyH("LEFT")
        row.Name:SetWordWrap(false)
        -- The row lights up, as the auction house's do, while the mouse is
        -- over it or one of its buttons: which sound a button is for (the
        -- user, 2026-12-07).
        row.Lit = row:CreateTexture(nil, "BACKGROUND")
        row.Lit:SetAtlas("auctionhouse-ui-row-highlight")
        row.Lit:SetAllPoints()
        row.Lit:Hide()
        local function Light()
            row.Lit:Show()
        end
        local function Unlight()
            row.Lit:Hide()
        end
        -- The whole of a name too long for its row.
        row:SetScript("OnEnter", function(self)
            Light()
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetText(ns.SoundName(self.key), 1, 1, 1)
            GameTooltip:AddLine(ns.SoundSource(self.key), 0.5, 0.5, 0.5)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function()
            Unlight()
            GameTooltip:Hide()
        end)
        for _, button in ipairs({ row.Play, row.Rename, row.Action }) do
            button:HookScript("OnEnter", Light)
            button:HookScript("OnLeave", Unlight)
        end
    end
    row.key = key
    local text = ("%s  |cff808080(%s)|r"):format(ns.SoundName(key), ns.SoundSource(key))
    if ns.SoundMissing(key) then
        -- (the user, 2026-12-07: in red, after its file's name)
        text = ("%s  |cffff4040%s|r"):format(text, L["not found"])
    end
    row.Name:SetText(text)
    row.Action:SetText(inLibrary and L["Remove"] or L["Add"])
    row.Action:SetScript("OnClick", function()
        if not inLibrary then
            ns.AddToLibrary(key)
            Options.Refresh()
        elseif ns.SoundInUse(key) then
            -- (the user, 2026-12-07: warned, then those moments have none)
            Confirm(page, L["This sound is chosen on the Sounds page: removing it leaves those moments with no sound."],
                function()
                    ns.RemoveFromLibrary(key)
                    Options.Refresh()
                end)
        else
            ns.RemoveFromLibrary(key)
            Options.Refresh()
        end
    end)
    row.Rename:SetScript("OnClick", function()
        AskName(page, key, Options.Refresh)
    end)
end

-- A list of sounds on the library page, below y: its heading, the game's
-- search box (by name, its own or the game's) and a category filter, then
-- the sounds in the game's scroll box, height tall. source() gives the
-- sounds it may list. opts: plain (no search box nor filter), help() (what
-- an empty list says instead of No sounds, if anything). Returns its Draw,
-- to fill it again.
local function CreateSoundList(page, y, height, title, source, inLibrary, opts)
    opts = opts or {}
    CreateHeader(page, title, 16, y, 620)
    local category = "all"
    local Draw, search, filter
    if not opts.plain then
        search = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
        search:SetSize(250, 20)
        search:SetPoint("TOPLEFT", 24, y - 24)
        search:SetAutoFocus(false)
        search:HookScript("OnTextChanged", function()
            Draw()
        end)
        filter = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
        filter:SetWidth(220)
        filter:SetPoint("TOPLEFT", 290, y - 22)
        filter:SetupMenu(function(_, root)
            local function IsSelected(key)
                return category == key
            end
            local function SetSelected(key)
                category = key
                Draw()
            end
            root:CreateRadio(L["All categories"], IsSelected, SetSelected, "all")
            for _, one in ipairs(CategoriesOf(source())) do
                root:CreateRadio(CATEGORY_NAMES[one], IsSelected, SetSelected, one)
            end
        end)
    end
    local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", 16, y - (opts.plain and 24 or 50))
    inset:SetSize(620, height)
    local scrollBox = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 4, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", -18, 4)
    local scrollBar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView(0, 0, 0, 0, 0)
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", function(row, key)
        ShowSoundRow(page, row, key, inLibrary)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
    local empty = inset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    empty:SetPoint("TOP", 0, -16)
    empty:SetText(L["No sounds"])
    local help = inset:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    help:SetPoint("TOPLEFT", 12, -10)
    help:SetWidth(596)
    help:SetJustifyH("LEFT")
    help:Hide()
    function Draw()
        local query = Folded(search and search:GetText() or "")
        local shown = {}
        for _, key in ipairs(source()) do
            if (category == "all" or ns.SoundCategory(key) == category)
                and (query == "" or Folded(ns.SoundName(key)):find(query, 1, true)
                    or ns.SoundSource(key):lower():find(query, 1, true)) then
                shown[#shown + 1] = key
            end
        end
        scrollBox:SetDataProvider(CreateDataProvider(SortSounds(shown)),
            ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
        local helpText = #shown == 0 and opts.help and opts.help() or nil
        help:SetText(helpText or "")
        help:SetShown(helpText ~= nil)
        empty:SetShown(#shown == 0 and not helpText)
        if filter then
            filter:GenerateMenu()
        end
    end
    page.lists = page.lists or {}
    page.lists[#page.lists + 1] = { search = search, filter = filter, scrollBox = scrollBox, empty = empty, help = help }
    return Draw
end

-- Of sounds, those not in the library.
local function NotIn(sounds)
    local taken = {}
    for _, key in ipairs(ns.db.library) do
        taken[key] = true
    end
    local left = {}
    for _, key in ipairs(sounds) do
        if not taken[key] then
            left[#left + 1] = key
        end
    end
    return left
end

-- The sound library page (the user, 2026-12-07): the user's library, the
-- sounds the Sounds page offers, to hear, rename or remove; then the user's
-- own sound files not in it, or how to add some; then every named sound of
-- the game's not in it, to hear, rename or add. Shown, it looks again for
-- the user's files.
local function CreateLibraryPage()
    local page = CreateFrame("Frame")
    page:Hide()
    function page:OnRefresh()
        ns.FindCustomSounds()
        Options.Refresh()
    end
    local heading = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 16, -16)
    heading:SetText(L["Sound library"])
    local intro = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    intro:SetWidth(620)
    intro:SetJustifyH("LEFT")
    intro:SetText(L["Your library holds the sounds the Sounds page offers. Below, all the game's named sounds: hear them, add them, or give any of them a name of your own."])
    local drawLibrary = CreateSoundList(page, -84, 130, L["Your library"], function()
        return Copied(ns.db.library)
    end, true)
    -- With none of the user's files there, how to add some.
    local drawOwn = CreateSoundList(page, -276, 100, L["Your own sounds"], function()
        return NotIn(ns.CustomSounds())
    end, false, {
        plain = true,
        help = function()
            if #ns.CustomSounds() == 0 then
                -- (A file taken away stays till the game restarts: in
                -- game, 2026-12-07.)
                return L["Put your own sounds here: .ogg or .mp3 files named 1 to %d (1.ogg, 2.mp3…) in the folder %s, then reload the interface (/reload): the game finds them only on logging in or reloading. To remove one, delete its file and restart the game: a /reload is not enough, as the game keeps the files it found until then. Sounds under two seconds suit warnings best (under one second if you will repeat them for the countdowns)."]:format(
                    ns.CUSTOM_COUNT, "World of Warcraft\\_forever_\\Interface\\AddOns\\HunterTrapTimer_Sounds")
            end
        end,
    })
    local drawGame = CreateSoundList(page, -412, 130, L["Game sounds"], function()
        return NotIn(ns.AllSounds())
    end, false)
    refreshers[#refreshers + 1] = function()
        drawLibrary()
        drawOwn()
        drawGame()
    end
    return page
end

-- Missing files ---------------------------------------------------------------

-- On logging in, the user's files in the library that the game did not find
-- (the user, 2026-12-07): Remove takes them out of it, and off the moments
-- that play them; Cancel keeps them, marked "not found" in the list; Don't
-- show this again keeps them so, and they are not told again (the user,
-- 2026-12-07: those only). Told on a hunter only, whose traps play them.
-- The addon's own frame, not one of the game's popups, which an addon would
-- taint.
local function AskMissing()
    if not ns.isHunter then
        return
    end
    local missing = ns.MissingToTell()
    if #missing == 0 then
        return
    end
    local dialog = Options.missing
    if not dialog then
        dialog = CreateFrame("Frame", nil, UIParent)
        dialog:SetWidth(460)
        dialog:SetPoint("TOP", 0, -135)
        dialog:SetFrameStrata("DIALOG")
        dialog:EnableMouse(true)
        dialog.Border = CreateFrame("Frame", nil, dialog, "DialogBorderTemplate")
        dialog.Border:SetAllPoints()
        dialog.Title = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        dialog.Title:SetPoint("TOP", 0, -22)
        dialog.Title:SetText("Hunter Trap Timer")
        dialog.Text = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        dialog.Text:SetPoint("TOP", dialog.Title, "BOTTOM", 0, -12)
        dialog.Text:SetWidth(420)
        -- Three in a row: Remove, Don't show this again (the game's words
        -- for it), Cancel.
        dialog.Quiet = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Quiet:SetSize(120, 22)
        dialog.Quiet:SetPoint("BOTTOM", 0, 20)
        dialog.Quiet:SetText(CONFIRM_POPUP_DONT_SHOW_AGAIN)
        FitButton(dialog.Quiet, 120)
        dialog.Remove = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Remove:SetSize(120, 22)
        dialog.Remove:SetPoint("RIGHT", dialog.Quiet, "LEFT", -8, 0)
        dialog.Remove:SetText(L["Remove"])
        FitButton(dialog.Remove, 120)
        -- Cancel, not Accept: the text asks whether to remove them (the
        -- user, 2026-12-07).
        dialog.Cancel = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
        dialog.Cancel:SetSize(120, 22)
        dialog.Cancel:SetPoint("LEFT", dialog.Quiet, "RIGHT", 8, 0)
        dialog.Cancel:SetText(CANCEL)
        FitButton(dialog.Cancel, 120)
        dialog.Cancel:SetScript("OnClick", function()
            dialog:Hide()
        end)
        Options.missing = dialog
    end
    local names = {}
    for i, key in ipairs(missing) do
        names[i] = ("%s (%s)"):format(ns.SoundName(key), ns.SoundFile(key))
    end
    dialog.Text:SetText(L["These sounds of your own were not found: %s. Remove them from your library, and from the traps and the Flare that play them?"]:format(
        table.concat(names, ", ")))
    dialog:SetHeight(math.ceil(dialog.Text:GetStringHeight()) + 110)
    dialog.Remove:SetScript("OnClick", function()
        dialog:Hide()
        for _, key in ipairs(missing) do
            ns.RemoveFromLibrary(key)
        end
        Options.Refresh()
    end)
    dialog.Quiet:SetScript("OnClick", function()
        dialog:Hide()
        for _, key in ipairs(missing) do
            ns.db.quietMissing[key] = true
        end
    end)
    dialog:Show()
end

-- Setup -----------------------------------------------------------------------

function Options.Init()
    category = Settings.RegisterCanvasLayoutCategory(CreatePage(), "Hunter Trap Timer")
    Settings.RegisterAddOnCategory(category)
    Settings.RegisterCanvasLayoutSubcategory(category, CreateSoundsPage(), L["Sounds"])
    Settings.RegisterCanvasLayoutSubcategory(category, CreateLibraryPage(), L["Sound library"])
    Settings.RegisterCanvasLayoutSubcategory(category, CreateChatPage(), L["Chat announcements"])
    Options.Refresh()
    AskMissing()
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
