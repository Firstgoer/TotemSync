# TotemSync

A tiny totem tracker for **World of Warcraft: Forever** (interface 16001).

Four small bars, one per element (40×6 px by default):

| Bar | Meaning |
| --- | --- |
| Lit, element colour, soft glow | totem is down and its buff is on you (or it has no buff to check) |
| Dimmed with a red outline (or solid red) | totem is down but its buff is **not** on you — you're out of range |
| Dark outline | no totem in that element |

Bars drain with the totem's time left. Pulsing totems (Healing Stream, Mana Spring,
Magma, Tremor, Earthbind, Cleansing, Windfury, Mana Tide) get a **tick spark** that runs
along the bar and flashes on each pulse, and a matching tick bar above the totem's
**nameplate**.

## Party and raid frames
Small coloured dots on Blizzard's and HealKit's party and raid frames show which members
have your totems' buffs, one per element. The game draws them itself (aura containers),
so they stay exact in combat and in instances. Position (corners, edges), size and inset are in the
options; by default only buffs from your own totems count. Totem buffs reach your own
party only, so in a raid just your subgroup can get dots.

## Commands
- `/ts` — options (also in Options › AddOns › TotemSync)
- `/ts unlock` / `/ts lock` — move the bars
- `/ts reset` — reset position
- `/ts test` — sample bars on any character
- `/ts order 2134` — bar order (1 Fire, 2 Earth, 3 Water, 4 Air)
- `/ts debug` — what the game reports for each totem slot and your buffs

## WoW: Forever notes
Forever uses Midnight's addon restrictions: in combat, encounters and PvP the game hides
totem and aura data from addons ("secret values"). TotemSync works around that:

- The bar timer is drawn by the game itself, so it stays exact in combat.
- Which totem you dropped comes from your own casts, which stay readable.
- Losing a buff in combat is seen; getting it back in combat is only estimated from your
  distance to where you dropped the totem (open world). Everything resyncs when combat ends.
- Totems placed by *Call of the Elements* in combat are shown as up, but their buff and
  ticks are only known once combat ends.
- Tick sparks are timed from the moment the totem went down.
- Changing a dot setting in combat applies when the fight ends (the game only lets
  addons build these displays out of combat).
- Nameplate sparks need friendly nameplates with totems shown, and work in the open world
  only: the game locks friendly nameplates away from addons in dungeons and raids.

Tick periods and buff ids live in `Data.lua`. If one is off, run `/ts debug` with the
totem down and open an issue.

## Credits
By Firstgoer, co-authored with Claude. Totem buff spell IDs for Forever from
ShamanPower's measurements. MIT licensed.
