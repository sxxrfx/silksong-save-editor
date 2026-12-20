// What the editor shows: each section is a list of groups, each group a list of entries.
// An entry is { key, name, desc, icon, own?, partial?, badge?, controls? }.
(function (root) {
  "use strict";
  function sections(cat, core, state) {
    const pd = () => state.save.playerData;
    const find = (list, id) => cat[list].find((x) => x.id === id) || {};
    const item = (id) => find("items", id).icon, foe = (id) => find("journal", id).icon;
    const art = (zone) => "area/" + cat.areas[zone] + ".webp";
    const has = (f) => f in pd() || f in cat.fields;
    const words = (s) => s.replace(/_/g, " ").replace(/([a-z])([A-Z0-9])/g, "$1 $2").replace(/^./, (c) => c.toUpperCase());

    const flag = (f, name, icon, desc, verb = "Unlocked", more) => ({
      key: f, name, icon, desc, field: f,
      own: { label: verb, get: () => !!pd()[f], set: (v) => { pd()[f] = v; if (more) more(v); } },
    });
    const num = (label, f, min, max, more) => ({ t: "num", label, min, max, get: () => pd()[f] || 0, set: (v) => { pd()[f] = v; if (more) more(v); } });
    const level = (f, name, icon, desc, min, max, label, more) => ({
      key: f, name, icon, desc, field: f, level: true,
      own: null, partial: () => (pd()[f] || 0) > min && pd()[f] < max, full: () => (pd()[f] || 0) >= max,
      badge: () => String(pd()[f] || 0), controls: [{ ...num(label, f, min, max, more), t: "pips" }],
    });

    // ---- Hornet ----
    const NEEDLES = ["Needle", "Sharpened Needle", "Shining Needle", "Hivesteel Needle", "Pale Steel Needle"];
    const hornet = () => [
      { title: "Vitals", big: true, entries: [
        level("maxHealthBase", "Masks", cat.ui.mask4, "Hornet’s health. Four mask shards make a new mask.", 5, 10, "Masks", (v) => Object.assign(pd(), { maxHealth: v, health: v, prevHealth: v })),
        level("heartPieces", "Mask shards", () => cat.ui["mask" + Math.max(1, pd().heartPieces || 0)], "Shards held towards the next mask.", 0, 3, "Shards"),
        level("silkMax", "Silk spool", cat.ui.spool, "How much silk Hornet can hold. Two spool fragments extend it.", 9, 18, "Silk"),
        level("silkSpoolParts", "Spool fragments", cat.ui.spoolhalf, "Fragments held towards the next spool extension.", 0, 1, "Fragments"),
        level("silkRegenMax", "Silk Hearts", find("pickups", "silkRegenMax").icon, "Each heart lets a little silk grow back on its own.", 0, 3, "Hearts"),
      ] },
      { title: "Upgrades", big: true, entries: [
        { ...level("nailUpgrades", "Needle", () => cat.ui["needle" + (pd().nailUpgrades || 0)], "Hornet’s weapon. The Pinmaster sharpens it up to four times with Pale Oil.", 0, 4, "Level"), name: () => NEEDLES[pd().nailUpgrades || 0] },
        level("ToolPouchUpgrades", "Tool Pouch", find("pickups", "ToolPouchUpgrades").icon, "Carry more of each tool, and more shell shards.", 0, 4, "Level"),
        level("ToolKitUpgrades", "Crafting Kit", find("pickups", "ToolKitUpgrades").icon, "Tools deal more damage.", 0, 4, "Level"),
      ] },
      { title: "Abilities", entries: [
        ...cat.abilities.map((a) => flag(a.id, a.name, a.icon, a.desc)),
        flag("hasChargeSlash", "Needle Strike", cat.ui.needle1, "Hold the attack to focus, then release a powerful strike."),
        flag("hasNeedolinMemoryPowerup", "Elegy of the Deep", find("abilities", "hasNeedolin").icon, "Attune to the old memories of Pharloom."),
        flag("UnlockedFastTravelTeleport", "Beastling Call", foe("Bone Beast"), "Summon the Beastlings and return together to their mother."),
      ] },
      { title: "Purse", big: true, entries: [
        { key: "geo", name: "Rosaries", icon: "theme/rosary.webp", field: "geo", desc: "Prayer beads, used as money across Pharloom. Hornet loses them when she dies.", badge: () => (pd().geo || 0).toLocaleString("en"), own: null, full: () => pd().geo > 0, controls: [num("Rosaries", "geo", 0, 9999999)] },
        { key: "ShellShards", name: "Shell Shards", icon: "theme/shard.webp", field: "ShellShards", desc: "Used to repair tools at a bench. The Tool Pouch sets how many Hornet can carry.", badge: () => String(pd().ShellShards || 0), own: null, full: () => pd().ShellShards > 0, controls: [{ ...num("Shards", "ShellShards", 0, 0), max: () => core.shardCap(pd()) }] },
      ] },
      { title: "This save", big: true, entries: [
        { key: "act", name: "Act", icon: "theme/spool_hunter.webp", own: null, full: () => true, field: "act2Started, blackThreadWorld, act3_wokeUp",
          desc: "Changes which version of Pharloom you load into. Wishes and story events stay as they are, so moving to a later act than you reached can leave gaps in the story.",
          badge: () => ["I", "II", "III"][act() - 1],
          controls: [{ t: "pick", label: "Act", opts: [[1, "Act I"], [2, "Act II"], [3, "Act III"]], get: act, set: (v) => Object.assign(pd(), { act2Started: v > 1, blackThreadWorld: v > 2, act3_wokeUp: v > 2, act3_enclaveWakeSceneCompleted: v > 2 }) }] },
        { key: "mode", name: "Steel Soul", icon: find("quests", (cat.quests.find((q) => q.kind === "Steel") || {}).id).icon, own: null, field: "permadeathMode", full: () => pd().permadeathMode === 1,
          desc: "In Steel Soul, dying ends the save. Choose Normal to turn a Steel Soul save into an ordinary one, or to bring back one that ended.",
          badge: () => ["Off", "On", "Ended"][pd().permadeathMode || 0],
          controls: [{ t: "pick", label: "Mode", opts: [[0, "Normal"], [1, "Steel Soul"], [2, "Ended"]], get: () => pd().permadeathMode || 0, set: (v) => (pd().permadeathMode = v) }] },
        { key: "playTime", name: "Play time", icon: item("Shining Cog"), own: null, field: "playTime", full: () => true, desc: "The time shown on the save slot. Speed achievements look at it too.",
          badge: () => Math.floor((pd().playTime || 0) / 3600) + " h",
          controls: [
            { t: "num", label: "Hours", min: 0, max: 9999, get: () => Math.floor((pd().playTime || 0) / 3600), set: (v) => (pd().playTime = v * 3600 + ((pd().playTime || 0) % 3600)) },
            { t: "num", label: "Minutes", min: 0, max: 59, get: () => Math.floor(((pd().playTime || 0) % 3600) / 60), set: (v) => (pd().playTime = Math.floor((pd().playTime || 0) / 3600) * 3600 + v * 60) },
          ] },
      ] },
    ];
    const act = () => (pd().blackThreadWorld ? 3 : pd().act2Started ? 2 : 1);

    // ---- Tools ----
    const toolEntry = (t) => ({
      key: "tool:" + t.id, name: t.name || words(t.id), icon: t.icon, desc: t.desc, field: t.id, tone: t.type, count: t.counted,
      own: { label: "Unlocked", get: () => core.toolOwned(pd(), t), set: (v) => core.setTool(pd(), t, v) },
      controls: [
        t.storage > 0 && t.type !== 3 && { t: "num", label: "Carried", min: 0, max: () => core.storage(pd(), t), when: () => core.toolOwned(pd(), t), get: () => (core.peek(pd(), "Tools", t.id) || {}).AmountLeft || 0, set: (v) => (core.touch(pd(), "Tools", t.id).AmountLeft = v) },
        t.refills > 0 && { t: "num", label: "Refills left", min: 0, max: t.refills, when: () => core.toolOwned(pd(), t), get: () => (core.peek(pd(), "ToolLiquids", t.id) || {}).RefillsLeft || 0, set: (v) => (core.touch(pd(), "ToolLiquids", t.id).RefillsLeft = v) },
      ].filter(Boolean),
    });
    const tools = () => [["Silk Skills", 3], ["Attack", 0], ["Defend", 1], ["Explore", 2]].map(([title, type]) => ({ title, tone: type, bulk: true, entries: cat.tools.filter((t) => t.type === type).map(toolEntry) }));

    // ---- Crests ----
    const equip = (c) => (core.peek(pd(), "ToolEquips", c.id) || {}), mark = { Hunter_v2: " II", Hunter_v3: " III", Seafarer_v2: " II" };
    const options = (type) => [["", "Empty"], ...cat.tools.filter((t) => t.type === type && core.toolOwned(pd(), t)).map((t) => [t.id, t.name || words(t.id)]).sort((a, b) => a[1].localeCompare(b[1]))];
    const crests = () => [
      { title: "Crests", crest: true, bulk: true, entries: cat.crests.filter((c) => !c.hidden).sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id)).map((c) => ({
        key: "crest:" + c.id, name: c.name + (mark[c.id] || ""), icon: c.icon, desc: c.desc, field: c.id,
        own: { label: "Unlocked", get: () => !!equip(c).IsUnlocked, set: (v) => core.setCrest(pd(), cat.crests, c, v) },
        badge: () => (pd().CurrentCrestID === c.id ? "Equipped" : ""),
        controls: [
          { t: "button", label: "Equip this crest", when: () => equip(c).IsUnlocked && pd().CurrentCrestID !== c.id, run: () => Object.assign(pd(), { PreviousCrestID: pd().CurrentCrestID, CurrentCrestID: c.id }) },
          ...c.slots.map((type, i) => ({
            t: "slot", tone: type, label: ["Attack", "Defend", "Explore", "Skill"][type] + " slot", when: () => equip(c).IsUnlocked && !!(equip(c).Slots || [])[i],
            opts: () => options(type), get: () => equip(c).Slots[i].EquippedTool || "", set: (v) => (equip(c).Slots[i].EquippedTool = v),
            open: c.locked[i] ? { get: () => equip(c).Slots[i].IsUnlocked, set: (v) => (equip(c).Slots[i].IsUnlocked = v) } : null,
          })),
        ],
      })) },
      { title: "Vesticrest", note: "Extra slots that stay with Hornet whichever crest she wears.", entries: [["Defend1", "UnlockedExtraBlueSlot", "Defend slot", 1], ["Explore1", "UnlockedExtraYellowSlot", "Explore slot", 2]].map(([id, f, name, type]) => ({
        ...flag(f, name, null, "An extra slot, opened by the Vesticrest."), gem: type,
        controls: [{ t: "slot", tone: type, label: "Tool", when: () => pd()[f], opts: () => options(type), get: () => (core.peek(pd(), "ExtraToolEquips", id) || {}).EquippedTool || "", set: (v) => (core.touch(pd(), "ExtraToolEquips", id).EquippedTool = v) }],
      })) },
    ];

    // ---- Items ----
    const itemEntry = (x) => {
      const amount = () => (core.peek(pd(), "Collectables", x.id) || {}).Amount || 0;
      const set = (v) => { Object.assign(core.touch(pd(), "Collectables", x.id), { Amount: v, IsSeenMask: v ? 1 : 0 }); if (x.flag && v) pd()[x.flag] = true; };
      const e = {
        key: "item:" + x.id, name: (x.name || words(x.id)).replace(/\s+/g, " "), icon: x.icon || item("Shining Cog"), desc: x.desc, field: x.id,
        own: { label: "Held", get: () => amount() > 0, set: (v) => set(v ? amount() || 1 : 0) }, badge: () => (amount() > 1 ? String(amount()) : ""),
        controls: [{ t: "num", label: "Amount", min: 0, max: x.max || 999, get: amount, set }],
      };
      if (x.kind === "memento") {
        // A memento is either carried or on display at Bellhome, never both.
        const shown = () => !!(core.peek(pd(), "MementosDeposited", x.id) || {}).IsDeposited, put = (v) => { if (v || shown()) core.touch(pd(), "MementosDeposited", x.id).IsDeposited = v; };
        e.own = { label: "Found", get: () => amount() > 0 || shown(), set: (v) => { if (v) set(1); else { set(0); put(false); } } };
        e.controls = [{ t: "check", label: "Displayed at Bellhome", get: shown, set: (v) => { put(v); set(v ? 0 : 1); } }];
      }
      return e;
    };
    const SUPPLY = /^(Rosary_Set|Shard Pouch|Great Shard|Pristine Core|Tool Metal|Silk Grub|Crest Socket|Pale_Oil|Fixer Idol|Growstone|Plasmium)/;
    const items = () => {
      const plain = cat.items.filter((x) => x.kind === "item"), isKey = (x) => /\bKey$/.test(x.id);
      const listed = (list, rows, verb, controls) => rows.map((r) => {
        const d = () => core.peek(pd(), list, r.id) || {};
        return { key: list + ":" + r.id, name: r.name, icon: r.icon, desc: r.desc, field: r.id, own: { label: verb, get: () => !!d().IsCollected, set: (v) => { const t = core.touch(pd(), list, r.id); t.IsCollected = v; if (!v && "IsDeposited" in t) t.IsDeposited = false; } }, controls };
      });
      return [
        { title: "Supplies", entries: plain.filter((x) => SUPPLY.test(x.id)).map(itemEntry) },
        { title: "Keys", entries: [...plain.filter(isKey).map(itemEntry), ...["HasSlabKeyA", "HasSlabKeyB", "HasSlabKeyC"].map((id) => { const p = find("pickups", id); return flag(id, p.name, p.icon, "Opens cells in the Slab.", "Held"); })] },
        { title: "Quest items", entries: [...plain.filter((x) => !SUPPLY.test(x.id) && !isKey(x)), ...cat.items.filter((x) => x.kind === "delivery")].map(itemEntry).concat(["hasLavaLure", "HasLocketLure"].map((id) => { const p = find("pickups", id); return flag(id, p.name, p.icon, "A lure for Linecaster fishing.", "Held"); })) },
        { title: "Mementos", bulk: true, entries: cat.items.filter((x) => x.kind === "memento").map(itemEntry) },
        { title: "Relics", bulk: true, entries: listed("Relics", cat.relics, "Found").map((e, i) => ({ ...e, controls: [{ t: "check", label: "Given to the Relic Seeker", when: e.own.get, get: () => !!(core.peek(pd(), "Relics", cat.relics[i].id) || {}).IsDeposited, set: (v) => (core.touch(pd(), "Relics", cat.relics[i].id).IsDeposited = v) }] })) },
        { title: "Materium", note: "The game fills in most of these from your tools, wishes and story. Turn one on to add it yourself.", bulk: true, entries: listed("MateriumCollected", cat.materium, "Added") },
        { title: "Reeled catches", note: "Sea of Sorrow", bulk: true, entries: cat.items.filter((x) => x.kind === "catch").map(itemEntry) },
      ];
    };

    // ---- Wishes ----
    const questEntry = (q) => {
      const d = () => core.peek(pd(), "QuestCompletionData", q.id) || {}, stage = () => (d().IsCompleted ? 2 : d().IsAccepted ? 1 : 0);
      const set = (v) => Object.assign(core.touch(pd(), "QuestCompletionData", q.id), { HasBeenSeen: v > 0, IsAccepted: v > 0, IsCompleted: v === 2, WasEverCompleted: v === 2 });
      return {
        key: "quest:" + q.id, name: q.name, sub: q.loc || q.kind, icon: q.icon, desc: q.desc, field: q.id, partial: () => stage() === 1, badge: () => (stage() === 1 ? "Accepted" : ""),
        own: { label: "Completed", get: () => stage() === 2, set: (v) => set(v ? 2 : 0), hidden: true },
        controls: [{ t: "pick", label: "Progress", opts: [[0, "Not found"], [1, "Accepted"], [2, "Completed"]], get: stage, set }],
      };
    };
    const wishes = () => {
      const kinds = [["Main story", (q) => q.main], ["Wayfarer", (q) => q.kind === "Wayfarer"], ["Hunts", (q) => /Hunt/.test(q.kind)], ["Gathering", (q) => /Gather|Catch/.test(q.kind)], ["Donations", (q) => q.kind === "Donate"], ["Deliveries", (q) => q.kind === "Delivery"], ["Others", () => true]], seen = new Set();
      return kinds.map(([title, test]) => ({ title, rows: true, bulk: true, entries: cat.quests.filter((q) => !seen.has(q) && test(q) && seen.add(q)).map(questEntry) })).filter((g) => g.entries.length);
    };

    // ---- Journal ----
    const foeEntry = (e) => ({
      key: "foe:" + e.id, name: e.name, icon: e.icon, desc: e.desc, field: e.id, partial: () => core.kills(pd(), e.id) > 0 && core.kills(pd(), e.id) < e.kills,
      own: { label: "Entry complete", get: () => core.kills(pd(), e.id) >= Math.max(1, e.kills), set: (v) => core.setKills(pd(), e.id, v ? Math.max(1, e.kills, core.kills(pd(), e.id)) : 0) },
      badge: () => (core.kills(pd(), e.id) ? String(core.kills(pd(), e.id)) : ""),
      controls: [{ t: "num", label: "Defeated", min: 0, max: 99999, hint: e.kills > 1 ? `${e.kills} needed for the full entry` : "", get: () => core.kills(pd(), e.id), set: (v) => core.setKills(pd(), e.id, v) }],
    });
    const journal = () => {
      const sort = (a, b) => a.name.localeCompare(b.name);
      return [{ title: "Hunter’s Journal", bulk: true, entries: cat.journal.filter((e) => e.req).sort(sort).map(foeEntry) }, { title: "Optional entries", note: "These don’t count towards a full journal.", bulk: true, entries: cat.journal.filter((e) => !e.req).sort(sort).map(foeEntry) }].filter((g) => g.entries.length);
    };

    // ---- Travel ----
    const place = (rows, verb, desc) => rows.filter((r) => has(r[0])).map(([f, name, zone]) => flag(f, name, art(zone), desc, verb));
    const MAPS = "HasMossGrottoMap|Mosslands|13 HasBoneforestMap|The Marrow|2 HasDocksMap|Deep Docks|15 HasWildsMap|Far Fields|16 HasHuntersNestMap|Hunter’s March|11 HasGreymoorMap|Greymoor|3 HasBellhartMap|Bellhart|10 HasShellwoodMap|Shellwood|4 HasCrawlMap|Wormways|34 HasDustpensMap|Sinner’s Road|9 HasJudgeStepsMap|Blasted Steps|32 HasCoralMap|Sands of Karak|5 HasPeakMap|Mount Fay|24 HasSwampMap|Bilewater|36 HasAqueductMap|Putrified Ducts|38 HasSlabMap|The Slab|7 HasSongGateMap|Grand Gate|40 HasHallsMap|Choral Chambers|6 HasCitadelUnderstoreMap|Underworks|22 HasLibraryMap|Whispering Vaults|20 HasCogMap|Cogwork Core|23 HasHangMap|High Halls|27 HasWardMap|Whiteward|26 HasArboriumMap|Memorium|28 HasCradleMap|The Cradle|29 HasWeavehomeMap|Weavenest Atla|17 HasAbyssMap|The Abyss|37 HasCloverMap|Verdania|21 HasBayTownMap|Pharloom Bay|14 HasBaySeaMap|Undersea|44 HasBayFortMap|Scourer’s Fort|43 HasBayKelpForestMap|Drowned Depths|42 HasBayGalleonMap|Dauntilus|43 HasBlueIslandMap|Gamorga|14";
    const STATIONS = "UnlockedFastTravel|The Marrow|2 UnlockedDocksStation|Deep Docks|15 UnlockedBoneforestEastStation|Far Fields|16 UnlockedGreymoorStation|Greymoor|3 UnlockedBelltownStation|Bellhart|10 UnlockedShellwoodStation|Shellwood|4 UnlockedCoralTowerStation|Blasted Steps|32 UnlockedPeakStation|The Slab|7 UnlockedCityStation|Grand Bellway|6 UnlockedShadowStation|Bilewater|36 UnlockedAqueductStation|Putrified Ducts|38";
    const TUBES = "UnlockedSongTube|Choral Chambers|6 UnlockedUnderTube|Underworks|22 UnlockedCityBellwayTube|Grand Bellway|23 UnlockedHangTube|High Halls|27 UnlockedEnclaveTube|First Shrine|40 UnlockedArboriumTube|Memorium|28";
    const SHRINES = "bellShrineBoneForest|The Marrow|2 bellShrineWilds|Far Fields|16 bellShrineGreymoor|Greymoor|3 bellShrineShellwood|Shellwood|4 bellShrineBellhart|Bellhart|10 bellShrineEnclave|First Shrine|40";
    const FLEAS = "Bone_06|The Marrow|2 Dock_16|Deep Docks|15 Dock_03d|Deep Docks|15 Bone_East_05|Far Fields|16 Bone_East_17b|Far Fields|16 Bone_East_10_Church|Pilgrim’s Rest|30 Ant_03|Hunter’s March|11 Greymoor_06|Greymoor|3 Greymoor_15b|Greymoor|3 Shellwood_03|Shellwood|4 Belltown_04|Bellhart|10 Crawl_06|Wormways|34 Dust_09|Sinner’s Road|9 Dust_12|Sinner’s Road|9 Coral_35|Blasted Steps|32 Coral_24|Sands of Karak|5 Peak_05c|Mount Fay|24 Slab_06|The Slab|7 Slab_Cell|The Slab|7 Shadow_10|Bilewater|36 Shadow_28|Bilewater|36 Under_21|Underworks|22 Under_23|Underworks|22 Song_11|Choral Chambers|6 Song_14|Choral Chambers|6 Library_01|Whispering Vaults|20 Library_09|Whispering Vaults|20";
    const split = (s, pre = "") => s.match(/[^|]+\|[^|]+\|\d+/g).map((r) => { const [f, name, zone] = r.trim().split("|"); return [pre + f, name, +zone]; });
    const PINS = [["hasPinBench", "Bench Pins"], ["hasPinStag", "Bellway Pins"], ["hasPinTube", "Ventrica Pins"], ["hasPinShop", "Vendor Pins"], ["hasPinFleaMarrowlands", "Flea pins: Marrowlands"], ["hasPinFleaMidlands", "Flea pins: Midlands"], ["hasPinFleaBlastedlands", "Flea pins: Blastedlands"], ["hasPinFleaCitadel", "Flea pins: Citadel"], ["hasPinFleaPeaklands", "Flea pins: Peaklands"], ["hasPinFleaMucklands", "Flea pins: Mucklands"], ["hasMarker_a", "Shell Marker"], ["hasMarker_b", "Ring Marker"], ["hasMarker_c", "Hunt Marker"], ["hasMarker_d", "Dark Marker"], ["hasMarker_e", "Bronze Marker"]];
    const travel = () => [
      { title: "Maps", cards: true, bulk: true, entries: place(split(MAPS), "Map owned", "Shows this area on Hornet’s map.") },
      { title: "Bellways", cards: true, bulk: true, entries: place(split(STATIONS), "Station open", "A stop for travelling with the Bell Beast.") },
      { title: "Ventrica", cards: true, bulk: true, entries: place(split(TUBES), "Station open", "A stop on the Citadel’s tube network.") },
      { title: "Bellshrines", cards: true, bulk: true, entries: place(split(SHRINES), "Bell rung", "One of the bells that open the way to the Citadel.") },
      { title: "Lost fleas", cards: true, bulk: true, entries: place(split(FLEAS, "SavedFlea_"), "Flea rescued", "A flea separated from the caravan.") },
      { title: "Mapping", bulk: true, entries: [
        flag("hasQuill", "Quill", item("Quill"), "Lets Hornet fill in her map while resting.", "Owned"),
        flag("mapAllRooms", "Every room mapped", find("pickups", "HasCradleMap").icon, "Fills in every room on the maps Hornet owns.", "On"),
        ...PINS.filter((p) => has(p[0])).map(([f, name]) => flag(f, name, f.includes("Flea") ? foe("Giant Flea") : item("Quill"), f.includes("Marker") ? "Place these on the map to mark a spot." : "Shows these places on the map.", "Owned", f.startsWith("hasMarker_") ? (v) => { if (v) pd().hasMarker = true; } : null)),
      ] },
    ];

    // ---- Story ----
    const BOSSES = [["defeatedMossMother", "Moss Mother", "Mossbone Mother"], ["defeatedBellBeast", "Bell Beast", "Bone Beast"], ["defeatedLace1", "Lace, Deep Docks", "Lace"], ["defeatedSongGolem", "Fourth Chorus", "Song Golem"], ["defeatedBoneFlyerGiant", "Savage Beastfly", "Bone Flyer Giant"], ["defeatedBoneFlyerGiantGolemScene", "Savage Beastfly, Far Fields", "Bone Flyer Giant"], ["defeatedDockForemen", "Signis & Gron", "Dock Guard Thrower"], ["defeatedAntTrapper", "Gurr the Outcast", "Bone Hunter Trapper"], ["defeatedAntQueen", "Skarrsinger Karmelita", "Hunter Queen"], ["defeatedVampireGnatBoss", "Moorwing", "Vampire Gnat"], ["defeatedCrowCourt", "Crawfather", "Crawfather"], ["defeatedWispPyreEffigy", "Father of the Flame", "Wisp Pyre Effigy"], ["defeatedSplinterQueen", "Sister Splinter", "Splinter Queen"], ["defeatedSeth", "Shrine Guardian Seth", "Seth"], ["defeatedFlowerQueen", "Nyleth", "Flower Queen"], ["defeatedRoachkeeperChef", "Disgraced Chef Lugoli", "Roachkeeper Chef"], ["defeatedPhantom", "Phantom", "Phantom"], ["defeatedCoralDrillers", "Great Conchflies", "Coral Conch Driller Giant"], ["defeatedCoralDrillerSolo", "Raging Conchfly", "Coral Conch Driller Giant"], ["defeatedLastJudge", "Last Judge", "Last Judge"], ["defeatedCoralKing", "Crust King Khann", "Coral King"], ["defeatedZapCoreEnemy", "Voltvyrm", "Zap Core Enemy"], ["defeatedGreyWarrior", "Watcher at the Edge", "Coral Warrior Grey"], ["defeatedFirstWeaver", "First Sinner", "First Weaver"], ["defeatedBroodMother", "Broodmother", "Slab Fly Broodmother"], ["defeatedCogworkDancers", "Cogwork Dancers", "Clockwork Dancer"], ["defeatedTrobbio", "Trobbio", "Trobbio"], ["defeatedTormentedTrobbio", "Tormented Trobbio", "Tormented Trobbio"], ["defeatedSongChevalierBoss", "Second Sentinel", "Song Knight"], ["defeatedLaceTower", "Lace, the Cradle", "Lace"], ["defeatedWhiteCloverstag", "Palestag", "Cloverstag White"], ["defeatedCloverDancers", "Clover Dancers", "Clover Dancer"], ["defeatedBayGull", "Abersham the Insatiable", "Gull Boss"], ["defeatedBlueAngel", "Plasmidia", "Blueblood Angel"], ["defeatedKelpPirateCrew", "Dreadclaw’s crew", "Pirate Boss Kelp"]];
    const story = () => [
      { title: "Bosses", named: true, bulk: true, note: "Clear a boss to fight it again. Arena doors and cutscenes may already have played.", entries: BOSSES.filter((b) => has(b[0])).map(([f, name, id]) => flag(f, name, foe(id), find("journal", id).desc, "Defeated")) },
      { title: "The Threefold Melody", named: true, bulk: true, entries: [["HasMelodyArchitect", "Architect’s Melody", "Cogwork Core"], ["HasMelodyLibrarian", "Vaultkeeper’s Melody", "Whispering Vaults"], ["HasMelodyConductor", "Conductor’s Melody", "High Halls"]].map(([f, name, loc]) => flag(f, name, find("abilities", "hasNeedolin").icon, `Learned in the ${loc}. Together, the three melodies open the way to the Cradle.`, "Learned")) },
    ];

    // ---- Every field ----
    const fields = () => {
      const p = pd(), known = { bool: "boolean", int: "number", float: "number", string: "string" };
      const names = [...new Set([...Object.keys(p).filter((k) => p[k] === null || typeof p[k] !== "object"), ...Object.keys(cat.fields)])].sort((a, b) => a.localeCompare(b));
      return [{ title: "All fields", table: true, note: "Every simple value in the save, by its name in the game’s code. Most have no checks, so change only what you know.", entries: names.map((k) => {
        const kind = k in p && p[k] !== null ? typeof p[k] : known[cat.fields[k]] || "string";
        return { key: "field:" + k, name: k, desc: "", own: null, kind, whole: cat.fields[k] === "int", get: () => (pd()[k] === undefined || pd()[k] === null ? { boolean: false, number: 0, string: "" }[kind] : pd()[k]), set: (v) => (pd()[k] = v) };
      }) }];
    };

    return [
      { id: "hornet", name: "Hornet", icon: cat.ui.mask4, groups: hornet },
      { id: "tools", name: "Tools", icon: find("tools", "Tri Pin").icon, groups: tools },
      { id: "crests", name: "Crests", icon: find("crests", "Hunter").icon, groups: crests },
      { id: "items", name: "Items", icon: item("Simple Key"), groups: items },
      { id: "wishes", name: "Wishes", icon: find("quests", (cat.quests.find((q) => q.kind === "Wayfarer") || {}).id).icon, groups: wishes },
      { id: "journal", name: "Journal", icon: foe("Bone Goomba"), groups: journal },
      { id: "travel", name: "Travel", icon: item("Quill"), groups: travel },
      { id: "story", name: "Story", icon: (cat.quests.find((q) => q.name === "The Great Citadel") || {}).icon, groups: story },
      { id: "fields", name: "All fields", icon: item("Shining Cog"), groups: fields },
    ];
  }
  if (typeof module !== "undefined") module.exports = sections; else root.buildSections = sections;
})(typeof self !== "undefined" ? self : this);
