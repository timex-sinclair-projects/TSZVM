#!/usr/bin/env python3
"""Turn ZXZVM's pasmo --nocase sources into sjasmplus ones.

    convert.py OUTDIR FILE...

sjasmplus labels are case-sensitive and can't hold '$', so everything outside
strings and comments is lower-cased and a '$' ending a name becomes '_s'.
The upstream files stay exactly as John Elliott published them. The handful of
changes the 2068 needs are in PATCHES below; each must match exactly once.
"""
import os
import re
import sys

PATCHES = {
    "vm.zsm": [
        # the core is loaded wherever the 2068 build puts it
        ("\torg\t7000h\t", "\torg\tVMBASE\t"),
        ("param\tequ\t705Ch\t", "param\tequ\tVMBASE+5Ch\t"),
        ("\torg\t7100h\n", "\tdefs\tVMBASE+100h-$\n"),
        # 5C3Ah was BASIC's ERR_NR; BASIC is gone by the time this runs
        ("stub:\tld\ta,8\n\tld\t(5C3Ah),a\n", "stub:\n"),
    ],
    "vmprop.zsm": [
        # Properties in versions 4 and up: a length of 0 in the second size byte
        # means 64, one-byte properties are one byte, and the data comes after
        # both size bytes.  (Czech tests 273-282.)
        ("\tand\t03Fh\t;Size\n", "\tand\t03Fh\n\tjr\tnz,pnv5\n\tld\ta,64\n"),
        ("gpr4:\tld\ta,(psmask)\n\tld\tb,a\t;Property size mask\n\tcall\tpeek64\n\tinc\thl\n"
         "\tand\tb\t;Size = 0 (ie one byte)?\n", "gpr4:\tcall\tpropdat\n"),
        ("ppr4:   ld      a,(psmask)\n        ld      b,a     ;Property size mask\n"
         "        call    peek64\n        inc     hl\n        and     b       ;Size = 0 (ie one byte)?\n",
         "ppr4:\tcall\tpropdat\n"),
        # get_prop_len 0 is 0
        ("\tld\td,a\n\tdec\thl\t;HL -> property ID\n", "\tld\td,a\n\tld\ta,h\n\tor\tl\n\tscf\n\tret\tz\n\tdec\thl\n"),
        ("\tand\td\n\tjr\trprop\n", "\tand\td\n\tjr\tnz,rprop\n\tld\ta,64\n\tjr\trprop\n"),
        ("propnxt:\t\t;get_next_property()\n", """\
propdat:                        ; HL -> property: -> its data, Z if it's one byte
\tcall\tpeek64
\tinc\thl
\tld\tb,a
\tld\ta,(zver)
\tcp\t4
\tld\ta,b
\tjr\tc,pdat3
\tbit\t7,a
\tjr\tnz,pdat2
\tbit\t6,a
\tret
pdat2:\tcall\tpeek64
\tinc\thl
\tand\t3Fh
\tdec\ta
\tret
pdat3:\tand\t0E0h
\tret
;
propnxt:
"""),
    ],
    "vmeops.zsm": [
        # log_shift right lost the top bit, art_shift right filled with the wrong
        # one, and a shift by 0 went round 256 times.  (Czech tests 129-143.)
        ("z_srll:\tadd\thl,hl\n", "z_srll:\tld\ta,c\n\tor\ta\n\tjr\tz,z_srlm\nz_srl0:\tadd\thl,hl\n"),
        ("\tjr\tnz,z_srll\nz_srlm:", "\tjr\tnz,z_srl0\nz_srlm:"),
        ("z_srlr:\tres\t7,h\n\tcall\tabsbc\n", "z_srlr:\tcall\tabsbc\n"),
        ("z_srar:\tsrl\th\n\trr\tl\n\tbit\t6,h\n\tjr\tnz,z_srat\n\tset\t7,h\nz_srat:\tdec\tc\n",
         "z_srar:\tsra\th\n\trr\tl\n\tdec\tc\n"),
        # the save isn't safe until the last write has worked: say so if not
        ("\tld\thl,(rsp)\n\tcall\tZXWRIT\n", "\tld\thl,(rsp)\n\tcall\tZXWRIT\n\tjp\tnc,badsave\n"),
    ],
    # Reading or writing the stack pointer through a variable number works on the
    # top of the stack in place.  (Czech tests 283-339.)
    "vm1ops.zsm": [
        ("\tcall\tget_var\t;HL = value of referenced variable\n",
         "\tpush\taf\n\tcall\tget_var\n\tpop\taf\n\tor\ta\n\tcall\tz,zpush\n"),
    ],
    "vm2ops.zsm": [
        ("\tld\thl,(v_arg2)\t;Value\n\tscf\n\tjp\tput_var\n",
         "\tld\thl,(v_arg2)\nput_ind:\n\tor\ta\n\tjp\tnz,put_var\n\tpush\thl\n\tcall\tzpop\n\tpop\thl\n\tjp\tzpush\n"),
    ],
    "vmvops.zsm": [
        ("\tld\ta,(v_arg1)\t;A = variable number\n\tscf\n\tjp\tput_var\n",
         "\tld\ta,(v_arg1)\n\tjp\tput_ind\n"),
        # get_cursor stores the row, then the column, both counted from 1
        ("\tex\tde,hl\n\tpop\tbc\n\tld\td,0\t;DE = Y\n\tld\tb,0\t;BC = X\n",
         "\tld\tc,l\n\tpop\tde\n\tld\tb,0\n\tld\td,0\n\tinc\tc\n\tinc\te\n"),
    ],
}


def code(line):
    """One line, lower-cased outside quotes, its comment dropped."""
    out, i = "", 0
    while i < len(line):
        c = line[i]
        if c == ";":
            break
        if c == "'" and not re.search(r"\baf$", out):
            j = line.index("'", i + 1)
            out += line[i:j + 1]
            i = j + 1
            continue
        out += c.lower()
        i += 1
    parts = re.split(r"('[^']*')", out)
    return "".join(p if k % 2 else re.sub(r"\b([a-z_]\w*)\$", r"\1_s", p)
                   for k, p in enumerate(parts)).rstrip()


def main():
    out, files = sys.argv[1], sys.argv[2:]
    os.makedirs(out, exist_ok=True)
    for f in files:
        name = os.path.basename(f)
        text = open(f, encoding="latin-1").read().replace("\r", "").replace("\x1a", "")
        for old, new in PATCHES.get(name, []):
            assert text.count(old) == 1, "%s: patch %r matches %d times" % (name, old, text.count(old))
            text = text.replace(old, new)
        with open(os.path.join(out, name), "w") as o:
            lines = [code(l) for l in text.split("\n")]
            # END would stop the assembly before the including file is done
            o.write("\n".join(l for l in lines if l.strip() != "end") + "\n")


if __name__ == "__main__":
    main()
