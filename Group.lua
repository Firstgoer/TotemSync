-- TotemSync: coloured dots on party / raid frames for members who have your totem buffs
--
-- The dots are drawn by the game itself: each frame gets one of Blizzard's aura
-- containers (Blizzard_AuraContainer) bound to that frame's unit, with one slot
-- per element. A slot only accepts that element's totem buffs (every rank, by
-- spell id) and, with "Only buffs from my totems", only your own (HELPFUL|PLAYER).
-- The game shows the slot's dot while the member has the buff and hides it the
-- moment it's gone, in combat and in instances too; the addon never reads it.
--
-- Rules the game sets: containers are built out of combat only, and a dot's look
-- and place can only be set while the game creates it, so changing a dot setting
-- in combat waits for the fight to end.
--
-- Your own frame is the exception: its dots follow the same state as the bars.
--
-- Frames supported: Blizzard's party and raid frames, and HealKit's frames.
local _, ns = ...

local IsSecret, Call = ns.IsSecret, ns.Call
local pairs, ipairs, type = pairs, ipairs, type

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local holders = {}       -- unit frame -> holder
local rebuildPending = false
local engineLoaded

local function UnitOf(frame)
    local unit = frame.unit
    if IsSecret(unit) or type(unit) ~= "string" then return end
    if unit == "player" or unit:match("^party%d$") or unit:match("^raid%d+$") then return unit end
end

local function IsPlayerUnit(unit)
    if unit == "player" then return true end
    local same = Call(UnitIsUnit, unit, "player")
    return not IsSecret(same) and same and true or false
end

---------------------------------------------------------------------------
-- where each element's dot sits on a frame (fixed places, in the bar order)
---------------------------------------------------------------------------
local function Placement(slot)
    local db = ns.db
    local order = ns.ParseOrder(db.order)
    local k = 1
    for i, s in ipairs(order) do if s == slot then k = i end end
    local n, size, gap, pos, inset = #order, db.dotSize, 1, db.dotPosition, db.dotInset
    local step = (k - 1) * (size + gap)
    local long = n * size + (n - 1) * gap

    if pos == "LEFT" or pos == "RIGHT" then
        local x = pos == "LEFT" and inset or -inset
        return pos, x, long / 2 - size / 2 - step
    end
    local y = pos:find("TOP") and -inset or inset
    local x
    if pos:find("LEFT") then
        x = inset + step
    elseif pos:find("RIGHT") then
        x = -inset - (n - k) * (size + gap)
    else
        x = -long / 2 + size / 2 + step
    end
    return pos, x, y
end

-- a round dot with a dark rim on `owner`, `size` across
local function PaintDot(owner, size, c)
    local function round(tex)
        pcall(function()
            local mask = owner:CreateMaskTexture()
            mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(tex)
            tex:AddMaskTexture(mask)
        end)
    end
    local ring = owner:CreateTexture(nil, "OVERLAY", nil, 1)
    ring:SetTexture(WHITE)
    ring:SetVertexColor(0, 0, 0, 0.9)
    ring:SetAllPoints(owner)
    round(ring)
    local dot = owner:CreateTexture(nil, "OVERLAY", nil, 2)
    dot:SetTexture(WHITE)
    dot:SetVertexColor(c[1], c[2], c[3], 1)
    dot:SetPoint("TOPLEFT", owner, "TOPLEFT", 1, -1)
    dot:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -1, 1)
    round(dot)
end

---------------------------------------------------------------------------
-- the game-drawn dots (everyone but you)
---------------------------------------------------------------------------
local function EngineAvailable()
    if engineLoaded == nil then
        if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer") end
        local ok, probe = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
        engineLoaded = ok and probe and type(probe.AddAuraSlot) == "function" or false
        if ok and probe then probe:Hide() end
    end
    return engineLoaded
end

local function RetireContainer(h)
    local c = h.container
    if not c then return end
    pcall(c.SetEnabled, c, false)
    pcall(c.SetUnit, c, "none")
    c:Hide()
    h.container = nil
end

-- the unit the game should watch for this frame ("none" for you: your dots are ours)
local function EngineUnit(frame)
    local unit = UnitOf(frame)
    if not unit or IsPlayerUnit(unit) then return "none" end
    return unit
end

local function BuildContainer(h)
    RetireContainer(h)
    local db = ns.db
    if not db.groupDots or not ns.isShaman or not EngineAvailable() then return end

    local frame = h.frame
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, frame, "CustomAuraContainerTemplate")
    if not ok or not c then return end
    c:SetAllPoints(frame)
    local level = Call(frame.GetFrameLevel, frame)
    if not IsSecret(level) and type(level) == "number" then c:SetFrameLevel(level + 10) end
    pcall(c.EnableMouse, c, false)
    if c.SetEditModePreviewEnabled then pcall(c.SetEditModePreviewEnabled, c, false) end

    local filter = db.groupOwnOnly and "HELPFUL|PLAYER" or "HELPFUL"
    local size = db.dotSize
    for slot = 1, ns.NUM_SLOTS do
        local ids = ns.ELEMENT_BUFF_IDS[slot]
        if ids then
            local point, x, y = Placement(slot)
            local color = ns.ELEMENT_COLORS[slot]
            pcall(c.AddAuraSlot, c, "e" .. slot, filter, {
                candidateFilters = { includeSpellIDs = ids },
                -- the only moment the game lets us shape and place the dot
                initializeFrame = function(button)
                    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
                    if button.SetMouseMotionEnabled then pcall(button.SetMouseMotionEnabled, button, false) end
                    button:ClearAllPoints()
                    button:SetSize(size, size)
                    button:SetPoint(point, frame, point, x, y)
                    PaintDot(button, size, color)
                end,
            })
        end
    end
    pcall(c.SetUnit, c, EngineUnit(frame))
    pcall(c.SetEnabled, c, true)
    pcall(c.UpdateAllAuras, c)
    h.container = c
end

---------------------------------------------------------------------------
-- our own dots (your frame, and the /tsync test preview)
---------------------------------------------------------------------------
local function LayoutOwnDots(h)
    local db = ns.db
    for slot, d in ipairs(h.dots) do
        local point, x, y = Placement(slot)
        d:ClearAllPoints()
        d:SetSize(db.dotSize, db.dotSize)
        d:SetPoint(point, h.frame, point, x, y)
    end
end

local function CreateHolder(frame)
    local h = { frame = frame, dots = {} }
    local overlay = CreateFrame("Frame", nil, frame)
    overlay:SetAllPoints(frame)
    local level = Call(frame.GetFrameLevel, frame)
    if not IsSecret(level) and type(level) == "number" then overlay:SetFrameLevel(level + 11) end
    h.overlay = overlay
    for slot = 1, ns.NUM_SLOTS do
        local d = CreateFrame("Frame", nil, overlay)
        PaintDot(d, ns.db.dotSize, ns.ELEMENT_COLORS[slot])
        d:Hide()
        h.dots[slot] = d
    end
    LayoutOwnDots(h)
    return h
end

-- which of your own dots are lit right now, worked out once per redraw
local ownLit = {}
local function ComputeOwnLit()
    for slot = 1, ns.NUM_SLOTS do
        local s = ns.slots[slot]
        if not s.active then
            ownLit[slot] = false
        elseif ns.testMode then
            ownLit[slot] = s.buff ~= "no"
        else
            ownLit[slot] = s.buff == "yes" and s.entry ~= nil and s.entry.buffIds ~= nil
        end
    end
end

function ns.UpdateGroupDots()
    local on = ns.db.groupDots
    ComputeOwnLit()
    for frame, h in pairs(holders) do
        -- our dots only ever show on your frame (or everywhere in test mode)
        local mine = false
        if on then
            if ns.testMode then
                mine = true
            else
                local unit = UnitOf(frame)
                mine = unit ~= nil and IsPlayerUnit(unit)
            end
        end
        for slot, d in ipairs(h.dots) do
            local show = mine and ownLit[slot] or false
            if d:IsShown() ~= show then d:SetShown(show) end
        end
    end
end

-- Core calls this when a totem or your buff state changes
ns.PollGroup = ns.UpdateGroupDots
function ns.ResetGroupSlot() end

---------------------------------------------------------------------------
-- frames
---------------------------------------------------------------------------
local function Track(frame)
    if not frame or holders[frame] then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    if frame.fake then return end   -- HealKit's settings previews
    if not UnitOf(frame) then return end
    local h = CreateHolder(frame)
    holders[frame] = h
    if InCombatLockdown() then rebuildPending = true else BuildContainer(h) end
end

-- a frame now shows someone else: point its container at them
local function Retarget(frame)
    local h = holders[frame]
    if not h then return Track(frame) end
    if h.container then pcall(h.container.SetUnit, h.container, EngineUnit(frame)) end
end

local FRAME_NAMES = {}
for i = 1, 5 do FRAME_NAMES[#FRAME_NAMES + 1] = "CompactPartyFrameMember" .. i end
for i = 1, 40 do FRAME_NAMES[#FRAME_NAMES + 1] = "CompactRaidFrame" .. i end
for g = 1, 8 do
    for m = 1, 5 do FRAME_NAMES[#FRAME_NAMES + 1] = "CompactRaidGroup" .. g .. "Member" .. m end
end

local function ScanFrames()
    for i = 1, #FRAME_NAMES do Track(_G[FRAME_NAMES[i]]) end
    local hk = _G.HealKit
    if type(hk) == "table" and type(hk.cells) == "table" then
        for _, cell in ipairs(hk.cells) do Track(cell) end
    end
end

-- a dot setting changed: the game only lets us shape dots while creating them, so
-- the containers are made again (once the fight is over, and once a slider stops)
local builtKey, rebuildToken

local function SettingsKey()
    local db = ns.db
    return table.concat({ tostring(db.groupDots), tostring(db.groupOwnOnly), db.dotPosition,
        db.dotSize, db.dotInset, db.order }, ":")
end

local function RebuildNow()
    if InCombatLockdown() then rebuildPending = true return end
    rebuildPending = false
    builtKey = SettingsKey()
    ScanFrames()
    for _, h in pairs(holders) do BuildContainer(h) end
end

function ns.RebuildGroupDots()
    for _, h in pairs(holders) do LayoutOwnDots(h) end
    ns.UpdateGroupDots()
    if SettingsKey() == builtKey then return end
    local token = {}
    rebuildToken = token
    C_Timer.After(0.4, function()
        if rebuildToken == token then RebuildNow() end
    end)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if rebuildPending then
            RebuildNow()
            ns.UpdateGroupDots()
        else
            ScanFrames()
        end
    else
        if not InCombatLockdown() then ScanFrames() end
        for frame in pairs(holders) do Retarget(frame) end
        ns.UpdateGroupDots()
    end
end)

function ns.CreateGroupDots()
    if not ns.isShaman then return end
    if CompactUnitFrame_SetUnit and hooksecurefunc then
        hooksecurefunc("CompactUnitFrame_SetUnit", function(frame) Retarget(frame) end)
    end
    events:RegisterEvent("GROUP_ROSTER_UPDATE")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    builtKey = SettingsKey()
    ScanFrames()
    -- frames from other addons (HealKit) may appear after us
    C_Timer.After(3, function() if not InCombatLockdown() then ScanFrames() end ns.UpdateGroupDots() end)
end
