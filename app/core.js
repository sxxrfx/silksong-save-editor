// Save-file codec and model. No DOM, so Node tests can load it too.
(function (root) {
  "use strict";
  const KEY = "UKu52ePUBwetZ9wNX88o54dnfKRu0T1l";

  // ---- AES-256-ECB (WebCrypto has no ECB mode) ----
  const S = new Uint8Array(256), SI = new Uint8Array(256);
  const xt = (a) => ((a << 1) ^ (a & 0x80 ? 0x11b : 0)) & 0xff;
  const mul = (a, b) => { let r = 0; for (; b; b >>= 1, a = xt(a)) if (b & 1) r ^= a; return r; };
  for (let p = 1, q = 1, first = true; first || p !== 1; first = false) {
    p = p ^ xt(p);
    q ^= q << 1; q ^= q << 2; q ^= q << 4; q &= 0xff; if (q & 0x80) q ^= 0x09;
    const rot = (n) => ((q << n) | (q >> (8 - n))) & 0xff;
    S[p] = q ^ rot(1) ^ rot(2) ^ rot(3) ^ rot(4) ^ 0x63;
  }
  S[0] = 0x63;
  for (let i = 0; i < 256; i++) SI[S[i]] = i;
  const table = (n) => Uint8Array.from({ length: 256 }, (_, i) => mul(i, n));
  const M2 = table(2), M3 = table(3), M9 = table(9), MB = table(11), MD = table(13), ME = table(14);

  const RK = (() => {
    const w = new Uint8Array(240);
    for (let i = 0; i < 32; i++) w[i] = KEY.charCodeAt(i);
    for (let i = 32, rc = 1; i < 240; i += 4) {
      let t = [w[i - 4], w[i - 3], w[i - 2], w[i - 1]];
      if (i % 32 === 0) { t = [S[t[1]] ^ rc, S[t[2]], S[t[3]], S[t[0]]]; rc = xt(rc); }
      else if (i % 32 === 16) t = t.map((x) => S[x]);
      for (let j = 0; j < 4; j++) w[i + j] = w[i - 32 + j] ^ t[j];
    }
    return w;
  })();

  function encryptBlocks(d) {
    const t = new Uint8Array(16);
    for (let o = 0; o < d.length; o += 16) {
      for (let i = 0; i < 16; i++) d[o + i] ^= RK[i];
      for (let r = 1; r <= 14; r++) {
        for (let i = 0; i < 16; i++) t[i] = S[d[o + ((i + 4 * (i & 3)) & 15)]];
        for (let c = 0; c < 16; c += 4) {
          const a = t[c], b = t[c + 1], e = t[c + 2], f = t[c + 3];
          if (r < 14) {
            d[o + c] = M2[a] ^ M3[b] ^ e ^ f; d[o + c + 1] = a ^ M2[b] ^ M3[e] ^ f;
            d[o + c + 2] = a ^ b ^ M2[e] ^ M3[f]; d[o + c + 3] = M3[a] ^ b ^ e ^ M2[f];
          } else { d[o + c] = a; d[o + c + 1] = b; d[o + c + 2] = e; d[o + c + 3] = f; }
        }
        for (let i = 0; i < 16; i++) d[o + i] ^= RK[r * 16 + i];
      }
    }
    return d;
  }

  function decryptBlocks(d) {
    const t = new Uint8Array(16);
    for (let o = 0; o < d.length; o += 16) {
      for (let i = 0; i < 16; i++) d[o + i] ^= RK[224 + i];
      for (let r = 13; r >= 0; r--) {
        for (let i = 0; i < 16; i++) t[(i + 4 * (i & 3)) & 15] = SI[d[o + i]];
        for (let i = 0; i < 16; i++) t[i] ^= RK[r * 16 + i];
        for (let c = 0; c < 16; c += 4) {
          const a = t[c], b = t[c + 1], e = t[c + 2], f = t[c + 3];
          if (r > 0) {
            d[o + c] = ME[a] ^ MB[b] ^ MD[e] ^ M9[f]; d[o + c + 1] = M9[a] ^ ME[b] ^ MB[e] ^ MD[f];
            d[o + c + 2] = MD[a] ^ M9[b] ^ ME[e] ^ MB[f]; d[o + c + 3] = MB[a] ^ MD[b] ^ M9[e] ^ ME[f];
          } else { d[o + c] = a; d[o + c + 1] = b; d[o + c + 2] = e; d[o + c + 3] = f; }
        }
      }
    }
    return d;
  }

  const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  const UNB64 = new Int16Array(256).fill(-1);
  for (let i = 0; i < 64; i++) UNB64[B64.charCodeAt(i)] = i;

  function fromB64(src) {
    let n = src.length;
    while (n && src[n - 1] === 61) n--;
    const out = new Uint8Array((n * 3) >> 2);
    for (let i = 0, o = 0, acc = 0, bits = 0; i < n; i++) {
      const v = UNB64[src[i]];
      if (v < 0) throw new Error("This file isn't a Silksong save: its contents can't be decoded.");
      acc = ((acc << 6) | v) & 0xffffff; bits += 6;
      if (bits >= 8) { bits -= 8; out[o++] = (acc >> bits) & 0xff; }
    }
    return out;
  }

  function toB64(src) {
    const out = new Uint8Array(Math.ceil(src.length / 3) * 4);
    for (let i = 0, o = 0; i < src.length; i += 3) {
      const a = src[i], b = src[i + 1], c = src[i + 2];
      out[o++] = B64.charCodeAt(a >> 2);
      out[o++] = B64.charCodeAt(((a & 3) << 4) | ((b || 0) >> 4));
      out[o++] = b === undefined ? 61 : B64.charCodeAt(((b & 15) << 2) | ((c || 0) >> 6));
      out[o++] = c === undefined ? 61 : B64.charCodeAt(c & 63);
    }
    return out;
  }

  // ---- .dat container: a .NET BinaryFormatter record holding one Base64 string ----
  const HEAD = [0, 1, 0, 0, 0, 255, 255, 255, 255, 1, 0, 0, 0, 0, 0, 0, 0, 6, 1, 0, 0, 0];

  function decode(bytes) {
    let json;
    const first = bytes.find((b) => b > 32);
    if (first === 123) json = new TextDecoder().decode(bytes); // plain JSON (Switch saves)
    else {
      if (!HEAD.every((b, i) => bytes[i] === b)) throw new Error("This file isn't a Silksong save. Choose a file named user1.dat to user4.dat.");
      let at = HEAD.length, len = 0, shift = 0, b;
      do { b = bytes[at++]; len |= (b & 127) << shift; shift += 7; } while (b & 128);
      if (at + len > bytes.length) throw new Error("This save is cut short, so it can't be opened.");
      const raw = fromB64(bytes.subarray(at, at + len));
      if (!raw.length || raw.length % 16) throw new Error("This save is damaged: its encrypted data has the wrong length.");
      decryptBlocks(raw);
      const pad = raw[raw.length - 1];
      json = new TextDecoder().decode(raw.subarray(0, raw.length - (pad <= 16 ? pad : 0)));
    }
    let save;
    try { save = JSON.parse(json); } catch { throw new Error("This save is damaged: its contents aren't readable."); }
    if (!save.playerData) throw new Error("This file has no player data, so it isn't a save slot.");
    if (!("silkMax" in save.playerData)) throw new Error("This is a save from the first Hollow Knight. This editor only opens Silksong saves.");
    return save;
  }

  function encode(save) {
    const text = new TextEncoder().encode(JSON.stringify(save));
    const pad = 16 - (text.length % 16);
    const raw = new Uint8Array(text.length + pad).fill(pad);
    raw.set(text);
    const body = toB64(encryptBlocks(raw));
    const len = [];
    for (let n = body.length; ; n >>>= 7) { if (n > 127) len.push((n & 127) | 128); else { len.push(n); break; } }
    const out = new Uint8Array(HEAD.length + len.length + body.length + 1);
    out.set(HEAD); out.set(len, HEAD.length); out.set(body, HEAD.length + len.length);
    out[out.length - 1] = 11;
    return out;
  }

  // ---- Named lists ("savedData": [{Name, Data}]) ----
  const BLANK = {
    Tools: () => ({ IsUnlocked: false, IsHidden: false, HasBeenSeen: false, HasBeenSelected: false, AmountLeft: 0 }),
    ToolLiquids: () => ({ RefillsLeft: 0, SeenEmptyState: false, UsedExtra: false }),
    ExtraToolEquips: () => ({ EquippedTool: "", IsUnlocked: false }),
    ToolEquips: () => ({ IsUnlocked: false, Slots: [], DisplayNewIndicator: false }),
    Collectables: () => ({ Amount: 0, IsSeenMask: 0, AmountWhileHidden: 0 }),
    Relics: () => ({ IsCollected: false, IsDeposited: false, HasSeenInRelicBoard: false }),
    MementosDeposited: () => ({ IsDeposited: false, HasSeenInRelicBoard: false }),
    MateriumCollected: () => ({ IsCollected: false, HasSeenInRelicBoard: false }),
    QuestCompletionData: () => ({ HasBeenSeen: false, IsAccepted: false, CompletedCount: 0, IsCompleted: false, WasEverCompleted: false }),
  };
  function peek(pd, list, name) {
    const row = pd[list] && pd[list].savedData.find((r) => r.Name === name);
    return row ? row.Data : null;
  }
  function touch(pd, list, name) {
    pd[list] = pd[list] || { savedData: [] };
    let row = pd[list].savedData.find((r) => r.Name === name);
    if (!row) pd[list].savedData.push((row = { Name: name, Data: BLANK[list]() }));
    return row.Data;
  }

  const kills = (pd, id) => ((pd.EnemyJournalKillData.list.find((r) => r.Name === id) || {}).Record || {}).Kills || 0;
  function setKills(pd, id, n) {
    const list = pd.EnemyJournalKillData.list, row = list.find((r) => r.Name === id);
    if (row) Object.assign(row.Record, { Kills: n, HasBeenSeen: n > 0 && row.Record.HasBeenSeen });
    else if (n > 0) list.push({ Name: id, Record: { Kills: n, HasBeenSeen: false } });
  }

  // ---- Rules copied from the game ----
  const toolOwned = (pd, t) => !!(peek(pd, "Tools", t.id) || {}).IsUnlocked || (t.flags.length > 0 && t.flags.every((f) => pd[f]));
  const storage = (pd, t) => t.storage + Math.floor(t.storage * 0.25 * (pd.ToolPouchUpgrades || 0));
  const shardCap = (pd) => 400 + 100 * (pd.ToolPouchUpgrades || 0);

  function setTool(pd, t, on) {
    const d = touch(pd, "Tools", t.id);
    d.IsUnlocked = on;
    if (on) { d.IsHidden = false; d.HasBeenSeen = true; d.AmountLeft = Math.max(d.AmountLeft, storage(pd, t)); }
    for (const f of t.flags) pd[f] = on;
    if (on && t.type === 3) pd.hasSilkSpecial = true;
    if (!on) {
      const slots = [...((pd.ToolEquips || {}).savedData || []).flatMap((r) => r.Data.Slots || []), ...((pd.ExtraToolEquips || {}).savedData || []).map((r) => r.Data)];
      for (const s of slots) if (s.EquippedTool === t.id) s.EquippedTool = "";
    }
  }

  function setCrest(pd, crests, c, on) {
    if (on) {
      const prev = c.prev && crests.find((x) => x.id === c.prev);
      if (prev && !(peek(pd, "ToolEquips", prev.id) || {}).IsUnlocked) setCrest(pd, crests, prev, true);
      const d = touch(pd, "ToolEquips", c.id);
      if (d.IsUnlocked) return;
      d.IsUnlocked = true;
      if (!d.Slots || !d.Slots.length) {
        d.Slots = prev ? structuredClone(peek(pd, "ToolEquips", prev.id).Slots) : c.slots.map(() => ({ EquippedTool: "", IsUnlocked: false }));
      }
      d.DisplayNewIndicator = true;
      if (prev && pd.CurrentCrestID === prev.id) pd.CurrentCrestID = c.id;
    } else {
      for (const next of crests.filter((x) => x.prev === c.id)) if ((peek(pd, "ToolEquips", next.id) || {}).IsUnlocked) setCrest(pd, crests, next, false);
      touch(pd, "ToolEquips", c.id).IsUnlocked = false;
      if (pd.CurrentCrestID === c.id) pd.CurrentCrestID = c.prev || "Hunter";
      if (pd.PreviousCrestID === c.id) pd.PreviousCrestID = "";
    }
  }

  // PlayerData.CountGameCompletion, line for line.
  function completion(pd, cat) {
    const tools = new Set(cat.tools.filter((t) => t.counted && toolOwned(pd, t) && !(peek(pd, "Tools", t.id) || {}).IsHidden).map((t) => t.key));
    const crests = cat.crests.filter((c) => !c.hidden && !c.prev && (peek(pd, "ToolEquips", c.id) || {}).IsUnlocked).length;
    const flags = ["upgradedSeafarerCrest", "hasNeedolin", "hasDash", "hasWalljump", "hasHarpoonDash", "hasSuperJump", "hasChargeSlash", "HasBoundCrestUpgrader"];
    return tools.size + crests - 1 + pd.nailUpgrades + pd.ToolKitUpgrades + pd.ToolPouchUpgrades + pd.silkRegenMax
      + pd.maxHealthBase - 5 + pd.silkMax - 9 + flags.filter((f) => pd[f]).length + ((peek(pd, "Collectables", "White Flower") || {}).Amount > 0 ? 1 : 0);
  }

  // ---- What changed between two saves, as flat rows ----
  function diff(a, b) {
    const out = [], A = a.playerData, B = b.playerData, same = (x, y) => JSON.stringify(x) === JSON.stringify(y);
    for (const k of new Set([...Object.keys(A), ...Object.keys(B)])) {
      if (same(A[k], B[k])) continue;
      const list = BLANK[k] ? "savedData" : k === "EnemyJournalKillData" ? "list" : null;
      if (!list) { out.push({ field: k, from: A[k], to: B[k] }); continue; }
      const val = (row) => row && (row.Data || row.Record), rows = (o) => new Map((((o || {})[list]) || []).map((r) => [r.Name, r]));
      const X = rows(A[k]), Y = rows(B[k]);
      for (const n of new Set([...X.keys(), ...Y.keys()])) if (!same(X.get(n), Y.get(n))) out.push({ field: k, name: n, from: val(X.get(n)), to: val(Y.get(n)) });
    }
    return out;
  }
  function revert(orig, save, d) {
    const A = orig.playerData, B = save.playerData;
    if (d.name === undefined) { if (d.field in A) B[d.field] = structuredClone(A[d.field]); else delete B[d.field]; return; }
    const list = d.field === "EnemyJournalKillData" ? "list" : "savedData", rows = B[d.field][list];
    const was = ((A[d.field] || {})[list] || []).find((r) => r.Name === d.name), at = rows.findIndex((r) => r.Name === d.name);
    if (was && at >= 0) rows[at] = structuredClone(was); else if (was) rows.push(structuredClone(was)); else if (at >= 0) rows.splice(at, 1);
  }

  const core = { decode, encode, peek, touch, kills, setKills, toolOwned, setTool, setCrest, storage, shardCap, completion, diff, revert };
  if (typeof module !== "undefined") module.exports = core; else root.Core = core;
})(typeof self !== "undefined" ? self : this);
