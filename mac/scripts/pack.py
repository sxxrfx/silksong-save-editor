#!/usr/bin/env python3
"""Makes Resources/ from data/things.tsv and the pictures of the browser editor. build.sh runs it when something is newer."""
import os, subprocess, tempfile, zlib
from pathlib import Path
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parent.parent
art, out = root.parent / 'app/assets', root / 'Resources'
CELL, ACROSS, CREST = 48, 26, 240


def square(path, size):
    image = Image.open(path).convert('RGBA')
    if path.parent.name == 'area':
        side = min(image.size)
        left, top = (image.width - side) // 2, (image.height - side) // 2
        image = image.crop((left, top, left + side, top + side))
    image.thumbnail((size, size), Image.LANCZOS)
    cell = Image.new('RGBA', (size, size))
    cell.paste(image, ((size - image.width) // 2, (size - image.height) // 2))
    return cell


def sheet(paths, size, across, name, quality):
    image = Image.new('RGBA', (across * size, -(-len(paths) // across) * size))
    for i, path in enumerate(paths):
        image.paste(square(art / path, size), (i % across * size, i // across * size))
    image.save(out / name, quality=quality, alpha_quality=20, method=6)


def icon():
    side, tile, gap = 1024, 168, 40
    image = Image.new('RGBA', (side, side))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((100, 100, 924, 924), 185, fill='#13161f')
    start = (side - 3 * tile - 2 * gap) // 2
    for i in range(9):
        x, y = start + i % 3 * (tile + gap), start + i // 3 * (tile + gap)
        colour = {4: '#d5c4ff', 2: '#3a3e4a', 7: '#3a3e4a'}.get(i, '#f5f6f8')
        draw.rounded_rectangle((x, y, x + tile, y + tile), 34, fill=colour)
    with tempfile.TemporaryDirectory() as folder:
        icons = Path(folder) / 'icon.iconset'
        icons.mkdir()
        for size in (16, 32, 128, 256):
            for scale in (1, 2):
                name = f'icon_{size}x{size}{"@2x" * (scale - 1)}.png'
                image.resize((size * scale,) * 2, Image.LANCZOS).quantize(64).save(icons / name)
        subprocess.run(['iconutil', '-c', 'icns', icons, '-o', out / 'icon.icns'], check=True)


out.mkdir(exist_ok=True)
for old in ('things', 'pictures.webp', 'crests.webp', 'icon.icns'):
    (out / old).unlink(missing_ok=True)
pictures, crests, lines = {}, [], []
for line in (root / 'data/things.tsv').read_text().splitlines():
    cells = line.split('\t')
    if line[0] not in '=+':
        if cells[0] == 'crest':
            crests.append(cells[3])
        cells[3] = '|'.join(str(pictures.setdefault(p, len(pictures))) for p in cells[3].split('|') if p)
    lines.append('\t'.join(cells))
missing = [p for p in pictures if not (art / p).exists()]
assert not missing, missing
sheet(list(pictures), CELL, ACROSS, 'pictures.webp', 60)
sheet(crests, CREST, len(crests), 'crests.webp', 40)
packer = zlib.compressobj(9, zlib.DEFLATED, -15)
table = '\n'.join(lines).encode()
packed = len(table).to_bytes(4, 'little') + packer.compress(table) + packer.flush()
icon()
# Last, so that a build that was stopped halfway starts again
(out / 'things').write_bytes(packed)
print(len(pictures), 'pictures')
for name in sorted(os.listdir(out)):
    print(name, (out / name).stat().st_size)
