# Rebuilding Mobs.lua

`Mobs.lua` lists the mobs that call for Tremor Totem (fear, charm, sleep), Poison Cleansing
Totem or Disease Cleansing Totem.

## Sources
1. **Which NPC uses which ability on WoW: Forever**: the Wowhead Forever NPC scan published by
   [ForeverNPCAbilities](https://github.com/l-zariqi/ForeverNPCAbilities)
   (`Database/runtime/npc_spells.lua`, `wowhead_npc_abilities.lua`). It is the authority for
   every NPC it covers, except bosses, whose scripted abilities Wowhead often lacks.
2. **What a spell does**: the Forever client's dispel type and mechanic (same project,
   `spell_details.lua`, from Wago.Tools), Wowhead Forever's NPC-ability filters by dispel type
   and mechanic (`wowhead_lists.json`, pulled 2026-12-09), and the cmangos Classic spell data
   for effects applied through a triggered spell.
3. **Where mobs live, bosses, NPCs the Forever scan lacks**: the
   [cmangos Classic database](https://github.com/cmangos/classic-db) and its boss scripts
   ([mangos-classic](https://github.com/cmangos/mangos-classic)).
4. A few NPCs checked by hand on their Wowhead Forever pages (`VERIFIED_EXTRA` in the script).

## Steps
1. Import `Full_DB/ClassicDB_1_12_1_z2815.sql.gz` from classic-db into a MySQL/MariaDB
   database `cdb`.
2. Export the TSVs into a working folder:
   ```sh
   q(){ mysql cdb -N -B -e "$1"; }
   q "select Id, Dispel, Mechanic, EffectMechanic1,EffectMechanic2,EffectMechanic3, Effect1,Effect2,Effect3, EffectApplyAuraName1,EffectApplyAuraName2,EffectApplyAuraName3, EffectImplicitTargetA1,EffectImplicitTargetA2,EffectImplicitTargetA3, EffectTriggerSpell1,EffectTriggerSpell2,EffectTriggerSpell3, SpellName from spell_template" > spells.tsv
   q "select entry, spell1,spell2,spell3,spell4,spell5,spell6,spell7,spell8,spell9,spell10 from creature_template_spells" > ctspells.tsv
   q "select ct.Entry, csl.SpellId from creature_template ct join creature_spell_list csl on csl.Id = ct.SpellList where ct.SpellList>0" > spelllist.tsv
   q "select creature_id, action1_type,action1_param1, action2_type,action2_param1, action3_type,action3_param1 from creature_ai_scripts" > eai.tsv
   q "select entry, auras from creature_template_addon where auras is not null and auras<>''" > addon.tsv
   q "select Entry, Name, Rank, ScriptName, CreatureType from creature_template" > creatures.tsv
   q "select distinct id, map from creature" > spawns.tsv
   q "select map from instance_template" > instmaps.tsv
   q "select entry, creditType, creditEntry from instance_encounters" > ienc.tsv
   ```
3. Run from that folder:
   ```sh
   python3 build_mobs.py <mangos-classic>/src/game/AI/ScriptDevAI/scripts <ForeverNPCAbilities> wowhead_lists.json
   ```
   and copy the resulting `Mobs.lua` into the addon.
