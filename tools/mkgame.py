#!/usr/bin/env python3
"""Pack a Z-machine story file with TSZVM, ready for a TS2068.

    mkgame.py STORY [--tspico | --picocart] [-o FILE] [--title TEXT]

--tspico    a .TAP for a TS-Pico v2 with ROM and firmware 2.4 or later.  Mount
            it and LOAD "".  It fills SRAM slots 0 and up, two per 64K of story.
--picocart  a multi-bank .DCK for a PicoCart whose firmware has the
            TSZVM bank switch.
With neither, both are made where the story fits.
"""
import argparse
import os
import sys

import build

CHUNK = 8192
BANK = 65536
CFG = 0x80                      # cfg_backend's offset in the image
VMBASE = build.equ("VMBASE")
ZJT = build.equ("ZJT")
TSPICO_BANKS = 8                # 16 SRAM slots of 32K
PICOCART_BANKS = 6              # including the boot bank: MAX_BANKS in its firmware


class TooBig(Exception):
    pass


def check(story):
    v = story[0]
    if v not in (3, 4, 5, 8):
        sys.exit("version %d story: TSZVM runs versions 3, 4, 5 and 8" % v)
    scale = {3: 2, 4: 4, 5: 4, 8: 8}[v]
    length = int.from_bytes(story[0x1A:0x1C], "big") * scale
    if length > len(story):
        sys.exit("story is cut short: %d bytes of %d" % (len(story), length))
    want = int.from_bytes(story[0x1C:0x1E], "big")
    if length and sum(story[0x40:length]) & 0xFFFF != want:
        print("warning: the story's checksum is wrong; it may be damaged", file=sys.stderr)
    return v, int.from_bytes(story[0x0E:0x10], "big")


def config(image, backend, first, prist, story, dyn, name):
    """The image with its configuration block filled in."""
    img = bytearray(image)
    c = bytearray(32)
    c[0:4] = bytes([backend, first, prist, 0])
    c[4:6] = dyn.to_bytes(2, "little")
    c[6:8] = (sum(story[0x40:dyn]) & 0xFFFF).to_bytes(2, "little")
    short = "".join(ch for ch in name.lower() if ch.isalnum() and ch.isascii())[:8] or "game"
    c[8:8 + len(short)] = short.encode()
    img[CFG:CFG + 32] = c
    return bytes(img)


# ---- TS-Pico: a tape ---------------------------------------------------------

SAVE, LOAD, CODE, CLS, PRINT, FOR, TO, NEXT, IF, THEN, STOP, USR, CLEAR, RAND, INT, AT, PAUSE = (
    0xF8, 0xEF, 0xAF, 0xFB, 0xF5, 0xEB, 0xCC, 0xF3, 0xFA, 0xCB, 0xE2, 0xC0, 0xFD, 0xF9, 0xBA, 0xAC, 0xF2)


def num(n):
    return str(n).encode() + bytes([0x0E, 0, 0, n & 0xFF, n >> 8, 0])


def line(n, *parts):
    t = b"".join(bytes([p]) if isinstance(p, int) else p.encode() if isinstance(p, str) else p
                 for p in parts) + b"\r"
    return n.to_bytes(2, "big") + len(t).to_bytes(2, "little") + t


def block(flag, body):
    d = bytes([flag]) + bytes(body)
    x = 0
    for b in d:
        x ^= b
    return (len(d) + 1).to_bytes(2, "little") + d + bytes([x])


def tapfile(typ, name, body, p1, p2):
    h = bytes([typ]) + name.encode().ljust(10)[:10] + b"".join(
        v.to_bytes(2, "little") for v in (len(body), p1, p2))
    return block(0, h) + block(0xFF, body)


COPIER = 0x7E00                 # see src/loader.asm


def piece(name):
    return open(os.path.join(build.ROOT, "build", name + ".bin"), "rb").read()


def tspico(image, story, dyn, title, name):
    chunks = (len(story) + CHUNK - 1) // CHUNK
    banks = (chunks + 7) // 8
    if banks > TSPICO_BANKS:
        raise TooBig("%d bytes: the TS-Pico's 512K of SRAM can't hold it" % len(story))
    prist = TSPICO_BANKS - 1 if banks < TSPICO_BANKS else 0xFF
    if prist == 0xFF:
        print("note: the story fills the SRAM, so its RESTART command will only end the game",
              file=sys.stderr)
    t = title.replace('"', '""')
    prog = b"".join([
        line(10, CLEAR, num(COPIER - 1), ":", LOAD, '""', CODE),
        line(20, FOR, "k=", num(0), TO, num(chunks - 1)),
        line(30, CLS, ":", PRINT, '"TSZVM"\'\'"', t, '"\'\'"Loading part ";k+', num(1), ';" of ', str(chunks), '"'),
        line(40, IF, "k/", num(8), "=", INT, "(k/", num(8), ")", THEN, SAVE, '"tpi:dock"', CODE,
             num(1), ",k/", num(4), ":", PAUSE, num(6)),    # the firmware is still busy for a moment
        line(50, LOAD, '""', CODE),
        line(60, IF, USR, num(COPIER), THEN, PRINT, '"SRAM slot ";', INT, "(k/", num(4),
             ');" didn\'t take it"', ":", STOP),
        line(70, NEXT, "k"),
        line(80, CLS, ":", LOAD, '""', CODE, ":", RAND, USR, num(VMBASE)),
    ])
    out = tapfile(0, name, prog, 10, len(prog))
    out += tapfile(3, "copier", piece("copier"), COPIER, 32768)
    for k in range(chunks):
        data = story[k * CHUNK:(k + 1) * CHUNK].ljust(CHUNK, b"\0")
        out += tapfile(3, "part %d" % (k + 1), data, 0xA000 if k % 8 == 4 else 0x8000, 32768)
    img = config(image, 0, 0, prist, story, dyn, name)
    out += tapfile(3, "TSZVM", img, ZJT, 32768)
    return out


# ---- PicoCart: a cartridge ---------------------------------------------------

def picocart(image, story, dyn, title, name):
    if dyn > 7 * CHUNK:                 # the top of bank 1 would be RAM under the bank register
        raise TooBig("%d bytes of dynamic memory: the PicoCart version takes up to 56K" % dyn)
    banks = (len(story) + BANK - 1) // BANK
    small = dyn <= 0x8000
    total = 1 + banks + (0 if small else 1)
    if total > PICOCART_BANKS and not small and total - 1 <= PICOCART_BANKS:
        print("note: no room for a spare copy, so the story's RESTART will only end the game",
              file=sys.stderr)
        prist, total = 0xFF, total - 1
    else:
        prist = 0 if small else 1 + banks
    if total > PICOCART_BANKS:
        raise TooBig("%d bytes: the PicoCart holds %d" % (len(story), (PICOCART_BANKS - 1) * BANK))
    img = config(image, 1, 1, prist, story, dyn, name)
    code = piece("boot") + img
    assert len(code) <= 3 * CHUNK
    dynchunks = (dyn + CHUNK - 1) // CHUNK
    # .DCK page types: 0 nothing, 1 RAM, 2 ROM, 3 RAM with contents
    clean = story[:dynchunks * CHUNK].ljust(dynchunks * CHUNK, b"\0")
    types = [2 if prist == 0 and c < dynchunks else 2 if 4 <= c < 7 else 0 for c in range(8)]
    out = bytes([0] + types) + (clean if prist == 0 else b"") + code.ljust(3 * CHUNK, b"\0")
    for b in range(banks):
        part = story[b * BANK:(b + 1) * BANK]
        used = (len(part) + CHUNK - 1) // CHUNK
        types = [0 if c >= used else 3 if b == 0 and c < dynchunks else 2 for c in range(8)]
        out += bytes([b + 1] + types) + part.ljust(used * CHUNK, b"\0")
    if prist == 1 + banks:
        out += bytes([prist] + [2 if c < dynchunks else 0 for c in range(8)]) + clean
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("story")
    ap.add_argument("--tspico", action="store_true")
    ap.add_argument("--picocart", action="store_true")
    ap.add_argument("-o", "--output", help="output file (with one target only)")
    ap.add_argument("--title", help="shown while loading")
    a = ap.parse_args()
    story = open(a.story, "rb").read()
    if len(story) < 64:
        sys.exit("that isn't a story file")
    v, dyn = check(story)
    name = os.path.splitext(os.path.basename(a.story))[0]
    title = (a.title or name)[:32]
    both = a.tspico == a.picocart
    if both and a.output:
        ap.error("-o needs --tspico or --picocart")
    image = build.build(quiet=True)
    for want, make, ext in ((a.tspico, tspico, ".tap"), (a.picocart, picocart, ".dck")):
        if not (want or both):
            continue
        try:
            data = make(image, story, dyn, title, name)
        except TooBig as e:
            if want and not both:
                sys.exit(str(e))
            print("no %s: %s" % (ext, e))
            continue
        path = a.output or name + ext
        with open(path, "wb") as f:
            f.write(data)
        print("%s: %d bytes (version %d, %dK story, %d bytes of dynamic memory)"
              % (path, len(data), v, len(story) // 1024, dyn))


if __name__ == "__main__":
    main()
