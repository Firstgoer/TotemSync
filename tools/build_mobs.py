"""Build TotemSync's Mobs.lua: mobs that cast fear/charm/sleep (what Tremor breaks), poisons or diseases.

Usage: build_mobs.py <cmangos ScriptDevAI scripts dir> <ForeverNPCAbilities dir> <wowhead_lists.json>
Run from a folder holding the TSV exports of the cmangos Classic DB (see the queries in README_mobs.md).

Sources, by priority:
  * which NPC uses which ability on WoW: Forever: the Wowhead Forever NPC scan published by
    ForeverNPCAbilities (github.com/l-zariqi/ForeverNPCAbilities, Database/runtime/npc_spells.lua
    and wowhead_npc_abilities.lua)
  * what a spell does: the Forever client's dispel type and mechanic (same project's
    spell_details.lua, from Wago.Tools), Wowhead Forever's NPC-ability filters by dispel type and
    mechanic, and the cmangos Classic spell data for spells that only apply the effect through a
    triggered spell
  * where mobs live and which bosses they are: the cmangos Classic database
"""
import csv, re, glob, sys, collections

FEAR, POISON, DISEASE = 1, 2, 4

def rows(name):
    with open(name, newline="", encoding="utf-8", errors="replace") as f:
        for r in csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
            yield r

def num(x):
    try: return int(x)
    except Exception: return 0

# ---------------------------------------------------------------- spells
spells = {}
for r in rows("spells.tsv"):
    sid = num(r[0])
    spells[sid] = dict(
        dispel=num(r[1]), mech=num(r[2]), emech=[num(x) for x in r[3:6]],
        effect=[num(x) for x in r[6:9]], aura=[num(x) for x in r[9:12]],
        target=[num(x) for x in r[12:15]], trigger=[num(x) for x in r[15:18]], name=r[18])

SELF_TARGETS = {1}          # TARGET_SELF
FEAR_AURAS = {7, 6, 2}      # MOD_FEAR, MOD_CHARM, MOD_POSSESS
TREMOR_MECH = {5, 1, 10}    # fear, charm, sleep
TRIGGER_AURAS = {42, 23}    # PROC_TRIGGER_SPELL, PERIODIC_TRIGGER_SPELL
TRIGGER_EFFECTS = {64}      # TRIGGER_SPELL

def harmful_effect_indices(s):
    return [i for i in range(3) if s["effect"][i] and s["target"][i] not in SELF_TARGETS]

def direct_flags(sid):
    s = spells.get(sid)
    if not s: return 0
    hit = harmful_effect_indices(s)
    if not hit: return 0
    f = 0
    if s["dispel"] == 4: f |= POISON
    if s["dispel"] == 3: f |= DISEASE
    if s["mech"] in TREMOR_MECH: f |= FEAR
    for i in hit:
        if s["aura"][i] in FEAR_AURAS or s["emech"][i] in TREMOR_MECH:
            f |= FEAR
    return f

memo = {}
def flags(sid, depth=0):
    if sid in memo: return memo[sid]
    if depth > 3: return 0
    s = spells.get(sid)
    if not s: return 0
    f = direct_flags(sid)
    for i in range(3):
        t = s["trigger"][i]
        if t and t != sid and (s["aura"][i] in TRIGGER_AURAS or s["effect"][i] in TRIGGER_EFFECTS):
            f |= flags(t, depth + 1)
    memo[sid] = f
    return f

# ---------------------------------------------------------------- creature -> spells
cspells = collections.defaultdict(set)
for r in rows("ctspells.tsv"):
    for x in r[1:]:
        if num(x): cspells[num(r[0])].add(num(x))
for r in rows("spelllist.tsv"):
    cspells[num(r[0])].add(num(r[1]))
for r in rows("eai.tsv"):
    cid = num(r[0])
    for t, p in ((r[1], r[2]), (r[3], r[4]), (r[5], r[6])):
        if num(t) == 11 and num(p): cspells[cid].add(num(p))
for r in rows("addon.tsv"):
    for x in r[1].split():
        if num(x): cspells[num(r[0])].add(num(x))

# boss scripts: every spell constant in a script file belongs to every script name it registers
script_spells = collections.defaultdict(set)
for path in glob.glob(sys.argv[1] + "/**/*.cpp", recursive=True):
    src = open(path, encoding="utf-8", errors="replace").read()
    ids = {int(m) for m in re.findall(r"\bSPELL_[A-Z0-9_]+\s*=\s*(\d+)", src)}
    for name in re.findall(r'->Name\s*=\s*"([^"]+)"', src):
        script_spells[name] |= ids

creatures = {}
for r in rows("creatures.tsv"):
    cid = num(r[0])
    creatures[cid] = dict(name=r[1], rank=num(r[2]), script=r[3], ctype=num(r[4]))
    if r[3] in script_spells:
        cspells[cid] |= script_spells[r[3]]

maps = collections.defaultdict(set)
for r in rows("spawns.tsv"):
    maps[num(r[0])].add(num(r[1]))
instance_maps = {num(r[0]) for r in rows("instmaps.tsv")}

# ---------------------------------------------------------------- WoW: Forever
import json, os
FNA = sys.argv[2]
fna_npc = collections.defaultdict(set)
txt = open(os.path.join(FNA, "Database/runtime/npc_spells.lua"), encoding="utf-8").read()
for m in re.finditer(r"\[(\d+)\] = \{sod_spell_ids = \{([^}]*)\}, classic_spell_ids = \{([^}]*)\}", txt):
    for part in (m.group(2), m.group(3)):
        for x in re.findall(r"\d+", part): fna_npc[int(m.group(1))].add(int(x))
txt = open(os.path.join(FNA, "Database/runtime/wowhead_npc_abilities.lua"), encoding="utf-8").read()
for m in re.finditer(r"addAbilities\((\d+), \{(.*?)\n\}\)", txt, re.S):
    for x in re.findall(r"spellID = (\d+)", m.group(2)): fna_npc[int(m.group(1))].add(int(x))

details = {}
txt = open(os.path.join(FNA, "Database/runtime/spell_details.lua"), encoding="utf-8").read()
for m in re.finditer(r"\[(\d+)\] = \{([^}]*)\}", txt):
    d = dict(re.findall(r'(\w+) = "([^"]*)"', m.group(2)))
    details[int(m.group(1))] = d

wh = json.load(open(sys.argv[3]))
wh_flag = collections.defaultdict(int)
for k, b in (("fear", FEAR), ("sleep", FEAR), ("charm", FEAR), ("poison", POISON), ("disease", DISEASE)):
    for s in wh[k]: wh_flag[s] |= b

TREMOR_MECHANICS = {"Fleeing", "Charmed", "Asleep"}
# noise on Wowhead's NPC pages: an event infection attached to 185 unrelated NPCs
EXCLUDED_SPELLS = {43958}   # You're Infected!
def forever_flags(s):
    if s in EXCLUDED_SPELLS: return 0
    f = wh_flag.get(s, 0)
    d = details.get(s)
    if d:
        if d.get("dispel_type") == "Poison": f |= POISON
        if d.get("dispel_type") == "Disease": f |= DISEASE
        if d.get("mechanic") in TREMOR_MECHANICS: f |= FEAR
    return f | flags(s)

forever_mob = {}
for npc, sp in fna_npc.items():
    f = 0
    for s in sp: f |= forever_flags(s)
    if f: forever_mob[npc] = f

classic_mob = {}
for cid, sp in cspells.items():
    if cid in creatures and (maps.get(cid) or creatures[cid]["script"]):
        f = 0
        for s in sp: f |= flags(s)
        if f: classic_mob[cid] = f

# Forever is the authority for the NPCs it lists. Classic entries stay for NPCs the Forever scan
# doesn't cover, and for bosses (rank 3): their scripted abilities (Onyxia's Bellowing Roar) are
# often missing from Wowhead's ability lists.
mob = dict(forever_mob)
kept_classic = 0
for cid, f in classic_mob.items():
    if cid not in fna_npc or creatures[cid]["rank"] == 3:
        mob[cid] = mob.get(cid, 0) | f
        kept_classic += 1
# NPCs the Forever scan lacks, checked one by one on their Wowhead Forever pages (2026-12-09)
VERIFIED_EXTRA = {
    1863: FEAR,     # Succubus: Seduction
    8657: FEAR,     # Hukku's Succubus: Seduction
    15007: FEAR,    # Sir Malory Wheeler: Intimidating Shout
    185317: FEAR,   # Incubus (Forever's Succubus counterpart: Lash of Pain on Wowhead; Seduction is pet-AI driven)
}
for cid, f in VERIFIED_EXTRA.items():
    mob[cid] = mob.get(cid, 0) | f
dropped = [cid for cid in classic_mob if cid in fna_npc and cid not in mob]
added = [cid for cid in forever_mob if cid not in classic_mob]
print("forever npcs scanned", len(fna_npc), "threat npcs", len(forever_mob), "new vs classic", len(added),
      "classic entries no longer casting it on Forever", len(dropped), "classic-only kept", kept_classic)
# ---------------------------------------------------------------- results

map_flags = collections.defaultdict(int)
for cid, f in mob.items():
    if cid in creatures and creatures[cid]["rank"] >= 1:               # elites and bosses set the dungeon's theme
        for m in maps.get(cid, ()):
            if m in instance_maps: map_flags[m] |= f

boss = {}
for r in rows("ienc.tsv"):
    if num(r[1]) == 0 and num(r[2]) in mob:
        boss[creatures[num(r[2])]["name"]] = mob[num(r[2])]

def lua_str(s): return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

out = []
out.append("-- TotemSync: mobs that call for Tremor, Poison Cleansing or Disease Cleansing Totem")
out.append("-- GENERATED by tools/build_mobs.py. Which NPC uses which ability on WoW: Forever comes from the")
out.append("-- Wowhead Forever NPC scan published by ForeverNPCAbilities (github.com/l-zariqi/ForeverNPCAbilities);")
out.append("-- what each spell does from the Forever client's dispel type and mechanic, Wowhead Forever's ability")
out.append("-- filters and the cmangos Classic spell data (github.com/cmangos/classic-db) for triggered effects;")
out.append("-- dungeons and bosses from the cmangos Classic database. The addon also learns as you play.")
out.append("-- flags: 1 fear/charm/sleep, 2 poison, 4 disease")
out.append("local _, ns = ...")
out.append("")
out.append("-- [npc id] = flags")
out.append("ns.MOB_THREATS = {")
line = []
for cid in sorted(mob):
    line.append("[%d]=%d," % (cid, mob[cid]))
    if len(line) == 12:
        out.append("    " + "".join(line)); line = []
if line: out.append("    " + "".join(line))
out.append("}")
out.append("")
out.append("-- dungeons and raids by map id (GetInstanceInfo's instanceID): what their elites and bosses cast")
out.append("ns.MAP_THREATS = {")
for m in sorted(map_flags):
    out.append("    [%d] = %d," % (m, map_flags[m]))
out.append("}")
out.append("")
out.append("-- boss fights by the boss's English name (ENCOUNTER_START's encounter name)")
out.append("ns.BOSS_THREATS = {")
for n in sorted(boss):
    out.append("    [%s] = %d," % (lua_str(n), boss[n]))
out.append("}")
open("Mobs.lua", "w").write("\n".join(out) + "\n")

cnt = collections.Counter()
for f in mob.values():
    for b, n in ((FEAR, "fear"), (POISON, "poison"), (DISEASE, "disease")):
        if f & b: cnt[n] += 1
print("mobs", len(mob), dict(cnt), "maps", len(map_flags), "bosses", len(boss))
for cid in (4542, 3976, 10184, 3654, 642, 1663, 10436, 185317, 261319):
    print(cid, creatures.get(cid, {}).get("name"), mob.get(cid))
print("sample new:", sorted(added)[-15:])
print("sample dropped:", [(c, creatures[c]["name"]) for c in dropped[:15]])

if os.environ.get("EXPORT_VERIFY"):
    cand = json.load(open("cand.json"))["npcs"]
    todo = [i for i in cand if i not in mob and i not in fna_npc and i < 200000 or i in (185317, 261319) and i not in mob]
    threat = sorted(s for s in set(details) | set(wh_flag) | set(spells) if forever_flags(s))
    json.dump({"todo": todo, "threat": threat}, open("verify.json", "w"))
    print("verify", len(todo), "threat spells", len(threat))
