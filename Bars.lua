-- TotemSync: the four bars
local _, ns = ...

local GetTime, max, min = GetTime, math.max, math.min

local WHITE = "Interface\\Buttons\\WHITE8X8"
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local NO_BUFF_BORDER = { 0.85, 0.16, 0.16 }

local INTERP = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
local DIRECTION = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1

local container
local bars = {}

local function Crisp(tex)
    if tex.SetSnapToPixelGrid then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
    return tex
end

local function ParseOrder(str)
    local order, seen = {}, {}
    if type(str) == "string" then
        for d in str:gmatch("%d") do
            local n = tonumber(d)
            if n >= 1 and n <= ns.NUM_SLOTS and not seen[n] then
                seen[n] = true
                order[#order + 1] = n
            end
        end
    end
    if #order ~= ns.NUM_SLOTS then return ParseOrder(ns.defaults.order) end
    return order
end
ns.ParseOrder = ParseOrder

local function CreateBar(slot)
    local bar = CreateFrame("StatusBar", nil, container)
    bar.slot = slot
    bar:SetStatusBarTexture(WHITE)
    Crisp(bar:GetStatusBarTexture())
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)

    -- soft halo while the totem's buff is on you
    bar.glow = Crisp(bar:CreateTexture(nil, "BACKGROUND", nil, -8))
    bar.glow:SetTexture(WHITE)
    bar.glow:SetPoint("TOPLEFT", -3, 3)
    bar.glow:SetPoint("BOTTOMRIGHT", 3, -3)
    bar.glow:SetBlendMode("ADD")

    bar.border = Crisp(bar:CreateTexture(nil, "BACKGROUND", nil, -7))
    bar.border:SetPoint("TOPLEFT", -1, 1)
    bar.border:SetPoint("BOTTOMRIGHT", 1, -1)

    bar.bg = Crisp(bar:CreateTexture(nil, "BACKGROUND", nil, -6))
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(0.06, 0.06, 0.07, 0.85)

    -- brief flash on each tick
    bar.flash = Crisp(bar:CreateTexture(nil, "OVERLAY", nil, 1))
    bar.flash:SetAllPoints()
    bar.flash:SetColorTexture(1, 1, 1, 1)
    bar.flash:SetBlendMode("ADD")
    bar.flash:SetAlpha(0)

    bar.spark = bar:CreateTexture(nil, "OVERLAY", nil, 2)
    bar.spark:SetTexture(SPARK)
    bar.spark:SetBlendMode("ADD")
    bar.spark:Hide()

    return bar
end

local function SavePosition()
    local point, _, relPoint, x, y = container:GetPoint(1)
    ns.db.point = { point, relPoint, x, y }
end

function ns.CreateBars()
    container = CreateFrame("Frame", "TotemSyncBars", UIParent)
    container:SetMovable(true)
    container:SetClampedToScreen(true)
    container:RegisterForDrag("LeftButton")
    container:SetScript("OnDragStart", function(self)
        if not ns.db.locked then self:StartMoving() end
    end)
    container:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)

    container.mover = container:CreateTexture(nil, "BACKGROUND", nil, -8)
    container.mover:SetPoint("TOPLEFT", -4, 4)
    container.mover:SetPoint("BOTTOMRIGHT", 4, -4)
    container.mover:SetColorTexture(0.2, 0.6, 1, 0.35)

    container.label = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    container.label:SetPoint("BOTTOM", container, "TOP", 0, 6)
    container.label:SetText("TotemSync - drag, then /ts lock")

    for i = 1, ns.NUM_SLOTS do bars[i] = CreateBar(i) end

    container:SetScript("OnUpdate", ns.OnUpdate)
    ns.ApplyLayout()
    ns.UpdateAllBars()
end

function ns.ApplyLayout()
    if not container then return end
    local db = ns.db
    local w, h, sp = db.width, db.height, db.spacing

    container:SetScale(db.scale)
    container:ClearAllPoints()
    local pt = db.point
    container:SetPoint(pt[1] or "CENTER", UIParent, pt[2] or "CENTER", pt[3] or 0, pt[4] or 0)

    local order = ParseOrder(db.order)
    local prev
    for _, slot in ipairs(order) do
        local bar = bars[slot]
        bar:SetSize(w, h)
        bar:ClearAllPoints()
        if not prev then
            bar:SetPoint("TOPLEFT", container, "TOPLEFT", 1, -1)
        elseif db.vertical then
            bar:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -(sp + 2))
        else
            bar:SetPoint("TOPLEFT", prev, "TOPRIGHT", sp + 2, 0)
        end
        bar.spark:SetSize(max(6, h * 2), h * 3 + 4)
        prev = bar
    end

    local n = ns.NUM_SLOTS
    if db.vertical then
        container:SetSize(w + 2, n * (h + 2) + (n - 1) * sp)
    else
        container:SetSize(n * (w + 2) + (n - 1) * sp, h + 2)
    end

    local unlocked = not db.locked
    container:EnableMouse(unlocked)
    container.mover:SetShown(unlocked)
    container.label:SetShown(unlocked)
end

function ns.UpdateVisibility()
    if not container then return end
    container:SetShown(ns.isShaman or ns.testMode or not ns.db.locked)
end

local function SetFill(bar, s)
    local db = ns.db
    bar.manual = nil
    if db.durationFill and s.durObj and bar.SetTimerDuration then
        if pcall(bar.SetTimerDuration, bar, s.durObj, INTERP, DIRECTION) then return end
    end
    if bar.ClearTimerDuration then pcall(bar.ClearTimerDuration, bar) end
    if db.durationFill and s.start and s.duration and s.duration > 0 then
        bar.manual = true
        bar:SetMinMaxValues(0, s.duration)
    else
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(1)
    end
end

function ns.UpdateBar(i)
    local bar = bars[i]
    if not bar then return end
    local s, db = ns.slots[i], ns.db
    local c = ns.ELEMENT_COLORS[i]

    if not s.active then
        bar.manual = nil
        bar:SetStatusBarColor(c[1], c[2], c[3], 0)
        bar.border:SetColorTexture(0, 0, 0, 1)
        bar.glow:Hide()
        bar.spark:Hide()
        bar.flash:SetAlpha(0)
        bar:SetAlpha(db.showEmpty and 0.6 or 0)
        return
    end

    bar:SetAlpha(1)
    if s.buff == "no" then
        bar.glow:Hide()
        if db.noBuffStyle == "red" then
            bar:SetStatusBarColor(NO_BUFF_BORDER[1], NO_BUFF_BORDER[2], NO_BUFF_BORDER[3], 1)
            bar.border:SetColorTexture(0, 0, 0, 1)
        else
            bar:SetStatusBarColor(c[1] * 0.4, c[2] * 0.4, c[3] * 0.4, 1)
            bar.border:SetColorTexture(NO_BUFF_BORDER[1], NO_BUFF_BORDER[2], NO_BUFF_BORDER[3], 1)
        end
    else
        bar:SetStatusBarColor(c[1], c[2], c[3], 1)
        bar.border:SetColorTexture(0, 0, 0, 1)
        bar.glow:SetVertexColor(c[1], c[2], c[3], 0.35)
        bar.glow:Show()
    end
    bar.spark:SetVertexColor(1, 1, 1, 1)
    SetFill(bar, s)
end

function ns.UpdateAllBars()
    for i = 1, ns.NUM_SLOTS do ns.UpdateBar(i) end
end

function ns.OnUpdate()
    local now = GetTime()
    local db = ns.db
    for i = 1, ns.NUM_SLOTS do
        local bar, s = bars[i], ns.slots[i]
        if s.active then
            if bar.manual then
                bar:SetValue(max(0, s.start + s.duration - now))
                if ns.testMode and now > s.start + s.duration then s.start = now end
            end
            local p = ns.TickProgress(s, now)
            if p and db.barSpark then
                if bar.lastP and p < bar.lastP then bar.flashAt = now end
                bar.lastP = p
                bar.spark:ClearAllPoints()
                bar.spark:SetPoint("CENTER", bar, "LEFT", p * db.width, 0)
                bar.spark:Show()
                local f = bar.flashAt and (1 - (now - bar.flashAt) / 0.3) or 0
                bar.flash:SetAlpha(min(0.6, max(0, f * 0.6)))
            else
                bar.lastP = nil
                bar.spark:Hide()
                bar.flash:SetAlpha(0)
            end
        end
    end
    if ns.UpdatePlateSparks then ns.UpdatePlateSparks(now) end
end
