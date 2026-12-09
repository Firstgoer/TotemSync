-- TotemSync: settings panel (Options > AddOns > TotemSync) and /ts
local ADDON, ns = ...

local ORDERS = {
    { "2134", "Earth, Fire, Water, Air" },
    { "1234", "Fire, Earth, Water, Air" },
    { "1243", "Fire, Earth, Air, Water" },
    { "2314", "Earth, Water, Fire, Air" },
}

local function OnChanged()
    ns.ApplyLayout()
    ns.UpdateAllBars()
    ns.UpdateVisibility()
    if ns.RefreshPlates then ns.RefreshPlates() end
end
ns.OnSettingsChanged = OnChanged

local function BuildPanel()
    local category = Settings.RegisterVerticalLayoutCategory("TotemSync")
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

    Slider("width", "Bar width", 6, 60, 1, "Width of each bar in pixels.")
    Slider("height", "Bar height", 2, 20, 1, "Height of each bar in pixels.")
    Slider("spacing", "Spacing", 0, 12, 1, "Gap between bars.")
    Slider("scale", "Scale", 0.5, 3, 0.05, "Scale of the whole bar group.")
    Checkbox("vertical", "Stack vertically", "Put the bars in a column instead of a row.")
    Dropdown("order", "Bar order", ORDERS, "Which element goes where.")
    Checkbox("showEmpty", "Show empty slots", "Keep a dim outline for elements with no totem down.")
    Checkbox("durationFill", "Drain with time left", "The bar empties as the totem runs out.")
    Dropdown("noBuffStyle", "Totem up, no buff", {
        { "dim", "Dim with red outline" },
        { "red", "Solid red" },
    }, "How a bar looks when the totem is down but its buff isn't on you.")
    Checkbox("rangeEstimate", "Estimate range in combat",
        "Open world only: when the game hides your buffs in combat, guess from how far you are from where you dropped the totem.")
    Checkbox("barSpark", "Tick spark on bars", "A spark runs along the bar of pulsing totems and resets on each pulse.")
    Checkbox("plateSpark", "Tick spark on nameplates",
        "A small tick bar above your pulsing totems. Needs friendly totem nameplates; open world only.")
    Checkbox("plateFullWidth", "Nameplate bar: full width", "Span the whole nameplate. Turn off to use the width below.")
    Slider("plateWidth", "Nameplate bar width", 16, 160, 1)
    Slider("plateHeight", "Nameplate bar height", 2, 12, 1)
    Slider("plateOffset", "Nameplate bar offset", -40, 40, 1)

    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
end

function ns.CreateOptions()
    if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
    local ok, err = pcall(BuildPanel)
    if not ok then
        print("|cff33ccffTotemSync|r: settings panel unavailable (" .. tostring(err) .. "); use /ts help")
    end
end

local function Print(msg)
    print("|cff33ccffTotemSync|r " .. msg)
end

local function OpenPanel()
    if ns.settingsCategory and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    else
        Print("/ts lock | unlock | reset | test | order 2134 | debug")
    end
end

SLASH_TOTEMSYNC1 = "/ts"
SLASH_TOTEMSYNC2 = "/totemsync"
SlashCmdList.TOTEMSYNC = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local db = ns.db
    if cmd == "" or cmd == "config" or cmd == "options" then
        OpenPanel()
    elseif cmd == "unlock" or cmd == "move" then
        db.locked = false
        OnChanged()
        Print("unlocked: drag the bars, then /ts lock")
    elseif cmd == "lock" then
        db.locked = true
        OnChanged()
        Print("locked")
    elseif cmd == "reset" then
        db.point = { unpack(ns.defaults.point) }
        OnChanged()
        Print("position reset")
    elseif cmd == "test" then
        ns.SetTestMode(not ns.testMode)
        Print("test mode " .. (ns.testMode and "on" or "off"))
    elseif cmd == "order" then
        local order = ns.ParseOrder(arg)
        db.order = table.concat(order)
        OnChanged()
        Print("order " .. db.order .. " (1 Fire, 2 Earth, 3 Water, 4 Air)")
    elseif cmd == "debug" then
        ns.Debug()
    else
        Print("/ts - options | lock | unlock | reset | test | order 2134 | debug")
    end
end
