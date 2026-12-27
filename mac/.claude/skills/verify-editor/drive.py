#!/usr/bin/env python3
"""Drives hidden copies of the Silksong save editor on made-up saves.

  drive.py doctor             is this build worth driving?
  drive.py list               every feature, one line each
  drive.py run [FEATURE…]     drives them, all when none is named
  drive.py try                one copy that stays until Return, to look around by hand

  --app PATH    another build     --out FOLDER    another place for the evidence

Evidence goes to build/verified/<feature>/ and stays until the next run. Everything else is gone at the end.
Nothing comes to the screen, and the clipboard, Finder and the user's saves are left alone.
Three copies work at the same time. They get their commands over the socket, as from `silksong press` and the like in Terminal.
"""
import base64, ctypes, json, os, shutil, signal, socket, subprocess, sys, tempfile, threading, time, traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
MADE = REPO / 'build/made'
KEY = b'UKu52ePUBwetZ9wNX88o54dnfKRu0T1l'
HEAD = bytes([0, 1, 0, 0, 0, 255, 255, 255, 255, 1, 0, 0, 0, 0, 0, 0, 0, 6, 1, 0, 0, 0])


SYSTEM, PACKER = ctypes.CDLL('/usr/lib/libSystem.B.dylib'), ctypes.CDLL('/usr/lib/libcompression.dylib')
PACKER.compression_decode_buffer.restype = ctypes.c_size_t


def aes(way, text):
    """`way` is 0 to encrypt and 1 to decrypt. `doctor` compares it with OpenSSL."""
    out, count = ctypes.create_string_buffer(len(text) + 16), ctypes.c_size_t()
    wrong = SYSTEM.CCCrypt(way, 0, 3, KEY, ctypes.c_size_t(32), None, text, ctypes.c_size_t(len(text)), out, ctypes.c_size_t(len(out)), ctypes.byref(count))
    assert not wrong, f'AES says {wrong}'
    return out.raw[:count.value]


def unpack(packed, size):
    out = ctypes.create_string_buffer(size + 1)
    count = PACKER.compression_decode_buffer(out, ctypes.c_size_t(size + 1), packed, ctypes.c_size_t(len(packed)), None, 0x801)
    assert count == size, 'a version is damaged'
    return out.raw[:size]


def read_save(path):
    """It shares no code with the editor, so it can't be wrong in the same way."""
    file = Path(path).read_bytes()
    if file[:1] == b'{':
        return json.loads(file)
    assert file.startswith(HEAD) and file[-1] == 11, 'not a save'
    at = len(HEAD)
    while file[at] > 127:
        at += 1
    return json.loads(aes(1, base64.b64decode(file[at + 1:-1], validate=True)))


def write_save(path, save):
    """Saves the way the game does: a new file, renamed over the old one."""
    body = base64.b64encode(aes(0, json.dumps(save, separators=(',', ':'), ensure_ascii=False).encode()))
    length, size = len(body), b''
    while length > 127:
        size, length = size + bytes([length & 127 | 128]), length >> 7
    new = Path(str(path) + '.game')
    new.write_bytes(HEAD + size + bytes([length]) + body + b'\x0b')
    new.replace(path)


def differences(old, new, at=''):
    if type(old) is type(new) and isinstance(old, (dict, list)):
        keys = old.keys() | new.keys() if isinstance(old, dict) else range(max(len(old), len(new)))
        found = {}
        for key in keys:
            sides = [side.get(key) if isinstance(side, dict) else side[key] if key < len(side) else None for side in (old, new)]
            found |= differences(*sides, f'{at}.{key}' if at else str(key))
        return found
    return {} if old == new and type(old) is type(new) else {at: (old, new)}


class Feature:

    def __init__(self, bench, name):
        self.bench, self.name, self.out = bench, name, bench.out / name
        shutil.rmtree(self.out, ignore_errors=True)
        self.out.mkdir(parents=True)
        self.lines, self.failed, self.checks, self.copies = [], [], 0, []

    def log(self, line):
        self.lines.append(line)

    def check(self, what, good, got=None):
        self.checks += 1
        shown = '' if got is None else '  →  ' + (got if isinstance(got, str) else json.dumps(got, ensure_ascii=False, default=str))[:500]
        self.log(('ok    ' if good else 'FAIL  ') + what + shown)
        if not good:
            self.failed.append(what)
        return good


def over(path, words):
    """What the window answers to a command."""
    with socket.socket(socket.AF_UNIX) as one:
        one.settimeout(20)
        one.connect(str(path))
        one.sendall('\0'.join(words).encode())
        one.shutdown(socket.SHUT_WR)
        answer = b''.join(iter(lambda: one.recv(1 << 18), b''))
    return answer[1:].decode().rstrip('\n'), answer[:1] == b'\1'


class Copy:
    """In a home folder of its own, so that the app uses the places it would use for a user."""

    def __init__(self, feature, slots=(1, 2, 3), settings='', start=True, short=False, hurry=False):
        """macOS allows a socket 104 bytes, and cua-driver uses the whole path, so `short` keeps the folder's path short."""
        self.f, self.bench = feature, feature.bench
        self.home = Path(tempfile.mkdtemp(prefix='h', dir=self.bench.box))
        support = self.home / 'Library/Application Support'
        self.saves, self.data = support / 'unity.Team-Cherry.Silksong/12345678', support / 'Silksong Save Editor'
        self.saves.mkdir(parents=True)
        self.words = [self.bench.program]
        if short:
            self.data = self.home / 'd'
            self.words += ['--data', self.data]
        for file in self.bench.saves.iterdir():
            if int(file.name[4]) in slots:
                shutil.copy2(file, self.saves)
        # A socket's path can't be longer than 104 bytes, so there is a short way to its folder.
        self.short = self.bench.box / f's{self.home.name[1:]}'
        self.short.symlink_to(self.data)
        if settings:
            self.data.mkdir()
            (self.data / 'settings').write_text(settings + '\n')
        self.env = {**os.environ, 'HOME': str(self.home), 'CFFIXED_USER_HOME': str(self.home), 'STANDIN': str(self.home), 'DYLD_INSERT_LIBRARIES': str(MADE / 'othergames.dylib'), 'STANDIN_BOARD': 'silksong-' + self.home.name}
        if hurry:
            self.env['HURRY'] = 'yes'
        self.process, self.started = None, []
        feature.copies.append(self)
        if start:
            self.start()

    def start(self, *words):
        self.process = subprocess.Popen([*self.words, '--hidden', *words], env={**self.env, 'DYLD_INSERT_LIBRARIES': f"{MADE / 'standin.dylib'}:{MADE / 'othergames.dylib'}"}, stdin=subprocess.DEVNULL,
                                        stdout=subprocess.DEVNULL, stderr=(self.home / 'errors').open('a'))
        self.started.append(self.process)
        assert self.until(lambda: self.quiet('state')[1], 20), 'the app didn’t answer'

    def quiet(self, *words):
        words = [*map(str, words)]
        if words[0] in ('state', 'press', 'click', 'type', 'key', 'hover', 'screenshot', 'cua', 'quit'):
            try:
                return over(self.short / 'socket', words)
            except (FileNotFoundError, ConnectionRefusedError):
                return 'The window isn’t open. silksong opens it.', False
        return self.terminal(*words)

    def terminal(self, *words):
        said = subprocess.run([*self.words, *words], env=self.env, capture_output=True, text=True, timeout=20, stdin=subprocess.DEVNULL, cwd=self.home)
        return (said.stdout + said.stderr).rstrip('\n'), said.returncode == 0

    def __call__(self, *words):
        text, good = self.quiet(*words)
        shown = ' '.join(json.dumps(str(w), ensure_ascii=False) if ' ' in str(w) or not str(w) else str(w) for w in words).replace(str(self.home), '~')
        self.f.log(f'$ silksong {shown}' + ('' if good else f'\n      {text}'))
        return text

    def until(self, test, seconds=8):
        end = time.time() + seconds
        while time.time() < end:
            if got := test():
                return got
            time.sleep(.015)
        return None

    def state(self):
        return json.loads(self.quiet('state', 'all', '--json')[0])

    def value(self, name):
        return next(t['value'] for t in self.state()['things'] if t['name'] == name)

    def controls(self):
        return [c['name'] for c in self.state()['controls']]

    def message(self):
        return self.state()['message'] or ''

    def picture(self, name):
        said = self(*('screenshot', self.f.out / f'{name}.png'))
        self.f.check(f'picture: {name}.png', (self.f.out / f'{name}.png').exists(), None if (self.f.out / f'{name}.png').exists() else said)

    def at(self, name):
        s = self.state()
        buttons = [c for c in s['controls'] if c['kind'] == 'button']
        found = [c['at'] for c in buttons if c['name'] == name] or [t['at'] for t in s.get('things', []) if name in (t['name'], t['key'])] or [c['at'] for c in buttons if c['name'].startswith(name)]
        assert found, f'nothing on the screen is called “{name}”: {[c["name"] for c in buttons]}'
        return found[0]

    def click(self, name, to=None):
        places = [*self.at(name), *(self.at(to) if to else [])]
        self.f.log(f'      “{name}”' + (f' to “{to}”' if to else '') + ' is here:')
        return self('click', *places)

    def keys(self, *keys):
        for key in keys:
            self('key', key)

    def slot(self, number):
        return self.saves / f'user{number}.dat'

    def kept(self, number):
        for file in sorted(self.data.glob(f'Versions/*/slot {number}/*.save')):
            head, _, packed = file.read_bytes().partition(b'\n')
            data = unpack(packed, int(head.split(b' ')[1]))
            yield json.loads(data) if head.startswith(b'dat') else data

    def player(self, number):
        return read_save(self.slot(number))['playerData']

    def game_saves(self, number, **values):
        save = read_save(self.slot(number))
        save['playerData'] |= values
        write_save(self.slot(number), save)
        self.f.log(f'      the game saves slot {number}: {values}')

    def plays(self):
        self.f.log('      Silksong starts')
        # Each copy sees only the game in its own home. It has to be a file of its own: for a linked one macOS may tell the path of another copy's.
        game = self.home / 'Hollow Knight Silksong'
        if not game.exists():
            shutil.copy2(MADE / 'game', game)
        self.game = subprocess.Popen([game])

    def stops_playing(self):
        self.f.log('      Silksong quits')
        self.game.terminate()
        self.game.wait()

    def asked(self):
        return (self.home / 'asked').read_text().replace(str(self.home), '~').split('\n')[:-1]

    def chooses(self, path):
        (self.home / 'choose').write_text(str(path))

    def drops(self, path):
        (self.home / 'drop').write_text(str(path))
        self.f.log(f'      {Path(path).name} is dropped on the window')
        os.kill(self.process.pid, signal.SIGUSR1)

    def voiceover(self):
        file = self.home / 'voiceover'
        file.unlink(missing_ok=True)
        os.kill(self.process.pid, signal.SIGUSR2)
        assert self.until(file.exists), 'no answer about VoiceOver'
        return json.loads(file.read_text())

    def ended(self, seconds=8):
        return self.until(lambda: self.process.poll() is not None, seconds)

    def end(self):
        for process in (*self.started, getattr(self, 'game', None)):
            if process and process.poll() is None:
                process.terminate()
                process.wait()


class Bench:

    def __init__(self, app, out):
        self.app, self.program, self.out = app, app / 'Contents/MacOS/silksong', out
        self.box = Path(tempfile.mkdtemp(prefix='ssv')).resolve()
        # Made-up saves, with dates as if they had been made just now.
        self.saves = self.box / 'saves'
        shutil.copytree(MADE / 'saves', self.saves)
        later = time.time() - 2 * 3600 - (self.saves / 'user1.dat').stat().st_mtime
        for file in self.saves.iterdir():
            os.utime(file, (file.stat().st_mtime + later,) * 2)

    def close(self):
        shutil.rmtree(self.box, ignore_errors=True)


def git(*words):
    return subprocess.run(['git', *words], cwd=REPO, capture_output=True, text=True).stdout.strip()


def doctor(app):
    program, wrong = app / 'Contents/MacOS/silksong', []
    if not program.exists():
        return [f'{app} isn’t there. Build it with scripts/build.sh']
    built = subprocess.run([REPO / 'scripts/build.sh', 'features'], capture_output=True, text=True)
    if built.returncode:
        return ['What the features need can’t be built: ' + built.stdout + built.stderr]
    if subprocess.run(['codesign', '--verify', '--strict', app], capture_output=True).returncode:
        wrong.append('The signature is broken')
    if subprocess.run(['openssl', 'enc', '-aes-256-ecb', '-K', KEY.hex()], input=HEAD * 9, capture_output=True).stdout != aes(0, HEAD * 9):
        wrong.append('This script encrypts in another way than OpenSSL')
    with tempfile.TemporaryDirectory() as home:
        said = subprocess.run([program, 'list'], env={**os.environ, 'HOME': home}, capture_output=True, text=True)
        if said.stderr.strip() != 'There are no Silksong saves on this Mac.':
            wrong.append('It doesn’t stay in the home folder it is given, so don’t drive it: ' + said.stdout + said.stderr)
    return wrong


def main():
    words, options = [], {}
    rest = sys.argv[1:]
    while rest:
        word = rest.pop(0)
        if word in ('--app', '--out'):
            options[word] = Path(rest.pop(0)).resolve()
        else:
            words.append(word)
    app = options.get('--app', REPO / 'build/Silksong Save Editor.app')
    commit = git('rev-parse', '--short', 'HEAD') + ('+changes' if git('status', '--porcelain', 'Sources', 'Resources', 'scripts') else '')
    from features import all as features
    if not words or words[0] not in ('doctor', 'list', 'run', 'try'):
        return print(__doc__)
    if words[0] == 'list':
        return print('\n'.join(f'{name:24}{work.__doc__}' for name, work in features.items()))
    wrong = doctor(app)
    if words[0] == 'doctor' or wrong:
        print('\n'.join(wrong) or f'Ready: {app}, {commit}')
        sys.exit(bool(wrong))
    chosen = [name for name in features if not words[1:] or any(name == word or name.startswith(word + '-') for word in words[1:])]
    unknown = [word for word in words[1:] if not any(name == word or name.startswith(word + '-') for name in features)]
    if unknown:
        sys.exit(f'No feature is called {", ".join(unknown)}. drive.py list shows them.')
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    bench = Bench(app, options.get('--out', REPO / 'build/verified'))
    result, waiting, lock = {}, list(chosen), threading.Lock()

    def lane():
        while True:
            with lock:
                if not waiting:
                    return
                name = waiting.pop(0)
            f, start = Feature(bench, name), time.time()
            try:
                features[name](f)
            except Exception:
                f.check('it ran to the end', False, traceback.format_exc()[-480:])
            for copy in f.copies:
                copy.end()
            (f.out / 'steps.txt').write_text(f'{name}: {features[name].__doc__}\n{app}, {commit}, {time.strftime("%Y-%m-%d %H:%M")}\n\n' + '\n'.join(f.lines) + '\n')
            with lock:
                result[name] = {'passed': not f.failed, 'checks': f.checks, 'failed': f.failed}
                print(f'{"FAIL" if f.failed else "ok"}  {name:24}{f.checks} checks, {time.time() - start:.1f} s', *(f'\n      {what}' for what in f.failed), flush=True)
    try:
        if words[0] == 'try':
            copy = Copy(Feature(bench, 'try'))
            print(f'export HOME="{copy.home}"\nalias silksong="{bench.program}"\n\nIt ends when you press Return here.')
            input()
            return copy.end()
        lanes = [threading.Thread(target=lane) for _ in range(3)]
        for one in lanes:
            one.start()
        for one in lanes:
            one.join()
        if not words[1:]:
            (bench.out / 'result.json').write_text(json.dumps({'commit': commit, 'features': result}, indent=2) + '\n')
        print(f'{sum(r["checks"] for r in result.values())} checks. Evidence: {bench.out}')
    finally:
        bench.close()
    sys.exit(len(result) < len(chosen) or any(r['failed'] for r in result.values()))


if __name__ == '__main__':
    main()
