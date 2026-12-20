#!/usr/bin/env python3
"""Edit your Silksong saves in place: run this, and the editor opens in your browser.

Needs Python 3.8 or newer and nothing else. Only this computer can reach it.
Every save is copied to the backups folder before it is overwritten.

Usage: serve.py [--port 8730] [--saves FOLDER] [--no-open]
"""
import argparse, hmac, json, os, re, secrets, shutil, subprocess, sys, tempfile, time, webbrowser
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

HERE = Path(__file__).resolve().parent
BACKUPS = HERE / "backups"
TOKEN = secrets.token_urlsafe(24)
LIMIT = 32 * 1024 * 1024


def save_root():
    home = Path.home()
    if sys.platform == "darwin":
        return home / "Library/Application Support/unity.Team-Cherry.Silksong"
    if os.name == "nt":
        return home / "AppData/LocalLow/Team Cherry/Hollow Knight Silksong"
    return Path(os.environ.get("XDG_CONFIG_HOME", home / ".config")) / "unity3d/Team Cherry/Hollow Knight Silksong"


def list_saves():
    """Map each save's id, such as default/user1.dat, to its path."""
    found = {}
    for path in sorted(ROOT.glob("*/user*.dat")) + sorted(ROOT.glob("user*.dat")):
        if re.fullmatch(r"user[1-4]\.dat", path.name) and path.is_file():
            found[path.relative_to(ROOT).as_posix()] = path
    return found


def game_running():
    try:
        if os.name == "nt":
            out = subprocess.run(["tasklist"], capture_output=True, text=True, timeout=5).stdout
        else:
            out = subprocess.run(["ps", "-Ao", "comm"], capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return False
    return any(os.path.basename(line.strip()).startswith("Hollow Knight Silksong") for line in out.splitlines())


def version(path):
    return str(path.stat().st_mtime_ns)


def write_save(path, data):
    """Back up the save, then swap the new one in so a crash can't leave half a file."""
    BACKUPS.mkdir(exist_ok=True)
    stamp = time.strftime("%Y-%m-%d %H.%M.%S")
    backup = BACKUPS / f"{stamp} {path.parent.name} {path.name}"
    copy = 2
    while backup.exists():
        backup = BACKUPS / f"{stamp} ({copy}) {path.parent.name} {path.name}"
        copy += 1
    shutil.copy2(path, backup)
    fd, temp = tempfile.mkstemp(dir=path.parent, prefix=".editor-", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        shutil.copymode(path, temp)
        os.replace(temp, path)
    except BaseException:
        if os.path.exists(temp):
            os.unlink(temp)
        raise


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(HERE / "app"), **kwargs)

    def log_message(self, *args):
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "frame-ancestors 'none'")
        super().end_headers()

    def reply(self, status, body, kind="application/json", **headers):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        for name, value in headers.items():
            self.send_header(name.replace("_", "-"), value)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def allowed(self):
        # The Host check stops a website that points its own name at this computer.
        # The token stops any other page from reading or writing saves.
        if self.headers.get("Host") not in HOSTS:
            self.reply(403, {"error": "Open the editor at its own address."})
        elif self.path.startswith("/api/") and not hmac.compare_digest(self.headers.get("X-Token", "").encode(), TOKEN.encode()):
            self.reply(403, {"error": "This page is out of date. Reload it."})
        else:
            return True
        return False

    def target(self):
        path = list_saves().get(parse_qs(urlsplit(self.path).query).get("id", [""])[0])
        if not path:
            self.reply(404, {"error": "That save is no longer there."})
        return path

    def do_GET(self):
        if not self.allowed():
            return
        route = urlsplit(self.path).path
        if route == "/api/saves":
            self.reply(200, [{"id": k, "slot": int(p.stem[4:]), "folder": str(p.parent).replace(str(Path.home()), "~", 1)} for k, p in list_saves().items()])
        elif route == "/api/save":
            path = self.target()
            if path:
                stamp = version(path)
                self.reply(200, path.read_bytes(), "application/octet-stream", X_Version=stamp)
        elif route in ("/", "/index.html"):
            page = (HERE / "app/index.html").read_text("utf-8")
            page = page.replace('<script src="catalogue.js">', f'<script>window.LOCAL="{TOKEN}"</script>\n<script src="catalogue.js">')
            self.reply(200, page.encode(), "text/html; charset=utf-8")
        else:
            super().do_GET()

    def do_HEAD(self):
        if self.allowed():
            super().do_HEAD()

    def do_PUT(self):
        if not self.allowed():
            return
        size = int(self.headers.get("Content-Length") or 0)
        if not 0 < size <= LIMIT:
            self.close_connection = True
            return self.reply(413, {"error": "That save is too large."})
        data = self.rfile.read(size)
        path = self.target()
        if not path:
            return
        if self.headers.get("X-Version") != version(path):
            return self.reply(409, {"error": "This save changed on disk since you opened it, probably because the game saved. Nothing was overwritten."})
        if len(data) != size or data[:1] not in (b"\0", b"{"):
            return self.reply(400, {"error": "That isn't a save file, so nothing was written."})
        try:
            write_save(path, data)
        except OSError as e:
            return self.reply(500, {"error": f"The save couldn't be written: {e.strerror}."})
        self.reply(200, {"version": version(path), "running": game_running()})


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("--port", type=int, default=8730)
    args.add_argument("--saves", type=Path, default=save_root(), help="folder that holds default/ or your Steam ID folder")
    args.add_argument("--no-open", action="store_true", help="don't open the browser")
    args = args.parse_args()
    ROOT = args.saves.expanduser().resolve()
    try:
        server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    except OSError:
        sys.exit(f"Port {args.port} is in use. The editor may already be running at http://localhost:{args.port}. If not, try --port {args.port + 1}.")
    HOSTS = {f"{name}:{args.port}" for name in ("localhost", "127.0.0.1")}
    url = f"http://localhost:{args.port}"
    print(f"Silksong save editor: {url}\nSaves: {ROOT}\nPress Ctrl C to stop.", flush=True)
    if not args.no_open:
        webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
