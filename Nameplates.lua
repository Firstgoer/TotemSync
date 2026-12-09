-- TotemSync: tick spark over your pulsing totems' nameplates
--
-- Needs friendly nameplates (and friendly totem nameplates) turned on. Inside
-- dungeons and raids the game locks friendly nameplates away from addons, so
-- this works in the open world only.
--
-- A plate is matched to a totem slot by its name when the game lets us read it.
-- In combat the name can be secret, so a plate that appears within a moment of
-- your own totem cast is taken to be that totem; the "is it yours" check is then
-- handed to the game as a secret boolean (SetAlphaFromBoolean), so other
-- shamans' totems stay blank.
local _, ns = ...

local GetTime, max, tremove, tinsert, wipe = GetTime, math.max, table.remove, table.insert, wipe
local IsSecret, Call = ns.IsSecret, ns.Call

local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local MATCH_WINDOW = 1.5

local pool = {}
local byUnit = {}     -- unit token -> overlay
local bySlot = {}     -- totem slot -> overlay
local recent = {}     -- unmatched plates whose identity was secret: { unit, plate, own, time }

local function GetPlate(unit)
    if not C_NamePlate then return end
    local plate = Call(C_NamePlate.GetNamePlateForUnit, unit)
    if not plate or IsSecret(plate) then return end
    if plate.IsForbidden and plate:IsForbidden() then return end
    return plate
end

local function Ownership(unit)
    if not UnitIsOwnerOrControllerOfUnit then return true end
    return Call(UnitIsOwnerOrControllerOfUnit, "player", unit)
end

local function Acquire()
    local o = tremove(pool)
    if o then return o end
    o = CreateFrame("StatusBar")
    o:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    o:SetMinMaxValues(0, 1)
    o:SetValue(0)
    ns.CreateSkin(o)
    o.spark = o:CreateTexture(nil, "OVERLAY", nil, 2)
    o.spark:SetTexture(SPARK)
    o.spark:SetBlendMode("ADD")
    o.spark:SetPoint("CENTER", o:GetStatusBarTexture(), "RIGHT", 0, 0)
    return o
end

local function Release(o)
    o:Hide()
    o:ClearAllPoints()
    o:SetParent(nil)
    if o.unit and byUnit[o.unit] == o then byUnit[o.unit] = nil end
    if o.slot and bySlot[o.slot] == o then bySlot[o.slot] = nil end
    o.unit, o.slot = nil, nil
    tinsert(pool, o)
end

local function Shown(region)
    if not (region and region.IsShown) then return false end
    local shown = Call(region.IsShown, region)
    return not IsSecret(shown) and shown and true or false
end

-- the health bar when the plate shows one, so the tick bar can span its width
local function HealthBar(plate)
    local uf = plate.UnitFrame
    if not uf then return end
    local hb = uf.HealthBarsContainer or uf.healthBar
    if Shown(hb) then return hb end
end

local function NameText(plate)
    local uf = plate.UnitFrame
    if uf and Shown(uf.name) then return uf.name end
end

local function PlainWidth(region)
    local w = Call(region.GetWidth, region)
    if not IsSecret(w) and type(w) == "number" and w > 0 then return w end
end

local function Place(o, plate)
    local db = ns.db
    local off = db.plateOffset
    local hb = HealthBar(plate)
    if db.plateFullWidth and hb then
        o:SetPoint("BOTTOMLEFT", hb, "TOPLEFT", 1, off + 1)
        o:SetPoint("BOTTOMRIGHT", hb, "TOPRIGHT", -1, off + 1)
        o:SetHeight(db.plateHeight)
        return
    end
    local width = db.plateWidth
    if db.plateFullWidth then width = PlainWidth(plate) and (PlainWidth(plate) - 2) or width end
    o:SetSize(width, db.plateHeight)
    local anchor = hb or NameText(plate) or plate
    if not pcall(o.SetPoint, o, "BOTTOM", anchor, "TOP", 0, off + 1) then
        o:SetPoint("BOTTOM", plate, "TOP", 0, off + 1)
    end
end

local function Attach(unit, plate, slot, own)
    if bySlot[slot] then Release(bySlot[slot]) end
    if byUnit[unit] then Release(byUnit[unit]) end
    local db = ns.db
    local o = Acquire()
    o:SetParent(plate)
    local level = Call(plate.GetFrameLevel, plate)
    if not IsSecret(level) and type(level) == "number" then o:SetFrameLevel(level + 10) end
    o:ClearAllPoints()
    Place(o, plate)
    local c = ns.ELEMENT_COLORS[slot]
    o:SetStatusBarColor(c[1], c[2], c[3], 0.85)
    ns.SetGlow(o, c[1], c[2], c[3], 0.35)
    ns.SkinHeight(o, db.plateHeight)
    o.spark:SetSize(max(6, db.plateHeight * 1.5), db.plateHeight * 2 + 6)
    if IsSecret(own) then
        if not pcall(o.SetAlphaFromBoolean, o, own, 1, 0) then o:SetAlpha(1) end
    else
        o:SetAlpha(1)
    end
    o.unit, o.slot = unit, slot
    byUnit[unit], bySlot[slot] = o, o
    o:Show()
end

-- the slot whose ticking totem this plate's (readable) name belongs to
local function SlotForName(name)
    for i = 1, ns.NUM_SLOTS do
        local s = ns.slots[i]
        if s.active and s.entry and s.entry.tick and not bySlot[i] then
            if (s.name and name == s.name) or ns.NameMatches(s.entry, name) then return i end
        end
    end
end

-- the most recently dropped ticking totem that has no plate yet
local function RecentTickSlot(now)
    local best, bestStart
    for i = 1, ns.NUM_SLOTS do
        local s = ns.slots[i]
        if s.active and s.entry and s.entry.tick and s.start and not bySlot[i]
            and now - s.start < MATCH_WINDOW and (not bestStart or s.start > bestStart) then
            best, bestStart = i, s.start
        end
    end
    return best
end

local function PruneRecent(now)
    for n = #recent, 1, -1 do
        local r = recent[n]
        if now - r.time > MATCH_WINDOW or GetPlate(r.unit) ~= r.plate then tremove(recent, n) end
    end
end

local function TryPlate(unit)
    if byUnit[unit] then return end
    local plate = GetPlate(unit)
    if not plate then return end

    local own = Ownership(unit)
    if not IsSecret(own) and not own then return end

    local name = Call(UnitName, unit)
    if not IsSecret(name) then
        if not name then return end
        local slot = SlotForName(name)
        if slot then Attach(unit, plate, slot, own) end
        return
    end

    local now = GetTime()
    local slot = RecentTickSlot(now)
    if slot then
        Attach(unit, plate, slot, own)
    else
        PruneRecent(now)
        tinsert(recent, { unit = unit, plate = plate, own = own, time = now })
    end
end

function ns.OnPlateAdded(unit)
    if IsSecret(unit) or not ns.db.plateSpark or ns.testMode then return end
    TryPlate(unit)
end

function ns.OnPlateRemoved(unit)
    if IsSecret(unit) then return end
    if byUnit[unit] then Release(byUnit[unit]) end
    for n = #recent, 1, -1 do
        if recent[n].unit == unit then tremove(recent, n) end
    end
end

-- your cast came in after the plate appeared
function ns.OnTotemCast(slot, now)
    if not ns.db.plateSpark then return end
    local s = ns.slots[slot]
    if not (s.active and s.entry and s.entry.tick) or bySlot[slot] then return end
    PruneRecent(now)
    local r = tremove(recent)
    if r then Attach(r.unit, r.plate, slot, r.own) end
end

function ns.ReleaseSlotPlates(slot)
    if bySlot[slot] then Release(bySlot[slot]) end
end

-- look again at plates already on screen (out of combat, or after a setting change)
function ns.ScanPlates()
    if not ns.db.plateSpark or ns.testMode or not C_NamePlate then return end
    local plates = Call(C_NamePlate.GetNamePlates)
    if type(plates) ~= "table" or IsSecret(plates) then return end
    for _, plate in ipairs(plates) do
        local unit = plate.namePlateUnitToken
        if unit and not IsSecret(unit) and not byUnit[unit] then
            local name = Call(UnitName, unit)
            if not IsSecret(name) then TryPlate(unit) end
        end
    end
end

function ns.RefreshPlates()
    for _, o in pairs(byUnit) do Release(o) end
    wipe(recent)
    ns.ScanPlates()
end

function ns.UpdatePlateSparks(now)
    for _, o in pairs(byUnit) do
        local p = ns.TickProgress(ns.slots[o.slot], now)
        if p then
            o:SetValue(p)
            o:Show()
        else
            o:Hide()
        end
    end
end
