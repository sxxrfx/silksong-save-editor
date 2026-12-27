import json, os, shutil, signal, socket, stat, subprocess, time
from drive import Copy, differences, read_save, write_save

all = {}


def feature(work):
    all[work.__name__.replace('_', '-')] = work
    return work


@feature
def open_a_slot(f):
    """Which save is it? Then the slots from the menu and the keyboard, and the same slot at the next start."""
    c = Copy(f)
    f.check('the first start asks which save it is', c.state()['place'] == 'choosing')
    f.check('it shows all four slots, and says that slot 4 is empty', [n.split(',')[1].strip() for n in c.controls() if n.startswith('Slot ')] == ['63% complete', '37% complete', '3% complete', 'Empty'], c.controls())
    c.picture('which-save')
    before = {n: c.slot(n).read_bytes() for n in (1, 2, 3)}
    c.click('Slot 2,')
    s = c.state()
    f.check('a press on slot 2 opens it', (s['place'], s['slot'], s['complete']) == ('open', 2, 37))
    f.check('looking at a save changes no file', {n: c.slot(n).read_bytes() for n in (1, 2, 3)} == before)
    f.check('what it shows is in the file', c.value('Rosaries') == c.player(2)['geo'], c.player(2)['geo'])
    c.click('Slot 2')
    f.check('the menu lists the slots', len([n for n in c.controls() if n.startswith('Slot ') and ',' in n]) == 4)
    c.picture('slots')
    c.click('Slot 1,')
    f.check('a press there opens slot 1', c.state()['slot'] == 1)
    c.picture('slot-1')
    c.keys('cmd+3')
    f.check('⌘3 opens slot 3', c.state()['slot'] == 3)
    second = subprocess.run([c.bench.program, '--hidden'], env=c.env, stdin=subprocess.DEVNULL, timeout=20)
    f.check('a second copy for the same saves ends by itself, and the first goes on', second.returncode == 0 and c.state()['slot'] == 3)
    c('quit')
    f.check('it quits', c.ended() is not None)
    c.start()
    f.check('the next start opens slot 3 again', c.state()['slot'] == 3 and c.state()['place'] == 'open')

    c.end()

    none = Copy(f, slots=())
    f.check('without saves it says so', none.state()['place'] == 'noSaves' and 'No Silksong saves on this Mac' in none.controls(), none.controls())
    none.picture('no-saves')
    shutil.copy2(c.slot(2), none.saves)
    none.click('Look again')
    f.check('“Look again” finds one that came later', (none.state()['place'], none.state()['slot']) == ('open', 2))


@feature
def change_things(f):
    """Give, take, set and count: tiles, the small editor, whole sections, groups and crests."""
    c = Copy(f, settings='slot 1')
    was = read_save(c.slot(1))
    c.click('Clawline')
    f.check('a press gives an ability', c.value('Clawline') == 1)
    f.check('the ring and the message say so', next(t['ring'] for t in c.state()['things'] if t['name'] == 'Clawline') == 'change' and 'Save 1 change' in c.controls())
    c.click('Clawline')
    f.check('a second press takes it again, and nothing is left to save', c.value('Clawline') == 0 and 'Saved' in c.controls())
    c.click('Rosaries')
    c('type', '12345')
    c.picture('number')
    c.keys('return')
    f.check('a number can be typed', c.value('Rosaries') == 12345)
    c.click('Masks')
    c.click('More')
    f.check('+ adds one', c.value('Masks') == 9)
    c.click('Less')
    c.click('Less')
    f.check('− takes one', c.value('Masks') == 7)
    c.click('10')
    f.check('the quick numbers set it', c.value('Masks') == 10)
    c.click('Act')
    c.picture('choices')
    c.click('Act III')
    f.check('a choice out of several', c.value('Act') == 2, c.value('Act'))
    c.click('Drifter’s Cloak', to='Faydown Cloak')
    f.check('dragging from a tile Hornet has takes all on the way', [c.value(n) for n in ('Drifter’s Cloak', 'Cling Grip', 'Needolin', 'Clawline', 'Faydown Cloak')] == [0] * 5)
    c.click('Drifter’s Cloak', to='Faydown Cloak')
    f.check('dragging back over them gives all', [c.value(n) for n in ('Drifter’s Cloak', 'Cling Grip', 'Needolin', 'Clawline', 'Faydown Cloak')] == [1] * 5)
    missing = next(n for n in c.controls() if n.endswith(' to Bosses'))
    c.click(missing)
    f.check('“Add” at a heading adds what is missing there', '38 of 38' in c.controls(), missing)
    c.click('Tools')
    c.picture('groups')
    group = next(n for n in c.controls() if n.startswith('Add') and not n.endswith(tuple('Hornet Tools Crests Items Wishes Journal Travel Bosses'.split())))
    name = group.split(' to ')[1]
    c.click(group)
    f.check('a group can be added', 'Take all ' + name in c.controls(), group)
    c.click('Take all ' + name)
    f.check('and taken', any(n.startswith('Add') and n.endswith(' to ' + name) for n in c.controls()))
    c.keys('esc')

    c.click('Reaper')
    c.picture('crest')
    if 'Give the crest' in c.controls():
        c.click('Give the crest')
    c.click('Wear it')
    f.check('a crest can be worn', 'Worn now' in ' '.join(c.controls()))
    slot = next(n for n in c.controls() if n.startswith('Attack slot') and 'empty' in n)
    c.click(slot)
    c.picture('pick-a-tool')
    c.click('Tacks')
    f.check('a tool goes from the board into the crest', any(n.startswith(slot.split(',')[0]) and 'Tacks' in n for n in c.controls()), slot)
    shut = next((n for n in c.controls() if n.endswith(', closed')), None)
    if f.check('one slot is still closed', shut):
        c.click(shut)
        c.click('Open the slot')
        f.check('and can be opened', any(n.startswith(shut.split(',')[0]) and n.endswith(', empty') for n in c.controls()))
    c.keys('esc', 'esc')
    c.picture('changed')
    c.keys('cmd+s')
    now = read_save(c.slot(1))
    p = now['playerData']
    f.check('the file has the new values', (p['geo'], p['maxHealthBase'], p['CurrentCrestID'], p['hasHarpoonDash'], p['blackThreadWorld']) == (12345, 10, 'Reaper', True, True))
    crest = next(row for row in p['ToolEquips']['savedData'] if row['Name'] == 'Reaper')
    f.check('and the tool in the crest', any(s['EquippedTool'] == 'Tack' for s in crest['Data']['Slots']), crest)
    f.check('nothing outside the player’s part changed', not differences(was['sceneData'], now['sceneData']))
    f.check('values that the editor doesn’t show are as they were', not [d for d in differences(was, now) if 'madeUp' in d or d in ('playerData.version', 'playerData.date', 'playerData.nothing')])
    c.click('Rosaries')
    c.game_saves(1, geo=555)
    f.check('a number that is open follows the game', c.until(lambda: c.value('Rosaries') == 555))
    c.keys('return')
    f.check('and isn’t written over it', c.value('Rosaries') == 555 and not c.state()['changes'], c.state()['changes'])
    c.click('Rosaries')
    c('type', '777')
    c.game_saves(1, geo=666)
    c.until(lambda: c.player(1)['geo'] == 666 and c.state()['versions'])
    c.keys('return')
    f.check('unless one was typed', c.until(lambda: [(x['was'], x['now']) for x in c.state()['changes']] == [('666', '777')]), c.state()['changes'])


@feature
def overview(f):
    """How far a save is: how complete, how long, and what is missing. In the window and in Terminal."""
    c = Copy(f, settings='slot 1\nlook Dark')
    before = c.slot(1).read_bytes()
    c.click('63% complete')
    says = c.controls()
    f.check('a press in the bar opens it', '63% of the game is complete' in says and any(' of play, in Act II' in n for n in says), says)
    c.picture('overview')
    told = json.loads(c('overview', '1', '--json'))
    f.check('Terminal says the same', c('overview', '1').split('\n')[0] == 'Slot 1, 63% complete' and f"{told['missing']} things are missing" in says, told)
    parts = {p['name']: p for p in told['sections']}
    f.check('every section has a column with its number', not [n for n, p in parts.items() if f"{n}, {p['missing']} of {p['all']} missing" not in says], says)
    f.check('the sections add up', sum(p['missing'] for p in parts.values()) == told['missing'] and sum(p['all'] for p in parts.values()) == len(c.state()['things']))
    c('hover', 'Items')
    f.check('pointing at a column says its number in words', f"Items, {parts['Items']['missing']} of {parts['Items']['all']} missing" in [x['name'] for x in c.state()['controls'] if x['kind'] == 'words'])
    c.picture('pointed-at')
    for _ in range(30):
        if c.state()['keyboardOn'].startswith('Travel,'):
            break
        c.keys('tab')
    f.check('so does the keyboard', f"Travel, {parts['Travel']['missing']} of {parts['Travel']['all']} missing" in [x['name'] for x in c.state()['controls'] if x['kind'] == 'words'], c.state()['keyboardOn'])
    c.picture('keyboard')
    c.keys('esc')
    f.check('esc goes back to the board', 'Add 9 to Hornet' in c.controls() and 'Back to the board' not in c.controls())
    c.keys('cmd+i')
    f.check('⌘I opens it too', 'Back to the board' in c.controls())
    c.click('Show them')
    f.check('“Show them” goes to the section that is nearest to done', 'Back to the board' not in c.controls() and any(n.startswith('Add 8 to ') for n in c.controls()), c.controls()[:8])
    c.picture('show-them')
    c.keys('esc')
    c.click('Add 8 to Crests')
    c.keys('cmd+i')
    f.check('a change counts at once, and it says that it isn’t saved', 'Crests, all 13 here' in c.controls() and any('not saved yet' in n for n in c.controls()), c.controls())
    c.picture('not-saved-yet')
    c.keys('cmd+z', 'cmd+[')
    s = c.state()
    f.check('it shows older versions too, and says which one', s['inThePast'] and f"{s['complete']}% of the game is complete" in c.controls() and any(n.startswith('This is the version from') for n in c.controls()), c.controls())
    c.picture('an-older-version')
    c.keys('esc', 'esc', 'cmd+3', 'cmd+i')
    f.check('another slot has its own', '3% of the game is complete' in c.controls())
    c.keys('cmd+4')
    f.check('an empty slot has none', c.state()['place'] == 'empty' and 'Back to the board' not in c.controls())
    c.keys('cmd+1')
    f.check('looking changed no file', c.slot(1).read_bytes() == before)
    c('press', 'Play time')
    c('type', '59999')
    c.keys('return')
    while add := next((n for n in c.controls() if n.startswith('Add ')), None):
        c('press', add)
    c.keys('cmd+i')
    f.check('with nothing missing it says so', 'Nothing is missing' in c.controls(), c.controls())
    c.picture('everything')


@feature
def find(f):
    """Names, commands like “rosaries 50000”, and every value that has no tile."""
    c = Copy(f, settings='slot 1')
    c.keys('cmd+f')
    f.check('⌘F puts the keyboard in Find', c.state()['keyboardOn'] == 'Find')
    c('type', 'cloak')
    c.picture('cloak')
    c.keys('return')
    s = c.state()
    f.check('Return goes to the first one, and the field is empty again', 'Cloak' in s['keyboardOn'] and s['find'] == '', s['keyboardOn'])
    c.keys('cmd+f')
    c('type', 'rosaries 50k')
    f.check('a command says what it will do', any('Return sets Rosaries to 50,000' in n for n in c.controls()), c.controls()[:3])
    c.picture('command')
    c.keys('return')
    f.check('and does it', c.value('Rosaries') == 50000)
    c('press', 'Rosaries')
    c('type', '1.5')
    c.keys('return')
    f.check('a number that doesn’t fit is told in words, and the old one stays', c.message() == '“1.5” doesn’t fit Rosaries, so it stays 50,000.' and c.value('Rosaries') == 50000, c.message())
    c('press', 'Masks')
    c('type', '50')
    c.keys('return')
    f.check('so is one that is too large', c.message() == 'Masks goes from 5 to 10, so 50 became 10.' and c.value('Masks') == 10, c.message())
    c.picture('too-large')
    c.keys('cmd+z')
    c.keys('cmd+f')
    c('type', 'no such thing')
    f.check('nothing found is said', any('Nothing is called “no such thing”' in n for n in c.controls()))
    c.click('Clear')
    f.check('× empties the field', c.state()['find'] == '')
    c.keys('cmd+f')
    c('type', 'environment')
    c.click('Show 1 other value')
    c.picture('values')
    c.click('environmentScale')
    c('type', '2.5')
    c.keys('return')
    f.check('a value without a tile can be changed', 'environmentScale, 2.5' in c.controls(), c.controls()[:6])
    c.click('environmentScale')
    c('type', 'red')
    c.keys('return')
    f.check('what doesn’t fit is refused', 'doesn’t fit' in c.message(), c.message())
    c.keys('esc', 'esc', 'cmd+s')
    f.check('both are in the file', (c.player(1)['geo'], c.player(1)['environmentScale']) == (50000, 2.5))
    c('press', 'Every Other Value')
    f.check('all of them can be paged through', any(n.startswith('1 to 14') for n in c.controls()), next(n for n in c.controls() if n.endswith('values')))
    c.click('Later')
    f.check('“Later” shows the next ones', any(n.startswith('15 to 28') for n in c.controls()))


@feature
def undo(f):
    """Undo, redo, and dropping all changes."""
    c = Copy(f, settings='slot 1')
    old = c.value('Rosaries')
    c('press', 'Clawline')
    c('press', 'Rosaries')
    c('type', '7')
    c.keys('return')
    f.check('Undo says what it undoes', 'Undo Rosaries' in c.controls())
    c.keys('cmd+z')
    f.check('⌘Z takes back the last change', c.value('Rosaries') == old and c.value('Clawline') == 1)
    c.click('Undo Clawline')
    f.check('the button takes back the one before', c.value('Clawline') == 0 and not c.state()['changes'])
    c.keys('shift+cmd+z', 'shift+cmd+z')
    f.check('⇧⌘Z brings both again', c.value('Rosaries') == 7 and c.value('Clawline') == 1)
    before = c.slot(1).read_bytes()
    c('press', 'Drop All Changes')
    f.check('all changes can be dropped at once', not c.state()['changes'] and c.value('Rosaries') == old)
    f.check('and nothing was written', c.slot(1).read_bytes() == before)


@feature
def save(f):
    """Save writes only what changed and keeps the save before it. Undo works after saving too."""
    c = Copy(f, settings='slot 1\nbring-in no')
    before, was = c.slot(1).read_bytes(), read_save(c.slot(1))
    f.check('there is nothing to save', any(x['name'] == 'Saved' and not x.get('enabled', True) for x in c.state()['controls']))
    c('press', 'Rosaries')
    c('type', '50000')
    c.keys('return')
    f.check('a change isn’t in the file before it is saved', c.slot(1).read_bytes() == before)
    c.click('Save 1 change')
    f.check('it says what it did, and what became of the old save', c.message().startswith('1 change saved to slot 1. Your old save from ') and c.message().endswith(' is kept.'), c.message())
    c.picture('saved')
    changed = differences(was, read_save(c.slot(1)))
    f.check('one value in the file is new', changed == {'playerData.geo': (was['playerData']['geo'], 50000)}, changed)
    f.check('the save before is kept, and the new one', list(c.kept(1)) == [was, read_save(c.slot(1))])
    c.click('Undo')
    f.check('“Undo” in the message puts the old file back, byte for byte', c.slot(1).read_bytes() == before)
    f.check('and the change is on the board again', c.value('Rosaries') == 50000 and 'Save 1 change' in c.controls())
    c.keys('cmd+s')
    f.check('⌘S saves', c.player(1)['geo'] == 50000)

    c('press', 'Clawline')
    c.game_saves(1, geo=777, playTime=999999.5)
    f.check('the game’s new save is on the board at once, with the change on top', c.until(lambda: c.value('Rosaries') == 777) and c.value('Clawline') == 1)
    f.check('and it says so', 'Silksong saved slot 1 while you were editing' in c.message(), c.message())
    c.picture('the-game-saved')
    c.keys('cmd+s')
    p = c.player(1)
    f.check('the save has both', (p['geo'], p['playTime'], p['hasHarpoonDash']) == (777, 999999.5, True))

    c('press', 'Needolin')
    os.chmod(c.saves, 0o500)
    c.keys('cmd+s')
    text = c.message()
    f.check('a folder that can’t be written is a message, not a loss', text.startswith('Not saved, because') and 'your changes are still here' in text, text)
    c.picture('not-saved')
    os.chmod(c.saves, 0o700)
    c.click('Try again')
    f.check('“Try again” saves once it can be written', c.player(1)['hasNeedolin'] is False, c.message())


@feature
def silksong_is_open(f):
    """Saving while the game runs: ask, wait until it quits, save now, or don't."""
    c = Copy(f, settings='slot 1')
    before = c.slot(1).read_bytes()
    c.plays()
    c('press', 'Clawline')
    c.keys('cmd+s')
    f.check('it asks first', 'Silksong is open' in c.controls() and c.slot(1).read_bytes() == before)
    c.picture('silksong-is-open')
    c.click('Don’t save')
    f.check('“Don’t save” leaves the file and the change', c.slot(1).read_bytes() == before and c.value('Clawline') == 1 and 'Silksong is open' not in c.controls())
    c.keys('cmd+s')
    c.click('Save when it quits')
    f.check('it waits', 'Waiting to save' in c.controls() and c.slot(1).read_bytes() == before, c.message())
    c.picture('waiting')
    c.game_saves(1, geo=111)
    f.check('it goes on waiting when the game saves at a bench', c.until(lambda: c.value('Rosaries') == 111) and 'Waiting to save' in c.controls() and 'Waiting for Silksong' in c.message())
    c.game_saves(1, geo=222)
    c.stops_playing()
    f.check('when the game has quit, the change goes on top of its last save', c.until(lambda: c.player(1)['hasHarpoonDash']) and c.player(1)['geo'] == 222, c.message())
    c.plays()
    c('press', 'Needolin')
    c.keys('cmd+s')
    c.game_saves(1, geo=333)
    c.until(lambda: c.value('Rosaries') == 333)
    c.click('She’s at the main menu, save now')
    f.check('“save now” saves on top of the newest save', c.until(lambda: not c.player(1)['hasNeedolin']) and c.player(1)['geo'] == 333)
    said = c('set', '1', 'rosaries=1')
    f.check('the command line refuses while the game runs', said.startswith('Silksong is open') and c.player(1)['geo'] == 333, said)
    c('set', '1', 'rosaries=444', '--anyway')
    f.check('and does it with --anyway', c.player(1)['geo'] == 444)
    c.stops_playing()


@feature
def versions(f):
    """Every save is kept: look back, bring one thing back, go back, and give a version a name."""
    c = Copy(f, settings='slot 1')
    f.check('the game’s own older copies are versions too', c.until(lambda: c.state()['versions'] == 9), c.state()['versions'])
    now, was = c.slot(1).read_bytes(), read_save(c.slot(1))
    c.keys('cmd+[')
    s = c.state()
    f.check('⌘[ shows the version before', s['inThePast'] and s['position'] == 7 and s['complete'] < 63, s['complete'])
    f.check('a look back changes nothing', c.slot(1).read_bytes() == now)
    c.picture('looking-back')
    past = c.state()['things']
    differ = next(t for t in past if t['ring'] == 'past' and t['key'].startswith('tool:'))
    c.click(differ['key'])
    f.check('a press brings one thing back', f"{differ['name']} comes back as it was then" in c.message(), c.message())
    c.keys('esc', 'esc')
    changes = c.state()['changes']
    f.check('only that one is a change of the save now', [x['name'] for x in changes] == [differ['name']] and c.value('Rosaries') == was['playerData']['geo'], changes)
    c('press', 'Drop All Changes')
    third, sixth, last = ((70 + 118 * i, 700) for i in (2, 5, 8))
    c('click', *third)
    f.check('a press on a version along the bottom shows it', (c.state()['position'], c.state()['inThePast']) == (2, True), c.state()['position'])
    c('click', *third, *sixth)
    f.check('dragging along them goes through them', (c.state()['position'], c.state()['inThePast']) == (5, True), c.state()['position'])
    c('click', *last)
    f.check('and the last one is now', not c.state()['inThePast'] and c.slot(1).read_bytes() == now)
    c.keys('cmd+[', 'cmd+[', 'cmd+[')
    f.check('three steps back', c.state()['position'] == 5)
    c.click('Go back to this')
    f.check('“Go back to this” puts that save into the slot', c.message().startswith('Slot 1 is back to') and c.slot(1).read_bytes() != now, c.message())
    c.picture('went-back')
    f.check('the version that was left is kept', c.state()['versions'] == 10)
    c.click('Undo')
    f.check('Undo brings it back, byte for byte', c.slot(1).read_bytes() == now)
    c('press', 'Name This Version…')
    c('type', 'Before the last fight')
    c.picture('name')
    c.click('Save the name')
    f.check('a version can have a name', 'Before the last fight' in c('versions', '1'))
    c('press', 'Name This Version…')
    c.keys('cmd+4')
    f.check('another slot closes the question for a name', c.state()['slot'] == 4 and 'Save the name' not in c.controls(), c.controls())
    c.keys('cmd+1')
    c('press', 'Name This Version…')
    c.keys('cmd+2', 'cmd+1')
    f.check('also when that slot has versions', c.state()['slot'] == 1 and c.state()['keyboardOn'].startswith('board'), c.state()['keyboardOn'])
    c('quit')
    c.ended()
    c.start()
    f.check('versions and names are there at the next start', 'Before the last fight' in c('versions', '1') and c.state()['versions'] >= 10)


@feature
def files(f):
    """Files from elsewhere, copies between slots, and slots that are empty or damaged."""
    # It waits ten seconds for a save that has gone. Here it is one.
    c = Copy(f, settings='slot 2\nbring-in no', hurry=True)
    before = c.slot(2).read_bytes()
    said = c('export', '1', 'one.json')
    f.check('a slot can be written as plain JSON', read_save(c.home / 'one.json') == read_save(c.slot(1)), said)
    c.chooses(c.home / 'one.json')
    c('press', 'Open a File…')
    f.check('the panel for files is asked for', any('Choose a file' in line for line in c.asked()), c.asked())
    f.check('a JSON file becomes the save in this slot', c.until(lambda: 'is now the save in slot 2' in c.message()) and read_save(c.slot(2)) == read_save(c.slot(1)), c.message())
    f.check('in the form the game reads on a Mac', c.slot(2).read_bytes()[:22] == before[:22])
    c.picture('opened')
    c.click('Undo')
    f.check('Undo puts the save before back', c.slot(2).read_bytes() == before)
    (c.home / 'photo.dat').write_bytes(os.urandom(5000))
    c.chooses(c.home / 'photo.dat')
    c('press', 'Open a File…')
    f.check('a file that isn’t a save is refused, and the slot stays', c.until(lambda: 'can’t be opened' in c.message()) and c.slot(2).read_bytes() == before, c.message())

    c.drops(c.home / 'one.json')
    f.check('a file dropped on the window becomes the save too', c.until(lambda: 'is now the save in slot 2' in c.message()) and c.asked()[-1] == 'The window took the file' and read_save(c.slot(2)) == read_save(c.slot(1)), c.message())
    c.click('Undo')
    f.check('and Undo puts the save before back', c.slot(2).read_bytes() == before)

    c('press', 'Copy to Another Slot…')
    f.check('“Copy here” waits for a choice', any(x['name'] == 'Copy here' and not x.get('enabled', True) for x in c.state()['controls']))
    c.click('Slot 4, Empty')
    c.picture('copy')
    c.click('Copy here')
    f.check('a slot can be copied to an empty one', c.state()['slot'] == 4 and read_save(c.slot(4)) == read_save(c.slot(2)), c.message())
    c('press', 'Show in Finder')
    f.check('Finder is asked to show the file', any(line.startswith('Finder shows') and line.endswith('user4.dat') for line in c.asked()), c.asked())

    c.slot(4).unlink()
    f.check('a slot whose file is gone is empty', c.until(lambda: c.state()['place'] == 'empty', 15))
    c.picture('empty')
    c.click('Go back to')
    f.check('and its last version can come back', c.until(lambda: c.state()['place'] == 'open') and read_save(c.slot(4)) == read_save(c.slot(2)))
    good = c.slot(3).read_bytes()
    c.keys('cmd+3')
    c.keys('cmd+1')
    c.slot(3).write_bytes(good[:len(good) // 2])
    # It looks ten seconds old. In a fresh one the game could still be writing, and that wait is tried in Tests/SlotTests.swift.
    os.utime(c.slot(3), (time.time() - 11,) * 2)
    broken = c.slot(3).read_bytes()
    c.keys('cmd+3')
    f.check('a damaged file is refused, with the reason', c.state()['place'] == 'damaged' and any('stops halfway through' in n for n in c.controls()), c.controls())
    c.picture('damaged')
    f.check('and not touched', c.slot(3).read_bytes() == broken)
    c.click('Go back to the good one')
    f.check('the last good version comes back', c.until(lambda: c.state()['place'] == 'open') and c.slot(3).read_bytes() == good)
    f.check('the damaged file is kept', broken in c.kept(3))


@feature
def settings(f):
    """Every setting does what it says, and is there at the next start."""
    c = Copy(f, settings='slot 1')
    c.keys('cmd+,')
    c.picture('settings')
    c.click('Light')
    c.keys('esc')
    c.picture('light')
    c.keys('cmd+,')
    c.click('Dark')
    c.click('The last 100')
    c.click('Allow numbers above the game’s limit')
    c.click('Wait until it quits')
    c.click('Bring in the copies Silksong keeps')
    c.keys('esc')
    c('press', 'Larger Pictures')
    c.picture('larger')
    said = (c.data / 'settings').read_text()
    f.check('all of them are written down', [x in said for x in ('look Dark', 'keep The last 100', 'over no', 'asks no', 'bring-in no', 'larger yes')] == [True] * 6, said)
    c('press', 'Shell shards')
    c('type', '99999')
    c.keys('return')
    f.check('numbers stop at the game’s limit now', c.value('Shell shards') < 1000, c.value('Shell shards'))
    before = c.slot(1).read_bytes()
    c.plays()
    c.keys('cmd+s')
    f.check('it waits for the game without asking', 'Waiting to save' in c.controls() and 'Silksong is open' not in c.controls() and c.slot(1).read_bytes() == before)
    c.stops_playing()
    f.check('and saves when it has quit', c.until(lambda: c.slot(1).read_bytes() != before and not c.state()['changes']))
    c('quit')
    c.ended()
    c.start()
    c.keys('cmd+,')
    on = [x['name'] for x in c.state()['controls'] if x.get('on')]
    f.check('the next start has the same settings', on == ['The last 100', 'Wait until it quits', 'Dark'], on)

    other = c.home / 'Other saves'
    other.mkdir()
    shutil.copy2(c.slot(2), other / 'user2.dat')
    c.chooses(other)
    c.click('Choose the folder with the saves')
    f.check('saves in another folder can be chosen', c.until(lambda: c.state()['place'] == 'open' and c.state()['slot'] == 2) and f'folder {other}' in (c.data / 'settings').read_text())
    (c.home / 'nothing').mkdir()
    c.chooses(c.home / 'nothing')
    c.keys('cmd+,')
    c.click('Choose the folder with the saves')
    f.check('a folder without saves is refused', c.until(lambda: 'no Silksong saves in that folder' in c.message()), c.message())

    c.end()

    old = Copy(f, settings='slot 1\nkeep The last 30 days', start=False)
    for i in range(5):
        path = old.saves / f'user1.dat.bak1{i}'
        write_save(path, read_save(old.slot(1)) | {'number': i})
        os.utime(path, (time.time() - (40 + i) * 86400,) * 2)
    old.start()
    f.check('“The last 30 days” lets older versions go, but keeps the ten newest', old.until(lambda: old.state()['versions'] == 10), old.state()['versions'])


@feature
def close(f):
    """Closing asks about changes, finishes what it began, and leaves nothing running."""
    c = Copy(f, settings='slot 1\nbring-in no')
    c('press', 'Clawline')
    c.keys('cmd+2')
    c('press', 'Clawline')
    f.check('changes stay with their slot', c.state()['unsavedSlots'] == [1, 2])
    refused = c('quit')
    f.check('an agent can’t quit over changes', 'aren’t saved' in refused and c.process.poll() is None, refused)
    c.keys('cmd+w')
    f.check('closing asks', any('Slots 1 and 2 have changes that aren’t saved' in n for n in c.controls()), c.controls())
    c.picture('closing')
    c.click('Keep editing')
    f.check('“Keep editing” goes on', c.process.poll() is None and c.state()['unsavedSlots'] == [1, 2])
    c.keys('cmd+q')
    c.click('Save and close')
    f.check('“Save and close” saves both slots and ends', c.ended() is not None and c.player(1)['hasHarpoonDash'] and c.player(2)['hasHarpoonDash'], c.process.returncode)
    f.check('no process is left', not subprocess.run(['pgrep', '-f', str(c.home)], capture_output=True, text=True).stdout and not (c.data / 'socket').exists())
    f.check('it remembers where the window was', 'window {{' in (c.data / 'settings').read_text())
    c.start()
    before = c.slot(1).read_bytes()
    c.keys('cmd+1')
    c('press', 'Clawline')
    c.keys('cmd+w')
    said = c.click('Close without saving')
    f.check('and the press is answered', said == '', said)
    f.check('“Close without saving” ends and leaves the file', c.ended() is not None and c.slot(1).read_bytes() == before)
    c.start()
    c('press', 'Clawline')
    os.kill(c.process.pid, signal.SIGKILL)
    c.process.wait()
    c.start()
    f.check('after a crash it starts again, with every save as it was', c.state()['place'] == 'open' and c.slot(1).read_bytes() == before)
    f.check('⌘W on the command line closes it, and that isn’t an error', c.quiet('key', 'cmd+w') == ('', True) and c.ended() is not None)


@feature
def command_line(f):
    """Everything on files works in Terminal too, without a window."""
    c = Copy(f, start=False)
    said = c('help')
    f.check('help fits in 80 columns', max(map(len, said.split('\n'))) <= 78)
    f.check('the slots', [line.split()[1] for line in c('list').split('\n')] == ['63%', '37%', '3%', 'empty'])
    was = read_save(c.slot(1))
    said = c('set', '1', 'rosaries=50000', 'Clawline=on', 'maxSilkRegen=5')
    f.check('one name that isn’t there, and nothing is changed', 'Nothing was changed' in said and read_save(c.slot(1)) == was, said)
    c('set', '1', 'rosaries=50000', 'Clawline=on')
    changed = differences(was, read_save(c.slot(1)))
    f.check('a change is in the file, and nothing else is', {k: v[1] for k, v in changed.items() if k != 'playerData.completionPercentage'} == {'playerData.geo': 50000, 'playerData.hasHarpoonDash': True}, changed)
    f.check('JSON for agents', json.loads(c('show', '1', 'rosaries', '--json'))['values'][0]['value'] == 50000)
    c('name', '1', '0', 'From Terminal')
    f.check('versions, with the name', 'From Terminal' in c('versions', '1').split('\n')[0])
    c('back', '1')
    f.check('back', read_save(c.slot(1)) == was)
    c('copy', '1', '4')
    f.check('copy', read_save(c.slot(4)) == was)
    c('export', '1', 'here.dat')
    c('open', '2', 'here.dat')
    f.check('export and open', read_save(c.slot(2)) == was)
    f.check('check proves that writing changes nothing else', 'The two are the same' in c('check', '1'))
    kept = len(list(c.kept(4)))
    f.check('the same save again is no news', [c.quiet(*w.split())[1] for w in ('copy 1 4', 'back 1 0', 'open 2 here.dat')] == [True] * 3 and len(list(c.kept(4))) == kept, c('copy', '1', '4'))
    said = c('export', '1', '/nowhere/here.json')
    f.check('a place that isn’t there is said in words', '/nowhere/here.json' in said and 'Trouble' not in said, said)
    f.check('a command that isn’t there is named', c('dance') == c('dance', '1') == 'There is no command called "dance". silksong help lists them.')
    said, was = c('set', '1', 'rosaries=8.9'), c.player(1)['geo']
    f.check('half a rosary is refused', 'whole number' in said and c.player(1)['geo'] == was, said)
    f.check('words that macOS adds are left out, others are an error', not any(c.quiet('--hidden', *w.split())[1] for w in ('--json', '--anyway', '-x', '-x 1', '-x list')) and c.quiet('-NSQuitAlwaysKeepsWindows', 'NO', 'list')[1])
    f.check('a wrong command ends with an error', [c.quiet(*w.split())[1] for w in ('dance 1', 'show 9', 'set 1 geo', 'press Save', '--nonsense')] == [False] * 5)


@feature
def agents(f):
    """An agent sees and does what a user does, and nobody else can."""
    c = Copy(f, settings='slot 1', short=True)
    path = c.data / 'socket'
    f.check('only this user can open the socket', stat.S_ISSOCK(path.stat().st_mode) and not path.stat().st_mode & 0o77)
    ports = subprocess.run(['lsof', '-nP', '-a', '-p', str(c.process.pid), '-i'], capture_output=True, text=True).stdout
    f.check('no network port is open', not ports, ports)
    s = json.loads(c('state', '--json'))
    f.check('state has the slot, the changes and every control', {'slot', 'changes', 'controls', 'keyboardOn', 'message'} <= s.keys())
    f.check('a press on something that isn’t there is an error', not c.quiet('press', 'Dance')[1])
    slow = [socket.socket(socket.AF_UNIX) for _ in range(5)]
    for one in slow:
        one.connect(str(path))
    took = []
    for byte in b'state':
        slow[0].send(bytes([byte]))
        start = time.time()
        c.quiet('state')
        took.append(round(time.time() - start, 3))
    f.check('callers that are slow or say nothing hold nobody up', max(took) < .5, took)
    many = [socket.socket(socket.AF_UNIX) for _ in range(60)]
    for one in many:
        one.settimeout(20)
        one.connect(str(path))
    for one in many:
        one.sendall(b'state')
        one.shutdown(socket.SHUT_WR)
    answers = [b''.join(iter(lambda: one.recv(1 << 18), b'')) for one in many]
    f.check('60 callers at once all get an answer', {a[:1] for a in answers} == {b'\1'} and len(set(answers)) == 1, len(set(answers)))
    for one in slow + many:
        one.close()
    f.check('the program in Terminal asks the same window', c.terminal('state') == c.quiet('state') and json.loads(c.terminal('state', '--json')[0]) == json.loads(c('state', '--json')))
    said = [c.terminal('press', 'Clawline'), c.terminal('key', 'cmd+z'), c.terminal('screenshot', 'here.png'), c.terminal('press', 'Dance')]
    f.check('and presses, writes pictures and fails like it', [good for _, good in said] == [True] * 3 + [False] and (c.home / 'here.png').read_bytes()[1:4] == b'PNG', said)
    if not os.path.exists('/Applications/CuaDriver.app'):
        return f.log('      cua-driver isn’t on this Mac, so what the editor does with it was not checked')
    said = c('cua', 'start')
    if f.check('cua-driver starts when it is asked for', 'runs as part of this app' in said, said):
        cua = '/Applications/CuaDriver.app/Contents/MacOS/cua-driver'
        call = lambda: subprocess.run([cua, 'call', 'get_screen_size', '{}', '--socket', str(c.data / 'cua')], capture_output=True, text=True, timeout=30).stdout
        f.check('and answers', c.until(lambda: 'width' in call()), call()[:200])
        child = subprocess.run(['pgrep', '-P', str(c.process.pid)], capture_output=True, text=True).stdout.split()
        c('cua', 'stop')
        f.check('and stops', len(child) == 1 and c.until(lambda: subprocess.run(['ps', '-p', child[0]], capture_output=True).returncode != 0), child)
        c('cua', 'start')
        child = subprocess.run(['pgrep', '-P', str(c.process.pid)], capture_output=True, text=True).stdout.split()
        c('quit')
        f.check('and doesn’t outlive the editor', c.ended() is not None and len(child) == 1 and c.until(lambda: subprocess.run(['ps', '-p', child[0]], capture_output=True).returncode != 0), child)


@feature
def keyboard_and_voiceover(f):
    """Everything can be done without a mouse, and everything has a name."""
    c = Copy(f, settings='slot 1')
    places = []
    for _ in range(40):
        places.append(c.state()['keyboardOn'])
        c.keys('tab')
        if c.state()['keyboardOn'] == places[0]:
            break
    f.check('Tab goes around: board, versions, Find and the bar', len(places) >= 4 and 'Slot 1' in places and any(p.startswith('board') for p in places) and 'versions' in places and 'Find' in places, places)
    while not c.state()['keyboardOn'].startswith('board'):
        c.keys('tab')
    start = c.state()['keyboardOn']
    c.keys('right', 'down', 'left', 'up')
    f.check('the arrows move on the board', c.state()['keyboardOn'].startswith('board'), (start, c.state()['keyboardOn']))
    c.keys('down', 'down', 'space')
    c.picture('keyboard')
    f.check('space gives or opens what the keyboard is on', c.state()['changes'] or c.state()['keyboardOn'] == 'number', c.state()['keyboardOn'])
    c.keys('esc')
    c('press', 'Drop All Changes')

    def look(when, needs, over=()):
        all = c.voiceover()
        # A dialog hides what is behind it from VoiceOver.
        top = next((i for i, e in enumerate(all) if e['modal']), None)
        all = all if top is None else all[top:]
        inner = [e for e in all if e['role'] not in ('AXGroup', 'AXList', 'AXScrollArea', 'AXScrollBar', 'AXValueIndicator')]
        f.check(f'{when}: everything has a name', not [e for e in inner if not e['label']], [e for e in inner if not e['label']][:3] or len(inner))
        gone = [e['label'] for e in all if not e['stays']]
        f.check(f'{when}: every element is still there when VoiceOver comes back to it', not gone, (len(gone), gone[:3]) if gone else len(all))
        f.check(f'{when}: every element has a role', all[0]['role'] and not [e for e in all if e['role'] in ('', 'AXUnknown')], [e for e in all if e['role'] in ('', 'AXUnknown')][:3])
        lost = [n for n in needs if not any(n in e['label'] or n in e['value'] for e in inner)]
        f.check(f'{when}: VoiceOver reaches what is on the screen', not lost, lost or needs)
        wrong = [(e['label'], e['hit']) for e in inner if e['hit'] != e['label'] and e['hit'] not in over]
        f.check(f'{when}: what is under the finger is what it says', not wrong, wrong[:5])
    # The newest made-up save is two hours old, which is yesterday just after midnight.
    day = 'Today' if time.localtime((c.saves / 'user1.dat').stat().st_mtime)[:3] == time.localtime()[:3] else 'Yesterday'
    look('on the board', ['Slot 1', 'Undo', 'Saved', 'Find on the board', 'Hornet', 'Add 9 to Hornet', 'Rosaries, 3,191', day])
    c('press', 'Rosaries')
    look('in the small editor', ['Rosaries', 'Less', 'More', '9,999'], ['', *(e['label'] for e in c.voiceover()[-10:])])
    c.keys('esc', 'cmd+i')
    look('in the overview', ['63% of the game is complete', 'Back to the board', '34 h 26 min of play, in Act II', 'Show them', 'Journal, 99 of 265 missing', day])
    c.keys('esc', 'cmd+,')
    look('in the settings', ['The last 100', 'Bring in the copies Silksong keeps', 'Close'])
    told = {e['label']: e['value'] for e in c.voiceover() if e['role'] == 'AXCheckBox'}
    f.check('VoiceOver tells what is on and what is off', [told.get(name) for name in ('Like the Mac', 'Light', 'Dark')] == ['1', '0', '0'], told)
    c.keys('esc')
    c('press', 'Clawline')
    c.keys('cmd+s')
    # The board goes on under the message and the note of the tile.
    look('with the message after saving', ['1 change saved to slot 1', 'is kept', 'Undo', 'Close message'], ['', *c.controls()])


def size(name, size, look):
    def work(f):
        c = Copy(f, settings='slot 1\nlook ' + look + '\nwindow {{0, 0}, {' + size + '}}')
        c.picture(name)
        width, height = map(int, size.split(', '))
        s = c.state()
        outside = [t['name'] for t in s['things'] if not (0 < t['at'][0] < width)] + [x['name'] for x in s['controls'] if not (0 < x['at'][0] < width and 0 < x['at'][1] < height)]
        f.check(f'{size}: every tile and control is inside', not outside, outside[:5] or len(s['things']))
        places = [tuple(t['at']) for t in s['things']]
        f.check(f'{size}: no tile lies on another', len(set(places)) == len(places))
        c.keys('cmd+,')
        c.picture(name + '-settings')
        c.keys('esc', 'cmd+i')
        c.picture(name + '-overview')
        outside = [x['name'] for x in c.state()['controls'] if not (0 < x['at'][0] < width and 0 < x['at'][1] < height)]
        f.check(f'{size}: everything in the overview is inside', not outside, outside)
        c.keys('esc')
        c('press', 'Clawline')
        c.keys('cmd+s')
        f.check(f'{size}: it is saved', c.message().startswith('1 change saved to slot 1.'), c.message())
        c.picture(name + '-saved')
        c('quit')
        c.ended()
        (c.data / 'settings').write_text(f'look {look}\nwindow {{{{0, 0}}, {{{size}}}}}\n')
        c.start()
        c.picture(name + '-which-save')
    work.__doc__ = f'A window of {size.replace(", ", " by ")}, {look}: nothing is cut off or lies over something else.'
    all['sizes-' + name] = work


for one in ('smallest', '900, 600', 'Dark'), ('smallest-light', '900, 600', 'Light'), ('usual', '1180, 760', 'Dark'), ('usual-light', '1180, 760', 'Light'), ('large', '1700, 1000', 'Dark'):
    size(*one)
