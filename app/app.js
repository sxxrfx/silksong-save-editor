(function () {
  "use strict";
  const cat = window.CATALOGUE, $ = (id) => document.getElementById(id), val = (x) => (typeof x === "function" ? x() : x);
  const state = { save: null, orig: null, name: "", note: "", source: "", plain: false, undo: [], saved: "", section: "hornet", at: {}, q: "", local: null };
  const sections = buildSections(cat, Core, state);
  const pd = () => state.save.playerData;

  function el(tag, props = {}, ...kids) {
    const n = document.createElement(tag);
    for (const [k, v] of Object.entries(props)) {
      if (v === undefined || v === null || v === false) continue;
      if (k === "class") n.className = v;
      else if (k.startsWith("on")) n.addEventListener(k.slice(2), v);
      else if (k in n && k !== "list") n[k] = v;
      else n.setAttribute(k, v === true ? "" : v);
    }
    n.append(...kids.flat().filter((x) => x !== null && x !== undefined && x !== false));
    return n;
  }
  const pic = (icon, cls = "pic") => el("img", { class: cls, src: "assets/" + encodeURI(icon), alt: "", loading: "lazy", draggable: false });

  let toastTimer;
  function toast(text, action, run) {
    $("toast").replaceChildren(text, action ? el("button", { type: "button", onclick: () => { $("toast").hidden = true; run(); } }, action) : "");
    $("toast").hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => ($("toast").hidden = true), 6000);
  }

  // ---- Changing the save ----
  let syncs = [];
  const refresh = () => { syncs.forEach((f) => f()); hud(); };
  function commit(change) {
    const before = JSON.stringify(pd());
    change();
    if (JSON.stringify(pd()) === before) return refresh();
    if ("completionPercentage" in pd()) pd().completionPercentage = Core.completion(pd(), cat);
    state.undo.push(before);
    if (state.undo.length > 100) state.undo.shift();
    refresh();
  }
  function undo() {
    if (!state.undo.length) return;
    state.save.playerData = JSON.parse(state.undo.pop());
    refresh();
  }
  const dirty = () => state.save && JSON.stringify(state.save) !== state.saved;
  // Values that only follow another one are listed, and reverted, with it.
  const FOLLOW = { maxHealth: "maxHealthBase", health: "maxHealthBase", prevHealth: "maxHealthBase", PreviousCrestID: "CurrentCrestID", act3_wokeUp: "blackThreadWorld", act3_enclaveWakeSceneCompleted: "blackThreadWorld" };
  const diffs = () => {
    const all = Core.diff(state.orig, state.save), fields = new Set(all.map((d) => d.field));
    return all.filter((d) => d.field !== "completionPercentage" && !fields.has(FOLLOW[d.field])).map((d) => ({ ...d, with: all.filter((x) => FOLLOW[x.field] === d.field) }));
  };

  const CREST = { Hunter: "hunter", Hunter_v2: "hunter_v2", Hunter_v3: "hunter_v3", Cursed: "cursed", Reaper: "reaper", Spell: "shaman", Toolmaster: "architect", Warrior: "warrior", Wanderer: "wanderer", Witch: "witch", Seafarer: "seafarer_small", Seafarer_v2: "seafarer" };
  const spool = (p) => `theme/spool_${CREST[p.CurrentCrestID] || "hunter"}.webp`;
  const hours = (s) => `${Math.floor((s || 0) / 3600)}h ${String(Math.floor(((s || 0) % 3600) / 60)).padStart(2, "0")}m`;
  const view = (p) => `url("assets/area/${encodeURI(cat.areas[p.mapZone] || cat.areas[2])}.webp")`;
  function hud() {
    const p = pd(), n = diffs().length;
    $("hud").replaceChildren(
      pic(spool(p), "crest"),
      el("div", { class: "bars" },
        el("div", { class: "masks", role: "img", "aria-label": p.maxHealthBase + " masks" }, Array.from({ length: Math.min(p.maxHealthBase, 12) }, () => pic("theme/hp.webp", ""))),
        el("div", { class: "silk", role: "img", "aria-label": p.silkMax + " silk" }, Array.from({ length: Math.min(p.silkMax, 20) }, () => el("i")))),
      el("div", { class: "coins" }, el("span", { title: "Rosaries" }, pic("theme/rosary.webp", ""), (p.geo || 0).toLocaleString("en")), el("span", { title: "Shell Shards" }, pic("theme/shard.webp", ""), String(p.ShellShards || 0))));
    $("file-name").textContent = state.name;
    $("file-note").textContent = `${Core.completion(p, cat)}% complete, ${hours(p.playTime)}`;
    $("undo").disabled = !state.undo.length;
    $("changes").textContent = n ? (n === 1 ? "1 change" : n + " changes") : "No changes";
    $("changes").disabled = !n;
    $("save").textContent = state.source === "sample" ? "Open your save" : state.source === "local" ? "Save" : "Download";
    $("save").disabled = state.source === "local" && !dirty();
  }

  // ---- Controls ----
  const clamp = (v, c) => Math.min(val(c.max) ?? Infinity, Math.max(val(c.min) ?? -Infinity, v));
  const sync = (list, f) => { list.push(f); f(); };
  function toggle(list, label, get, set) {
    const b = el("button", { type: "button", class: "switch", role: "switch", "aria-label": label, onclick: () => commit(() => set(!get())) });
    sync(list, () => b.setAttribute("aria-checked", get()));
    return b;
  }
  function choice(list, label, opts, get, set) {
    const box = el("div", { class: "pick", role: "radiogroup", "aria-label": label }, opts.map(([v, text]) => el("button", { type: "button", role: "radio", onclick: () => set(v) }, text)));
    box.addEventListener("keydown", (e) => {
      const d = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (!d) return;
      e.preventDefault();
      const i = (opts.findIndex((o) => o[0] === get()) + d + opts.length) % opts.length;
      set(opts[i][0]); box.children[i].focus();
    });
    sync(list, () => opts.forEach(([v], i) => { const on = get() === v; box.children[i].setAttribute("aria-checked", on); box.children[i].tabIndex = on ? 0 : -1; }));
    return box;
  }
  function number(list, c) {
    const put = (v) => { if (Number.isFinite(v)) commit(() => c.set(clamp(Math.round(v), c))); refresh(); };
    const input = el("input", { type: "number", inputMode: "numeric", "aria-label": c.label, onchange: () => put(input.valueAsNumber), onfocus: () => input.select() });
    sync(list, () => { input.value = c.get(); input.min = val(c.min); input.max = val(c.max); });
    return el("div", { class: "step" }, el("button", { type: "button", "aria-label": "Less", onclick: () => put(c.get() - 1) }, "−"), input, el("button", { type: "button", "aria-label": "More", onclick: () => put(c.get() + 1) }, "+"));
  }
  function control(list, c) {
    let node;
    if (c.t === "num") {
      const hint = el("span", { class: "hint" });
      sync(list, () => { const m = val(c.max); hint.textContent = c.hint || (m !== undefined && m < 900 ? `Up to ${m}` : ""); });
      node = el("div", { class: "row" }, el("span", { class: "lab" }, c.label, hint), number(list, c));
    } else if (c.t === "pips") {
      const n = c.max - c.min, dots = el("span", { class: "dots", "aria-hidden": "true" }, Array.from({ length: n }, () => el("i"))), out = el("span", { role: "status" });
      const go = (d) => commit(() => c.set(clamp(c.get() + d, c)));
      const less = el("button", { type: "button", class: "arrow", "aria-label": "Less", onclick: () => go(-1) }, "−"), more = el("button", { type: "button", class: "arrow", "aria-label": "More", onclick: () => go(1) }, "+");
      sync(list, () => { const v = c.get(); [...dots.children].forEach((d, i) => d.classList.toggle("on", i < v - c.min)); out.textContent = `${v} of ${c.max}`; less.disabled = v <= c.min; more.disabled = v >= c.max; });
      node = el("div", { class: "stack" }, el("div", { class: "pips" }, less, dots, more), el("div", { class: "pips hint" }, out));
    } else if (c.t === "check") node = el("div", { class: "row" }, el("span", { class: "lab" }, c.label), toggle(list, c.label, c.get, c.set));
    else if (c.t === "pick") node = el("div", { class: "stack" }, el("span", {}, c.label), choice(list, c.label, c.opts, c.get, (v) => commit(() => c.set(v))));
    else if (c.t === "button") node = el("button", { type: "button", class: "quiet", onclick: () => commit(c.run) }, c.label);
    else if (c.t === "slot") {
      const sel = el("select", { "aria-label": c.label, onchange: () => commit(() => c.set(sel.value)) });
      const lock = c.open && el("button", { type: "button", class: "quiet", onclick: () => commit(() => c.open.set(!c.open.get())) });
      node = el("div", { class: "slotrow", "data-tone": c.tone }, sel, lock);
      list.push(() => {
        if (node.hidden) return;
        const opts = c.opts(), now = c.get();
        if (now && !opts.some((o) => o[0] === now)) opts.push([now, now]);
        sel.replaceChildren(...opts.map(([v, text]) => el("option", { value: v, selected: v === now }, v ? text : `${c.label}, empty`)));
        if (lock) { const open = c.open.get(); lock.textContent = open ? "Lock" : "Unlock"; sel.disabled = !open; node.classList.toggle("shut-slot", !open); }
      });
    }
    if (c.when) list.unshift(() => (node.hidden = !c.when()));
    return node;
  }

  // ---- Detail pane ----
  let detailSyncs = [];
  function detail(entry) {
    detailSyncs = [];
    const list = detailSyncs, box = $("detail");
    if (!entry) return box.replaceChildren();
    const head = el("h3"), shot = entry.gem ? el("span", { class: "gem", "data-tone": entry.gem }) : pic(val(entry.icon), "");
    sync(list, () => { head.textContent = val(entry.name); if (!entry.gem) { const src = "assets/" + encodeURI(val(entry.icon)); if (shot.getAttribute("src") !== src) shot.src = src; } });
    const ctl = el("div", { class: "ctl" });
    if (entry.own && !entry.own.hidden) ctl.append(el("div", { class: "row" }, el("span", { class: "lab" }, entry.own.label), toggle(list, entry.own.label, entry.own.get, entry.own.set)));
    for (const c of entry.controls || []) ctl.append(control(list, c));
    box.replaceChildren(
      el("button", { class: "shut", type: "button", "aria-label": "Close details", onclick: () => box.classList.remove("up") }, "×"),
      el("div", { class: "shot" + (String(val(entry.icon)).startsWith("area/") ? " place" : "") }, shot), head, el("span", { class: "rule" }),
      entry.desc ? el("p", { class: "desc" }, entry.desc) : "", ctl, entry.field ? el("p", { class: "code", title: "Name in the save file" }, entry.field) : "");
    box.scrollTop = 0;
    list.forEach((f) => f());
  }

  // ---- Grid ----
  const tiles = new Map();
  function select(key, focus) {
    const t = tiles.get(key);
    if (!t) return;
    for (const o of tiles.values()) { o.node.tabIndex = -1; o.node.removeAttribute("aria-current"); }
    t.node.tabIndex = 0;
    t.node.setAttribute("aria-current", "true");
    state.at[state.q ? "?" : state.section] = key;
    if (focus) { t.node.focus({ preventScroll: true }); t.node.scrollIntoView({ block: "nearest" }); }
    detail(t.entry);
  }
  const flip = (e) => { if (e.own) commit(() => e.own.set(!e.own.get())); };
  function tile(e, g) {
    const withName = g.big || g.named || g.crest || g.cards || g.rows;
    const name = el("span", { class: "name" }), badge = el("span", { class: "badge" }), img = e.gem ? el("span", { class: "gem", "data-tone": e.gem }) : pic(val(e.icon));
    const node = el("button", { type: "button", class: "tile", tabIndex: -1, onclick: () => { select(e.key); $("detail").classList.add("up"); }, ondblclick: () => flip(e) }, img);
    if (g.rows) node.append(el("span", { style: "min-width:0;width:100%" }, name, el("span", { class: "sub" }, e.sub || "", badge)));
    else node.append(withName ? name : "", badge);
    sync(syncs, () => {
      const on = e.own ? e.own.get() : e.full ? e.full() : false, part = e.partial ? e.partial() : false, b = e.badge ? e.badge() : "", title = val(e.name);
      node.classList.toggle("own", on); node.classList.toggle("part", part);
      name.textContent = title; badge.textContent = b; badge.hidden = !b;
      if (!withName) node.title = title;
      node.setAttribute("aria-label", [title, e.own ? (on ? e.own.label : "Not " + e.own.label.toLowerCase()) : "", b].filter(Boolean).join(", "));
      if (!e.gem) { const src = "assets/" + encodeURI(val(e.icon)); if (img.getAttribute("src") !== src) img.src = src; }
    });
    tiles.set(e.key, { node, entry: e });
    return node;
  }
  function field(e) {
    let c;
    if (e.kind === "boolean") c = toggle(syncs, e.name, e.get, e.set);
    else if (e.kind === "number") {
      c = el("input", { class: "text", type: "number", step: "any", "aria-label": e.name, onchange: () => { const v = c.valueAsNumber; if (Number.isFinite(v)) commit(() => e.set(e.whole ? Math.trunc(v) : v)); else refresh(); } });
      sync(syncs, () => (c.value = e.get()));
    } else { c = el("input", { class: "text", type: "text", "aria-label": e.name, onchange: () => commit(() => e.set(c.value)) }); sync(syncs, () => (c.value = e.get())); }
    return el("div", { class: "field" }, el("code", {}, e.name), c);
  }
  function group(g) {
    const count = el("span", { class: "count" }), owned = g.entries.filter((e) => e.own), cls = ["group", g.big && "big", g.named && "named", g.crest && "crests", g.rows && "rows", g.cards && "cards", g.table && "table"].filter(Boolean).join(" ");
    const set = (v) => { commit(() => owned.forEach((e) => { if (e.own.get() !== v) e.own.set(v); })); toast(v ? `${g.title}: all set.` : `${g.title}: cleared.`, "Undo", undo); };
    const grid = el("div", { class: "grid" });
    if (g.table) {
      let shown = 0;
      const more = el("button", { class: "quiet more", type: "button", onclick: () => page() }, "Show more");
      const page = () => { grid.append(...g.entries.slice(shown, shown + 150).map(field)); shown += 150; more.hidden = shown >= g.entries.length; };
      page();
      return el("section", { class: cls }, el("header", {}, el("h2", {}, g.title), el("span", { class: "count" }, String(g.entries.length)), g.note ? el("p", { class: "note" }, g.note) : ""), grid, more);
    }
    grid.append(...g.entries.map((e) => tile(e, g)));
    if (owned.length) sync(syncs, () => (count.textContent = `${owned.filter((e) => e.own.get()).length} of ${owned.length}`));
    return el("section", { class: cls, "data-tone": g.tone },
      el("header", {}, el("h2", {}, g.title), count, g.bulk && owned.length > 1 ? el("div", { class: "bulk" }, el("button", { type: "button", onclick: () => set(true) }, "All"), el("button", { type: "button", onclick: () => set(false) }, "None")) : "", g.note ? el("p", { class: "note" }, g.note) : ""), grid);
  }
  function show() {
    syncs = [() => detailSyncs.forEach((f) => f())];
    tiles.clear();
    let groups;
    if (state.q) {
      const q = state.q.toLowerCase(), hit = (e) => [val(e.name), e.desc, e.sub, e.field].some((s) => s && s.toLowerCase().includes(q));
      groups = sections.flatMap((s) => s.groups().map((g) => ({ ...g, title: g.title, entries: g.entries.filter(hit), bulk: false }))).filter((g) => g.entries.length);
    } else groups = sections.find((s) => s.id === state.section).groups();
    $("groups").replaceChildren(...(groups.length ? groups.map(group) : [el("p", { class: "empty" }, `Nothing matches “${state.q}”.`)]));
    for (const b of $("tabs").children) { const on = !state.q && b.dataset.id === state.section; b.setAttribute("aria-selected", on); b.tabIndex = b.dataset.id === state.section ? 0 : -1; }
    $("body").classList.toggle("wide", !tiles.size);
    const key = state.at[state.q ? "?" : state.section];
    if (tiles.size) select(tiles.has(key) ? key : tiles.keys().next().value); else detail(null);
  }
  function go(id, focus) {
    state.section = id; state.q = ""; $("search").value = "";
    $("detail").classList.remove("up");
    show();
    $("pane").scrollTop = 0;
    const tab = [...$("tabs").children].find((b) => b.dataset.id === id);
    tab.scrollIntoView({ block: "nearest", inline: "center" });
    if (focus) tab.focus();
  }
  $("tabs").append(...sections.map((s) => el("button", { type: "button", role: "tab", "data-id": s.id, "aria-controls": "pane", onclick: () => go(s.id) }, pic(s.icon, ""), s.name)));
  $("tabs").addEventListener("keydown", (e) => {
    const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (d) { e.preventDefault(); go(sections[(sections.findIndex((s) => s.id === state.section) + d + sections.length) % sections.length].id, true); }
  });

  // Arrow keys move to the nearest tile in that direction, as in the game's inventory.
  $("groups").addEventListener("keydown", (e) => {
    const dir = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key], from = e.target.closest(".tile");
    if (!from) return;
    if (e.key === " " || e.key === "Enter") { const hit = [...tiles.values()].find((t) => t.node === from); if (hit.entry.own) { e.preventDefault(); flip(hit.entry); } return; }
    if (!dir) return;
    e.preventDefault();
    const a = from.getBoundingClientRect(), ax = a.left + a.width / 2, ay = a.top + a.height / 2;
    let best = null, score = Infinity;
    for (const [key, t] of tiles) {
      if (t.node === from) continue;
      const b = t.node.getBoundingClientRect(), dx = b.left + b.width / 2 - ax, dy = b.top + b.height / 2 - ay;
      const along = dx * dir[0] + dy * dir[1], across = Math.abs(dx * dir[1]) + Math.abs(dy * dir[0]);
      if (along < 12 || (dir[0] && across > a.height / 2)) continue;
      const s = along + across * 2;
      if (s < score) { score = s; best = key; }
    }
    if (best) select(best, true);
  });

  // ---- Opening and saving ----
  function fail(message) { $("start-error").textContent = message; $("start-error").hidden = false; }
  function begin(save, info) {
    Object.assign(state, { save, orig: structuredClone(save), undo: [], saved: JSON.stringify(save), section: "hornet", at: { crests: "crest:" + save.playerData.CurrentCrestID }, q: "", plain: false }, info);
    $("start").hidden = true; $("editor").hidden = false; $("start-error").hidden = true; $("search").value = "";
    $("backdrop").style.backgroundImage = view(pd());
    document.title = `${state.name}, Silksong Save Editor`;
    show(); hud();
    $("pane").focus({ preventScroll: true });
  }
  async function openFile(file) {
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      begin(Core.decode(bytes), { name: file.name, source: "file", plain: bytes.find((b) => b > 32) === 123 });
    } catch (e) { fail(e.message); }
  }
  function leave() {
    if (dirty() && state.source !== "sample" && !confirm("Close without saving your changes?")) return;
    state.save = null;
    $("editor").hidden = true; $("start").hidden = false; $("file").value = "";
    $("backdrop").style.backgroundImage = `url("assets/area/${encodeURI(cat.areas[6])}.webp")`;
    document.title = "Silksong Save Editor";
    if (state.local) slots();
  }
  async function store() {
    if (state.source === "sample") return leave();
    const bytes = state.plain ? new TextEncoder().encode(JSON.stringify(state.save)) : Core.encode(state.save);
    if (state.source === "file") {
      const a = el("a", { href: URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" })), download: state.name });
      a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 5000);
      state.saved = JSON.stringify(state.save);
      return toast(`Downloaded ${state.name}. Quit the game, then put it in your save folder.`);
    }
    const r = await api("PUT", "/api/save?id=" + encodeURIComponent(state.id), bytes, { "X-Version": state.version }).catch(() => null);
    if (!r) return toast("The editor’s local server has stopped. Start serve.py again, then save.");
    const body = await r.json();
    if (r.status === 409) return toast(body.error, "Reload it", () => openSlot(state.id, state.name));
    if (!r.ok) return toast(body.error);
    state.version = body.version; state.saved = JSON.stringify(state.save);
    hud();
    toast(body.running ? "Saved, but the game is open. Go back to its main menu before you load this slot, or it will overwrite your edits." : "Saved. The previous version is in the backups folder.");
  }

  const api = (method, url, body, headers = {}) => fetch(url, { method, body, headers: { "X-Token": state.local, ...headers } });
  async function openSlot(id, name) {
    try {
      const r = await api("GET", "/api/save?id=" + encodeURIComponent(id));
      if (!r.ok) throw new Error((await r.json()).error);
      const bytes = new Uint8Array(await r.arrayBuffer());
      begin(Core.decode(bytes), { name, source: "local", id, version: r.headers.get("X-Version") });
    } catch (e) { fail(e.message); }
  }
  async function slots() {
    const list = await (await api("GET", "/api/saves")).json();
    const cards = await Promise.all(list.map(async (s) => {
      let p = null;
      try { p = Core.decode(new Uint8Array(await (await api("GET", "/api/save?id=" + encodeURIComponent(s.id))).arrayBuffer())).playerData; } catch { /* shown as unreadable */ }
      const name = "Slot " + s.slot;
      if (!p) return { s, node: el("div", { class: "slot" }, el("span"), el("div", {}, el("strong", {}, name), el("div", { class: "meta" }, "This save can’t be read."))) };
      return { s, node: el("button", { type: "button", class: "slot", onclick: () => openSlot(s.id, name) },
        el("span", { class: "view", style: `background-image:${view(p).replace(/"/g, "'")}` }), pic(spool(p), "crest"),
        el("div", {}, el("strong", {}, name), el("div", { class: "meta" }, `${["Act I", "Act II", "Act III"][p.blackThreadWorld ? 2 : p.act2Started ? 1 : 0]}, ${hours(p.playTime)}`), el("div", { class: "meta" }, `${(p.geo || 0).toLocaleString("en")} rosaries`)),
        el("span", { class: "pct" }, `${Core.completion(p, cat)}%`)) };
    }));
    const folders = [...new Set(list.map((s) => s.folder))];
    $("slots").replaceChildren(...folders.flatMap((f) => [folders.length > 1 ? el("h2", {}, f) : "", ...cards.filter((c) => c.s.folder === f).map((c) => c.node)]));
    $("slots").hidden = !list.length;
  }

  // ---- Changes list ----
  const crestName = (id) => { const e = sections.find((s) => s.id === "crests").groups()[0].entries.find((x) => x.field === id); return e ? e.name : id; };
  function changeName(d) {
    const look = { Tools: "tools", ToolEquips: "crests", Collectables: "items", Relics: "relics", MateriumCollected: "materium", MementosDeposited: "items", QuestCompletionData: "quests", EnemyJournalKillData: "journal", ToolLiquids: "tools" }[d.field];
    if (look === "crests") return crestName(d.name);
    if (look) return (cat[look].find((x) => x.id === d.name) || {}).name || d.name;
    if (d.name) return d.name;
    const plain = { CurrentCrestID: "Equipped crest", act2Started: "Act II started", blackThreadWorld: "Act III started", ShellShards: "Shell Shards", geo: "Rosaries" }[d.field];
    if (plain) return plain;
    for (const s of sections) if (s.id !== "fields") for (const g of s.groups()) for (const e of g.entries) if (e.key === d.field) return `${g.cards ? g.title + ": " : ""}${val(e.name)}`;
    return d.field;
  }
  const brief = (v) => {
    if (v === undefined) return "not set";
    if (v === null || typeof v !== "object") return v === true ? "yes" : v === false ? "no" : String(v) || "empty";
    if ("Slots" in v) return `${v.IsUnlocked ? "unlocked" : "locked"}, ${v.Slots.filter((s) => s.EquippedTool).length} tools equipped`;
    for (const [k, yes, no] of [["IsCompleted", "completed", v.IsAccepted ? "accepted" : "not found"], ["IsCollected", "found", "not found"], ["IsUnlocked", "unlocked", "locked"], ["IsDeposited", "displayed", "not displayed"]]) if (k in v) return v[k] ? yes : no;
    return String(v.Amount ?? v.Kills ?? v.RefillsLeft ?? v.EquippedTool ?? "changed");
  };
  function showDiff() {
    const list = diffs();
    if (!list.length) return $("diff").close();
    $("diff-list").replaceChildren(...list.slice(0, 400).map((d) => {
      const say = d.field === "CurrentCrestID" ? crestName : brief, from = say(d.from), to = say(d.to);
      return el("li", {}, el("div", {}, changeName(d), el("span", {}, from === to ? "details changed" : `${from} → ${to}`)), el("button", { type: "button", class: "quiet", onclick: () => { commit(() => [d, ...d.with].forEach((x) => Core.revert(state.orig, state.save, x))); showDiff(); } }, "Revert"));
    }));
    if (!$("diff").open) $("diff").showModal();
  }

  // ---- Start screen ----
  const OS = {
    mac: ["macOS", "~/Library/Application Support/unity.Team-Cherry.Silksong/", "In the file window, press ⌘ Shift G and paste this path. Then open the folder named default, or the one with your Steam ID."],
    win: ["Windows", "%USERPROFILE%\\AppData\\LocalLow\\Team Cherry\\Hollow Knight Silksong\\", "Paste this path into the file window’s address bar. Then open the folder named default, or the one with your Steam ID."],
    linux: ["Linux", "~/.config/unity3d/Team Cherry/Hollow Knight Silksong/", "Open the folder named default, or the one with your Steam ID. On Steam Deck, switch to Desktop Mode first."],
  };
  const agent = navigator.userAgent;
  let os = /Win/.test(agent) ? "win" : /Mac|iPhone|iPad/.test(agent) ? "mac" : "linux";
  const osSync = [], setOs = (v) => { os = v; osSync.forEach((f) => f()); };
  $("os").replaceWith(Object.assign(choice(osSync, "Your system", Object.entries(OS).map(([k, v]) => [k, v[0]]), () => os, setOs), { id: "os" }));
  sync(osSync, () => { $("path").textContent = OS[os][1]; $("path-hint").textContent = OS[os][2]; });
  $("copy").onclick = async () => { try { await navigator.clipboard.writeText(OS[os][1]); $("copy").textContent = "Copied"; setTimeout(() => ($("copy").textContent = "Copy"), 1500); } catch { getSelection().selectAllChildren($("path")); } };
  $("file").onchange = (e) => e.target.files[0] && openFile(e.target.files[0]);
  $("sample").onclick = () => begin(sampleSave(cat, Core), { name: "Sample save", source: "sample" });
  for (const t of ["dragover", "dragleave", "drop"]) addEventListener(t, (e) => {
    e.preventDefault();
    $("drop").classList.toggle("over", t === "dragover");
    if (t === "drop" && e.dataTransfer.files[0]) { if (dirty() && state.source !== "sample" && !confirm("Open another save without saving your changes?")) return; $("editor").hidden = true; $("start").hidden = false; openFile(e.dataTransfer.files[0]); }
  });

  $("undo").onclick = undo; $("save").onclick = store; $("close").onclick = leave; $("changes").onclick = showDiff;
  let typing;
  $("search").oninput = () => { clearTimeout(typing); typing = setTimeout(() => { state.q = $("search").value.trim(); show(); }, 120); };
  addEventListener("keydown", (e) => {
    if (!state.save) return;
    const text = e.target.matches("input, select"), mod = e.metaKey || e.ctrlKey;
    if (mod && e.key === "s") { e.preventDefault(); document.activeElement.blur(); if (state.source !== "sample" && !$("save").disabled) store(); }
    else if (mod && e.key === "z" && !text) { e.preventDefault(); undo(); }
    else if (e.key === "/" && !text) { e.preventDefault(); $("search").focus(); }
    else if (e.key === "Escape" && e.target === $("search")) { $("search").value = ""; state.q = ""; show(); }
    else if (e.key === "Escape") $("detail").classList.remove("up");
  });
  addEventListener("beforeunload", (e) => { if (dirty() && state.source !== "sample") e.preventDefault(); });
  $("backdrop").style.backgroundImage = `url("assets/area/${encodeURI(cat.areas[6])}.webp")`;

  if (window.LOCAL) { state.local = window.LOCAL; slots().catch(() => fail("Your saves couldn’t be listed. You can still choose a file below.")); }
})();
