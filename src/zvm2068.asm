; TSZVM -- the TS2068 front end for ZXZVM.
;
;    Copyright (C) 2026  David Anderson
;    Based on the Spectrum +3 front end of ZXZVM 1.12,
;    Copyright (C) 1998-9,2006,2016  John Elliott <seasip.webmaster@gmail.com>
;
;    This program is free software; you can redistribute it and/or modify
;    it under the terms of the GNU General Public License as published by
;    the Free Software Foundation; either version 2 of the License, or
;    (at your option) any later version.  See the file COPYING.
;
; The machine-independent core (vm*.zsm) calls this file through the jump
; table at ZJT; upstream/in_zxzvm.inc documents every entry.  The core is
; assembled on its own (src/core.asm) to run at VMBASE and tools/build.py
; joins the two.
;
; HOME RAM
;   4000-57FF  display file 1 (even columns)
;   5800-5FFF  BOUNCE: 2K, for copies whose two ends share a chunk
;   6000-77FF  display file 2 (odd columns)
;   7800-7FFF  copies of the dock routines, buffers, the Z80 stack
;   8000-      this file, then the core at VMBASE
;   CACHE-     story cache, 512-byte lines, up to CACHE_END
;   -FCFF      the Z-machine's stacks (the core puts them under ZXTMEM)
;   FDFD-FF00  interrupt vector and its table
; DOCK
;   the story's first 64K, each byte at its own Z-machine address.

        device NOSLOT64K
        include "defs.inc"

        org ZJT
        jp init1                ; 00 initialise
        jp exit1                ; 03 leave
        jp cls1                 ; 06 clear screen
        jp peek1                ; 09 byte at EHL
        jp poke1                ; 0C store A at HL
        jp peek64               ; 0F byte at HL
        jp peekw                ; 12 word at EHL
        jp ipeekw               ; 15 word at EHL, EHL += 2
        jp fdos1                ; 18 console calls
        jp ihdr1                ; 1B story header
        jp tmem1                ; 1E top of memory
        jp eraw1                ; 21 erase window
        jp zchr1                ; 24 print a character
        jp swnd1                ; 27 split window
        jp swnd2                ; 2A select window
        jp styl1                ; 2D text style
        jp scur1                ; 30 set cursor
        jp lineinp              ; 33 read a line
        jp rchar                ; 36 read a key
        jp yes                  ; 39 colours: not in 64 columns
        jp sfnt1                ; 3C font
        jp rndi1                ; 3F random seed
        jp getx1                ; 42 cursor column
        jp gety1                ; 45 cursor row
        jp strm1                ; 48 output stream
        jp eral1                ; 4B erase to end of line
        jp snd1                 ; 4E sound
        jp rst1                 ; 51 restart
        jp f_name               ; 54 ask for a file name
        jp f_open               ; 57 open
        jp f_close              ; 5A close
        jp f_read               ; 5D read
        jp f_write              ; 60 write
        jp f_rmem               ; 63 read into Z-memory
        jp f_wmem               ; 66 write from Z-memory
        jp vrfy1                ; 69 checksum
        jp bfit1                ; 6C does a word fit?
        ret                     ; 6F give up the CPU: no
        nop
        nop
        ret                     ; 72 debug breakpoint: no
        nop
        nop
        ld a,4                  ; 75 interface version
        ret
        ret                     ; 78 flush output: nothing buffered
        nop
        nop

yes:    scf
        ret

; ---------------------------------------------------------------------------
; Filled in by the packager (tools/mkgame.py).
        assert $ <= ZJT+80h
        ds ZJT+80h-$,0
cfg_backend: db BK_TSPICO       ; 0 which bank switch: BK_*
cfg_first:   db 0               ; 1 the bank holding the story's first 64K
cfg_prist:   db 0FFh            ; 2 the bank with the untouched dynamic memory
cfg_boot:    db 0               ; 3 the bank to leave selected on exit
cfg_dyn:     dw 0               ; 4 size of dynamic memory (header 0Eh)
cfg_dynsum:  dw 0               ; 6 sum of its bytes from 40h on
cfg_name:    db "game",0        ; 8 default save name, 0-terminated, 8 max
             ds ZJT+0A0h-$,0

        include "dock.asm"
        include "screen.asm"
        include "input.asm"
        include "files.asm"
        include "tspico.asm"
        include "tape.asm"

; ---------------------------------------------------------------------------
; Start and stop

init1:  di                      ; from the loader, or the cartridge's boot code
        xor a
        out (PHSR),a
        pop hl                  ; the core has only its return address on the stack
        ld sp,STACKTOP
        push hl
        ld hl,altimg            ; the copies that stand in for this file while
        ld de,ALTBASE           ; chunk 4 shows the dock
        ld bc,altlen
        ldir
        ld hl,IMTAB
        ld de,IMTAB+1
        ld bc,256
        ld (hl),high IMVEC
        ldir
        ld a,0C3h
        ld (IMVEC),a
        ld hl,isr
        ld (IMVEC+1),hl
        ld a,high IMTAB
        ld i,a
        im 2
        call masks
        call cinit
        ld hl,keyold
        ld b,16
        xor a
.k:     ld (hl),a
        inc hl
        djnz .k
        call cls1
        ld a,DEFMODE
        ld (vmode),a
        out (PSCLD),a
        ei
        ld a,(cfg_first)
        ld (curbank),a          ; the loader leaves something else selected
        call selforce
        ld a,(cfg_prist)
        inc a
        scf
        ret z
        ld a,(cfg_backend)      ; a cartridge comes with its clean copy, and may
        cp BK_PICOCART          ; have been played since it was powered up
        jr z,.cart
        call save_dyn
        jr .ok
.cart:  call restore_dyn
.ok:    scf
        ret

exit1:  jr c,reboot             ; the story ended and the core has said so
        ei
        push hl
        ld hl,(WINH-1)*256
        ld (lwx),hl             ; bottom line
        ld a,1
        ld (cwin),a
        xor a
        ld (hvf),a
        ld hl,m_fatal
        call print0
        pop hl
        call print7
        call newline
        call flushkb
        call waitkey
reboot: call selboot
        di
        im 1
        xor a
        ld i,a
        out (PHSR),a
        out (PSCLD),a
        jp 0
m_fatal: db 13,"TSZVM stopped: ",0

tmem1:  ld hl,ZTOP
        ret

rndi1:  ld a,r
        ld d,a
        ld a,(frames)
        ld e,a
        ld a,(frames+1)
        xor d
        ld d,a
        ret

; Restart: put dynamic memory back, keep the two bytes of Flags 2.
rst1:   ld a,(cfg_prist)
        inc a
        jr z,.cant
        ld hl,10h
        call peek64
        ld b,a
        inc l
        call peek64
        ld c,a
        push bc
        call restore_dyn
        pop bc
        ld hl,10h
        ld a,b
        call poke1
        inc l
        ld a,c
        call poke1
        ld a,1
        ld (cfont),a
        xor a
        ld (hvf),a
        ld (itf),a
        ld (bof),a
        scf
        ret
.cant:  ld hl,m_norst
        and a
        ret
m_norst: dc "no room to RESTART; load the game again"

; The story's header.
ihdr1:  ld hl,0
        call peek64
        ld (zver),a
        cp 3
        jr z,.v3
        cp 4
        jr z,.v4
        cp 5
        jr z,.v4
        cp 8
        jr z,.v4
        ld hl,m_badver
        and a
        ret
.v3:    ld l,1
        call peek64
        and 8Fh                 ; status line yes, fixed pitch
        or 20h                  ; split screen
        jr .f1
.v4:    ld l,1
        ld a,9Ch                ; timed input, fixed space, italic, bold
.f1:    call poke1
        ld l,10h
        call peek64
        and 0FEh                ; no menus
        call poke1
        inc l
        call peek64
        and 43h                 ; no pictures, undo, mouse, sound
        call poke1
        ld de,scrset
        ld l,20h
        ld b,8
.s:     ld a,(de)
        inc de
        call poke1
        inc l
        djnz .s
        ld a,(zver)
        cp 5
        jr c,.ok
        ld l,2Ch
        ld a,9                  ; white paper
        call poke1
        inc l
        ld a,2                  ; black ink
        call poke1
.ok:    scf
        ret
scrset: db WINH,WINW,0,WINW,0,WINH,1,1
m_badver: dc "this story's version isn't 3, 4, 5 or 8"

snd1:   ld a,h
        or a
        ret nz
        ld a,l
        ld de,0C28h             ; 1: high beep
        dec a
        jr z,beep
        dec a
        ret nz                  ; 3 and up: samples
        ld de,0650h             ; 2: low beep
beep:   ld c,d                  ; D = length, E = pitch
.o:     ld b,16
.w:     ld a,b
        and 1
        rlca
        rlca
        rlca
        rlca
        or 8
        out (0FEh),a
        ld a,e
.d:     dec a
        jr nz,.d
        djnz .w
        dec c
        jr nz,.o
        ret

; ---------------------------------------------------------------------------
; Copies of the dock routines, assembled to run at ALTBASE
altimg:
        phase ALTBASE
        DOCKCODE alt
        dephase
altlen  equ $-altimg
        assert ALTBASE+altlen <= VARS

codeend:
        assert $ <= VMBASE
        display "front end ends at ",/H,$," of ",/H,VMBASE
        savebin "build/front.bin",ZJT,$-ZJT
