; Saved games.  A save is one stream of bytes: the core's 128-byte header, a
; copy of dynamic memory and two stacks.  The header says how long the rest is,
; so both backends know the total before they start.  The first 26 bytes and the
; rest of the layout are ZXZVM's own; the story's identity goes in the header's
; spare bytes.

stmode: db 0                    ; 0 closed, 1 opened, 2 streaming
stdir:  db 0                    ; 1 saving, 0 loading
stleft: dw 0                    ; bytes still to come
stcrc:  db 0                    ; running XOR (TS-Pico)
HID     equ 26                  ; where the identity goes in the header

; ZXNAME: A = 1 to save, 0 to load.  HL = the name; carry clear = never mind.
f_name: ld hl,m_save
        or a
        jr nz,.p
        ld hl,m_load
.p:     push hl
        call flushkb
        call res_more
        pop hl
        call print0
        call isedpos
        ld a,(cfg_backend)
        cp BK_TSPICO
        ld a,32
        jr z,.m
        ld a,10
.m:     ld (edmax),a
        ld a,(fnset)            ; offer the last name used
        or a
        ld de,linebuf
        ld hl,fname
        jr nz,.d
        ld hl,cfg_name
.d:     ld b,0
.c:     ld a,(hl)
        ld (de),a
        or a
        jr z,.e
        inc hl
        inc e
        inc b
        jr .c
.e:     ld a,b
        ld (edlen),a
        ld (edcur),a
        ld a,1
        ld (edesc),a
        ld de,0
        call initime
        call edit
        cp 13
        jr nz,.no
        ld a,(edlen)
        or a
        jr z,.no
        ld c,a
        ld b,0
        ld hl,linebuf
        ld de,fname
        ldir
        xor a
        ld (de),a
        inc a
        ld (fnset),a
        ld hl,fname
        scf
        ret
.no:    and a
        ret
fnset:  db 0
m_save: db "Save as (ESC = CAPS 1): ",0
m_load: db "Load which (ESC = CAPS 1): ",0

isedpos:                        ; edpos = the cursor
        ld hl,(uwx)
        ld a,(cwin)
        or a
        jr z,.u
        ld hl,(lwx)
.u:     ld (edpos),hl
        ret

; ZXOPEN: the file named by f_name, B = 1 to create it, 0 to read it.
f_open: ld a,b
        ld (stdir),a
        ld a,1
        ld (stmode),a
        ld a,(cfg_backend)
        cp BK_TSPICO
        jp z,tp_open
        jp tape_open

; ZXCLSE
f_close:
        ld a,(stmode)
        or a
        scf
        ret z
        xor a
        ld (stmode),a
        ld a,(cfg_backend)
        cp BK_TSPICO
        jp z,tp_close
        jp tape_close

; ZXWRIT: BC bytes from HL
f_write:
        ld a,b
        or c
        scf
        ret z
        ld a,(stmode)
        dec a
        jr nz,.w
        call .first
        ret nc
.w:     ld a,(hl)
        inc hl
        call putb
        dec bc
        ld a,b
        or c
        jr nz,.w
        jr putend
.first: push hl
        push bc
        push hl
        ld de,HID
        add hl,de
        ex de,hl
        call storyid
        pop hl
        ld de,20
        add hl,de               ; memory, stack and routine stack sizes
        ex de,hl
        ld hl,128
        ld b,3
.sum:   push bc
        ld a,(de)
        ld c,a
        inc de
        ld a,(de)
        ld b,a
        inc de
        add hl,bc
        pop bc
        jr c,.big
        djnz .sum
        ld (stleft),hl
        ld a,2
        ld (stmode),a
        ld a,(cfg_backend)
        cp BK_TSPICO
        jr nz,.t
        call tp_wbegin
        jr .r
.t:     call tape_wbegin
.r:     pop bc
        jr nc,.bad
        pop hl
        scf
        ret
.big:   pop bc
        ld hl,m_big
.bad:   pop de                  ; keep HL, the message
        and a
        ret
m_big:  dc "Too much to save"

; ZXWMEM: BC bytes from Z-memory at HL
f_wmem: ld a,b
        or c
        scf
        ret z
.w:     call peek64
        inc hl
        call putb
        dec bc
        ld a,b
        or c
        jr nz,.w
putend: ld hl,(stleft)
        ld a,h
        or l
        scf
        ret nz
        ld a,(cfg_backend)
        cp BK_TSPICO
        jp z,tp_wend
        jp tape_wend

putb:   push hl                 ; A = the next byte.  Keeps BC, DE, HL
        push af
        ld hl,(stleft)
        dec hl
        ld (stleft),hl
        ld a,(cfg_backend)
        cp BK_TSPICO
        jr nz,.t
        pop af
        pop hl
        jp tp_putb
.t:     pop af
        pop hl
        jp tape_putb

; ZXREAD: BC bytes to HL
f_read: ld a,b
        or c
        scf
        ret z
        ld a,(stmode)
        dec a
        jr nz,.r
        ld a,2                  ; the header: whose game is it?
        ld (stmode),a
        push hl
        call .r
        pop de
        ret nc
        push de
        ld hl,HID
        add hl,de
        ld a,(hl)
        inc hl
        cp 'I'
        jr nz,.any              ; saved by another ZXZVM: can't tell
        ld de,idbuf
        push de
        push hl
        call storyid
        pop hl
        pop de
        inc de
        ld b,10
.id:    ld a,(de)
        cp (hl)
        inc de
        inc hl
        jr nz,.other
        djnz .id
.any:   pop de
        scf
        ret
.other: pop de
        ld hl,m_other
        and a
        ret
.r:     push bc
        call getb
        pop bc
        jr nc,getbad
        ld (hl),a
        inc hl
        dec bc
        ld a,b
        or c
        jr nz,.r
getend: ld hl,(stleft)
        ld a,h
        or l
        scf
        ret nz
        ld a,(cfg_backend)
        cp BK_TSPICO
        jp z,tp_rend
        scf                     ; tape blocks are checked as they come
        ret
getbad: ld hl,m_short
        and a
        ret
m_other: dc "That was saved in another story"
m_short: dc "The saved game can't be read"
idbuf:  ds 11

; ZXRMEM: BC bytes to Z-memory at HL
f_rmem: ld a,b
        or c
        scf
        ret z
.r:     push bc
        call getb
        pop bc
        jr nc,getbad
        call poke1
        inc hl
        dec bc
        ld a,b
        or c
        jr nz,.r
        jr getend

getb:   push hl                 ; A = the next byte, carry clear if none
        ld hl,(stleft)
        ld a,h
        or l
        jr z,.no
        dec hl
        ld (stleft),hl
        pop hl
        ld a,(cfg_backend)
        cp BK_TSPICO
        jp z,tp_getb
        jp tape_getb
.no:    pop hl
        ret

; 'I', release, serial number and checksum -> DE
storyid:
        ld a,'I'
        ld (de),a
        inc de
        ld hl,2
        ld b,2
        call .c
        ld l,12h
        ld b,6
        call .c
        ld l,1Ch
        ld b,2
.c:     call peek64
        ld (de),a
        inc de
        inc hl
        djnz .c
        ret
