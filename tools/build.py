#!/usr/bin/env python3
"""Assemble the interpreter: build/tszvm.bin, to be run at 8000h.

Needs sjasmplus (on the PATH or in $SJASMPLUS).
"""
import glob
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORE = ["vm", "vmdebug", "vmvar", "vm0ops", "vm1ops", "vm2ops", "vmvops", "vmeops",
        "vmarith", "vmobj", "vmprop", "vmzchar", "vmdict"]


def equ(name):
    """A hex constant from src/defs.inc."""
    text = open(os.path.join(ROOT, "src", "defs.inc")).read()
    return int(re.search(r"^%s\s+equ\s+0?([0-9A-F]+)h" % name, text, re.M).group(1), 16)


def build(quiet=False):
    asm = os.environ.get("SJASMPLUS") or shutil.which("sjasmplus")
    if not asm:
        sys.exit("sjasmplus not found: put it on the PATH or set SJASMPLUS")
    out = os.path.join(ROOT, "build")
    vm = os.path.join(out, "vm")
    up = os.path.join(ROOT, "upstream")
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "convert.py"), vm]
                   + [os.path.join(up, f + ".zsm") for f in CORE]
                   + sorted(glob.glob(os.path.join(up, "in_*.inc"))), check=True)

    def assemble(name, *opts):
        r = subprocess.run([asm, "--nologo", "--msg=war", "--fullpath", "-isrc", "-ibuild/vm",
                            "--sym=build/%s.sym" % name, *opts, "src/%s.asm" % name],
                           cwd=ROOT, capture_output=True, text=True)
        text = (r.stdout + r.stderr).strip()
        if text and not quiet:
            print(text)
        if r.returncode:
            sys.exit(text if quiet else r.returncode)

    assemble("zvm2068")
    assemble("core")
    front = open(os.path.join(out, "front.bin"), "rb").read()
    core = open(os.path.join(out, "core.bin"), "rb").read()
    zjt, vmbase = equ("ZJT"), equ("VMBASE")
    image = front.ljust(vmbase - zjt, b"\0") + core
    with open(os.path.join(out, "tszvm.bin"), "wb") as f:
        f.write(image)
    assemble("loader", "-DIMAGELEN=%d" % len(image))
    if not quiet:
        print("front end %d bytes (room for %d), core %d, image %d bytes, %04X-%04X"
              % (len(front), vmbase - zjt, len(core), len(image), zjt, zjt + len(image) - 1))
    return image


if __name__ == "__main__":
    build()
