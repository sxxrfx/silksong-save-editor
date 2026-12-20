#!/usr/bin/env python3
"""Build the editor's icons and item catalogue from an installed copy of Silksong.

Needs: pip install UnityPy TypeTreeGeneratorAPI Pillow pycryptodome dnfile
Usage: extract.py [path to "Hollow Knight Silksong.app"]
Only reads the game; writes app/assets/ and app/catalogue.js.
"""
import base64, collections, glob, html, json, os, re, shutil, struct, sys, warnings
from concurrent.futures import ProcessPoolExecutor

warnings.filterwarnings("ignore")
import UnityPy
from UnityPy.helpers.CompressionHelper import decompress_lz4

UNITY = "6000.0.61f1"
UnityPy.config.FALLBACK_UNITY_VERSION = UNITY
KEY = b"UKu52ePUBwetZ9wNX88o54dnfKRu0T1l"
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "app", "assets")
GAME = next((a for a in sys.argv[1:] if a.endswith(".app")), "/Applications/Hollow Knight Silksong.app")
DATA = GAME + "/Contents/Resources/Data"
BUNDLES = DATA + "/StreamingAssets/aa/StandaloneOSX"
MONO = next(iter(glob.glob(BUNDLES + "/*_monoscripts.bundle")), None)


def cab_names(path):
    """Read only a bundle's directory, so 1,500 bundles index in seconds."""
    with open(path, "rb") as f:
        head = f.read(256)
        ver = struct.unpack(">I", head[8:12])[0]
        o = 12
        for _ in range(2):
            o = head.index(b"\0", o) + 1
        size, csize, usize, flags = struct.unpack(">QIII", head[o:o + 20])
        o += 20
        if ver >= 7:
            o = (o + 15) // 16 * 16
        f.seek(size - csize if flags & 0x80 else o)
        blob = f.read(csize)
    if flags & 0x3F in (2, 3):
        blob = bytes(decompress_lz4(blob, usize))
    q = 20 + struct.unpack(">I", blob[16:20])[0] * 10
    count = struct.unpack(">I", blob[q:q + 4])[0]
    q += 4
    for _ in range(count):
        q += 20
        e = blob.index(b"\0", q)
        yield blob[q:e].decode().lower()
        q = e + 1


def language():
    from Crypto.Cipher import AES
    sheets = {}
    for o in UnityPy.load(DATA + "/resources.assets").objects:
        if o.type.name != "TextAsset":
            continue
        x = o.read()
        if not x.m_Name.startswith("EN_"):
            continue
        raw = AES.new(KEY, AES.MODE_ECB).decrypt(base64.b64decode(x.m_Script)).decode("utf-8", "replace")
        sheets[x.m_Name[3:]] = {k: html.unescape(html.unescape(v)) for k, v in
                                re.findall(r'<entry name="([^"]*)">(.*?)</entry>', raw, re.S)}
    return sheets


def objects(paths):
    from UnityPy.helpers.TypeTreeGenerator import TypeTreeGenerator
    g = TypeTreeGenerator(UNITY)
    g.load_local_dll_folder(DATA + "/Managed")
    env = UnityPy.load(*paths, MONO)
    env.typetree_generator = g
    return env


def ref(o, p):
    """PPtr -> (cab, path id)"""
    if not p or not p["m_PathID"]:
        return None
    f = p["m_FileID"]
    cab = o.assets_file.name if f == 0 else o.assets_file.externals[f - 1].path.split("/")[-1]
    return cab.lower(), p["m_PathID"]


def render(job):
    """Export one bundle's sprites: by path id and/or by name."""
    path, ids, names = job
    out = {}
    for o in UnityPy.load(path).objects:
        if o.type.name != "Sprite":
            continue
        want = []
        if o.path_id in ids:
            want.append(ids[o.path_id])
        n = o.peek_name()
        if n in names:
            want.append(names[n])
        for file, size in want:
            img = o.read().image
            box = img.getbbox()
            if box:
                img = img.crop(box)
            img.thumbnail((size, size))
            dst = os.path.join(OUT, file)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            img.save(dst, quality=88, method=6)
            out[file] = img.size
    return out


def main():
    if not os.path.isdir(BUNDLES):
        sys.exit("Game not found: " + GAME)
    with_cabs = {}
    for p in glob.glob(BUNDLES + "/**/*.bundle", recursive=True):
        if "scenes_scenes_scenes" not in p:
            for c in cab_names(p):
                with_cabs.setdefault(c, p)
    text = language()

    def tr(p):
        s = text.get((p or {}).get("Sheet"), {}).get((p or {}).get("Key"), "")
        s = re.sub(r"<br\s*/?>|<page[^>]*>|<hpage[^>]*>", "\n", s)
        return re.sub(r"<[^>]+>", "", s).replace("&#8217;", "’").strip()

    ids = collections.defaultdict(dict)    # bundle -> {path id: (file, size)}
    names = collections.defaultdict(dict)  # bundle -> {sprite name: (file, size)}

    def icon(r, kind, size=128):
        if not r or r[0] not in with_cabs:
            return None
        bundle = with_cabs[r[0]]
        hit = ids[bundle].get(r[1])
        if not hit:
            hit = ids[bundle][r[1]] = (f"{kind}/{r[0][4:12]}{r[1] & 0xFFFFFFFFFFFFFFFF:016x}.webp", size)
        return hit[0]

    env = objects(glob.glob(BUNDLES + "/dataassets_assets_assets/**/*.bundle", recursive=True))
    rows = collections.defaultdict(list)
    byid = {}
    for o in env.objects:
        if o.type.name != "MonoBehaviour":
            continue
        cls = o.parse_monobehaviour_head().m_Script.read().m_ClassName
        if re.match(r"ToolItem|ToolCrest|CollectableItem|CollectableRelic|Relic|MateriumItem|.*Quest|EnemyJournalRecord|PlayerDataCollectable|Reelbug|ToolItemList|ItemCurrency", cls):
            try:
                t = o.read_typetree()
            except Exception as e:
                print("skip", cls, e)
                continue
            rows[cls].append((o, t))
            byid[(o.assets_file.name.lower(), o.path_id)] = t
    def pd_tests(t):
        return [x["FieldName"] for g in (t or {}).get("TestGroups", []) for x in g["Tests"] if x["Type"] == 0 and x["BoolValue"]]

    def sprite(o, v):
        return ref(o, v) if isinstance(v, dict) and v.get("m_PathID") else None

    def tool_art(o, t):
        """Multi-state tools keep their sprite inside a state struct."""
        for holder in (t, t.get("fullState"), t.get("onState"), *(t.get("states") or [])):
            if isinstance(holder, dict):
                r = sprite(o, holder.get("inventorySprite") or holder.get("InventorySprite"))
                if r:
                    return r, holder
        return None, t

    cat = {k: [] for k in ("tools", "crests", "items", "relics", "materium", "quests", "journal", "pickups", "abilities")}
    relic_kind = {}
    for o, t in rows["CollectableItemRelicType"]:
        for r in t["relics"]:
            relic_kind[ref(o, r)] = (tr(t["typeName"]), icon(ref(o, t["typeIcon"]), "items"))
    memento = set()
    for o, t in rows["CollectableItemMementoList"]:
        memento |= {ref(o, r) for r in t["list"]}

    for cls, rs in rows.items():
        for o, t in rs:
            name = t["m_Name"]
            base = {"id": name, "name": tr(t.get("displayName")), "desc": tr(t.get("description"))}
            if cls.startswith("ToolItem") and "type" in t:
                r, st = tool_art(o, t)
                base["name"] = base["name"] or tr(st.get("DisplayName"))
                base["desc"] = base["desc"] or tr(st.get("Description"))
                cat["tools"].append(dict(base, icon=icon(r, "tools"), type=t["type"], storage=t["baseStorageAmount"],
                                         counted=t["isCounted"], key=(byid.get(ref(o, t["countKey"]) or 0) or {"m_Name": name})["m_Name"], flags=pd_tests(t["alternateUnlockedTest"]),
                                         refills=t.get("refillsMax", 0)))
            elif cls == "ToolCrest":
                prev = byid.get(ref(o, t["previousVersion"]) or 0)
                cat["crests"].append(dict(base, icon=icon(ref(o, t["crestSprite"]), "crests", 320), hidden=t["isHidden"],
                                          prev=prev and prev["m_Name"], slots=[s["Type"] for s in t["slots"]],
                                          locked=[int(bool(s.get("IsLocked"))) for s in t["slots"]]))
            elif re.match(r"CollectableItem(?!MementoList)|DeliveryQuestItem", cls):
                st = (t.get("states") or [{}])[-1]
                r = next((x for x in (sprite(o, t.get(k)) for k in ("icon", "typeIcon", "singleIcon", "tinyIcon")) if x), None) or sprite(o, st.get("Icon"))
                base["name"] = base["name"] or next((x for x in map(tr, (t.get("typeName"), t.get("singleDisplayName"), st.get("DisplayName"), t.get("pickupDisplayName"))) if x), "")
                base["desc"] = base["desc"] or next((x for x in map(tr, (t.get("typeDescription"), t.get("singleDescription"), st.get("Description"))) if x), "")
                me = (o.assets_file.name.lower(), o.path_id)
                kind = ("catch" if "Reelbug" in cls else "relic" if "RelicType" in cls else "memento" if cls.endswith("Memento") or me in memento
                        else "derived" if t.get("states") and cls != "CollectableItemGrower" and name != "Silk Grub" else "delivery" if cls.startswith("Delivery") else "item")
                if name != "Invalid Item Template":
                    cat["items"].append(dict(base, icon=icon(r, "items"), kind=kind, max=t.get("customMaxAmount", 0),
                                             flag=t.get("uniqueCollectBool", "")))
                if name == "Dresses":
                    for s, flag in zip(t["states"][1:3], ("hasBrolly", "hasDoubleJump")):
                        cat["abilities"].append({"id": flag, "name": tr(s["DisplayName"]), "desc": tr(s["Description"]), "icon": icon(ref(o, s["Icon"]), "abilities", 160)})
            elif cls == "CollectableRelic":
                kind, art = relic_kind.get((o.assets_file.name.lower(), o.path_id), ("Relic", None))
                cat["relics"].append(dict(base, name=kind, icon=icon(sprite(o, t["typeIconOverride"]), "items") or art))
            elif cls == "MateriumItem":
                cat["materium"].append(dict(base, icon=icon(ref(o, t["icon"]), "items")))
            elif cls in ("Quest", "MainQuest"):
                q = byid.get(ref(o, t.get("questType")) or 0)
                src = [x for x in rows["QuestType"] if x[1] is q]
                art = ref(src[0][0], q["icon"]) if src else ref(o, t.get("typeIcon"))
                cat["quests"].append(dict(base, desc=tr(t["inventoryDescription"]) or tr(t["wallDescription"]), loc=tr(t["location"]),
                                          need=t["targetCount"], icon=icon(art, "quests"), main=int(cls == "MainQuest"),
                                          kind=tr(q["displayName"]) if q else tr(t.get("typeDisplayName"))))
            elif cls == "EnemyJournalRecord":
                cat["journal"].append(dict(base, icon=icon(ref(o, t["iconSprite"]), "journal", 96), kills=t["killsRequired"], req=t["requiredType"]))
            elif cls == "PlayerDataCollectable" and (t["linkedPDBool"] or t["linkedPDInt"]):
                cat["pickups"].append({"id": t["linkedPDBool"] or t["linkedPDInt"], "name": tr(t["uiMsgName"]), "map": t["isMap"],
                                       "icon": icon(ref(o, t["icon"]), "items")})

    # Order items the way the game lists them, where a master list exists.
    for lst, key in (("MateriumItemList", "materium"),):
        for o, t in rows[lst]:
            order = {byid[ref(o, r)]["m_Name"]: i for i, r in enumerate(t["list"]) if ref(o, r) in byid}
            cat[key].sort(key=lambda x: order.get(x["id"], 999))

    # Abilities, needle, masks and spool live in the inventory screen's own objects.
    env = objects(glob.glob(BUNDLES + "/coremanagers*"))
    go, tf, art, cond = {}, {}, {}, {}
    for o in env.objects:
        k, kind = (o.assets_file.name, o.path_id), o.type.name
        if kind == "GameObject":
            go[k] = o.peek_name()
        elif kind in ("Transform", "RectTransform"):
            t = o.read_typetree()
            tf[k] = ((k[0], t["m_GameObject"]["m_PathID"]), (k[0], t["m_Father"]["m_PathID"]))
        elif kind == "SpriteRenderer":
            t = o.read_typetree()
            art[(k[0], t["m_GameObject"]["m_PathID"])] = ref(o, t["m_Sprite"])
        elif kind == "MonoBehaviour":
            h = o.parse_monobehaviour_head()
            if h.m_Script.read().m_ClassName == "InventoryItemConditional":
                t = o.read_typetree()
                cond[(k[0], t["m_GameObject"]["m_PathID"])] = t

    def where(k):
        out = []
        while k in tf:
            out.append(go[tf[k][0]])
            k = tf[k][1]
        return "/".join(reversed(out))

    ui = {}
    named = {"Nail1": "needle0", "Nail2": "needle1", "Nail3": "needle2", "Nail4": "needle3", "Nail5": "needle4",
             "Heart Pieces/Pieces 1": "mask1", "Heart Pieces/Pieces 2": "mask2", "Heart Pieces/Pieces 3": "mask3", "Heart Pieces/Pieces 4": "mask4",
             "Spool/Wide": "spool", "Spool Pieces/Half": "spoolhalf", "Spool Pieces/Full": "spoolfull", "Heart/Center": "silkheart"}
    for k, (g, _) in tf.items():
        p = where(k)
        if "/Inv/" not in p or not art.get(g):
            continue
        for tail, key in named.items():
            if p.endswith("/" + tail):
                ui[key] = icon(art[g], "abilities", 256)
        if g in cond:
            t = cond[g]
            cat["abilities"].append({"id": (pd_tests(t["Test"]) or [""])[0], "name": tr(t["displayName"]), "desc": tr(t["description"]),
                                     "icon": icon(art[g], "abilities", 160)})

    # Theme art, by sprite name.
    atlas = BUNDLES + "/atlases_assets_assets/sprites/_atlases/%s.spriteatlas.bundle"
    for n in ("Hornet_Title_Fleur_top", "Hornet_Title_Fleur_bot", "COS_title_fleur_top", "pause_top_fleur", "bottom_fleur", "dialogue_fleur_top", "dialogue_fleur_bottom"):
        names[atlas % "titlefleurs"][n + "0006"] = (f"theme/{n}.webp", 900)
    for n, f in (("HUD_coin_shop", "rosary"), ("HUD_shard_shop", "shard"), ("Inv_0030_inv_health_backboard_mask_full", "mask"), ("cursor_large", "cursor")):
        names[atlas % "ui"][n] = (f"theme/{f}.webp", 256)
    for n in ("hunter", "hunter_v2", "hunter_v3", "cursed", "reaper", "shaman", "architect", "warrior", "wanderer", "witch", "seafarer", "seafarer_small"):
        for i in range(11):
            names[atlas % "area_art"][f"Select_Game_Crest_Spools__{i:04}_{n}"] = (f"theme/spool_{n}.webp", 400)
    for n, f in (("select_game_HUD_0001_health", "hp"), ("select_game_HUD_coin_v020004", "coin"), ("h_profile_fleur_top0008", "slot_top"), ("h_profile_fleur_bottom0008", "slot_bot")):
        names[atlas % "area_art"][n] = (f"theme/{f}.webp", 400)
    for f in AREAS.values():
        names[atlas % ("areaartpatch" if f.startswith("Area Art") or f in PATCH else "area_art")][f] = (f"area/{f}.webp", 640)

    shutil.rmtree(OUT, ignore_errors=True)

    jobs = [(b, dict(ids.get(b, {})), dict(names.get(b, {}))) for b in {*ids, *names}]
    jobs.sort(key=lambda j: -os.path.getsize(j[0]))
    done = {}
    with ProcessPoolExecutor(max_workers=4) as pool:
        for r in pool.map(render, jobs):
            done.update(r)

    cat["ui"] = ui
    cat["areas"] = AREAS
    cat["zones"] = {str(i): z.replace("_", " ").title() for i, z in enumerate(ZONES)}
    cat["fields"] = player_fields()
    cat["version"] = plist_version()
    for k in ("tools", "crests", "items", "relics", "materium", "quests", "journal", "pickups", "abilities"):
        for x in cat[k]:
            if x.get("icon") and x["icon"] not in done:
                x["icon"] = None
        print(f"{k:10} {len(cat[k]):4}  without icon: {[x['id'] for x in cat[k] if not x.get('icon')]}  without name: {[x['id'] for x in cat[k] if not x['name']]}")
    with open(os.path.join(HERE, "app", "catalogue.js"), "w") as f:
        f.write("window.CATALOGUE=" + json.dumps(cat, ensure_ascii=False, separators=(",", ":")) + ";\n")
    print(len(done), "images,", sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(OUT) for f in fs) // 1024, "KB")


ZONES = "NONE TEST_AREA PATH_OF_BONE GREYMOOR SHELLWOOD RED_CORAL_GORGE CITY_OF_SONG THE_SLAB GLOOM DUSTPENS BELLTOWN HUNTERS_NEST BONETOWN MOSS_CAVE PHARLOOM_BAY DOCKS WILDS WEAVER_SHRINE BONECHURCH MOSSTOWN LIBRARY CLOVER UNDERSTORE COG_CORE PEAK DUST_MAZE WARD HANG ARBORIUM CRADLE PILGRIMS_REST HALFWAY_HOUSE JUDGE_STEPS MEMORY CRAWLSPACE WISP SWAMP ABYSS AQUEDUCT SURFACE FRONT_GATE CORAL_CAVERNS KELP_FOREST BAY_FORT UNDERSEA".split()
_A = "Area_Art__"
PATCH = ("Area_Art__0001_Cradle_Act1",)
AREAS = {
    "2": _A + "0009_Boneforest", "3": _A + "0007_Greymoor", "4": _A + "0006_Shellwood", "5": _A + "0005_Coral-Gorge", "6": _A + "0004_City-of-Song",
    "7": _A + "0003_The-Slab", "9": "Area_Art_Dustpens", "10": _A + "0014_Bellhart", "11": _A + "0002_Hunters_Nest", "12": _A + "0013_Bonebottom",
    "13": _A + "0011_Mosscave", "14": "Area Art_Pharloom_Bay_new_v1", "15": _A + "0008_Docks", "16": _A + "0001_Scorchlands_option_02", "17": _A + "0005_Weaver_Shrine",
    "18": _A + "0012_Bonechurch", "19": _A + "0010_Mosstown", "20": _A + "0002_Library", "21": _A + "0001_Clover", "22": "Area_Art_Understore", "23": "Area_Art_Cog_Core",
    "24": "Area_Art_Peak", "25": "Area_Art_Dust_Maze", "26": _A + "Ward", "27": "Area_Art_Hang", "28": "Area_Art_Arborium", "29": "Area_Art__0001_Cradle_Act1",
    "30": "Area_Art_Pilgrims_Rest", "31": "Area_Art_Halfway", "32": _A + "GrandGate", "33": _A + "0001_Memory", "34": _A + "0001_Crawl", "35": _A + "0001_Wisp",
    "36": _A + "0001_Swamp", "37": _A + "0001_Abyss", "38": _A + "0001_Aqueduct", "39": _A + "0001_Border_Caves", "40": _A + "GrandGate", "41": _A + "0001_Coral_Caverns",
    "42": "Area Art_Kelp_Caves", "43": "Area Art_Crawl_Pirate_Fort", "44": "Area Art_Crawl_Undersea"}


def player_fields():
    """Saved bool/int/float/string fields of PlayerData in the installed version."""
    import dnfile
    kinds = {"0602": "bool", "0608": "int", "060c": "float", "060e": "string"}
    out = {}
    for ty in dnfile.dnPE(DATA + "/Managed/Assembly-CSharp.dll").net.mdtables.TypeDef.rows:
        if str(ty.TypeName) == "PlayerData":
            for f in ty.FieldList:
                sig = f.row.Signature
                kind = kinds.get((sig.value if hasattr(sig, "value") else bytes(sig)).hex())
                if kind and not f.row.Flags.fdStatic and not f.row.Flags.fdNotSerialized:
                    out[str(f.row.Name)] = kind
    return out


def plist_version():
    import plistlib
    return plistlib.load(open(GAME + "/Contents/Info.plist", "rb")).get("CFBundleShortVersionString", "")


if __name__ == "__main__":
    main()
