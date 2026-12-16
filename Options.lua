-- TotemSync: settings panel (Options > AddOns > TotemSync) and /tsync
local ADDON, ns = ...
local L = ns.L

-- bar orders offered in the dropdown (1 Fire, 2 Earth, 3 Water, 4 Air)
local ORDERS = { "2134", "1234", "1243", "2314" }

local function OrderLabel(order)
    local names = {}
    for d in order:gmatch("%d") do
        names[#names + 1] = L[ns.ELEMENT_NAMES[tonumber(d)]]
    end
    return table.concat(names, ", ")
end

local POSITIONS = {
    { "TOPLEFT", "Top left" }, { "TOP", "Top" }, { "TOPRIGHT", "Top right" }, { "RIGHT", "Right" },
    { "BOTTOMRIGHT", "Bottom right" }, { "BOTTOM", "Bottom" }, { "BOTTOMLEFT", "Bottom left" }, { "LEFT", "Left" },
}

local function OnChanged()
    ns.ApplyLayout()
    ns.UpdateAllBars()
    ns.UpdateVisibility()
    if ns.RefreshPlates then ns.RefreshPlates() end
    if ns.RebuildGroupDots then ns.RebuildGroupDots() end
    if ns.UpdateAlerts then ns.ApplyAlertLayout() ns.UpdateAlerts(true) end
end
ns.OnSettingsChanged = OnChanged

local function ResetPosition()
    ns.db.point = { unpack(ns.defaults.point) }
    OnChanged()
end

local function BuildPanel()
    local category, layout = Settings.RegisterVerticalLayoutCategory("TotemSync")
    local db, defaults = ns.db, ns.defaults

    local function Register(key, name)
        local default = defaults[key]
        local setting = Settings.RegisterAddOnSetting(category, ADDON .. "_" .. key, key, db, type(default), name, default)
        if setting.SetValueChangedCallback then
            setting:SetValueChangedCallback(OnChanged)
        elseif Settings.SetOnValueChangedCallback then
            Settings.SetOnValueChangedCallback(ADDON .. "_" .. key, OnChanged)
        end
        return setting
    end

    local function Header(text)
        if layout and CreateSettingsListSectionHeaderInitializer then
            pcall(function() layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text)) end)
        end
    end

    local function Slider(key, name, minV, maxV, step, tooltip)
        local options = Settings.CreateSliderOptions(minV, maxV, step)
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
        Settings.CreateSlider(category, Register(key, name), options, tooltip)
    end

    local function Checkbox(key, name, tooltip)
        Settings.CreateCheckbox(category, Register(key, name), tooltip)
    end

    local function Dropdown(key, name, list, tooltip)
        local function GetOptions()
            local container = Settings.CreateControlTextContainer()
            for _, item in ipairs(list) do container:Add(item[1], item[2]) end
            return container:GetData()
        end
        Settings.CreateDropdown(category, Register(key, name), GetOptions, tooltip)
    end

    local function Button(name, buttonText, onClick, tooltip)
        if layout and CreateSettingsButtonInitializer then
            pcall(function()
                layout:AddInitializer(CreateSettingsButtonInitializer(name, buttonText, onClick, tooltip, true))
            end)
        end
    end

    local orders = {}
    for _, o in ipairs(ORDERS) do orders[#orders + 1] = { o, OrderLabel(o) } end

    Header(L["Position"])
    Checkbox("locked", L["Lock position"], L["Untick to drag the bars with the mouse."])
    Button(L["Reset position"], L["Reset"], ResetPosition, L["Move the bars back to their default place."])
    Slider("scale", L["Scale"], 0.5, 3, 0.05, L["Scale of the whole bar group."])

    Header(L["Bars"])
    Slider("width", L["Bar width"], 6, 120, 1, L["Width of each bar in pixels."])
    Slider("height", L["Bar height"], 2, 30, 1, L["Height of each bar in pixels."])
    Slider("spacing", L["Spacing"], 0, 20, 1, L["Gap between bars."])
    Checkbox("vertical", L["Stack vertically"], L["Put the bars in a column instead of a row."])
    Dropdown("order", L["Bar order"], orders, L["Which element goes where."])
    Checkbox("showEmpty", L["Show empty slots"], L["Keep a dim outline for elements with no totem down."])
    Checkbox("durationFill", L["Drain with time left"], L["The bar empties as the totem runs out."])
    Dropdown("noBuffStyle", L["Totem up, no buff"], {
        { "dim", L["Dim with red outline"] },
        { "red", L["Solid red"] },
        { "shadow", L["Shadowed"] },
        { "gray", L["Grayscale"] },
    }, L["How a bar looks when the totem is down but its buff isn't on you."])
    Checkbox("rangeEstimate", L["Estimate range in combat"],
        L["Open world only: when the game hides your buffs in combat, guess from how far you are from where you dropped the totem."])
    Checkbox("barSpark", L["Tick spark on bars"],
        L["A spark runs along the bar of pulsing totems and resets on each pulse."])

    Header(L["Nameplates"])
    Checkbox("plateSpark", L["Tick spark on nameplates"],
        L["A tick bar above your pulsing totems. Needs friendly totem nameplates; open world only."])
    Checkbox("plateFullWidth", L["Nameplate bar: full width"],
        L["Span the whole nameplate. Turn off to use the width below."])
    Slider("plateWidth", L["Nameplate bar width"], 16, 160, 1)
    Slider("plateHeight", L["Nameplate bar height"], 2, 20, 1)
    Slider("plateOffset", L["Nameplate bar offset"], -40, 40, 1)

    Header(L["Group frames"])
    Checkbox("groupDots", L["Totem buff dots on party/raid frames"],
        L["A small coloured dot per element on the party and raid frames (Blizzard's and HealKit's) of everyone who has your totems' buffs. The game draws them, so they stay exact in combat."])
    Checkbox("groupOwnOnly", L["Only buffs from my totems"],
        L["Ignore the same buffs coming from other shamans' totems."])
    local positions = {}
    for _, p in ipairs(POSITIONS) do positions[#positions + 1] = { p[1], L[p[2]] } end
    Dropdown("dotPosition", L["Dot position"], positions, L["Where the dots sit on each frame."])
    Slider("dotSize", L["Dot size"], 3, 16, 1)
    Slider("dotInset", L["Dot inset"], 0, 20, 1, L["Distance from the frame's edge."])

    Header(L["Totem alerts"])
    Checkbox("alerts", L["Warn before you need a totem"],
        L["An icon next to the bars when a mob around you (target, focus, mouseover, enemy nameplates) casts fear, charm or sleep, a poison or a disease, until the totem that answers it is down."])
    local function SpellLabel(id, fallback)
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        if type(name) == "string" and not (issecretvalue and issecretvalue(name)) then return name end
        return fallback
    end
    Checkbox("alertFear", SpellLabel(8143, L["Tremor Totem"]), L["Mobs that fear, charm or put to sleep."])
    Checkbox("alertPoison", SpellLabel(8166, L["Poison Cleansing Totem"]), L["Mobs that poison."])
    Checkbox("alertDisease", SpellLabel(8170, L["Disease Cleansing Totem"]), L["Mobs that cause diseases."])
    Checkbox("alertCombat", L["Show alerts in combat"],
        L["Keep the alerts on screen during a fight, for mobs joining a chain pull. Off: alerts only between fights."])
    Checkbox("alertDungeonReminder", L["Dungeon reminder"],
        L["Inside dungeons and raids the game hides which mob is which, so mob alerts can't work there. This shows dim icons for everything the dungeon's mobs cast, for as long as you're inside, and a full alert when a boss fight that needs it starts."])
    Checkbox("alertSound", L["Sound"], L["Play a sound when a new alert appears."])
    Dropdown("alertPosition", L["Alert position"], {
        { "ABOVE", L["Above the bars"] }, { "BELOW", L["Below the bars"] },
        { "LEFT", L["Left of the bars"] }, { "RIGHT", L["Right of the bars"] },
    })
    Slider("alertSize", L["Alert icon size"], 12, 64, 1)

    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
end

local function Print(msg)
    print("|cff33ccffTotemSync|r " .. msg)
end

function ns.CreateOptions()
    if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
    local ok, err = pcall(BuildPanel)
    if not ok then
        Print(L["settings panel unavailable (%s); use /tsync help"]:format(tostring(err)))
    end
end

local HELP = "/tsync - options | lock | unlock | reset | test | order 2134 | debug"

local function OpenPanel()
    if ns.settingsCategory and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    else
        Print(HELP)
    end
end

SLASH_TOTEMSYNC1 = "/totemsync"
SLASH_TOTEMSYNC2 = "/tsync"
SlashCmdList.TOTEMSYNC = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local db = ns.db
    if cmd == "" or cmd == "config" or cmd == "options" then
        OpenPanel()
    elseif cmd == "unlock" or cmd == "move" then
        db.locked = false
        OnChanged()
        Print(L["unlocked: drag the bars, then /tsync lock"])
    elseif cmd == "lock" then
        db.locked = true
        OnChanged()
        Print(L["locked"])
    elseif cmd == "reset" then
        ResetPosition()
        Print(L["position reset"])
    elseif cmd == "test" then
        ns.SetTestMode(not ns.testMode)
        Print(ns.testMode and L["test mode on"] or L["test mode off"])
    elseif cmd == "order" then
        db.order = table.concat(ns.ParseOrder(arg))
        OnChanged()
        Print(L["order %s (1 Fire, 2 Earth, 3 Water, 4 Air)"]:format(db.order))
    elseif cmd == "debug" then
        ns.Debug()
    else
        Print(HELP)
    end
end
