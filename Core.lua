-- TotemSync: state, events and the rules for "is my totem up / do I have its buff"
--
-- WoW: Forever runs Midnight's addon restrictions. In combat, encounters and
-- PvP the totem and aura APIs hand out "secret" values: addon code may pass
-- them to widgets but must not compare, test or do maths on them (that is a
-- Lua error). So every value from the game goes through ns.IsSecret first, and
-- in combat the addon falls back on signals that stay plain:
--   * GetTotemDuration(slot) returning an object or nil (totem up or not)
--   * the spell id of your own UNIT_SPELLCAST_SUCCEEDED (which totem you dropped)
--   * removed aura instance ids in UNIT_AURA (you lost a buff you had)
--   * your position in the open world (still in range of where you dropped it)
local ADDON, ns = ...
ns.ADDON = ADDON

local GetTime, pcall, select, type, pairs, ipairs = GetTime, pcall, select, type, pairs, ipairs

---------------------------------------------------------------------------
-- secret-value helpers
---------------------------------------------------------------------------
local issecret = issecretvalue or function() return false end
ns.IsSecret = issecret
ns.HasSecrets = issecretvalue ~= nil

local function unpackCall(ok, ...)
    if ok then return ... end
end

-- call a game API that may be missing or may error; returns nothing on failure
local function Call(f, ...)
    if type(f) ~= "function" then return end
    return unpackCall(pcall(f, ...))
end
ns.Call = Call

-- true when none of the values are secret
function ns.Readable(...)
    for i = 1, select("#", ...) do
        if issecret((select(i, ...))) then return false end
    end
    return true
end

local GetSpellName = C_Spell and C_Spell.GetSpellName or GetSpellInfo

---------------------------------------------------------------------------
-- saved settings
---------------------------------------------------------------------------
ns.defaults = {
    width = 40,
    height = 6,
    spacing = 5,
    scale = 1,
    vertical = false,
    locked = true,
    point = { "CENTER", "CENTER", 0, -200 },
    order = "2134",          -- slots left to right: Earth, Fire, Water, Air
    showEmpty = true,
    durationFill = true,
    barSpark = true,
    plateSpark = true,
    plateFullWidth = true,
    plateWidth = 40,
    plateHeight = 6,
    plateOffset = 2,
    noBuffStyle = "dim",     -- "dim" or "red"
    rangeEstimate = true,
    groupDots = true,
    groupOwnOnly = true,
    dotPosition = "TOPRIGHT",
    dotSize = 6,
    dotInset = 2,
    alerts = true,
    alertFear = true,
    alertPoison = true,
    alertDisease = true,
    alertDungeonReminder = false,  -- (was alertDungeon, on by default: read as a bug)
    alertCombat = true,
    alertSound = false,
    alertSize = 24,
    alertPosition = "ABOVE",
}

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

---------------------------------------------------------------------------
-- totem data lookups
---------------------------------------------------------------------------
ns.NUM_SLOTS = 4
ns.byName = {}
ns.byId = {}

local function ResolveData()
    wipe(ns.byName)
    for _, e in ipairs(ns.TOTEM_DATA) do
        ns.byId[e.id] = e
        local name = Call(GetSpellName, e.id)
        if name and not issecret(name) and name ~= "" then
            e.name = name
            ns.byName[name] = e
            if e.buff then
                local buffName = Call(GetSpellName, e.buff)
                if buffName and not issecret(buffName) and buffName ~= "" then
                    e.buffName = buffName
                end
            end
        end
    end
end

-- totem names from GetTotemInfo / nameplates can carry a rank ("Searing Totem III")
local function NameMatches(e, name)
    if not e or not e.name or not name then return false end
    return name == e.name or name:sub(1, #e.name) == e.name
end
ns.NameMatches = NameMatches

function ns.EntryForName(name)
    if not name or issecret(name) or name == "" then return end
    local e = ns.byName[name]
    if e then return e end
    for _, entry in ipairs(ns.TOTEM_DATA) do
        if NameMatches(entry, name) then return entry end
    end
end

---------------------------------------------------------------------------
-- slot state
--   active    totem up in this slot
--   entry     ns.TOTEM_DATA entry, nil when unknown (e.g. Call of the Elements in combat)
--   start     GetTime() when it was dropped (plain number) or nil
--   duration  full duration in seconds, when known
--   durObj    the game's duration object (may hold secrets; only for widgets)
--   buff      "yes" | "no" | "na" (no buff to check) | nil (inactive)
---------------------------------------------------------------------------
ns.slots = {}
for i = 1, ns.NUM_SLOTS do ns.slots[i] = { index = i } end
local slots = ns.slots
local pending = {}   -- [element] = { entry, time, x, y, map } from your own casts

function ns.PlayerPosition()
    local y, x, _, map = Call(UnitPosition, "player")
    if issecret(y) or issecret(x) or issecret(map) or not y or not x then return end
    return x, y, map
end

local function ClearSlot(s)
    s.active, s.entry, s.start, s.duration, s.durObj, s.name = false, nil, nil, nil, nil, nil
    s.buff, s.auraInstance, s.x, s.y, s.map = nil, nil, nil, nil, nil
end

local function SetPosition(s, x, y, map)
    s.x, s.y, s.map = x, y, map
end

function ns.TickProgress(s, now)
    local e = s.entry
    if not (s.active and e and e.tick and s.start) then return end
    local t = (now or GetTime()) - s.start
    if t < 0 then return 0 end
    return (t % e.tick) / e.tick
end

---------------------------------------------------------------------------
-- buff detection
---------------------------------------------------------------------------
local function AurasSecret(e)
    if not ns.HasSecrets then return false end
    if C_Secrets then
        if C_Secrets.ShouldSpellAuraBeSecret and e.buff then
            local v = Call(C_Secrets.ShouldSpellAuraBeSecret, e.buff)
            if issecret(v) then return true end
            if v ~= nil then return v and true or false end
        end
        if C_Secrets.ShouldAurasBeSecret then
            local v = Call(C_Secrets.ShouldAurasBeSecret)
            if issecret(v) then return true end
            if v ~= nil then return v and true or false end
        end
    end
    return InCombatLockdown() and true or false
end

-- was this aura put there by you (your totem counts as yours)?
-- nil when the game won't say
local function IsOwnAura(aura)
    local mine = aura.isFromPlayerOrPlayerPet
    if not issecret(mine) and mine ~= nil then
        if mine then return true end
    end
    local src = aura.sourceUnit
    if not issecret(src) and type(src) == "string" then
        local same = Call(UnitIsUnit, src, "player")
        if not issecret(same) and same ~= nil then return same and true or false end
        local owner = Call(UnitIsOwnerOrControllerOfUnit, "player", src)
        if not issecret(owner) and owner ~= nil then return owner and true or false end
    end
    if not issecret(mine) and mine ~= nil then return false end
end
ns.IsOwnAura = IsOwnAura

-- returns readable, present, auraInstanceID
-- ownOnly: only count the buff when it comes from your own totem
local function QueryAura(e, unit, ownOnly)
    unit = unit or "player"
    if AurasSecret(e) then return false end
    local ok, aura
    if C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
        ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, e.buffName, "HELPFUL")
    elseif unit == "player" and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, e.buff)
    end
    if not ok or issecret(aura) then return false end
    if type(aura) == "table" then
        if ownOnly and IsOwnAura(aura) ~= true then return true, false end
        local id = aura.auraInstanceID
        if issecret(id) then id = nil end
        return true, true, id
    end
    return true, false
end
ns.QueryAura = QueryAura

-- nil when we can't tell, otherwise true/false
local function EstimateRange(s, e)
    if not ns.db.rangeEstimate or not s.x then return end
    local x, y, map = ns.PlayerPosition()
    if not x or map ~= s.map then return end
    local dx, dy, r = x - s.x, y - s.y, e.range or 20
    return dx * dx + dy * dy <= r * r
end

-- the same estimate for a group member
function ns.EstimateUnitRange(unit, s, e)
    if not ns.db.rangeEstimate or not s.x then return end
    local y, x, _, map = Call(UnitPosition, unit)
    if issecret(y) or issecret(x) or issecret(map) or not y or not x or map ~= s.map then return end
    local dx, dy, r = x - s.x, y - s.y, e.range or 20
    return dx * dx + dy * dy <= r * r
end

function ns.UpdateBuff(i)
    local s = slots[i]
    if not s.active then s.buff = nil return end
    local e = s.entry
    if not e then s.buff = "na" return end

    if e.buffName then
        local readable, present, id = QueryAura(e)
        if readable then
            if present then
                s.buff, s.auraInstance = "yes", id
            elseif s.start and GetTime() - s.start < 1.5 then
                -- the first pulse hasn't reached you yet
                s.buff = s.buff or "yes"
            else
                s.buff, s.auraInstance = "no", nil
            end
            return
        end
        local inRange = EstimateRange(s, e)
        if inRange ~= nil then
            s.buff = inRange and "yes" or "no"
        elseif s.buff == nil then
            s.buff = "yes"   -- just dropped at your feet; UNIT_AURA tells us if it goes
        end
    elseif e.rangeCheck then
        local inRange = EstimateRange(s, e)
        if inRange == nil then s.buff = "na" else s.buff = inRange and "yes" or "no" end
    else
        s.buff = "na"
    end
end

---------------------------------------------------------------------------
-- reading a totem slot
---------------------------------------------------------------------------
function ns.RefreshSlot(i)
    if ns.testMode then return end
    local s = slots[i]
    local wasActive, oldEntry, oldStart = s.active, s.entry, s.start

    local dur = GetTotemDuration and Call(GetTotemDuration, i)
    local _, name, start, duration = Call(GetTotemInfo, i)
    local infoReadable = ns.Readable(name, start, duration)

    local active
    if GetTotemDuration then
        active = dur ~= nil
        if active then
            -- some clients hand back a zero duration for an empty slot
            local zero = Call(dur.IsZero, dur)
            local expired = Call(dur.HasExpired, dur)
            if (not issecret(zero) and zero == true) or (not issecret(expired) and expired == true) then
                active = false
            end
        end
    else
        active = infoReadable
    end
    -- when the game lets us read the slot, an empty name means no totem
    if active and infoReadable and (not name or name == "" or not duration or duration == 0) then
        active = false
    end

    if not active then
        ClearSlot(s)
    else
        s.active, s.durObj = true, dur
        local p = pending[i]
        local fresh = p and (GetTime() - p.time) < 2
        if infoReadable and name and name ~= "" and start and start > 0 then
            local e = ns.EntryForName(name)
            local isNew = not wasActive or oldStart ~= start or oldEntry ~= e
            s.entry, s.name, s.start = e, name, start
            if duration and duration > 0 then
                s.duration = duration
                ns.db.learned[name] = duration
            end
            if fresh and p.entry == e then
                SetPosition(s, p.x, p.y, p.map)
                pending[i] = nil
            elseif isNew then
                if GetTime() - start < 2 then SetPosition(s, ns.PlayerPosition()) else SetPosition(s) end
            end
        elseif fresh then
            local e = p.entry
            s.entry, s.name, s.start = e, e.name, p.time
            s.duration = e.name and ns.db.learned[e.name] or nil
            SetPosition(s, p.x, p.y, p.map)
            pending[i] = nil
        elseif not wasActive then
            -- dropped without a cast we could read (Call of the Elements in combat)
            s.entry, s.name, s.start, s.duration = nil, nil, nil, nil
            SetPosition(s)
        end
        -- otherwise: unreadable update for the same totem, keep what we know
    end

    if s.active ~= wasActive or s.entry ~= oldEntry or s.start ~= oldStart then
        s.buff, s.auraInstance = nil, nil
        if ns.ReleaseSlotPlates then ns.ReleaseSlotPlates(i) end
        if ns.ResetGroupSlot then ns.ResetGroupSlot(i) end
        if s.active and s.entry and s.entry.tick and ns.ScanPlates then ns.ScanPlates() end
    end

    ns.UpdateBuff(i)
    if ns.UpdateBar then ns.UpdateBar(i) end
    if ns.PollGroup then ns.PollGroup() end
    if ns.UpdateAlerts then ns.UpdateAlerts() end
end

function ns.RefreshAll()
    if ns.testMode then return end
    for i = 1, ns.NUM_SLOTS do ns.RefreshSlot(i) end
end

local function OnCast(spellID)
    if issecret(spellID) or not spellID then return end
    local name = Call(GetSpellName, spellID)
    if not name or issecret(name) then return end
    local e = ns.byName[name]
    if not e then return end
    local x, y, map = ns.PlayerPosition()
    local now = GetTime()
    pending[e.element] = { entry = e, time = now, x = x, y = y, map = map }
    ns.RefreshSlot(e.element)
    if ns.OnTotemCast then ns.OnTotemCast(e.element, now) end
end

local function OnUnitAura(info)
    if not info or issecret(info) or type(info) ~= "table" then return end
    local removed = info.removedAuraInstanceIDs
    if not removed or issecret(removed) then return end
    for _, id in ipairs(removed) do
        if not issecret(id) then
            for i = 1, ns.NUM_SLOTS do
                local s = slots[i]
                if s.auraInstance and s.auraInstance == id then
                    s.buff, s.auraInstance = "no", nil
                end
            end
        end
    end
end

-- buffs and range are polled a few times a second, and redrawn on change
local function Poll()
    if ns.testMode or not ns.isShaman then return end
    local changed = false
    for i = 1, ns.NUM_SLOTS do
        local s = slots[i]
        if s.active then
            local before = s.buff
            ns.UpdateBuff(i)
            if s.buff ~= before then
                changed = true
                if ns.UpdateBar then ns.UpdateBar(i) end
            end
        end
    end
    -- your own frame's dots follow your buff state: redraw only when it moved
    if changed and ns.UpdateGroupDots then ns.UpdateGroupDots() end
end

---------------------------------------------------------------------------
-- test mode: fake totems so the look can be checked on any character
---------------------------------------------------------------------------
function ns.SetTestMode(on)
    ns.testMode = on and true or false
    if ns.testMode then
        local now = GetTime()
        local function fake(i, id, buff, duration)
            local s = slots[i]
            ClearSlot(s)
            local e = ns.byId[id]
            s.active, s.entry, s.name = true, e, e and e.name
            s.start, s.duration, s.buff = now, duration, buff
        end
        fake(ns.EARTH, 8075, "yes", 120)   -- Strength of Earth, buff on you
        fake(ns.FIRE, 8190, "na", 20)      -- Magma, ticking
        fake(ns.WATER, 5394, "no", 60)     -- Healing Stream, out of range
        ClearSlot(slots[ns.AIR])           -- nothing in Air
        if ns.UpdateAllBars then ns.UpdateAllBars() end
    else
        ns.RefreshAll()
    end
    if ns.UpdateVisibility then ns.UpdateVisibility() end
    if ns.UpdateGroupDots then ns.UpdateGroupDots() end
    if ns.UpdateAlerts then ns.UpdateAlerts() end
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")

local function SafeRegister(event, unit)
    if unit then
        pcall(events.RegisterUnitEvent, events, event, unit)
    else
        pcall(events.RegisterEvent, events, event)
    end
end

local handlers = {}

function handlers.PLAYER_LOGIN()
    TotemSyncDB = TotemSyncDB or {}
    CopyDefaults(ns.defaults, TotemSyncDB)
    TotemSyncDB.learned = TotemSyncDB.learned or {}
    ns.db = TotemSyncDB

    local _, class = UnitClass("player")
    ns.isShaman = class == "SHAMAN"

    ResolveData()
    ns.CreateBars()
    ns.CreateGroupDots()
    ns.CreateAlerts()
    ns.CreateOptions()

    if ns.isShaman then
        SafeRegister("PLAYER_TOTEM_UPDATE")
        SafeRegister("PLAYER_REGEN_ENABLED")
        SafeRegister("PLAYER_ENTERING_WORLD")
        SafeRegister("ADDON_RESTRICTION_STATE_CHANGED")
        SafeRegister("NAME_PLATE_UNIT_ADDED")
        SafeRegister("NAME_PLATE_UNIT_REMOVED")
        SafeRegister("UNIT_SPELLCAST_SUCCEEDED", "player")
        SafeRegister("UNIT_AURA", "player")
        C_Timer.NewTicker(0.25, Poll)
    end
    ns.RefreshAll()
    ns.UpdateVisibility()
end

function handlers.PLAYER_TOTEM_UPDATE(slot)
    if issecret(slot) or type(slot) ~= "number" or slot < 1 or slot > ns.NUM_SLOTS then return end
    ns.RefreshSlot(slot)
end

function handlers.UNIT_SPELLCAST_SUCCEEDED(_, _, spellID)
    OnCast(spellID)
end

function handlers.UNIT_AURA(_, info)
    if ns.testMode then return end
    OnUnitAura(info)
    Poll()
end

-- the game lets us read everything again: resync
function handlers.PLAYER_REGEN_ENABLED() ns.RefreshAll() end
function handlers.PLAYER_ENTERING_WORLD() ns.RefreshAll() end
function handlers.ADDON_RESTRICTION_STATE_CHANGED() C_Timer.After(0.1, ns.RefreshAll) end

function handlers.NAME_PLATE_UNIT_ADDED(unit) if ns.OnPlateAdded then ns.OnPlateAdded(unit) end end
function handlers.NAME_PLATE_UNIT_REMOVED(unit) if ns.OnPlateRemoved then ns.OnPlateRemoved(unit) end end

events:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if h then h(...) end
end)
events:RegisterEvent("PLAYER_LOGIN")

---------------------------------------------------------------------------
-- /tsync debug
---------------------------------------------------------------------------
local function fmt(v)
    if issecret(v) then return "|cffff8000<secret>|r" end
    return tostring(v)
end

function ns.Debug()
    local p = function(...) print("|cff33ccffTotemSync|r", ...) end
    local aurasSecret = C_Secrets and C_Secrets.ShouldAurasBeSecret and Call(C_Secrets.ShouldAurasBeSecret)
    p("combat:", tostring(InCombatLockdown()), "auras secret:", fmt(aurasSecret), "test mode:", tostring(ns.testMode))
    for i = 1, ns.NUM_SLOTS do
        local s = slots[i]
        local dur = GetTotemDuration and Call(GetTotemDuration, i)
        local _, name, start, duration, _, _, spellID = Call(GetTotemInfo, i)
        p(("%d %s: game[dur=%s name=%s start=%s len=%s spell=%s]"):format(i, ns.ELEMENT_NAMES[i],
            dur and "obj" or "nil", fmt(name), fmt(start), fmt(duration), fmt(spellID)))
        if s.active then
            local e = s.entry
            p(("   tracked: %s tick=%s buff=%s state=%s aura=%s pos=%s"):format(
                e and e.name or "?", e and tostring(e.tick) or "-", e and tostring(e.buffName) or "-",
                tostring(s.buff), tostring(s.auraInstance), s.x and "yes" or "no"))
            if e and e.buffName and C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
                local aura = Call(C_UnitAuras.GetAuraDataBySpellName, "player", e.buffName, "HELPFUL")
                if issecret(aura) then
                    p("   your buff: <secret>")
                elseif type(aura) == "table" then
                    p(("   your buff: fromYou=%s source=%s own=%s"):format(fmt(aura.isFromPlayerOrPlayerPet),
                        fmt(aura.sourceUnit), tostring(IsOwnAura(aura))))
                end
            end
        end
    end
    if ns.AlertState then
        local inInstance, instanceType = Call(IsInInstance)
        local instanceId = select(8, Call(GetInstanceInfo))
        p(("instance: %s (%s) id=%s combat=%s"):format(fmt(inInstance), fmt(instanceType), fmt(instanceId),
            tostring(InCombatLockdown())))
        local around, boss, dungeon, npc, plates, readable = ns.AlertState()
        p(("alerts: around=%d boss=%d dungeon=%d (1 fear, 2 poison, 4 disease) target npc=%s nameplates=%d readable=%d"):format(
            around, boss, dungeon, tostring(npc), plates, readable))
    end
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local list = {}
        for n = 1, 40 do
            local aura = Call(C_UnitAuras.GetAuraDataByIndex, "player", n, "HELPFUL")
            if aura == nil then break end
            if issecret(aura) then list[#list + 1] = "<secret>" break end
            list[#list + 1] = fmt(aura.name) .. "(" .. fmt(aura.spellId) .. ")"
        end
        p("your buffs:", #list > 0 and table.concat(list, ", ") or "none")
    end
end
