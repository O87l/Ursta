"""Prepare Ursta resources before assembly; validate the actual upload afterwards."""
import argparse
import copy
import io
import plistlib
import re
import shutil
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageOps

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'assets/ursta'
REEL = 'Sparkle.bundle/reels-options-icon.png'
BUNDLE = 'com.abddev.ursta'
ICONS = {'UrstaCuneiform': None}
for asset in sorted(ASSETS.glob('icon-*')):
    if asset.suffix in ('.jpg', '.png'):
        ICONS['Ursta' + asset.stem[5:].title().replace('-', '')] = asset
SIZES = {'60@2x': 120, '60@3x': 180, '76@2x~ipad': 152, '83.5@2x~ipad': 167}


def require(ok, why):
    if not ok:
        raise SystemExit(why)


def artwork(path):
    if path:
        with Image.open(path) as image:
            image = ImageOps.exif_transpose(image).convert('RGBA')
            base = Image.new('RGB', image.size, 'white')
            base.paste(image, mask=image.getchannel('A'))
            return base
    # Same five-wedge tablet as src/AssetUtils.m on a deep violet gradient.
    im = Image.new('RGB', (960, 960))
    d = ImageDraw.Draw(im)
    for y in range(960):
        d.line((0, y, 959, y), fill=(45 + y*96//960, 20 + y*26//960, 91 + y*113//960))
    bg = im.copy()
    d.rounded_rectangle((202, 186, 758, 812), 105, outline='white', width=57)
    d.rounded_rectangle((352, 120, 608, 254), 54, fill='white')
    mask = Image.new('L', im.size)
    ImageDraw.Draw(mask).ellipse((446, 153, 514, 221), fill=255)
    im.paste(bg, mask=mask)
    for x, y, w in [(280, 362, 205), (515, 362, 165), (280, 508, 400), (280, 654, 180), (493, 654, 187)]:
        d.polygon([(x,y-51), (x,y+51), (x+96,y)], fill='white')
        d.rounded_rectangle((x+44,y-24,x+w,y+24), 22, fill='white')
    return im


def metadata(z):
    paths = [n for n in z.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist', n)]
    require(len(paths) == 1, 'Expected one application plist')
    return paths[0][:-10], plistlib.loads(z.read(paths[0]))


def declarations(ipad):
    suffixes = ['76', '83.5'] if ipad else ['60']
    return {name: {'CFBundleIconFiles': [name+s for s in suffixes]} for name in ICONS}


def prepare(src, dest):
    require(src.resolve() != dest.resolve(), 'Use a separate output file')
    require(len(ICONS) == 9, 'Expected nine Ursta icon designs')
    with zipfile.ZipFile(src) as z, zipfile.ZipFile(dest, 'w') as out:
        app, p = metadata(z)
        p.setdefault('UrstaBaseVersion', p['CFBundleShortVersionString'])
        p['CFBundleDisplayName'] = 'Ursta'
        p['UrstaExpectedIcons'] = sorted(ICONS)
        original = p.setdefault('CFBundleIcons~original', copy.deepcopy(p['CFBundleIcons']))
        for key in ('CFBundleIcons', 'CFBundleIcons~ipad'):
            icons = p.setdefault(key, copy.deepcopy(original))
            require(icons.get('CFBundlePrimaryIcon'), 'Missing primary icon')
            icons['CFBundleAlternateIcons'] = declarations(key.endswith('ipad'))
        generated = {app+name+s+'.png' for name in ICONS for s in SIZES}
        for entry in z.infolist():
            if entry.filename in generated:
                continue
            if entry.filename == app+'Info.plist':
                out.writestr(copy.copy(entry), plistlib.dumps(p, fmt=plistlib.FMT_BINARY))
            else:
                with z.open(entry) as f, out.open(copy.copy(entry), 'w') as g:
                    shutil.copyfileobj(f, g, 1024*1024)
        for name, path in ICONS.items():
            image = artwork(path)
            for suffix, size in SIZES.items():
                buf = io.BytesIO()
                ImageOps.fit(image, (size,size), Image.Resampling.LANCZOS).save(buf, 'PNG')
                out.writestr(app+name+suffix+'.png', buf.getvalue())


def verify(src, bundle, count):
    with zipfile.ZipFile(src) as z:
        app, p = metadata(z)
        names = z.namelist()
        libs = [n for n in names if n in (app+'Sparkle.dylib', app+'Frameworks/Sparkle.dylib')]
        require(len(libs) == 1 and z.getinfo(libs[0]).file_size > 0, 'Missing, empty or duplicate Sparkle.dylib')
        require(names.count(app+REEL) == 1 and z.read(app+REEL) == (ROOT/'resources'/REEL).read_bytes(), 'Missing or changed Reels icon')
        ext = {n for n in names if re.fullmatch(re.escape(app)+r'PlugIns/[^/]+\.appex/Info\.plist', n)}
        require(len(ext) == count, f'Expected {count} extensions, found {len(ext)}')
        require(p.get('CFBundleIdentifier') == bundle, 'Unexpected bundle ID')
        require(p.get('UrstaBaseVersion') and p.get('CFBundleDisplayName') == 'Ursta', 'Missing base version or display name')
        require(len(ICONS) == 9 and p.get('UrstaExpectedIcons') == sorted(ICONS), 'Icon manifest mismatch')
        require(p['CFBundleIcons']['CFBundlePrimaryIcon'] == p['CFBundleIcons~original']['CFBundlePrimaryIcon'], 'Primary icon changed')
        for key in ('CFBundleIcons', 'CFBundleIcons~ipad'):
            require(p[key]['CFBundleAlternateIcons'] == declarations(key.endswith('ipad')), key+' mismatch')
        for name in ICONS:
            for suffix, size in SIZES.items():
                fn = app+name+suffix+'.png'
                require(names.count(fn) == 1, 'Missing or duplicate '+fn)
                with Image.open(io.BytesIO(z.read(fn))) as im:
                    require(im.format == 'PNG' and im.size == (size,size) and im.mode == 'RGB', 'Invalid '+fn)
                    im.verify()
        require(z.testzip() is None, 'Archive CRC error')
        print(src.name, p['UrstaBaseVersion'], bundle, libs[0], len(ext), 'extensions; archive checks passed')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest='action', required=True)
    prep = sub.add_parser('prepare')
    prep.add_argument('src', type=Path)
    prep.add_argument('dest', type=Path)
    check = sub.add_parser('verify')
    check.add_argument('src', type=Path)
    check.add_argument('--bundle', default=BUNDLE)
    check.add_argument('--extensions', type=int, default=9)
    args = parser.parse_args()
    if args.action == 'prepare':
        prepare(args.src, args.dest)
    else:
        verify(args.src, args.bundle, args.extensions)
