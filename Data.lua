-- TotemSync: totem data
--
-- Each entry is keyed by the RANK 1 spell id. The addon reads the spell's name
-- from the game at login, so every rank and every client language matches the
-- same entry. Entries whose spell doesn't exist on this client are skipped.
--
--   element    1 Fire, 2 Earth, 3 Water, 4 Air (the totem slot)
--   buff       spell id of the aura the totem puts on you (any rank; the name is used)
--   tick       seconds between pulses: the bar and nameplate show a tick spark
--   rangeCheck no aura to read, but standing in range matters (estimated from
--              where you dropped it, open world only)
--   range      yards for the estimate (default 20)
--
-- Tick periods and aura ids follow the original game; check them in-game with
-- /tsync debug and report anything that is off.
local _, ns = ...

local FIRE, EARTH, WATER, AIR = 1, 2, 3, 4
ns.FIRE, ns.EARTH, ns.WATER, ns.AIR = FIRE, EARTH, WATER, AIR

ns.ELEMENT_NAMES = { "Fire", "Earth", "Water", "Air" }

-- modern, slightly desaturated element colours
ns.ELEMENT_COLORS = {
    [FIRE]  = { 1.00, 0.45, 0.16 },
    [EARTH] = { 0.62, 0.82, 0.28 },
    [WATER] = { 0.25, 0.62, 1.00 },
    [AIR]   = { 0.72, 0.86, 1.00 },
}

-- buffIds: every rank of the aura the totem puts on party members. The game's
-- own aura display (party/raid dots) matches by exact spell ID, so a missing rank
-- is a dot that never lights. Ranks and the Forever changes (Windfury and
-- Grounding as party buffs, Flametongue's effect auras, Mana Tide rank 4) follow
-- the measurements in ShamanPower's party range module.
ns.TOTEM_DATA = {
    -- Earth
    { id = 8075,  element = EARTH, buff = 8076,  buffIds = { 8076, 8162, 8163, 10441, 25362 } },          -- Strength of Earth Totem
    { id = 8071,  element = EARTH, buff = 8072,  buffIds = { 8072, 8156, 8157, 10403, 10404, 10405 } },   -- Stoneskin Totem
    { id = 2484,  element = EARTH, tick = 3 },                                                           -- Earthbind Totem
    { id = 8143,  element = EARTH, tick = 4, rangeCheck = true, range = 30 },                            -- Tremor Totem
    { id = 5730,  element = EARTH },                                                                     -- Stoneclaw Totem
    { id = 2062,  element = EARTH },                                                                     -- Earth Elemental Totem

    -- Fire
    { id = 3599,  element = FIRE },                                                                      -- Searing Totem
    { id = 8190,  element = FIRE,  tick = 2 },                                                           -- Magma Totem
    { id = 1535,  element = FIRE },                                                                      -- Fire Nova Totem
    { id = 8181,  element = FIRE,  buff = 8182,  buffIds = { 8182, 10476, 10477 } },                    -- Frost Resistance Totem
    { id = 8227,  element = FIRE,  buff = 8230,  buffIds = { 8230, 8250, 10521, 15036 } },              -- Flametongue Totem (effect auras)
    { id = 30706, element = FIRE,  buff = 30708, buffIds = { 30708 } },                                 -- Totem of Wrath
    { id = 2894,  element = FIRE },                                                                      -- Fire Elemental Totem

    -- Water
    { id = 5394,  element = WATER, tick = 2, buff = 5672, buffIds = { 5672, 6371, 6372, 10460, 10461 } },        -- Healing Stream Totem
    { id = 5675,  element = WATER, tick = 2, buff = 5677, buffIds = { 5677, 10491, 10493, 10494 } },             -- Mana Spring Totem
    { id = 8184,  element = WATER, buff = 8185,  buffIds = { 8185, 10534, 10535 } },                             -- Fire Resistance Totem
    { id = 8166,  element = WATER, tick = 5, rangeCheck = true },                                                -- Poison Cleansing Totem
    { id = 8170,  element = WATER, tick = 5, rangeCheck = true },                                                -- Disease Cleansing / Cleansing Totem
    { id = 16190, element = WATER, tick = 3, buff = 16191, buffIds = { 16191, 17355, 17360, 1325257 } },         -- Mana Tide Totem

    -- Air
    { id = 8835,  element = AIR,   buff = 8836,  buffIds = { 8836, 10626, 25360 } },                    -- Grace of Air Totem
    { id = 8512,  element = AIR,   tick = 5, buff = 8515, buffIds = { 8515, 10609, 10612 } },            -- Windfury Totem (a party buff on Forever)
    { id = 10595, element = AIR,   buff = 10596, buffIds = { 10596, 10598, 10599 } },                   -- Nature Resistance Totem
    { id = 15107, element = AIR,   buff = 15108, buffIds = { 15108, 15109, 15110 } },                   -- Windwall Totem
    { id = 8177,  element = AIR,   buff = 8178,  buffIds = { 8178 } },                                  -- Grounding Totem
    { id = 25908, element = AIR,   buff = 25909, buffIds = { 25909 } },                                 -- Tranquil Air Totem
    { id = 3738,  element = AIR,   buff = 2895,  buffIds = { 2895 } },                                  -- Wrath of Air Totem
    { id = 6495,  element = AIR },                                                                       -- Sentry Totem
}

-- [element] = { [buff spell id] = true } over every totem of that element: only
-- one totem per element is ever down, so whichever buff is present is the right one
ns.ELEMENT_BUFF_IDS = {}
for _, e in ipairs(ns.TOTEM_DATA) do
    if e.buffIds then
        local map = ns.ELEMENT_BUFF_IDS[e.element] or {}
        ns.ELEMENT_BUFF_IDS[e.element] = map
        for _, id in ipairs(e.buffIds) do map[id] = true end
    end
end
