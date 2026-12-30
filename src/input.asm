; Keyboard and line input.  BASIC and its interrupt routine are gone, so this
; scans the matrix itself, 60 times a second.

frames: dw 0
keyin:  db 0                    ; ring indexes, 0-15
keyout: db 0
rptkey: db 0                    ; code repeating, 0 none
rptrow: db 0                    ; where its key is: offset in keyold...
rptbit: db 0                    ; ...and mask
rptcnt: db 0

KDELAY  equ 30                  ; frames before a key repeats, and between
KRATE   equ 3

isr:    push af
        push bc
        push de
        push hl
        ld hl,(frames)
        inc hl
        ld (frames),hl
        ld hl,keyold            ; B = row select, pressed keys are 1s here
        ld b,0FEh
.row:   ld c,0FEh
        in a,(c)
        cpl
        and 1Fh
        ld d,a                  ; D = pressed now
        ld e,(hl)               ; pressed last time
        ld (hl),a
        set 3,l
        ld a,(hl)               ; the time before that: rides out bounce
        ld (hl),e
        res 3,l
        or e
        cpl
        and d
        call nz,.new
        inc l
        rlc b
        jr c,.row
        ld a,(rptkey)
        or a
        jr z,.out
        ld a,(rptrow)
        ld l,a
        ld a,(rptbit)
        and (hl)
        jr nz,.held
        ld (rptkey),a           ; let go
        jr .out
.held:  ld hl,rptcnt
        dec (hl)
        jr nz,.out
        ld (hl),KRATE
        ld a,(rptkey)
        call .put
.out:   pop hl
        pop de
        pop bc
        pop af
        ei
        reti

.new:   push bc                 ; A = newly pressed keys in the row at HL
        push hl
        ld b,a
        ld a,l
        sub low keyold
        ld e,a                  ; row
        add a,a
        add a,a
        add a,e
        ld c,a                  ; its first key's number
        ld d,1                  ; mask
.bit:   srl b
        jr nc,.nx
        push bc
        push hl
        push de
        call .key
        pop de
        pop hl
        pop bc
.nx:    inc c
        sla d
        ld a,b
        or a
        jr nz,.bit
        pop hl
        pop bc
        ret

.key:   push hl                 ; key C, at row HL mask D
        xor a                   ; the two shifts, read directly: their rows
        ld b,0FEh               ; may not have been scanned yet
        push bc
        ld c,0FEh
        in a,(c)
        cpl
        and 1                   ; CAPS SHIFT
        ld e,a
        ld b,7Fh
        in a,(c)
        cpl
        and 2                   ; SYMBOL SHIFT
        or e
        pop bc
        ld b,0                  ; 0 plain, 1 caps, 2 symbol, 3 both
        ld hl,keymap
        ld e,a
        or a
        jr z,.look
.tab:   push de
        ld de,40
        add hl,de
        pop de
        dec a
        jr nz,.tab
.look:  add hl,bc
        ld a,(hl)
        pop hl
        or a
        ret z
        ld (rptkey),a
        ld e,a
        ld a,l
        ld (rptrow),a
        ld a,d
        ld (rptbit),a
        ld a,KDELAY
        ld (rptcnt),a
        ld a,e
.put:   ld c,a
        ld a,(keyin)
        ld e,a
        inc a
        and 15
        ld hl,keyout
        cp (hl)
        ret z                   ; full
        ld (keyin),a
        ld d,0
        ld hl,keyring
        add hl,de
        ld (hl),c
        ret

; Codes: 8 left, 9 right, 10 down, 11 up, 12 delete, 13 enter, 27 escape,
; 133-141 function keys 1-9 (both shifts and a digit).
keymap: db 0,"zxcv","asdfg","qwert","12345","09876","poiuy",13,"lkjh"," ",0,"mnb"
        db 0,"ZXCV","ASDFG","QWERT",27,0,0,0,8,12,0,9,11,10,"POIUY",13,"LKJH"," ",0,"MNB"
        db 0,":",96,"?/","~|",92,"{}",0,0,0,"<>","!@#$%","_)('&",34,59,0,"][",13,"=+-^"," ",0,".,*"
        db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,133,134,135,136,137,0,141,140,139,138
        db 0,0,0,0,0,13,0,0,0,0," ",0,0,0,0
        assert $-keymap == 160

getkey: push hl                 ; next key, or 0.  Keeps BC, DE, HL
        push de
        ld a,(keyout)
        ld hl,keyin
        cp (hl)
        jr z,.none
        ld e,a
        inc a
        and 15
        ld (keyout),a
        ld d,0
        ld hl,keyring
        add hl,de
        ld a,(hl)
        jr .x
.none:  xor a
.x:     pop de
        pop hl
        ret

waitkey: call getkey
        or a
        ret nz
        halt
        jr waitkey

flushkb: ld a,(keyin)
        ld (keyout),a
        ret

; A key with a time limit: DE = tenths of a second, 0 = for ever.
timev:  dw 0                    ; frames left
oframe: db 0
initime:
        push hl
        ld h,d
        ld l,e
        add hl,hl
        add hl,de
        add hl,hl               ; 6 frames to a tenth
        ld (timev),hl
        ld a,(frames)
        ld (oframe),a
        pop hl
        ret
rchar1: call getkey             ; A = the key, or 0 when time is up
        or a
        ret nz
        halt
        push hl
        ld hl,oframe
        ld a,(frames)
        cp (hl)
        jr z,.go
        ld (hl),a
        ld hl,(timev)
        ld a,h
        or l
        jr z,.go
        dec hl
        ld (timev),hl
        ld a,h
        or l
        jr z,.up
.go:    pop hl
        jr rchar1
.up:    pop hl
        ret

; ZXRCHR
rchar:  call initime
        call res_more
        call rchar1
        or a
        ret z
        ld hl,.tab              ; cursor keys and delete, as ZSCII has them
        ld b,5
.t:     cp (hl)
        inc hl
        jr z,.hit
        inc hl
        djnz .t
        ret
.hit:   ld a,(hl)
        ret
.tab:   db 12,8, 8,131, 9,132, 11,129, 10,130

; ---------------------------------------------------------------------------
; Line editor.  Text in linebuf; the start cell in edpos.
edpos:  dw 0                    ; x, then y
edmax:  db 0
edlen:  db 0
edcur:  db 0

; Edit until ENTER (A = 13), ESC (27) or time up (0).
edit:   call edshow
.key:   call edcurs
        call rchar1
        push af
        call edcurs
        pop af
        or a
        ret z
        cp 13
        ret z
        cp 27
        jr z,.esc
        cp 32
        jr c,.ctl
        cp 127
        jp nc,.key
        ld c,a                  ; insert it
        ld a,(edlen)
        ld hl,edmax
        cp (hl)
        jr nc,.full
        ld b,a
        ld a,(edcur)
        ld l,a
        ld h,high linebuf
        set 7,l                 ; linebuf starts at xx80h
.ins:   ld a,l
        and 7Fh
        cp b
        jr nc,.put
        ld a,(hl)
        ld (hl),c
        ld c,a
        inc l
        jr .ins
.put:   ld (hl),c
        ld hl,edlen
        inc (hl)
        inc hl
        inc (hl)
        jr edit
.full:  call chime
        jp .key
.esc:   ld a,(edesc)
        or a
        ld a,27
        ret nz
        jp .key
.ctl:   ld hl,edcur
        cp 12
        jr z,.del
        cp 8
        jr z,.left
        cp 9
        jr z,.right
        cp 10
        jr z,.ink
        cp 11
        jp nz,.key
        ld b,8                  ; up: the next ink, down: the one before
        jr .ink1
.ink:   ld b,38h
.ink1:  ld a,(vmode)
        add a,b
        and 3Fh
        ld (vmode),a
        out (PSCLD),a
        jp .key
.left:  ld a,(hl)
        or a
        jp z,.key
        dec (hl)
        jp .key
.right: ld a,(edlen)
        cp (hl)
        jp z,.key
        inc (hl)
        jp .key
.del:   ld a,(hl)
        or a
        jr z,.full
        dec (hl)
        ld c,a                  ; the character after the one going
        or 80h
        ld l,a
        ld h,high linebuf
        ld d,h
        ld e,l
        dec e
        ld a,(edlen)
        sub c
        jr z,.d2
        ld b,a
.d1:    ld a,(hl)
        ld (de),a
        inc l
        inc e
        djnz .d1
.d2:    ld hl,edlen
        dec (hl)
        jp edit
edesc:  db 0                    ; 1: ESC gives up

        assert low linebuf == 80h

edcurs: ld de,(edpos)           ; show or hide the cursor
        ld a,(edcur)
        add a,e
        ld e,a
        jp invcell

edshow: ld de,(edpos)           ; the text and one space after it
        ld hl,linebuf
        ld a,(edlen)
        or a
        jr z,.sp
        ld b,a
.l:     ld a,(hl)
        inc l
        push hl
        call putch
        pop hl
        inc e
        djnz .l
.sp:    ld a,' '
        jp putch

; ZXINP: read a line into the Z-machine's buffer at HL: maximum, length, text.
; DE = time limit.  B = 10 when done, 0 when time ran out.
lineinp:
        push ix
        push hl
        call initime
        call res_more
        xor a
        ld (wrapped),a
        ld (edesc),a
        call peek64
        ld c,a                  ; the most it holds
        inc hl
        call peek64
        ld b,a                  ; what is there already, and on screen
        call getx1
        ld a,l
        sub b
        jr nc,.x
        xor a
        ld b,a                  ; not on this line: start again
.x:     ld e,a
        push bc
        push de
        ld hl,(uwx)
        ld a,(cwin)
        or a
        jr z,.u
        ld hl,(lwx)
.u:     pop de
        pop bc
        ld l,e
        ld (edpos),hl
        ld a,WINW-1             ; keep it on one line, cursor included
        sub e
        cp c
        jr c,.m
        ld a,c
.m:     ld (edmax),a
        cp b
        jr nc,.n
        ld b,a
.n:     ld a,b
        ld (edlen),a
        ld (edcur),a
        pop hl
        push hl
        inc hl
        ld de,linebuf
        or a
        jr z,.go
.get:   inc hl
        call peek64
        ld (de),a
        inc e
        djnz .get
.go:    call edit
        pop hl
        push af
        inc hl
        ld a,(edlen)
        ld b,a
        call poke1
        or a
        jr z,.done
        ld de,linebuf
.st:    inc hl
        ld a,(de)
        inc e
        cp 'A'
        jr c,.lc
        cp 'Z'+1
        jr nc,.lc
        set 5,a
.lc:    call poke1
        djnz .st
.done:  ld a,(edpos)            ; the core prints the new line, or the text again
        ld b,a
        ld a,(cwin)
        or a
        ld a,b
        jr z,.du
        ld (lwx),a
        jr .dl
.du:    ld (uwx),a
.dl:    call res_more
        pop af
        pop ix
        ld b,0
        or a
        scf
        ret z
        ld b,10
        ret
