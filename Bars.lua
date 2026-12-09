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
local ClearTimer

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

---------------------------------------------------------------------------
-- shared skin (bars and nameplate tick bars): modern Forever look
--   soft outer glow, 1px dark border, recessed dark track with an inner shadow,
--   and a bevelled fill (light top edge, darker bottom)
---------------------------------------------------------------------------
local function Gradient(tex, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
    if CreateColor and tex.SetGradient then
        tex:SetGradient(orientation, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
    else
        tex:SetColorTexture(r2, g2, b2, (a1 + a2) / 2)
    end
end

local GLOW_SIZE = 4

-- four strips fading outwards from the border
local function CreateGlow(frame)
    local glow = {}
    local function strip(p1, rp1, x1, y1, p2, rp2, x2, y2)
        local t = Crisp(frame:CreateTexture(nil, "BACKGROUND", nil, -8))
        t:SetTexture(WHITE)
        t:SetBlendMode("ADD")
        t:SetPoint(p1, frame, rp1, x1, y1)
        t:SetPoint(p2, frame, rp2, x2, y2)
        glow[#glow + 1] = t
        return t
    end
    glow.top = strip("BOTTOMLEFT", "TOPLEFT", -1, 1, "TOPRIGHT", "TOPRIGHT", 1, 1 + GLOW_SIZE)
    glow.bottom = strip("TOPLEFT", "BOTTOMLEFT", -1, -1, "BOTTOMRIGHT", "BOTTOMRIGHT", 1, -1 - GLOW_SIZE)
    glow.left = strip("TOPRIGHT", "TOPLEFT", -1, 1, "BOTTOMLEFT", "BOTTOMLEFT", -1 - GLOW_SIZE, -1)
    glow.right = strip("TOPLEFT", "TOPRIGHT", 1, 1, "BOTTOMRIGHT", "BOTTOMRIGHT", 1 + GLOW_SIZE, -1)
    return glow
end

function ns.SetGlow(skin, r, g, b, a)
    local glow = skin.glow
    if not r then
        for _, t in ipairs(glow) do t:Hide() end
        return
    end
    -- min colour is bottom/left, max colour is top/right
    Gradient(glow.top, "VERTICAL", r, g, b, a, r, g, b, 0)
    Gradient(glow.bottom, "VERTICAL", r, g, b, 0, r, g, b, a)
    Gradient(glow.left, "HORIZONTAL", r, g, b, 0, r, g, b, a)
    Gradient(glow.right, "HORIZONTAL", r, g, b, a, r, g, b, 0)
    for _, t in ipairs(glow) do t:Show() end
end

function ns.SetBorder(skin, r, g, b)
    skin.border:SetColorTexture(r, g, b, 1)
end

-- frame is a StatusBar using WHITE as its texture
function ns.CreateSkin(frame)
    local skin = frame
    skin.glow = CreateGlow(frame)

    skin.border = Crisp(frame:CreateTexture(nil, "BACKGROUND", nil, -7))
    skin.border:SetPoint("TOPLEFT", -1, 1)
    skin.border:SetPoint("BOTTOMRIGHT", 1, -1)
    skin.border:SetColorTexture(0, 0, 0, 1)

    skin.bg = Crisp(frame:CreateTexture(nil, "BACKGROUND", nil, -6))
    skin.bg:SetAllPoints()
    skin.bg:SetTexture(WHITE)
    Gradient(skin.bg, "VERTICAL", 0.09, 0.09, 0.11, 0.9, 0.03, 0.03, 0.04, 0.9)

    -- inner shadow along the top of the track
    skin.shadow = Crisp(frame:CreateTexture(nil, "BACKGROUND", nil, -5))
    skin.shadow:SetTexture(WHITE)
    skin.shadow:SetPoint("TOPLEFT")
    skin.shadow:SetPoint("TOPRIGHT")
    skin.shadow:SetHeight(1)
    skin.shadow:SetColorTexture(0, 0, 0, 0.6)

    -- bevel over the fill: follows the fill as it drains
    local fill = frame:GetStatusBarTexture()
    skin.bevel = Crisp(frame:CreateTexture(nil, "ARTWORK", nil, 2))
    skin.bevel:SetTexture(WHITE)
    skin.bevel:SetAllPoints(fill)
    Gradient(skin.bevel, "VERTICAL", 0, 0, 0, 0.35, 1, 1, 1, 0.12)

    skin.shine = Crisp(frame:CreateTexture(nil, "ARTWORK", nil, 3))
    skin.shine:SetTexture(WHITE)
    skin.shine:SetPoint("TOPLEFT", fill, "TOPLEFT")
    skin.shine:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
    skin.shine:SetHeight(1)
    skin.shine:SetColorTexture(1, 1, 1, 0.25)

    ns.SetGlow(skin)
    return skin
end

-- the shine line only reads well on bars taller than a few pixels
function ns.SkinHeight(skin, h)
    skin.shine:SetShown(h >= 5)
    skin.shadow:SetShown(h >= 4)
end

local function CreateBar(slot)
    local bar = CreateFrame("StatusBar", nil, container)
    bar.slot = slot
    bar:SetStatusBarTexture(WHITE)
    Crisp(bar:GetStatusBarTexture())
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    ns.CreateSkin(bar)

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
    ns.barsFrame = container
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
    container.label:SetText(ns.L["TotemSync - drag to move"])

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
        bar.spark:SetSize(max(6, h * 1.5), h * 2 + 6)
        ns.SkinHeight(bar, h)
        prev = bar
    end

    local n = ns.NUM_SLOTS
    if db.vertical then
        container:SetSize(w + 2, n * (h + 2) + (n - 1) * sp)
    else
        container:SetSize(n * (w + 2) + (n - 1) * sp, h + 2)
    end

    if ns.ApplyAlertLayout then ns.ApplyAlertLayout() end

    local unlocked = not db.locked
    -- above the settings window while it is being moved from there
    container:SetFrameStrata(unlocked and "FULLSCREEN_DIALOG" or "MEDIUM")
    container:EnableMouse(unlocked)
    container.mover:SetShown(unlocked)
    container.label:SetShown(unlocked)
end

function ns.UpdateVisibility()
    if not container then return end
    container:SetShown(ns.isShaman or ns.testMode or not ns.db.locked)
end

-- stop the game-driven timer so the bar can be set by hand again
local zeroDuration
ClearTimer = function(bar)
    if bar.ClearTimerDuration then
        if pcall(bar.ClearTimerDuration, bar) then return end
    end
    if bar.SetTimerDuration and C_DurationUtil and C_DurationUtil.CreateDuration then
        zeroDuration = zeroDuration or ns.Call(C_DurationUtil.CreateDuration)
        if zeroDuration then pcall(bar.SetTimerDuration, bar, zeroDuration, INTERP, DIRECTION) end
    end
end

local function SetFill(bar, s)
    local db = ns.db
    bar.manual = nil
    if db.durationFill and s.durObj and bar.SetTimerDuration then
        if pcall(bar.SetTimerDuration, bar, s.durObj, INTERP, DIRECTION) then return end
    end
    ClearTimer(bar)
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
        ClearTimer(bar)
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
        bar.bevel:Hide()
        bar.shine:Hide()
        bar:SetStatusBarColor(c[1], c[2], c[3], 0)
        ns.SetBorder(bar, 0, 0, 0)
        ns.SetGlow(bar)
        bar.spark:Hide()
        bar.flash:SetAlpha(0)
        bar:SetAlpha(db.showEmpty and 0.6 or 0)
        return
    end

    bar:SetAlpha(1)
    bar.bevel:Show()
    ns.SkinHeight(bar, db.height)
    if s.buff == "no" then
        ns.SetGlow(bar)
        local style = db.noBuffStyle
        if style == "red" then
            bar:SetStatusBarColor(NO_BUFF_BORDER[1], NO_BUFF_BORDER[2], NO_BUFF_BORDER[3], 1)
            bar.border:SetColorTexture(0, 0, 0, 1)
        elseif style == "shadow" then
            -- the element colour in shadow, nothing else
            bar:SetStatusBarColor(c[1] * 0.35, c[2] * 0.35, c[3] * 0.35, 1)
            bar.border:SetColorTexture(0, 0, 0, 1)
        elseif style == "gray" then
            -- the element colour with the colour taken out, slightly dimmed
            local lum = (c[1] * 0.299 + c[2] * 0.587 + c[3] * 0.114) * 0.6
            bar:SetStatusBarColor(lum, lum, lum, 1)
            bar.border:SetColorTexture(0, 0, 0, 1)
        else
            bar:SetStatusBarColor(c[1] * 0.4, c[2] * 0.4, c[3] * 0.4, 1)
            bar.border:SetColorTexture(NO_BUFF_BORDER[1], NO_BUFF_BORDER[2], NO_BUFF_BORDER[3], 1)
        end
    else
        bar:SetStatusBarColor(c[1], c[2], c[3], 1)
        ns.SetBorder(bar, 0, 0, 0)
        ns.SetGlow(bar, c[1], c[2], c[3], 0.45)
    end
    bar.spark:SetVertexColor(1, 1, 1, 1)
    SetFill(bar, s)
end

function ns.UpdateAllBars()
    for i = 1, ns.NUM_SLOTS do ns.UpdateBar(i) end
end

function ns.OnUpdate()
    -- nothing to animate without a totem down
    local s1, s2, s3, s4 = ns.slots[1], ns.slots[2], ns.slots[3], ns.slots[4]
    if not (s1.active or s2.active or s3.active or s4.active) then return end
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
