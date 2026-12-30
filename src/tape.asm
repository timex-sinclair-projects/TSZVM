; Saved games on cassette, for a 2068 with no TS-Pico.  The tape holds an
; ordinary CODE header and then the data in blocks of up to 8K, because the
; story is out of the ROM's reach and has to go through a buffer.  The buffer
; is the story cache, which refills itself afterwards.
;
; The tape routines are the 2068's own, in the EXROM, entered past the point
; where they stack a return into BASIC's cleanup.

TBUF    equ CACHE
TBLEN   equ 8192
        assert TBUF+TBLEN <= CACHE_END

tbpos:  dw 0                    ; next byte in the buffer
tbend:  dw 0                    ; end of what a read put there

tape_open:
        call cinit
        ld hl,TBUF
        ld (tbpos),hl
        ld (tbend),hl
        ld a,(stdir)
        or a
        scf
        ret nz                  ; saving starts when the length is known
        ld hl,m_play
        call print0
.find:  ld ix,thdr
        ld de,17
        xor a
        call tp_rd
        jr c,.hdr
        call brk
        jr c,.find              ; noise, or a block that isn't a header
        jp tape_brk
.hdr:   ld hl,thdr+1            ; show what went by
        ld b,10
.n:     ld a,(hl)
        inc hl
        push hl
        push bc
        call out1
        pop bc
        pop hl
        djnz .n
        call newline
        ld a,(thdr)
        cp 3
        jr nz,.find
        ld hl,fname             ; the right one?
        ld de,thdr+1
        ld b,10
.m:     ld a,(hl)
        or a
        jr z,.sp
        inc hl
        jr .c
.sp:    ld a,' '
.c:     ld c,a
        ld a,(de)
        inc de
        xor c
        and 0DFh                ; either case
        jr nz,.find
        djnz .m
        ld hl,(thdr+11)
        ld (stleft),hl
        ld (tbleft),hl
        scf
        ret
tbleft: dw 0                    ; bytes still on the tape
tape_brk:
        ld hl,m_brk
        and a
        ret
m_play: db "Play the tape. BREAK to stop.",13,0
m_rec:  db "Start recording, then press a key.",0
m_brk:  dc "Tape stopped"

tape_getb:
        push hl
        push de
        ld hl,(tbpos)
        ld de,(tbend)
        ld a,h
        cp d
        jr nz,.ok
        ld a,l
        cp e
        jr nz,.ok
        call .more
        jr nc,.x
.ok:    ld a,(hl)
        inc hl
        ld (tbpos),hl
        scf
.x:     pop de
        pop hl
        ret
.more:  push bc                 ; the next block
        push ix
        ld hl,(tbleft)
        ld de,TBLEN
        and a
        sbc hl,de
        jr nc,.full
        add hl,de               ; the last, short one
        ex de,hl
        ld hl,0
.full:  ld (tbleft),hl
        ld hl,TBUF
        push hl
        add hl,de
        ld (tbend),hl
        ld ix,TBUF
        ld a,0FFh
        call tp_rd
        pop hl
        pop ix
        pop bc
        ret

tape_wbegin:
        ld hl,m_rec
        call print0
        call flushkb
        call waitkey
        call newline
        ld hl,(stleft)
        call mkhdr
        push ix
        ld ix,thdr
        ld de,17
        xor a
        call tp_wr
        pop ix
        jp nc,tape_brk
        ld b,30
.w:     halt
        djnz .w
        scf
        ret

tape_putb:
        push hl
        ld hl,(tbpos)
        ld (hl),a
        inc hl
        ld (tbpos),hl
        ld a,h
        cp high (TBUF+TBLEN)
        pop hl
        ret nz
tape_flush:                     ; write out the buffer.  Keeps BC, DE, HL
        push hl
        push de
        push bc
        push ix
        ld hl,(tbpos)
        ld de,TBUF
        ld (tbpos),de
        and a
        sbc hl,de
        jr z,.x
        ex de,hl
        ld ix,TBUF
        ld a,(tpbad)
        or a
        jr nz,.x                ; stopped already
        ld a,0FFh
        call tp_wr
        ld a,0
        rla
        xor 1
        ld (tpbad),a
.x:     pop ix
        pop bc
        pop de
        pop hl
        ret
tpbad:  db 0

tape_wend:
        call tape_flush
        ld hl,tpbad
        ld a,(hl)
        ld (hl),0
        or a
        scf
        ret z
        jp tape_brk

tape_close:
        call cinit
        xor a
        ld (tpbad),a
        scf
        ret

brk:    ld a,7Fh                ; carry clear = SPACE is down
        in a,(0FEh)
        rra
        ret

; Write or read DE bytes at IX, flag A.  Carry set = done.
tp_wr:  ld hl,ret_wr
        jr tp_go
tp_rd:  ld hl,ret_rd
tp_go:  di
        ld (.go+1),hl
        ld b,a
        ld a,(vmode)
        or 80h
        out (PSCLD),a           ; the EXROM...
        ld a,1
        out (PHSR),a            ; ...in chunk 0
        ld a,b
.go:    call 0
        push af
        xor a
        out (PHSR),a
        ld a,(vmode)
        out (PSCLD),a
        pop af
        ei
        ret
ret_wr: jp 006Ch                ; W_TAPE, its return address left out
ret_rd: scf                     ; R_TAPE's first lines, likewise
        inc d
        ex af,af'
        dec d
        ld a,0Fh
        out (0FEh),a
        jp 0108h
