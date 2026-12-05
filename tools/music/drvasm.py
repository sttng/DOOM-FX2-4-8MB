#!/usr/bin/env python3
"""
drvasm.py -- assembles the SPC700 music driver (src/spc700/driver.asm)

  drvasm.py [--asar ASAR] -o OUT            the driver as a DeCompress blob
                                            (tools/build.sh: build/gen/MUSIC_D.C, which musicdrv.asm includes)
  drvasm.py [--asar ASAR] --image OUT       the driver as it is in sound RAM (from $0700)
  drvasm.py [--asar ASAR] --check [--data DIR]
                                            the source with ORIGINAL=1 (without this port's changes) against the
                                            cartridge's driver: the data set's MUSIC_D.C if there is one, and its
                                            size and CRC

  --original (with -o or --image): the cartridge's driver, without this port's changes

The driver is Sculptured Software's in Randy Linden's build for DOOM (the
same in the 1995 cartridge and The Ultimate DOOM), taken apart into source:
driver.asm says what is what, and what this port changed.  It is loaded at
$0700 and has to end before $1EE0, where the modules are loaded (the source
checks that).
"""
import argparse, os, shutil, subprocess, sys, tempfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))  # (tools/: snescomp)
import snescomp as sc                       # noqa: E402

SRC = os.path.normpath(os.path.join(HERE, '..', '..', 'src', 'spc700', 'driver.asm'))
BASE, LIMIT = 0x0700, 0x1EE0                # where the driver is loaded, and where the modules are
SIZE, CRC = 6112, 0x064008E0                # the cartridges' driver (ORIGINAL=1)


def image(asar=None, original=False):
    """the assembled driver (sound RAM from $0700)"""
    asar = asar or os.environ.get('ASAR', 'asar')
    tmp = tempfile.mkdtemp(prefix='doomfx_drv_')
    try:
        f = os.path.join(tmp, 'driver.bin')
        try:
            r = subprocess.run([asar, '--fix-checksum=off', '--define', 'ORIGINAL=%d' % (1 if original else 0), SRC, f],
                               capture_output=True, text=True)
        except FileNotFoundError:
            sys.exit('drvasm.py: the assembler "%s" was not found (ASAR=<asar>)' % asar)
        if r.returncode != 0 or not os.path.exists(f):
            sys.exit('drvasm.py: %s did not assemble:\n%s' % (os.path.relpath(SRC), r.stderr.strip() or r.stdout.strip()))
        img = open(f, 'rb').read()
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    if not img or BASE + len(img) > LIMIT:
        sys.exit('drvasm.py: the driver is %d bytes: it has to end before $%04X (%d bytes)' % (len(img), LIMIT, LIMIT - BASE))
    return img


def check(data, asar=None):
    """ORIGINAL=1 against the cartridge's driver; the problems found"""
    img = image(asar, original=True)
    bad = []
    if len(img) != SIZE or zlib.crc32(img) != CRC:
        bad.append('ORIGINAL=1 is %d bytes, CRC %08X; the cartridge\'s driver: %d, %08X' % (len(img), zlib.crc32(img), SIZE, CRC))
    f = os.path.join(data, 'RLDATA', 'MUSIC', 'MUSIC_D.C')
    if os.path.exists(f):
        cart = sc.decompress(open(f, 'rb').read())[0]
        if cart != img:
            n = sum(1 for a, b in zip(cart, img) if a != b) + abs(len(cart) - len(img))
            bad.append('ORIGINAL=1 differs from %s in %d bytes' % (os.path.relpath(f), n))
        where = 'the same as %s' % os.path.relpath(f)
    else:
        where = 'no MUSIC_D.C in the data set: its size and CRC only'
    return bad, '%d bytes, CRC %08X; %s' % (len(img), zlib.crc32(img), where)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[1])
    ap.add_argument('--data', default=os.path.join(HERE, '..', '..', 'data'))
    ap.add_argument('--asar', default=os.environ.get('ASAR', 'asar'), help='asar binary (default $ASAR or asar)')
    ap.add_argument('-o', '--out', help='the packed driver')
    ap.add_argument('--image', help='the driver image')
    ap.add_argument('--original', action='store_true', help='without this port\'s changes')
    ap.add_argument('--check', action='store_true')
    a = ap.parse_args()
    if not (a.out or a.image or a.check):
        ap.error('-o OUT, --image OUT or --check')
    if a.check:
        bad, text = check(a.data, a.asar)
        if bad:
            sys.exit('drvasm.py: ' + '; '.join(bad))
        print('%s with ORIGINAL=1: the cartridge\'s driver (%s)' % (os.path.relpath(SRC), text))
    if a.out or a.image:
        img = image(a.asar, a.original)
        if a.image:
            open(a.image, 'wb').write(img)
        if a.out:
            blob = sc.compress(img, 'rlc')      # (as the cartridge's file)
            assert sc.decompress(blob)[0] == img
            open(a.out, 'wb').write(blob)
        print('%s: %s, $%04X-$%04X, %d bytes%s' % (a.out or a.image, os.path.relpath(SRC), BASE, BASE + len(img) - 1, len(img),
                                                  ' (%d packed)' % len(blob) if a.out else ''))


if __name__ == '__main__':
    main()
