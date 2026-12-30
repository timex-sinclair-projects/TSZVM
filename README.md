# TSZVM

ZXZVM, John Elliott's Z-machine interpreter for the Spectrum +3, ported to the Timex/Sinclair 2068. It plays Infocom and Inform story files (versions 3, 4, 5 and 8) in 64 columns.

There are two ways to run a game:

| | TS-Pico v2 | 2068 PicoCart |
|---|---|---|
| File | `game.tap` | `game.dck` |
| Largest story | 512K | 320K (256K if it has more than 32K of dynamic memory and RESTART is to work) |
| Needs | TS-Pico ROM and firmware 2.4 or later | the `claude/picocart-dock-banks` firmware |
| Saved games | files on the TS-Pico's card | cassette |

**So far this has only run in emulation. Neither version has been tried on a real 2068.** See [Testing](#testing).

## Making a game

You need Python 3 and [sjasmplus](https://github.com/z00m128/sjasmplus).

```
python3 tools/mkgame.py zork1.z3
```

This writes `zork1.tap` and `zork1.dck` in the current folder. `--tspico` or `--picocart` makes only one, `-o` names it, and `--title` sets the title shown while a tape loads.

### On a TS-Pico

Copy the `.tap` to the card, then:

```
LOAD "tpi:zork1.tap"
LOAD ""
```

The story goes into the TS-Pico's SRAM dock slots, from slot 0 up. **Whatever was in those slots is overwritten.** The last slot (7) holds a clean copy of the story's dynamic memory for RESTART. A story over 448K uses that slot itself, and then RESTART just ends the game.

If loading stops with report T or J, the TS-Pico missed the start of a block: start again from the first `LOAD`.

### On a PicoCart

Install firmware built from the `claude/picocart-dock-banks` branch of 2068PicoCart, copy the `.dck` to the cart's drive, and switch the 2068 off and on.

## Playing

| Key | |
|---|---|
| CAPS SHIFT+0 | delete |
| CAPS SHIFT+5, 8 | move along the line |
| CAPS SHIFT+6, 7 | change the ink colour |
| CAPS SHIFT+1 | ESC: give up a save or restore |
| both shifts + a digit | function keys |

A solid block in the bottom right corner means there is more text: press a key.

SAVE and RESTORE ask for a name. On a TS-Pico, `.sav` is added if the name has no dot. A saved game only loads into the story it came from.

A turn takes 2 to 4 seconds in Zork I, 2 to 13 in Curses, and 9 to 23 in Anchorhead (all on the emulated 2068). Anchorhead is much slower because it is over 500K and changes slots all the time.

Not supported: transcripts to a printer, UNDO, colours chosen by the story, sound beyond beeps, version 6.

## How it works

- `upstream/` is ZXZVM 1.12, unchanged.
- `tools/convert.py` turns its Z-machine core into sjasmplus source and applies the fixes below.
- `src/` is new: the 2068 screen (512 x 192), keyboard, files and memory. The core calls it through ZXZVM's own jump table.
- The first 64K of the story sits in the dock bank at its own addresses, so reading it needs no copying. The rest is read in 512-byte pieces into a cache of 19.
- On a TS-Pico, `tpi:dock` changes the slot. On a PicoCart, writing `$B0`+n to `$FFFF` in the dock does.

### Bugs fixed in ZXZVM's core

- Properties in version 4 and later: one-byte properties and sizes given in the second size byte. `get_prop_len 0` is 0.
- `log_shift` and `art_shift`, including a shift by 0.
- `load`, `store` and `pull` with the stack as the variable work on its top value in place.
- `get_cursor` gives the row first and counts from 1.
- A save that fails on its last write is reported.

## Testing

`test/` runs games on a headless 2068 built on TSRun (`../TSRun`, or set `TSRUN`):

```
node test/play.mjs zork1.dck "open mailbox" "read leaflet"
node test/tape.mjs zork1.dck
```

Checked in emulation:

- The Czech test suite (version 5): 406 passed, 0 failed.
- PicoCart version: Zork I and Curses play. In Zork I, cassette save and restore, RESTART and QUIT work.
- TS-Pico version, with the real 2.4 ROM and the real firmware running on a computer: Zork I, Curses and Anchorhead load from the `.tap`. Zork I, Curses and Anchorhead play, save and restore, and Zork I and Curses restart. The dock slots themselves were simulated.
- PicoCart firmware: its loader and bus code ran on a computer against the real `.dck` files.

Not checked:

- Anything on real hardware: bank switch timing, `tpi:dock` speed, video and cassette.
- Timed input, function keys, character graphics (font 3), and stories of versions 4 and 8 other than Anchorhead.

Interrupts are off while the dock is read, so in heavy work the story's clock can run a little slow.

## Licence

GPL version 2 or later, like ZXZVM: see `COPYING`. ZXZVM is by John Elliott, with work by Garry Lancaster: <https://www.seasip.info/ZX/zxzvm.html>. If you pass a game file on, the GPL asks you to offer this source with it. The stories have their own licences.
