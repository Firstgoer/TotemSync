-- TotemSync: coloured dots on party / raid frames for members who have your totem buffs
--
-- Works on Blizzard's party and raid frames (CompactUnitFrame).
-- How a member's buff is known:
--   * out of combat: read straight from their auras (optionally only buffs from YOUR totems)
--   * in combat the game hides other players' auras, so: a buff we saw them
--     lose is shown as lost, and in the open world their distance to your
--     totem is used as an estimate; otherwise the last known state stays
--   * totems with no buff to read (Healing Stream, Mana Spring...) use the
--     distance estimate only
-- Totem buffs only reach your own party, so in a raid only your subgroup can get a dot.
local _, ns = ...

local IsSecret, Call = ns.IsSecret, ns.Call
local pairs, ipairs, type, wipe = pairs, ipairs, type, wipe

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local holders = {}     -- unit frame -> holder
local state = {}       -- unit -> { [slot] = true/false }
local auraIds = {}     -- unit -> { [slot] = auraInstanceID }
local subgroupOf = {}  -- "raidN" -> subgroup
local myGroup

local function UnitOf(frame)
    local unit = frame.unit
    if IsSecret(unit) or type(unit) ~= "string" then return end
    if unit == "player" or unit:match("^party%d") or unit:match("^raid%d") then return unit end
end

local function IsPlayerUnit(unit)
    if unit == "player" then return true end
    local same = Call(UnitIsUnit, unit, "player")
    return not IsSecret(same) and same and true or false
end

local function UpdateRoster()
    wipe(subgroupOf)
    myGroup = nil
    if not IsInRaid() then return end
    for i = 1, 40 do
        local _, _, sub = Call(GetRaidRosterInfo, i)
        if sub and not IsSecret(sub) then
            local unit = "raid" .. i
            subgroupOf[unit] = sub
            local me = Call(UnitIsUnit, unit, "player")
            if not IsSecret(me) and me then myGroup = sub end
        end
    end
end

local function SameGroup(unit)
    if not IsInRaid() or not myGroup then return true end
    if not unit:match("^raid%d") then return true end
    return subgroupOf[unit] == myGroup
end

---------------------------------------------------------------------------
-- dots
---------------------------------------------------------------------------
local function Round(tex, holder)
    local ok = pcall(function()
        local mask = holder:CreateMaskTexture()
        mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(tex)
        tex:AddMaskTexture(mask)
    end)
    return ok
end

local function CreateHolder(frame)
    local h = CreateFrame("Frame", nil, frame)
    local level = Call(frame.GetFrameLevel, frame)
    if not IsSecret(level) and type(level) == "number" then h:SetFrameLevel(level + 8) end
    h.frame = frame
    h.dots = {}
    for slot = 1, ns.NUM_SLOTS do
        local ring = h:CreateTexture(nil, "OVERLAY", nil, 1)
        ring:SetTexture(WHITE)
        ring:SetVertexColor(0, 0, 0, 0.9)
        Round(ring, h)
        local dot = h:CreateTexture(nil, "OVERLAY", nil, 2)
        dot:SetTexture(WHITE)
        dot:SetPoint("TOPLEFT", ring, "TOPLEFT", 1, -1)
        dot:SetPoint("BOTTOMRIGHT", ring, "BOTTOMRIGHT", -1, 1)
        local c = ns.ELEMENT_COLORS[slot]
        dot:SetVertexColor(c[1], c[2], c[3], 1)
        Round(dot, h)
        ring:Hide()
        dot:Hide()
        h.dots[slot] = { ring = ring, dot = dot }
    end
    h:Hide()
    return h
end

local function Track(frame)
    if not frame or holders[frame] then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    if not UnitOf(frame) then return end
    holders[frame] = CreateHolder(frame)
end

local function ScanFrames()
    for i = 1, 5 do Track(_G["CompactPartyFrameMember" .. i]) end
    for i = 1, 40 do Track(_G["CompactRaidFrame" .. i]) end
    for g = 1, 8 do
        for m = 1, 5 do Track(_G["CompactRaidGroup" .. g .. "Member" .. m]) end
    end
end

local function Visible(unit, slot)
    local s = ns.slots[slot]
    if ns.testMode then return s.active and s.buff ~= "no" end
    local st = state[unit]
    return st and st[slot] == true
end

local function Layout(h, unit)
    local db = ns.db
    for _, d in ipairs(h.dots) do d.ring:Hide() d.dot:Hide() end
    if not db.groupDots or not unit then h:Hide() return end

    local shown = {}
    for _, slot in ipairs(ns.ParseOrder(db.order)) do
        if Visible(unit, slot) then shown[#shown + 1] = slot end
    end
    local n = #shown
    if n == 0 then h:Hide() return end

    local size, gap, pos, inset = db.dotSize, 1, db.dotPosition, db.dotInset
    local vertical = pos == "LEFT" or pos == "RIGHT"
    local long = n * size + (n - 1) * gap
    h:SetSize(vertical and size or long, vertical and long or size)

    local x = pos:find("LEFT") and inset or pos:find("RIGHT") and -inset or 0
    local y = pos:find("TOP") and -inset or pos:find("BOTTOM") and inset or 0
    h:ClearAllPoints()
    h:SetPoint(pos, h.frame, pos, x, y)

    for k, slot in ipairs(shown) do
        local d = h.dots[slot]
        local step = (k - 1) * (size + gap)
        d.ring:ClearAllPoints()
        d.ring:SetPoint("TOPLEFT", h, "TOPLEFT", vertical and 0 or step, vertical and -step or 0)
        d.ring:SetSize(size, size)
        d.ring:Show()
        d.dot:Show()
    end
    h:Show()
end

function ns.UpdateGroupDots()
    for frame, h in pairs(holders) do Layout(h, UnitOf(frame)) end
end

---------------------------------------------------------------------------
-- who has which buff
---------------------------------------------------------------------------
local function Evaluate(unit, slot)
    local s = ns.slots[slot]
    if not (s.active and s.entry) then return false end
    local e = s.entry
    if IsPlayerUnit(unit) then return s.buff == "yes" end
    if not SameGroup(unit) then return false end

    if e.buffName then
        local readable, present, id = ns.QueryAura(e, unit, ns.db.groupOwnOnly)
        if readable then
            auraIds[unit] = auraIds[unit] or {}
            auraIds[unit][slot] = present and id or nil
            return present and true or false
        end
        local inRange = ns.EstimateUnitRange(unit, s, e)
        if inRange ~= nil then return inRange end
        local prev = state[unit] and state[unit][slot]
        return prev and true or false
    elseif e.rangeCheck then
        return ns.EstimateUnitRange(unit, s, e) == true
    end
    return false
end

function ns.PollGroup()
    if not ns.db.groupDots or ns.testMode or not ns.isShaman then return end
    local seen, changed = {}, false
    for frame in pairs(holders) do
        local unit = UnitOf(frame)
        if unit and not seen[unit] then
            seen[unit] = true
            local st = state[unit] or {}
            state[unit] = st
            for slot = 1, ns.NUM_SLOTS do
                local v = Evaluate(unit, slot)
                if st[slot] ~= v then st[slot], changed = v, true end
            end
        end
    end
    if changed then ns.UpdateGroupDots() end
end

function ns.ResetGroupSlot(slot)
    for _, st in pairs(state) do st[slot] = nil end
    for _, ids in pairs(auraIds) do ids[slot] = nil end
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")

local function OnUnitAura(unit, info)
    if IsSecret(unit) or IsSecret(info) or type(info) ~= "table" then return end
    local ids = auraIds[unit]
    if not ids then return end
    local removed = info.removedAuraInstanceIDs
    if not removed or IsSecret(removed) then return end
    local changed
    for _, id in ipairs(removed) do
        if not IsSecret(id) then
            for slot, known in pairs(ids) do
                if known == id then
                    ids[slot] = nil
                    if state[unit] then state[unit][slot] = false end
                    changed = true
                end
            end
        end
    end
    if changed then ns.UpdateGroupDots() end
end

events:SetScript("OnEvent", function(_, event, unit, info)
    if event == "UNIT_AURA" then
        OnUnitAura(unit, info)
    else
        UpdateRoster()
        wipe(state)
        wipe(auraIds)
        ScanFrames()
        ns.PollGroup()
        ns.UpdateGroupDots()
    end
end)

function ns.CreateGroupDots()
    if CompactUnitFrame_SetUnit and hooksecurefunc then
        hooksecurefunc("CompactUnitFrame_SetUnit", function(frame)
            if not holders[frame] then Track(frame) end
        end)
    end
    UpdateRoster()
    ScanFrames()
    if ns.isShaman then
        events:RegisterEvent("GROUP_ROSTER_UPDATE")
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
        events:RegisterEvent("UNIT_AURA")
    end
end
