; The 512 x 192 screen: 24 lines of 64 characters, drawn with the ROM's font.
; There are no attributes in this mode: one ink for the whole screen, its
; paper the complement.  The windows behave as in the Spectrum version.

ROMFONT equ 3D00h-256

zver:   db 0
vmode:  db DEFMODE              ; what port FFh was last given
lwtop:  db 0                    ; first line of the lower window
scrls:  db 1                    ; lines to go before [MORE]
lwx:    db 0                    ; lower window's cursor (x, then y)
lwy:    db 0
uwx:    db 0                    ; upper window's
uwy:    db 0
cwin:   db 1                    ; 1 = lower
wrapped: db 0                   ; the last character moved to a new line
hvf:    db 0                    ; reverse
bof:    db 0                    ; bold
itf:    db 0                    ; italic, drawn as underline
cfont:  db 1

cls1:   xor a
        ld b,WINH
.l:     push af
        push bc
        call zapln
        pop bc
        pop af
        inc a
        djnz .l
        scf
        ret

; HL = address of line A's top left cell in display file 1.
lineadd:
        ld l,a
        and 18h
        or 40h
        ld h,a
        ld a,l
        rrca
        rrca
        rrca
        and 0E0h
        ld l,a
        ret

; Clear line A.  Uses AF, BC, HL.
zapln:  call lineadd
        call .file
        set 5,h
.file:  push hl
        ld c,8
.s:     ld b,8
        push hl
        xor a
.b:     ld (hl),a
        inc l
        ld (hl),a
        inc l
        ld (hl),a
        inc l
        ld (hl),a
        inc l
        djnz .b
        pop hl
        inc h
        dec c
        jr nz,.s
        pop hl
        ret

; Move the lines below A up one, and clear the last.
scrl_n: cp WINH-1
        jr nc,.last
        ld b,a
        ld a,WINH-1
        sub b
.l:     push af                 ; lines to move
        push bc
        ld a,b
        call lineadd
        ex de,hl
        ld a,b
        inc a
        call lineadd
        call .file
        set 5,h
        set 5,d
        call .file
        pop bc
        inc b
        pop af
        dec a
        jr nz,.l
.last:  ld a,WINH-1
        jp zapln
.file:  push hl
        push de
        ld a,8
.s:     push hl
        push de
        dup 32
        ldi
        edup
        pop de
        pop hl
        inc h
        inc d
        dec a
        jr nz,.s
        pop de
        pop hl
        ret

; Address of the cell at line D, column E -> HL.  Uses A.
celladd:
        ld a,d
        call lineadd
        ld a,e
        srl a
        jr nc,.even
        set 5,h
.even:  add a,l
        ld l,a
        ret

; Draw character A at line D, column E in the current style.
; Keeps BC, DE.
putch:  push bc
        push de
        push af
        call celladd
        pop af
        push hl
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,ROMFONT
        ld a,(cfont)
        cp 3
        jr nz,.f
        ld de,font3-256
.f:     add hl,de
        ex de,hl
        pop hl
        ld a,(hvf)
        neg                     ; 0, or FFh for reverse
        ld c,a
        ld a,(bof)
        or a
        jr nz,.bold
        ld b,8
.p:     ld a,(de)
        xor c
        ld (hl),a
        inc de
        inc h
        djnz .p
        jr .ul
.bold:  ld b,8
.q:     push bc
        ld a,(de)
        ld b,a
        rrca
        and 7Fh
        or b
        pop bc
        xor c
        ld (hl),a
        inc de
        inc h
        djnz .q
.ul:    ld a,(itf)
        or a
        jr z,.x
        dec h
        ld a,c
        cpl
        ld (hl),a
.x:     pop de
        pop bc
        ret

; Reverse the cell at line D, column E.  Keeps BC, DE.
invcell:
        push bc
        call celladd
        ld b,8
.i:     ld a,(hl)
        cpl
        ld (hl),a
        inc h
        djnz .i
        pop bc
        ret

; ---------------------------------------------------------------------------
; Printing

; ZXZCHR: character HL to stream A.  Carry clear only for the printer.
zchr1:  cp 1
        jr z,.scr
        cp 2
        scf
        ret nz
        and a                   ; no transcripts
        ret
.scr:   ld a,l
; A = a ZSCII character for the current window.
out1:   cp 13
        jr nz,.char
        ld a,(wrapped)          ; the line is already finished
        or a
        jp z,newline
        xor a
        ld (wrapped),a
        scf
        ret
.char:  cp 7
        jp z,chime
        cp 32
        jr c,.no
        cp 127
        jr c,.plain
        sub 155                 ; accented letters and so on
        jr c,.q
        cp 224-155
        jr nc,.q
        ld l,a
        ld h,0
        add hl,hl
        ld bc,stdtrans
        add hl,bc
        ld a,(hl)
        inc hl
        ld l,(hl)
        inc l
        dec l
        jr z,outg
        push hl
        call outg
        pop hl
        ld a,l
        jr outg
.q:     ld a,'?'
        jr outg
.no:    scf
        ret
.plain: cp '`'                  ; the ROM has a pound sign there
        jr nz,outg
        ld a,(cfont)
        cp 3
        ld a,'`'
        jr z,outg
        ld a,"'"
; A = a character of the font.
outg:   ld c,a
        xor a
        ld (wrapped),a
        ld hl,lwx
        ld a,(cwin)
        or a
        jr nz,.w
        ld hl,uwx
.w:     ld e,(hl)
        inc hl
        ld d,(hl)
        ld a,d
        cp WINH
        jr c,.yok
        ld d,WINH-1
.yok:   ld a,e
        cp WINW
        jr c,.xok
        ld e,WINW-1
.xok:   ld a,c
        push hl
        push de
        call putch
        pop de
        pop hl
        dec hl
        inc e
        ld (hl),e
        ld a,e
        cp WINW
        ret c
        call newline
        ld a,1
        ld (wrapped),a
        scf
        ret

newline:
        ld a,(cwin)
        or a
        jr z,.up
        xor a
        ld (lwx),a
        ld a,(scrls)
        or a
        call z,more
        dec a
        ld (scrls),a
        ld a,(lwy)
        inc a
        ld (lwy),a
        cp WINH
        ret c
        ld a,WINH-1
        ld (lwy),a
        ld a,(lwtop)
        call scrl_n
        scf
        ret
.up:    xor a
        ld (uwx),a
        ld a,(uwy)
        inc a
        cp WINH
        jr c,.u1
        ld a,WINH-1
.u1:    ld (uwy),a
        scf
        ret

; A full window of text: a block in the corner, until a key.
more:   push de
        ld de,(WINH-1)*256+WINW-1
        call invcell
        call waitkey
        call invcell
        pop de
; Lines until the next one -> scrls; A = that + 1.
res_more:
        push hl
        ld hl,lwtop
        ld a,WINH-1
        sub (hl)
        jr nc,.r
        xor a
.r:     ld (scrls),a
        pop hl
        inc a
        ret

chime:  push bc
        push de
        ld de,0C28h
        call beep
        pop de
        pop bc
        scf
        ret

print0: ld a,(hl)               ; 0-terminated text at HL
        or a
        ret z
        inc hl
        push hl
        call out1
        pop hl
        jr print0

print7: ld a,(hl)               ; text whose last character has bit 7 set
        push af
        push hl
        and 7Fh
        call out1
        pop hl
        pop af
        inc hl
        rla
        jr nc,print7
        ret

; ZXFDOS: a few CP/M-like calls the core uses for messages.
fdos1:  ld a,c
        cp 9
        jr z,.str
        cp 6
        jr z,.dir
        cp 2
        jr z,.out
        cp 1
        jr nz,.bad
        call waitkey
        push af
        call out1
        pop af
        scf
        ret
.out:   ld a,e
        call out1
        scf
        ret
.dir:   ld a,e
        cp 0FDh
        jr c,.out
        jr z,.wait
        cp 0FEh
        jr z,.poll
        call getkey             ; FF: a key or 0
        scf
        ret
.wait:  call waitkey
        scf
        ret
.poll:  ld a,(keyin)
        ld hl,keyout
        sub (hl)
        scf
        ret z
        ld a,1
        ret
.str:   ld a,(de)
        inc de
        cp '$'
        scf
        ret z
        cp 10
        jr z,.str
        push de
        call out1
        pop de
        jr .str
.bad:   ld hl,m_nofn
        and a
        ret
m_nofn: dc "bad console call"

; ---------------------------------------------------------------------------
; Windows

; ZXERAW: erase window A.
eraw1:  cp 0FFh
        jr z,erall
        cp 0FEh
        jr z,.both
        or a
        jr z,.lower
        dec a
        jr z,.upper
        ld hl,m_badwin
        and a
        ret
.both:  call cls1
        call .uhome
        jr .lhome
.upper: ld a,(lwtop)
        or a
        jr z,.uhome
        ld b,a
        xor a
        call zaplns
.uhome: ld hl,0
        ld (uwx),hl
        xor a
        ld (wrapped),a
        scf
        ret
.lower: ld a,(lwtop)
        ld b,a
        ld a,WINH
        sub b
        jr z,.lhome
        jr c,.lhome
        ld b,a
        ld a,(lwtop)
        call zaplns
.lhome: ld hl,(lwtop-1)         ; H = the window's first line
        ld a,(zver)
        cp 5
        jr nc,.v5
        ld h,WINH-1             ; before version 5, its last
.v5:    ld l,0
        ld (lwx),hl
        xor a
        ld (wrapped),a
        call res_more
        scf
        ret
m_badwin: dc "bad ERASE_WINDOW"

zaplns: push af                 ; B lines from A
        push bc
        call zapln
        pop bc
        pop af
        inc a
        djnz zaplns
        ret

erall:  xor a                   ; no upper window, all clear
        ld (lwtop),a
        inc a
        ld (cwin),a
        jr eraw1.both

; ZXSWND: the upper window gets A lines.
swnd1:  cp WINH
        jr c,.ok
        ld a,WINH
.ok:    ld (lwtop),a
        ld b,a
        call res_more
        ld a,(lwy)
        cp b
        jr nc,.low
        ld a,b
        cp WINH
        jr c,.set
        ld a,WINH-1
.set:   ld (lwy),a
.low:   ld a,(uwy)
        cp b
        ccf
        jr nc,.x
        ld hl,0
        ld (uwx),hl
.x:     scf
        ret

; ZXUWND: print in window A (0 lower, 1 upper).
swnd2:  and 1
        xor 1
        ld (cwin),a
        scf
        ret nz
        ld (wrapped),a
        ld hl,0
        ld (uwx),hl
        scf
        ret

; ZXSTYL: 0 roman, 1 reverse, 2 bold, 4 italic, 8 fixed pitch.
styl1:  ld c,a
        and 1
        ld (hvf),a
        ld a,c
        and 2
        ld (bof),a
        ld a,c
        and 4
        ld (itf),a
        scf
        ret

; ZXSCUR: line B, column C, from 1, in the current window.
scur1:  bit 7,c                 ; -1, -2: cursor off, on
        scf
        ret nz
        bit 7,b
        ret nz
        xor a
        ld (wrapped),a
        cp c
        jr z,.c0
        dec c
.c0:    cp b
        jr z,.b0
        dec b
.b0:    ld a,c
        cp WINW
        jr c,.c1
        ld c,WINW-1
.c1:    ld a,(cwin)
        or a
        ld a,b
        jr z,.up
        ld a,(lwtop)
        add a,b
        call .lim
        ld (lwx),bc
        ld a,WINH-1             ; as many lines as fit below it
        sub b
        ld (scrls),a
        scf
        ret
.up:    call .lim
        ld (uwx),bc
        scf
        ret
.lim:   cp WINH
        jr c,.l1
        ld a,WINH-1
.l1:    ld b,a
        ret

; ZXSFNT: font A -> A = the font before, or 0 if there is no such font.
sfnt1:  cp 1
        jr z,.ok
        cp 3
        jr z,.ok
        cp 4
        jr z,.ok
        xor a
        ret
.ok:    ld hl,cfont
        ld c,(hl)
        ld (hl),a
        ld a,c
        ret

; ZXGETX: L = column, H = columns left, A = width.  Keeps DE.
getx1:  ld hl,(uwx)
        ld a,(cwin)
        or a
        jr z,.u
        ld hl,(lwx)
.u:     ld a,WINW
        sub l
        ld h,a
        ld a,WINW
        scf
        ret

; ZXGETY: L = line
gety1:  ld hl,(uwx)
        ld a,(cwin)
        or a
        jr z,.u
        ld hl,(lwx)
        ld a,(lwtop)            ; the window's own lines
        ld l,a
        ld a,h
        sub l
        ld h,a
.u:     ld l,h
        ld h,0
        scf
        ret

; ZXERAL: erase to the end of the line.
eral1:  call getx1
        ld b,h
        ld e,l
        push de
        call gety1
        ld a,(cwin)
        or a
        ld a,l
        jr z,.u
        ld a,(lwtop)
        add a,l
.u:     pop de
        ld d,a
        ld a,b
        or a
        scf
        ret z
        ld hl,(hvf)             ; plain spaces: hvf, bof
        push hl
        ld a,(itf)
        push af
        xor a
        ld (hvf),a
        ld (itf),a
.l:     ld a,' '
        call putch
        inc e
        djnz .l
        pop af
        ld (itf),a
        pop hl
        ld (hvf),hl
        scf
        ret

; ZXBFIT: B letters and C separators are about to be printed.
; A = 0 all fit, 1 only the letters do, 2 not even they.
bfit1:  call getx1
        ld a,b
        add a,c
        cp h
        ld a,0
        ret c
        ret z
        ld a,b
        cp h
        ld a,1
        ret c
        ret z
        inc a
        ret

; ZXSTRM: stream A opened, or closed if negative.
strm1:  cp 2
        scf
        ret nz
        ld hl,m_noprt
        and a
        ret
m_noprt: dc "[No transcript in this version.]"

stdtrans:                       ; 155-223, one or two characters each
        db "aeoeueAeOeUess>><<"
        db "e",0,"i",0,"y",0,"E",0,"I",0
        db "a",0,"e",0,"i",0,"o",0,"u",0,"y",0
        db "A",0,"E",0,"I",0,"O",0,"U",0,"Y",0
        db "a",0,"e",0,"i",0,"o",0,"u",0
        db "A",0,"E",0,"I",0,"O",0,"U",0
        db "a",0,"e",0,"i",0,"o",0,"u",0
        db "A",0,"E",0,"I",0,"O",0,"U",0
        db "a",0,"A",0,"o",0,"O",0
        db "a",0,"n",0,"o",0,"A",0,"N",0,"O",0
        db "aeAE","c",0,"C",0,"ththThTh"
        db 96,0,"oeOE","!",0,"?",0
        assert $-stdtrans == 69*2

font3:  include "font3.inc"
        ds font3+96*8-$,0
