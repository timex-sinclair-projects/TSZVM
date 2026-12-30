; The two pieces that get a story and the interpreter into place.
; tools/mkgame.py puts them in the files it makes.

        device NOSLOT64K
        include "defs.inc"

; ---------------------------------------------------------------------------
; TS-Pico: USR 32256 from the BASIC loader puts the 8K it has just loaded into
; the next chunk of the dock and compares the two.  0 = it took.
; The 8K is at 8000h, or at A000h when it goes to chunk 4.  The part that runs
; with the dock mapped is also copied to C000h, for the chunks below 8000h:
; this one is in chunk 3.
        org 7E00h
copier: ld hl,.move
        ld de,0C000h
        ld bc,.end-.move
        ldir
        ld a,(.count)
        and 7
        ld b,a
        rrca
        rrca
        rrca
        ld d,a
        ld e,0                  ; where it goes
        ld h,80h                ; where it is
        cp h
        jr nz,.a
        ld h,0A0h
.a:     ld l,e
        ld a,1
        inc b
        jr .in
.sh:    rlca
.in:    djnz .sh                ; A = the chunk's bit in F4h
        ld bc,2000h
        bit 7,d
        jr z,.low
        call .move
        jr .done
.low:   call 0C000h
.done:  ld hl,.count
        inc (hl)
        ret                     ; BC = 0, or not
.move:  di                      ; no stack from here to EI
        out (PHSR),a
        ldir
        ld a,h
        sub 20h
        ld h,a
        ld a,d
        sub 20h
        ld d,a
        ld bc,2000h
.cmp:   ld a,(de)
        cp (hl)
        jr nz,.x
        inc hl
        inc de
        dec bc
        ld a,b
        or c
        jr nz,.cmp
.x:     xor a
        out (PHSR),a
        ei
        ret
.end:
.count: db 0
        savebin "build/copier.bin",copier,$-copier

; ---------------------------------------------------------------------------
; Cartridge: an AROS in dock chunks 4-6 that starts by itself, moves the
; interpreter to the same addresses in HOME RAM and runs it.  The interpreter
; follows at 8100h.
        org 8000h
        db 2,2                  ; machine code, an AROS
        dw .start
        db 8Fh                  ; chunks 4, 5 and 6 are the cartridge's
        db 1                    ; start at once
        dw 0
.start: di
        ld sp,8000h
        ld hl,.mover
        ld de,7E00h
        ld bc,moverlen
        ldir
        ld hl,8100h
        exx
        ld de,ZJT
        exx
        ld b,(IMAGELEN+2047)/2048
        jp 7E00h
.mover: phase 7E00h
mv:     ld a,70h
        out (PHSR),a
        push bc
        ld de,BOUNCE
        ld bc,2048
        ldir
        xor a
        out (PHSR),a
        exx
        ld hl,BOUNCE
        ld bc,2048
        ldir
        exx
        pop bc
        djnz mv
        jp VMBASE
moverlen equ $-mv
        dephase
        assert $ <= 8100h
        ds 8100h-$,0
        savebin "build/boot.bin",8000h,100h
