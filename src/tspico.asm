; The TS-Pico, through its two ports.  The frames are those of ROM 2.4 and
; firmware 2.4: see docs/PROTOCOL.md in the TS-Pico repository, whose example
; picolib.asm this follows.

ST_READY equ 6
ST_IDLE  equ 3
ST_RECOV equ 2

pmr1:   dw 0
pmr2:   dw 0
session: dw 0

tp_idle: ld bc,0                ; up to about a second for READY and IDLE
.p:     in a,(P_STAT)
        and (1<<ST_READY)|(1<<ST_IDLE)
        cp (1<<ST_READY)|(1<<ST_IDLE)
        ret z
        dec bc
        ld a,b
        or c
        jr nz,.p
        inc a
        ret

; The firmware says IDLE with a command's answer, a moment before it has tidied
; up after it.  A sync sent in that moment can be acted on late and take the
; bytes behind it along.  BASIC never gets there that fast; this program does.
tp_settle:                      ; so leave it time: 50 ms
        halt
        halt
        halt
        ret

tp_sync: ld bc,300              ; 2 ms; where that is too short, tp_cmd notices
.w:     dec bc
        ld a,b
        or c
        jr nz,.w
        call tp_idle
        ld a,3
        out (P_STAT),a
        jr tp_idle

; Wait up to 20 s for READY.  Carry set = ready.  Keeps BC, DE, HL.
tp_ready:
        push bc
        push hl
        ld hl,0
        ld c,13
.p:     in a,(P_STAT)
        bit ST_READY,a
        jr nz,.got
        ld a,7Fh                ; BREAK?
        in a,(0FEh)
        rra
        jr c,.more
        ld a,0FEh
        in a,(0FEh)
        rra
        jr nc,.brk
.more:  dec hl
        ld a,h
        or l
        jr nz,.p
        dec c
        jr nz,.p
        jr .fail
.brk:   ld a,3
        out (P_STAT),a
.fail:  pop hl
        pop bc
        and a
        ret
.got:   bit ST_RECOV,a          ; active low: it gave up on us
        jr z,.fail
        pop hl
        pop bc
        scf
        ret

tp_out: out (P_DATA),a          ; send A, XOR it into D, wait 50 us
        xor d
        ld d,a
tp_gap: push bc
        ld b,11
.d:     djnz .d
        pop bc
        ret

tp_in:  push bc                 ; wait 75 us, A = a byte
        ld b,16
.d:     djnz .d
        pop bc
        in a,(P_DATA)
        ret

; A pre-header: A = block type, C = operation, HL = the first word, DE -> last
; two: (tp_w2) second word, (tp_w3) length.  Carry set = go on.
tp_w2:  dw 0
tp_w3:  dw 0
tp_pre: push af
        push bc
        push hl
        call tp_sync
        pop hl
        pop bc
        pop af
        ld d,0
        call tp_out
        ld a,c
        call tp_out
        ld a,24h                ; the ROM's version
        call tp_out
        ld a,l
        call tp_out
        ld a,h
        call tp_out
        ld hl,(tp_w2)
        ld a,l
        call tp_out
        ld a,h
        call tp_out
        ld hl,(tp_w3)
        ld a,l
        call tp_out
        ld a,h
        call tp_out
        ld a,d
        call tp_out
        in a,(P_DATA)           ; waiting there since the sync
        cp 1
        jr nz,.no
        jp tp_ready
.no:    and a
        ret

; Send the command at HL, 0-terminated, with pmr1 and pmr2, and take the
; answer.  Carry set = it worked; else HL = a message.
tp_cmd: ld b,10
.try:   push bc
        push hl
        call tp_cmd1
        pop de
        pop bc
        ret c
        ld a,(tplost)
        or a
        ret z                   ; a real answer
        ex de,hl
        call tp_settle
        djnz .try
        ld hl,m_dead
        and a
        ret
tplost: db 0                    ; 1 = the command never reached the firmware

tp_cmd1:
        ld a,1
        ld (tplost),a
        push hl
        ld bc,0
.n:     ld a,(hl)
        inc hl
        or a
        jr z,.len
        inc c
        jr .n
.len:   ld (tp_w3),bc
        ld hl,(pmr2)
        ld (tp_w2),hl
        ld hl,(pmr1)
        ld a,'B'
        ld c,0
        call tp_pre
        pop hl
        jr nc,tp_dead
        in a,(P_STAT)           ; it is waiting for the text, so not idle.  If
        bit ST_IDLE,a           ; it is, the pre-header was thrown away
        jr nz,tp_dead
        ld d,0
        ld a,'D'
        call tp_out
        ld bc,(tp_w3)
        ld a,c
        call tp_out
        xor a
        call tp_out
.b:     ld a,(hl)
        inc hl
        or a
        jr z,.x
        call tp_out
        jr .b
.x:     ld a,d
        call tp_out
        call tp_ready
        jr nc,tp_dead
        in a,(P_DATA)
        ld hl,tplost
        ld (hl),0
        ld hl,msgbuf
        ld (hl),0
        cp 80h
        jp c,tp_status
        cp 81h
        jr z,tc_msg
        cp 86h
        jr z,tc_loop
        cp 88h
        jr z,tc_loop
        ld a,3
        out (P_STAT),a
tp_dead: ld hl,m_dead
        and a
        ret
tc_msg: call tp_in              ; status, text, 0
        ld c,a
        ld b,100
.m:     call tp_in
        cp 4
        jr c,.mend
        cp 32
        jr nc,.m1
        ld a,' '
.m1:    ld (hl),a
        dec b
        jr z,.m2
        inc hl
        jr .m
.m2:    inc b                   ; no more room: read on
        jr .m
.mend:  ld (hl),0
        ld a,c
        jr tp_status
tc_loop: call tp_in              ; status, text, 0, a key from us, ..., 3
        push af
.page:  call tp_in
        cp 3
        jr z,.lend
        or a
        jr z,.key
        call out1
        jr .page
.key:   call waitkey
        push af
        cp 32
        call nc,out1
        call tp_ready
        jr nc,.lost
        pop af
        out (P_DATA),a
        call tp_ready
        jr c,.page
        pop af
        jr tp_dead
.lost:  pop af
        pop af
        jr tp_dead
.lend:  call newline
        pop af
; A = a status byte, with text at msgbuf or none.
tp_status:
        cp 1
        scf
        ret z
        ld hl,m_refused
        cp 0Bh
        jr z,.no
        ld hl,m_nocard
        cp 0Ah
        jr z,.no
        ld hl,m_err
.no:    ld a,(msgbuf)
        or a
        ret z                   ; carry is clear
        push hl
        ld hl,msgbuf
.e:     ld a,(hl)
        inc hl
        or a
        jr nz,.e
.sp:    dec hl
        dec hl
        ld a,(hl)
        inc hl
        cp ' '
        jr z,.sp
        dec hl
        set 7,(hl)
        pop hl
        ld hl,msgbuf
        and a
        ret
m_dead: dc "The TS-Pico isn't answering"
m_refused: dc "Not saved"
m_nocard: dc "Can't use the SD card"
m_err:  dc "The TS-Pico reports an error"

; ---------------------------------------------------------------------------
; Show story bank A in the dock: SRAM slots 2A and 2A+1.
c_dock: db "tpi:dock",0
tp_dock:
        add a,a
        ld l,a
        ld h,0
        ld (pmr2),hl
        ld hl,1
        ld (pmr1),hl
        ld hl,c_dock
        call tp_cmd
        ret c
        jp exit1
tp_dock0:                       ; the usual power-up setting: flash slot 0
        ld hl,2
        ld (pmr1),hl
        ld l,h
        ld (pmr2),hl
        ld hl,c_dock
        jp tp_cmd

; ---------------------------------------------------------------------------
; Saved games: one native file on the SD card, through the same frames BASIC's
; SAVE "f:name" CODE uses.
c_open: db "tpi:fopen ",0
tp_open:
        ld de,cmdbuf
        ld hl,c_open
        call tp_cat
        ld hl,fname
        ld c,0                  ; a dot in it?
        call tp_cat
        ld a,c
        or a
        ld hl,c_ext
        call z,tp_cat
        ld hl,(frames)
        set 0,l
        ld (session),hl
        ld (pmr2),hl
        ld a,(stdir)
        xor 1                   ; 0 SAVE, 1 LOAD
        ld l,a
        ld h,0AFh               ; CODE
        ld (pmr1),hl
        ld hl,cmdbuf
        call tp_cmd
        ret nc
        ld a,(stdir)
        or a
        scf
        ret nz
        ; loading: the header block, for the length
        ld bc,17
        xor a
        call tp_ldpre
        jp nc,tp_short
        ld hl,thdr
        ld b,17
.h:     call tp_in
        ld (hl),a
        inc hl
        ld a,(hl)               ; (time only)
        djnz .h
        ld hl,thdr
        ld b,17
        xor a
.x:     xor (hl)
        inc hl
        djnz .x
        ld (stcrc),a
        call tp_rend
        ret nc
        ld bc,(thdr+11)
        ld (stleft),bc
        ld a,0FFh
        call tp_ldpre
        ret c
tp_short:
        ld hl,m_short
        and a
        ret
tp_cat:   ld a,(hl)
        ld (de),a
        or a
        ret z
        cp '.'
        jr nz,.nd
        ld c,1
.nd:    inc hl
        inc de
        jr tp_cat
c_ext:  db ".sav",0

; Ask for a block: A = its flag, BC = its length.  Carry set = data follows.
tp_ldpre:
        ld (tp_w3),bc
        push af
        call tp_settle
        ld hl,0
        ld (tp_w2),hl
        ld hl,(session)
        ld c,1
        pop af
        push af
        call tp_pre
        pop bc                  ; B = the flag
        ret nc
        ld a,b
        out (P_DATA),a          ; the first echo
        ld (stcrc),a
        call tp_in
        cp b
        scf
        ret z
        and a
        ret

tp_getb: call tp_in
        push hl
        ld hl,stcrc
        ld l,a
        ld a,(stcrc)
        xor l
        ld (stcrc),a
        ld a,l
        pop hl
        scf
        ret

tp_rend:                        ; the checksum, both ways, and the last word
        call tp_in
        ld hl,stcrc
        cp (hl)
        push af
        ld a,(hl)
        out (P_DATA),a
        call tp_ready
        jr nc,.bad
        in a,(P_DATA)
        ld c,a
        pop af
        jr nz,tp_short
        ld a,c
        cp 1
        scf
        ret z
        jr tp_short
.bad:   pop af
        jr tp_short

tp_close:                       ; a sync drops whatever was unfinished
        call tp_sync
        scf
        ret

; Start saving (stleft) bytes: a tape header block, then the data block's flag.
tp_wbegin:
        call tp_settle
        ld hl,(stleft)
        call mkhdr
        ld hl,0
        ld (tp_w2),hl
        ld l,17
        ld (tp_w3),hl
        ld hl,(session)
        xor a
        ld c,a
        call tp_pre
        jp nc,tp_dead
        xor a
        call .lead              ; flag, session
        ld hl,thdr
        ld b,17
.h:     ld a,(hl)
        inc hl
        call tp_out
        djnz .h
        ld a,d
        call tp_out
        call tp_ready
        jp nc,tp_dead
        in a,(P_DATA)
        ld hl,msgbuf
        ld (hl),0
        call tp_status
        ret nc
        ld b,6                  ; it is allocating the buffer
.w:     halt
        djnz .w
        ld a,0FFh
        call .lead
        ld a,d
        ld (stcrc),a
        scf
        ret
.lead:  ld d,0
        call tp_out
        push de                 ; the session isn't in the checksum
        ld hl,(session)
        ld a,l
        call tp_out
        ld a,h
        call tp_out
        pop de
        ret

tp_putb:
        out (P_DATA),a
        push hl
        ld hl,stcrc
        xor (hl)
        ld (hl),a
        pop hl
        jp tp_gap

tp_wend:
        xor a
        ld (stmode),a
        ld a,(stcrc)
        out (P_DATA),a
        call tp_ready           ; the file is written before this
        jp nc,tp_dead
        in a,(P_DATA)
        ld hl,msgbuf
        ld (hl),0
        jp tp_status

; A CODE header for HL bytes at thdr: type, name, length, address, 32768.
mkhdr:  ld (thdr+11),hl
        ld a,3
        ld (thdr),a
        ld hl,0
        ld (thdr+13),hl
        ld h,80h
        ld (thdr+15),hl
        ld hl,fname
        ld de,thdr+1
        ld b,10
.c:     ld a,(hl)
        or a
        jr z,.sp
        inc hl
        jr .p
.sp:    ld a,' '
.p:     ld (de),a
        inc de
        djnz .c
        ret
