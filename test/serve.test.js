// Runs the real server against a throwaway save folder.
const test = require("node:test"), assert = require("node:assert"), fs = require("node:fs"), os = require("node:os"), path = require("node:path"), http = require("node:http");
const { spawn } = require("node:child_process");
const PORT = 8749, base = "http://127.0.0.1:" + PORT;

test("the local server lists, reads, backs up and writes saves, and refuses strangers", async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "silksong-")), here = path.join(__dirname, ".."), file = path.join(dir, "saves/default/user2.dat");
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, "{old"); fs.writeFileSync(path.join(dir, "saves/default/user2_1.0.dat"), "{backup"); fs.writeFileSync(path.join(dir, "secret.dat"), "no");
  fs.cpSync(path.join(here, "serve.py"), path.join(dir, "serve.py"));
  fs.mkdirSync(path.join(dir, "app")); fs.copyFileSync(path.join(here, "app/index.html"), path.join(dir, "app/index.html"));
  const server = spawn("python3", [path.join(dir, "serve.py"), "--port", PORT, "--saves", path.join(dir, "saves"), "--no-open"]);
  t.after(() => { server.kill(); fs.rmSync(dir, { recursive: true }); });
  await new Promise((ok, no) => { server.stdout.once("data", ok); server.once("exit", () => no(new Error("server stopped"))); });

  const token = (await (await fetch(base)).text()).match(/LOCAL="([^"]+)"/)[1], auth = { "X-Token": token };
  const list = await (await fetch(base + "/api/saves", { headers: auth })).json();
  assert.deepStrictEqual(list.map((s) => [s.id, s.slot]), [["default/user2.dat", 2]]);
  const url = base + "/api/save?id=default/user2.dat", got = await fetch(url, { headers: auth }), version = got.headers.get("X-Version");
  assert.strictEqual(await got.text(), "{old");

  assert.strictEqual((await fetch(base + "/api/saves")).status, 403);
  assert.strictEqual((await fetch(base + "/api/save?id=../secret.dat", { headers: auth })).status, 404);
  const rebound = await new Promise((ok) => http.get({ port: PORT, host: "127.0.0.1", path: "/", headers: { Host: "evil.example" } }, (r) => ok(r.statusCode)));
  assert.strictEqual(rebound, 403);
  assert.strictEqual((await fetch(url, { method: "PUT", body: "{new", headers: { ...auth, "X-Version": "1" } })).status, 409);
  assert.strictEqual((await fetch(url, { method: "PUT", body: "junk", headers: { ...auth, "X-Version": version } })).status, 400);
  assert.strictEqual(fs.readFileSync(file, "utf8"), "{old");

  const put = await fetch(url, { method: "PUT", body: "{new", headers: { ...auth, "X-Version": version } });
  assert.strictEqual(put.status, 200);
  assert.strictEqual(fs.readFileSync(file, "utf8"), "{new");
  const backups = fs.readdirSync(path.join(dir, "backups"));
  assert.strictEqual(backups.length, 1);
  assert.strictEqual(fs.readFileSync(path.join(dir, "backups", backups[0]), "utf8"), "{old");
  assert.deepStrictEqual(fs.readdirSync(path.dirname(file)).sort(), ["user2.dat", "user2_1.0.dat"]);
});
