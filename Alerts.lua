-- TotemSync: "you'll want Tremor / Poison Cleansing / Disease Cleansing" before it's too late
--
-- Predictive: an icon lights up next to the bars when a mob that casts fear, charm or
-- sleep (Tremor), a poison or a disease is around: your target, focus, mouseover or any
-- enemy nameplate. That covers the pull you're planning and mobs joining mid-fight.
-- The icon goes away once the matching totem is down.
--
-- Mob identity: WoW: Forever hides mob names and GUIDs inside dungeons and raids, so there
-- the addon falls back on what it can know: the dungeon itself (a dim reminder out of
-- combat) and boss fights (at the pull, by the boss's name).
--
-- Mob list: Mobs.lua (Wowhead Forever NPC abilities, see tools/README_mobs.md), plus mobs you meet whose
-- poison or disease lands on your party out of combat (learned and saved).
local _, ns = ...

local IsSecret, Call = ns.IsSecret, ns.Call
local pairs, ipairs, type, tonumber, strsplit = pairs, ipairs, type, tonumber, strsplit

local FEAR, POISON, DISEASE = 1, 2, 4
ns.THREAT_FEAR, ns.THREAT_POISON, ns.THREAT_DISEASE = FEAR, POISON, DISEASE

-- each alert: the threat it answers, the totem that answers it, and that totem's element
local ALERTS = {
    { flag = FEAR,    totem = 8143, element = ns.EARTH, color = { 0.75, 0.35, 1.00 }, key = "alertFear" },
    { flag = POISON,  totem = 8166, element = ns.WATER, color = { 0.30, 0.90, 0.30 }, key = "alertPoison" },
    { flag = DISEASE, totem = 8170, element = ns.WATER, color = { 0.80, 0.60, 0.25 }, key = "alertDisease" },
}

local frame, icons
local seen = 0          -- threats from mobs around you right now
local bossFlags = 0     -- threats of the boss fight going on
local lastShown = 0

---------------------------------------------------------------------------
-- who is this mob?
---------------------------------------------------------------------------
local function NpcId(unit)
    local guid = Call(UnitGUID, unit)
    if IsSecret(guid) or type(guid) ~= "string" then return end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return end
    return tonumber(id)
end

local function Plain(v)
    if IsSecret(v) then return nil end
    return v
end

-- per unit token: the GUID it showed last and that mob's threat flags, so a plate costs one
-- UnitGUID call per scan and the rest only for mobs on the list
local tokenGuid, tokenFlags = {}, {}

local function ThreatOf(unit)
    local guid = Call(UnitGUID, unit)
    if IsSecret(guid) or type(guid) ~= "string" then return 0, false end
    local flags
    if tokenGuid[unit] == guid then
        flags = tokenFlags[unit]
    else
        flags = 0
        local kind, _, _, _, _, id = strsplit("-", guid)
        if kind == "Creature" or kind == "Vehicle" then
            id = tonumber(id)
            if id then flags = bit.bor(ns.MOB_THREATS[id] or 0, ns.db.learnedMobs[id] or 0) end
        end
        tokenGuid[unit], tokenFlags[unit] = guid, flags
    end
    if flags == 0 then return 0, true end
    if Plain(Call(UnitIsDead, unit)) == true then return 0, true end
    if Plain(Call(UnitCanAttack, "player", unit)) == false then return 0, true end
    return flags, true
end

-- nameplate unit tokens, from the game's own nameplate events (the plate frames' fields
-- differ between clients)
local plateUnits = {}
local plateStats = { units = 0, readable = 0 }
local FIXED_UNITS = { "target", "focus", "mouseover" }

local function ForgetToken(unit)
    plateUnits[unit], tokenGuid[unit], tokenFlags[unit] = nil, nil, nil
end

local function RescanPlateTokens()
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if Plain(Call(UnitExists, unit)) == true then plateUnits[unit] = true else ForgetToken(unit) end
    end
end

local function Scan()
    local f = 0
    for i = 1, #FIXED_UNITS do
        f = bit.bor(f, (ThreatOf(FIXED_UNITS[i])))
    end
    local units, readable = 0, 0
    for unit in pairs(plateUnits) do
        local flags, ok = ThreatOf(unit)
        units = units + 1
        if ok then readable = readable + 1 end
        f = bit.bor(f, flags)
    end
    plateStats.units, plateStats.readable = units, readable
    seen = f
end

-- the dungeon you're in (map id from GetInstanceInfo): everything its mobs cast
local function DungeonFlags()
    if not ns.db.alertDungeonReminder then return 0 end
    local inInstance = Plain(Call(IsInInstance))
    if inInstance ~= true then return 0 end
    local mapId = Plain(select(8, Call(GetInstanceInfo)))
    return mapId and ns.MAP_THREATS[mapId] or 0
end

---------------------------------------------------------------------------
-- is the answer already down, and can you cast it?
---------------------------------------------------------------------------
local totemMatch = {}   -- [spell id] = { name = localized name } for ns.NameMatches
local known = {}        -- [spell id] = true/false, refreshed on SPELLS_CHANGED

local function RefreshSpells()
    for _, a in ipairs(ALERTS) do
        local name = Call(C_Spell and C_Spell.GetSpellName or GetSpellInfo, a.totem)
        totemMatch[a.totem] = { name = (not IsSecret(name)) and name or nil }
        local k = IsPlayerSpell and Call(IsPlayerSpell, a.totem)
        if IsSecret(k) or k == nil then k = true end
        known[a.totem] = k and true or false
    end
end

local function TotemDown(spellId)
    local match = totemMatch[spellId]
    for i = 1, ns.NUM_SLOTS do
        local s = ns.slots[i]
        if s.active then
            if s.entry and s.entry.id == spellId then return true end
            if match and match.name and s.name and ns.NameMatches(match, s.name) then return true end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- display
---------------------------------------------------------------------------
local function CreateIcon(alert)
    local b = CreateFrame("Frame", nil, frame)
    b.alert = alert
    b.glow = b:CreateTexture(nil, "BACKGROUND", nil, -8)
    b.glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    b.glow:SetPoint("TOPLEFT", -3, 3)
    b.glow:SetPoint("BOTTOMRIGHT", 3, -3)
    b.glow:SetBlendMode("ADD")
    b.glow:SetVertexColor(alert.color[1], alert.color[2], alert.color[3], 0.6)
    b.border = b:CreateTexture(nil, "BACKGROUND", nil, -7)
    b.border:SetPoint("TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.border:SetColorTexture(0, 0, 0, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local tex = Call(C_Spell and C_Spell.GetSpellTexture or GetSpellTexture, alert.totem)
    b.icon:SetTexture((not IsSecret(tex) and tex) or 136108)

    local pulse = b.glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local a = pulse:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.15)
    a:SetDuration(0.6)
    b.pulse = pulse
    b:Hide()
    return b
end

function ns.ApplyAlertLayout()
    if not frame then return end
    local db = ns.db
    local size, gap = db.alertSize, 4
    local bars = ns.barsFrame
    frame:ClearAllPoints()
    local pos = db.alertPosition
    if pos == "BELOW" then
        frame:SetPoint("TOP", bars, "BOTTOM", 0, -8)
    elseif pos == "LEFT" then
        frame:SetPoint("RIGHT", bars, "LEFT", -8, 0)
    elseif pos == "RIGHT" then
        frame:SetPoint("LEFT", bars, "RIGHT", 8, 0)
    else
        frame:SetPoint("BOTTOM", bars, "TOP", 0, 8)
    end
    frame:SetSize(#ALERTS * size + (#ALERTS - 1) * gap, size)
    frame:SetScale(db.scale)
end

local shown, levels = {}, {}
local lastKey

local function Layout(list, n)
    local db = ns.db
    local size, gap = db.alertSize, 4
    local width = n * size + math.max(0, n - 1) * gap
    for i = 1, n do
        local b = list[i]
        b:ClearAllPoints()
        b:SetSize(size, size)
        b:SetPoint("LEFT", frame, "CENTER", -width / 2 + (i - 1) * (size + gap), 0)
    end
end

-- force: redraw even if nothing changed (a layout setting moved)
function ns.UpdateAlerts(force)
    if not frame then return end
    local db = ns.db
    local flagsNow = 0
    local on = db.alerts and ns.isShaman and (db.alertCombat or not InCombatLockdown())
    local strong = on and bit.bor(seen, db.alertDungeonReminder and bossFlags or 0) or 0
    local weak = on and DungeonFlags() or 0
    for i, b in ipairs(icons) do
        local a = b.alert
        local level = 0
        if on then
            if ns.testMode then
                level = 2
            elseif db[a.key] and known[a.totem] and not TotemDown(a.totem) then
                if bit.band(strong, a.flag) ~= 0 then level = 2 elseif bit.band(weak, a.flag) ~= 0 then level = 1 end
            end
        end
        levels[i] = level
        if level == 2 then flagsNow = bit.bor(flagsNow, a.flag) end
    end
    local key = levels[1] * 9 + levels[2] * 3 + levels[3]
    if key ~= lastKey or force then
        lastKey = key
        local n = 0
        for i, b in ipairs(icons) do
            local level = levels[i]
            if level > 0 then
                n = n + 1
                shown[n] = b
                b:SetAlpha(level == 2 and 1 or 0.45)
                if level == 2 then
                    if not b.pulse:IsPlaying() then b.pulse:Play() end
                else
                    b.pulse:Stop()
                end
                b:Show()
            else
                b.pulse:Stop()
                b:Hide()
            end
        end
        Layout(shown, n)
    end
    -- a sound when a new threat appears
    if db.alertSound and bit.band(flagsNow, bit.bnot(lastShown)) ~= 0 and not ns.testMode then
        PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
    end
    lastShown = flagsNow
end

---------------------------------------------------------------------------
-- learning: a poison or disease from a mob lands on you or your party, out of combat
---------------------------------------------------------------------------
local LEARN_TYPES = { Poison = POISON, Disease = DISEASE }

local function Learn(unit, info)
    if InCombatLockdown() or IsSecret(info) or type(info) ~= "table" then return end
    local added = info.addedAuras
    if not added or IsSecret(added) then return end
    for _, aura in ipairs(added) do
        if not IsSecret(aura) and type(aura) == "table" then
            local kind = Plain(aura.dispelName)
            local flag = kind and LEARN_TYPES[kind]
            local src = Plain(aura.sourceUnit)
            if flag and type(src) == "string" and Plain(aura.isHarmful) == true then
                local id = NpcId(src)
                if id and bit.band(ns.MOB_THREATS[id] or 0, flag) == 0 then
                    ns.db.learnedMobs[id] = bit.bor(ns.db.learnedMobs[id] or 0, flag)
                end
            end
        end
    end
end

-- for /tsync debug: threats around you, of the boss fight, of the dungeon, and the target's npc id
function ns.AlertState()
    Scan()
    return seen, bossFlags, DungeonFlags(), NpcId("target"), plateStats.units, plateStats.readable
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------
-- many events can arrive in one frame (a big pull adds a dozen plates): one scan for all
local scanQueued = false
local function RunScan()
    scanQueued = false
    if ns.db.alerts then Scan() else seen = 0 end
    ns.UpdateAlerts()
end
local function QueueScan()
    if not scanQueued then
        scanQueued = true
        C_Timer.After(0.1, RunScan)
    end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "NAME_PLATE_UNIT_ADDED" then
        if type(a1) == "string" and not IsSecret(a1) then plateUnits[a1] = true end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if type(a1) == "string" and not IsSecret(a1) then ForgetToken(a1) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        RescanPlateTokens()
    elseif event == "SPELLS_CHANGED" then
        RefreshSpells()
    elseif event == "ENCOUNTER_START" then
        local name = Plain(a2)
        bossFlags = (name and ns.BOSS_THREATS[name]) or 0
    elseif event == "ENCOUNTER_END" then
        bossFlags = 0
    end
    QueueScan()
end)

-- learning listens to you and your party only (RegisterUnitEvent takes two units per frame)
local function AuraWatcher(u1, u2)
    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function(_, _, unit, info) Learn(unit, info) end)
    pcall(f.RegisterUnitEvent, f, "UNIT_AURA", u1, u2)
end

function ns.CreateAlerts()
    if not ns.isShaman then return end
    ns.db.learnedMobs = ns.db.learnedMobs or {}
    frame = CreateFrame("Frame", "TotemSyncAlerts", UIParent)
    icons = {}
    for _, alert in ipairs(ALERTS) do icons[#icons + 1] = CreateIcon(alert) end
    RefreshSpells()
    ns.ApplyAlertLayout()
    RescanPlateTokens()
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UPDATE_MOUSEOVER_UNIT",
        "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "ENCOUNTER_START", "ENCOUNTER_END", "SPELLS_CHANGED" }) do
        pcall(events.RegisterEvent, events, e)
    end
    AuraWatcher("player", "party1")
    AuraWatcher("party2", "party3")
    AuraWatcher("party4")
    -- mouseover leaving and mobs dying don't always send an event
    C_Timer.NewTicker(0.5, RunScan)
end
