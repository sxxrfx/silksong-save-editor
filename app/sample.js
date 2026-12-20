// A made-up mid-game save for trying the editor. It has no scene data, so the game can't use it.
(function (root) {
  "use strict";
  function sample(cat, core) {
    const pd = {};
    for (const [k, kind] of Object.entries(cat.fields)) pd[k] = kind === "bool" ? false : kind === "string" ? "" : 0;
    for (const k of ["ToolEquips", "Tools", "Collectables", "Relics", "QuestCompletionData", "MateriumCollected", "MementosDeposited", "ExtraToolEquips"]) pd[k] = { savedData: [] };
    pd.EnemyJournalKillData = { list: [] };
    Object.assign(pd, { version: "1.0.30000", playTime: 81240, maxHealth: 7, maxHealthBase: 7, health: 7, prevHealth: 7, heartPieces: 2, silkMax: 12, silk: 9, silkRegenMax: 1,
      silkSpoolParts: 1, geo: 1846, ShellShards: 420, nailUpgrades: 2, ToolPouchUpgrades: 2, ToolKitUpgrades: 1, mapZone: 10, respawnScene: "Belltown", profileID: 1, CurrentCrestID: "Wanderer", PreviousCrestID: "Hunter_v2" });
    const yes = "hasDash hasBrolly hasWalljump hasNeedolin hasHarpoonDash hasNeedleThrow hasThreadSphere hasParry hasSilkSpecial hasQuill hasJournal HasSeenGeo HasSeenShellShards visitedCitadel act2Started UnlockedFastTravel UnlockedDocksStation UnlockedBoneforestEastStation UnlockedGreymoorStation UnlockedBelltownStation UnlockedShellwoodStation HasMossGrottoMap HasBoneforestMap HasDocksMap HasWildsMap HasGreymoorMap HasBellhartMap HasShellwoodMap defeatedMossMother encounteredMossMother encounteredBellBeast defeatedBellBeast encounteredLace1 defeatedLace1 encounteredSongGolem defeatedSongGolem defeatedVampireGnatBoss defeatedSplinterQueen defeatedLastJudge SavedFlea_Bone_06 SavedFlea_Dock_16 SavedFlea_Bone_East_05 SavedFlea_Ant_03 SavedFlea_Greymoor_06 SavedFlea_Shellwood_03 bellShrineBoneForest bellShrineWilds bellShrineGreymoor bellShrineShellwood bellShrineBellhart";
    for (const k of yes.split(" ")) pd[k] = true;
    for (const id of ["Hunter", "Hunter_v2", "Wanderer", "Reaper", "Warrior"]) core.setCrest(pd, cat.crests, cat.crests.find((c) => c.id === id), true);
    const tools = ["Straight Pin", "Tri Pin", "Sting Shard", "Tack", "Curve Claws", "Harpoon", "Flea Brew", "Compass", "Bone Necklace", "Rosary Magnet", "Mosscreep Tool 1", "Lava Charm", "Bell Bind", "Barbed Wire", "Dead Mans Purse", "Fractured Mask", "Weighted Anklet", "Poison Pouch", "Silk Spear", "Thread Sphere", "Parry"];
    for (const id of tools) core.setTool(pd, cat.tools.find((t) => t.id === id), true);
    const items = { Rosary_Set_Frayed: 3, Rosary_Set_Small: 4, Rosary_Set_Medium: 1, "Shard Pouch": 6, "Great Shard": 1, "Tool Metal": 2, "Simple Key": 1, "Crest Socket Unlocker": 3, "Silk Grub": 2, Mossberry: 2, "Pale_Oil": 1, "Common Spine": 9, "Ward Key": 1 };
    for (const [id, n] of Object.entries(items)) Object.assign(core.touch(pd, "Collectables", id), { Amount: n, IsSeenMask: 1 });
    cat.relics.slice(0, 7).forEach((r) => Object.assign(core.touch(pd, "Relics", r.id), { IsCollected: true }));
    cat.materium.slice(0, 14).forEach((r) => Object.assign(core.touch(pd, "MateriumCollected", r.id), { IsCollected: true }));
    cat.quests.filter((q) => !q.main).forEach((q, i) => { if (i % 3 < 2 && i < 44) Object.assign(core.touch(pd, "QuestCompletionData", q.id), { HasBeenSeen: true, IsAccepted: true, IsCompleted: i % 3 === 0, WasEverCompleted: i % 3 === 0 }); });
    cat.journal.forEach((e, i) => { if (i % 5 < 2) pd.EnemyJournalKillData.list.push({ Name: e.id, Record: { Kills: i % 5 ? Math.ceil(e.kills / 2) : e.kills + i % 7, HasBeenSeen: true } }); });
    pd.completionPercentage = core.completion(pd, cat);
    return { playerData: pd, sceneData: {} };
  }
  if (typeof module !== "undefined") module.exports = sample; else root.sampleSave = sample;
})(typeof self !== "undefined" ? self : this);
