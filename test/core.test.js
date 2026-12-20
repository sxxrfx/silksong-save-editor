const test = require("node:test"), assert = require("node:assert"), fs = require("node:fs"), path = require("node:path"), crypto = require("node:crypto");
const core = require("../app/core.js"), makeSample = require("../app/sample.js");
const app = path.join(__dirname, "..", "app");
const cat = JSON.parse(fs.readFileSync(path.join(app, "catalogue.js"), "utf8").slice("window.CATALOGUE=".length, -2));
const sample = () => makeSample(cat, core);
const by = (list, id) => cat[list].find((x) => x.id === id);

test("a save survives encode then decode", () => {
  const s = sample();
  s.playerData.currentArea = "Pâle \u{1F41B}";
  assert.deepStrictEqual(core.decode(core.encode(s)), s);
});

test("every length of padding round-trips", () => {
  for (let i = 0; i < 17; i++) { const s = { playerData: { silkMax: 9, x: "a".repeat(i) } }; assert.deepStrictEqual(core.decode(core.encode(s)), s); }
});

test("encryption matches OpenSSL", () => {
  const s = { playerData: { silkMax: 9, n: "x".repeat(300) } }, out = core.encode(s);
  let at = 22; while (out[at++] & 128);
  const body = Buffer.from(Buffer.from(out.slice(at, -1)).toString("latin1"), "base64");
  const d = crypto.createDecipheriv("aes-256-ecb", "UKu52ePUBwetZ9wNX88o54dnfKRu0T1l", null);
  assert.strictEqual(Buffer.concat([d.update(body), d.final()]).toString(), JSON.stringify(s));
});

test("wrong files are refused with a readable reason", () => {
  assert.throws(() => core.decode(new TextEncoder().encode("hello there")), /isn't a Silksong save/);
  assert.throws(() => core.decode(new TextEncoder().encode('{"playerData":{"geo":1}}')), /first Hollow Knight/);
  assert.throws(() => core.decode(core.encode(sample()).slice(0, 900)), /cut short/);
});

test("unlocking everything the game counts passes 100 with Sea of Sorrow", () => {
  const s = sample(), pd = s.playerData;
  cat.tools.forEach((t) => core.setTool(pd, t, true));
  cat.crests.filter((c) => !c.hidden).forEach((c) => core.setCrest(pd, cat.crests, c, true));
  Object.assign(pd, { nailUpgrades: 4, ToolKitUpgrades: 4, ToolPouchUpgrades: 4, silkRegenMax: 3, maxHealthBase: 10, silkMax: 18, upgradedSeafarerCrest: true, hasNeedolin: true, hasDash: true, hasWalljump: true, hasHarpoonDash: true, hasSuperJump: true, hasChargeSlash: true, HasBoundCrestUpgrader: true });
  core.touch(pd, "Collectables", "White Flower").Amount = 1;

  assert.strictEqual(core.completion(pd, cat), 108);
});

test("crest upgrades bring their earlier versions, and removing one removes later versions", () => {
  const s = sample(), pd = s.playerData, on = (id) => core.peek(pd, "ToolEquips", id)?.IsUnlocked;
  pd.ToolEquips.savedData = []; pd.CurrentCrestID = "Hunter";
  core.setCrest(pd, cat.crests, by("crests", "Hunter_v3"), true);
  assert.ok(on("Hunter") && on("Hunter_v2") && on("Hunter_v3"));
  assert.strictEqual(pd.CurrentCrestID, "Hunter_v3");
  assert.strictEqual(core.peek(pd, "ToolEquips", "Hunter_v3").Slots.length, 7);
  core.setCrest(pd, cat.crests, by("crests", "Hunter_v2"), false);
  assert.ok(on("Hunter") && !on("Hunter_v2") && !on("Hunter_v3"));
  assert.strictEqual(pd.CurrentCrestID, "Hunter");
});

test("removing a tool also unequips it, and silk skills follow their flag", () => {
  const s = sample(), pd = s.playerData, spear = by("tools", "Silk Spear");
  pd.ToolEquips.savedData[0].Data.Slots[0].EquippedTool = "Silk Spear";
  core.setTool(pd, spear, false);
  assert.strictEqual(pd.hasNeedleThrow, false);
  assert.strictEqual(pd.ToolEquips.savedData[0].Data.Slots[0].EquippedTool, "");
});

test("every change can be listed and reverted", () => {
  const a = sample(), b = structuredClone(a);
  b.playerData.geo = 9; core.setTool(b.playerData, by("tools", "Pimpilo"), true);
  b.playerData.EnemyJournalKillData.list[0].Record.Kills = 999;
  const d = core.diff(a, b);
  assert.strictEqual(d.length, 3);
  d.forEach((x) => core.revert(a, b, x));
  assert.deepStrictEqual(b, a);
});

test("every icon in the catalogue exists", () => {
  const icons = Object.values(cat).flatMap((v) => (Array.isArray(v) ? v.map((x) => x.icon) : [])).concat(Object.values(cat.ui)).filter(Boolean);
  for (const i of new Set(icons)) assert.ok(fs.existsSync(path.join(app, "assets", i)), i);
  for (const a of Object.values(cat.areas)) assert.ok(fs.existsSync(path.join(app, "assets/area", a + ".webp")), a);
});

test("every control in every section reads, writes and undoes cleanly", () => {
  const state = { save: sample() }, secs = require("../app/sections.js")(cat, core, state);
  const val = (x) => (typeof x === "function" ? x() : x);
  let entries = 0, controls = 0;
  for (const s of secs) {
    const keys = new Set();
    for (const g of s.groups()) for (const e of g.entries) {
      entries++;
      assert.ok(val(e.name), s.id + " entry without a name: " + e.key);
      assert.ok(!keys.has(e.key), "duplicate key " + e.key); keys.add(e.key);
      if (!g.table && !e.gem) assert.ok(val(e.icon) && fs.existsSync(path.join(app, "assets", val(e.icon))), "no icon: " + e.key);
      if (e.own) for (const v of [true, false, true]) { e.own.set(v); assert.strictEqual(e.own.get(), v, e.key); }
      for (const c of e.controls || []) {
        if (c.when && !c.when()) continue;
        controls++;
        if (c.t === "button") { c.run(); continue; }
        const picks = val(c.opts) ? val(c.opts).map((o) => o[0]) : c.t === "check" ? [true, false] : [val(c.min), val(c.max)];
        for (const v of picks) { c.set(v); assert.strictEqual(c.get(), v, e.key + " " + c.label); }
      }
      if (e.badge) assert.strictEqual(typeof e.badge(), "string", e.key);
    }
  }
  assert.ok(entries > 2000 && controls > 500, `${entries} entries, ${controls} controls`);
  assert.deepStrictEqual(core.decode(core.encode(state.save)), state.save);
});
