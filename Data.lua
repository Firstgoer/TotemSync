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
-- /ts debug and report anything that is off.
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

ns.TOTEM_DATA = {
    -- Earth
    { id = 8075,  element = EARTH, buff = 8076 },               -- Strength of Earth Totem
    { id = 8071,  element = EARTH, buff = 8072 },               -- Stoneskin Totem
    { id = 2484,  element = EARTH, tick = 3 },                  -- Earthbind Totem
    { id = 8143,  element = EARTH, tick = 4, rangeCheck = true, range = 30 }, -- Tremor Totem
    { id = 5730,  element = EARTH },                            -- Stoneclaw Totem
    { id = 2062,  element = EARTH },                            -- Earth Elemental Totem

    -- Fire
    { id = 3599,  element = FIRE },                             -- Searing Totem
    { id = 8190,  element = FIRE,  tick = 2 },                  -- Magma Totem
    { id = 1535,  element = FIRE },                             -- Fire Nova Totem
    { id = 8181,  element = FIRE,  buff = 8182 },               -- Frost Resistance Totem
    { id = 8227,  element = FIRE,  rangeCheck = true },         -- Flametongue Totem
    { id = 30706, element = FIRE,  rangeCheck = true },         -- Totem of Wrath
    { id = 2894,  element = FIRE },                             -- Fire Elemental Totem

    -- Water
    { id = 5394,  element = WATER, tick = 2, rangeCheck = true }, -- Healing Stream Totem
    { id = 5675,  element = WATER, tick = 2, rangeCheck = true }, -- Mana Spring Totem
    { id = 8184,  element = WATER, buff = 8185 },               -- Fire Resistance Totem
    { id = 8166,  element = WATER, tick = 5, rangeCheck = true }, -- Poison Cleansing Totem
    { id = 8170,  element = WATER, tick = 5, rangeCheck = true }, -- Disease Cleansing / Cleansing Totem
    { id = 16190, element = WATER, tick = 3, rangeCheck = true }, -- Mana Tide Totem

    -- Air
    { id = 8835,  element = AIR,   buff = 8836 },               -- Grace of Air Totem
    { id = 8512,  element = AIR,   tick = 5, rangeCheck = true }, -- Windfury Totem
    { id = 10595, element = AIR,   buff = 10596 },              -- Nature Resistance Totem
    { id = 15107, element = AIR,   buff = 15108 },              -- Windwall Totem
    { id = 8177,  element = AIR,   buff = 8178 },               -- Grounding Totem
    { id = 25908, element = AIR,   buff = 25909 },              -- Tranquil Air Totem
    { id = 3738,  element = AIR,   buff = 2895 },               -- Wrath of Air Totem
    { id = 6495,  element = AIR },                              -- Sentry Totem
}
