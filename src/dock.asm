; The story's memory.
;
; Its first 64K sits in the dock at its own addresses, with that bank always
; selected.  To reach a byte: chunk mask to port F4h, access, 0 to port F4h,
; interrupts off throughout.  While a chunk is mapped, neither code nor stack
; can be used in the HOME chunk it hides, and this file is in chunk 4, so each
; of these routines exists twice: here, and at ALTBASE in chunk 3 for Z-machine
; addresses 8000h-9FFFh.
;
; Everything above 64K is read through a cache of 512-byte lines, because
; changing banks takes a TS-Pico tens of milliseconds.

; C = chunk mask in every one of them.
        macro DOCKCODE p
p_rd:   ld a,c                  ; A = (HL).  Keeps BC DE HL
        di
        out (PHSR),a
        ld c,(hl)
        xor a
        out (PHSR),a
        ei
        ld a,c
        pop bc
        scf
        ret
p_wr:   ld a,c                  ; (HL) = B, then pops BC and AF
        di
        out (PHSR),a
        ld (hl),b
        xor a
        out (PHSR),a
        ei
        pop bc
        pop af
        scf
        ret
p_rw:   ld a,c                  ; BC = (HL) (HL+1) big-endian; HL kept
        di
        out (PHSR),a
        ld b,(hl)
        inc hl
        ld c,(hl)
        dec hl
        xor a
        out (PHSR),a
        ei
        pop af
        scf
        ret
p_cp:   di                      ; LDIR with mask A mapped
        out (PHSR),a
        ldir
        xor a
        out (PHSR),a
        ei
        ret
        endm

        DOCKCODE prim

masks:  ld hl,MASKTAB           ; high byte -> 1, 2, 4 ... 80h
        ld a,1
.c:     ld b,32
.b:     ld (hl),a
        inc l
        djnz .b
        rlca
        jr nc,.c
        ret

; ZXPK64: A = byte at HL
peek64: push bc
        ld b,high MASKTAB
        ld c,h
        ld a,(bc)
        ld c,a
        cp 10h
        jp nz,prim_rd
        jp alt_rd

; ZXPOKE: byte at HL = A.  Keeps everything.
poke1:  push af
        push bc
        push af
        ld b,high MASKTAB
        ld c,h
        ld a,(bc)
        ld c,a
        pop af
        ld b,a
        ld a,c
        cp 10h
        jp nz,prim_wr
        jp alt_wr

; ZXPKWD: BC = word at EHL.  Keeps A, DE, HL.
peekw:  push af
        ld a,e
        or a
        jr nz,.slow
        ld a,l
        inc a
        jr z,.slow              ; may cross into the next chunk
        ld b,high MASKTAB
        ld c,h
        ld a,(bc)
        ld c,a
        cp 10h
        jp nz,prim_rw
        jp alt_rw
.slow:  push de
        push hl
        and a
        call peek1
        ld b,a
        inc hl
        ld a,h
        or l
        jr nz,.s1
        inc e
.s1:    and a
        call peek1
        ld c,a
        pop hl
        pop de
        pop af
        scf
        ret

; ZXPKWI: the same, and EHL += 2
ipeekw: call peekw
        push af
        inc hl
        ld a,h
        or l
        jr nz,.i1
        inc e
.i1:    inc hl
        ld a,h
        or l
        jr nz,.i2
        inc e
.i2:    pop af
        ret

; ZXPEEK: A = byte at EHL; carry set = fetching an instruction.
; Keeps BC, DE, HL.
peek1:  inc e
        dec e
        jr z,peek64
        push hl
        jr nc,pk_data
        ld a,h
        and 0FEh
ic_h:   cp 1                    ; an odd number never matches: empty
        jr nz,pk_imiss
        ld a,e
ic_e:   cp 0
        jr nz,pk_imiss
        ld a,h
        and 1
ic_l:   add a,0
        ld h,a
        ld a,(hl)
        pop hl
        scf
        ret
pk_data:
        ld a,h
        and 0FEh
dc_h:   cp 1
        jr nz,pk_dmiss
        ld a,e
dc_e:   cp 0
        jr nz,pk_dmiss
        ld a,h
        and 1
dc_l:   add a,0
        ld h,a
        ld a,(hl)
        pop hl
        scf
        ret
pk_imiss:
        call getline            ; A = high byte of the line's address
        ld (ic_l+1),a
        ld a,h
        and 0FEh
        ld (ic_h+1),a
        ld a,e
        ld (ic_e+1),a
        ld a,(ic_l+1)
        jr pk_got
pk_dmiss:
        call getline
        ld (dc_l+1),a
        ld a,h
        and 0FEh
        ld (dc_h+1),a
        ld a,e
        ld (dc_e+1),a
        ld a,(dc_l+1)
pk_got: bit 0,h
        jr z,.g0
        inc a
.g0:    ld h,a
        ld a,(hl)
        pop hl
        scf
        ret

; Forget everything cached.
cinit:  ld hl,ctag
        ld b,NLINES*4
        xor a
.c:     ld (hl),a               ; tag 0 is bank 0, which is never looked up
        inc l
        djnz .c
        ld (stamp),a
        ld (stamp+1),a
        inc a
        ld (ic_h+1),a
        ld (dc_h+1),a
        ret

; The cached line holding EHL, reading it in if need be.
; Returns A = its high byte.  Keeps BC, DE, HL.
; A line's tag is H AND FEh, E; its stamp the time of its last lookup.
getline:
        push bc
        push de
        push hl
        ld a,h
        and 0FEh
        ld d,a                  ; ED is now tag hi, tag lo
        ld hl,(stamp)
        inc hl
        ld (stamp),hl
        ld a,h
        or l
        call z,restamp
        ld hl,ctag
        ld b,NLINES
.find:  ld a,(hl)
        cp d
        jr nz,.no
        inc l
        ld a,(hl)
        dec l
        cp e
        jr z,.hit
.no:    inc l
        inc l
        inc l
        inc l
        djnz .find
        call evict              ; HL = the oldest line's entry
        ld (hl),d
        inc l
        ld (hl),e
        dec l
        push hl
        call lineadr
        push af
        call fill               ; E:D00h -> A:00h
        pop af
        pop hl
        jr .mark
.hit:   call lineadr
.mark:  inc l
        inc l
        ld de,(stamp)
        ld (hl),e
        inc l
        ld (hl),d
        pop hl
        pop de
        pop bc
        ret

lineadr:                        ; HL = entry -> A = high byte of its line
        ld a,l
        sub low ctag
        rrca                    ; entry * 4 -> line * 2
        add a,high CACHE
        ret

evict:  push de
        ld de,0FFFFh            ; the smallest stamp so far
        ld hl,ctag+2
        ld b,NLINES
.e:     ld a,(hl)
        inc l
        ld c,(hl)
        inc l
        inc l
        inc l
        push af
        sub e
        ld a,c
        sbc a,d
        jr nc,.older
        pop af
        ld e,a
        ld d,c
        ld a,l
        sub 6
        ld (.best+1),a
        jr .nx
.older: pop af
.nx:    djnz .e
.best:  ld a,0
        ld l,a
        ld h,high ctag
        call lineadr            ; the fast tags may be on the line going out
        ld b,a
        ld a,(ic_l+1)
        cp b
        jr nz,.n1
        ld a,1
        ld (ic_h+1),a
.n1:    ld a,(dc_l+1)
        cp b
        jr nz,.n2
        ld a,1
        ld (dc_h+1),a
.n2:    pop de
        ret

restamp:                        ; the 16-bit clock wrapped: all equally old
        push hl
        ld hl,ctag+2
        ld b,NLINES
        xor a
.r:     ld (hl),a
        inc l
        ld (hl),a
        inc l
        inc l
        inc l
        djnz .r
        inc a
        ld (stamp),a
        pop hl
        ret
stamp:  dw 0

fill:   ld b,a                  ; the line's high byte
        push bc
        push de
        ld a,(cfg_first)
        add a,e
        call selbank
        pop de
        pop bc
        ld h,d
        ld l,0
        ld d,b
        ld e,l
        ld bc,512
        call fromdock
        ld a,(cfg_first)
        jp selbank

; Copy BC bytes (up to 2K, inside one chunk) from the dock at HL to HOME DE.
fromdock:
        push hl
        push bc
        ld b,high MASKTAB
        ld c,h
        ld a,(bc)
        ld l,a                  ; the chunk that will be mapped
        ld c,d
        ld a,(bc)
        cp l
        ld a,l
        pop bc
        pop hl
        jr z,.via
        cp 10h
        jp nz,prim_cp
        jp alt_cp
.via:   push de                 ; the destination would be hidden
        push bc
        ld de,BOUNCE
        call prim_cp            ; the cache is never in chunk 4
        pop bc
        pop de
        ld hl,BOUNCE
        ldir
        ret

; Copy BC bytes from HOME at HL to the dock at DE.  HL must not be in DE's
; chunk.
todock: push bc
        ld b,high MASKTAB
        ld c,d
        ld a,(bc)
        pop bc
        cp 10h
        jp nz,prim_cp
        jp alt_cp

; Dynamic memory: set a copy aside at the start, and put it back to restart.
save_dyn:
        ld a,(cfg_first)
        ld b,a
        ld a,(cfg_prist)
        jr copy_dyn
restore_dyn:
        ld a,(cfg_prist)
        ld b,a
        ld a,(cfg_first)
copy_dyn:                       ; bank B -> bank A
        ld (.to+1),a
        ld a,b
        ld (.from+1),a
        ld hl,(cfg_dyn)
        ld de,2047
        add hl,de
        ld a,h
        rra                     ; with the carry: up to 64K
        rra
        rra
        and 3Fh
        ld b,a                  ; 2K blocks
        ld hl,0
.r:     push bc
        push hl
.from:  ld a,0
        call selbank
        pop hl
        push hl
        ld de,BOUNCE
        ld a,h
        and 0E0h
        cp 40h
        jr nz,.b
        ld de,BOUNCE2
.b:     push de
        ld bc,2048
        call fromdock_nb
.to:    ld a,0
        call selbank
        pop hl
        pop de
        push de
        ld bc,2048
        call todock
        pop hl
        ld de,2048
        add hl,de
        pop bc
        djnz .r
        ld a,(cfg_first)
        jp selbank
fromdock_nb:                    ; fromdock, ends known to be apart
        push bc
        ld b,high MASKTAB
        ld c,h
        ld a,(bc)
        pop bc
        cp 10h
        jp nz,prim_cp
        jp alt_cp

; ZXVRFY: DBC = the story's length less 40h -> HL = sum of its bytes from 40h.
; Dynamic memory has changed since; the packager summed it.
vrfy1:  ld h,b
        ld l,c
        ld e,d
        ld bc,40h
        add hl,bc
        jr nc,.v0
        inc e
.v0:    ld (.endh+1),hl         ; EHL = the end
        ld a,e
        ld (.ende+1),a
        ld hl,(cfg_dynsum)
        ld (.sum),hl
        ld hl,(cfg_dyn)
        ld e,0
.next:  ld a,(cfg_first)        ; EHL = where we are
        add a,e
        push de
        push hl
        call selbank
        pop hl
        pop de
.blk:   push de                 ; up to the end of this 256-byte page
        push hl
        ld a,l
        neg
        ld c,a
        ld b,0
        jr nz,.len
        inc b
.len:   ld a,e                  ; the last page may be a short one
.ende:  cp 0
        jr nz,.full
.endh:  ld de,0
        ex de,hl
        and a
        sbc hl,de               ; bytes left
        ex de,hl
        jr z,.done
        jr c,.done
        ld a,d
        or a
        jr nz,.full
        ld a,b                  ; C or 256, against E
        or a
        jr nz,.short
        ld a,c
        cp e
        jr c,.full
.short: ld b,0
        ld c,e
.full:  push bc
        ld de,BOUNCE
        ld a,h
        and 0E0h
        cp 40h
        jr nz,.cp
        ld de,BOUNCE2
.cp:    push de
        call fromdock_nb
        pop hl
        pop bc
        ld a,c                  ; 1-256 bytes
        ld b,a
        ld de,(.sum)
.add:   ld a,(hl)
        inc hl
        add a,e
        ld e,a
        jr nc,.nc
        inc d
.nc:    djnz .add
        ld (.sum),de
        pop hl
        pop de
        ld l,0
        inc h
        jr nz,.blk
        inc e
        ld a,(.ende+1)
        cp e
        jr nc,.next
        jr .end
.done:  pop hl
        pop de
.end:   ld a,(cfg_first)
        call selbank
        ld hl,(.sum)
        scf
        ret
.sum:   dw 0

; ---------------------------------------------------------------------------
; Which 64K the dock shows.  A = bank.  May use every register but IX, IY.
curbank: db 0
selbank:
        ld hl,curbank
        cp (hl)
        ret z
        ld (hl),a
selforce:                       ; (curbank), whatever is there now
        ld a,(cfg_backend)
        cp BK_PICOCART
        ld a,(curbank)
        jp nz,tp_dock
selcart:                        ; no story has data at FFFFh to write to
        or 0B0h
        ld c,a
        ld a,80h
        di
        out (PHSR),a
        ld a,c
        ld (0FFFFh),a
        xor a
        out (PHSR),a
        ei
        ret
selboot:                        ; as the machine would find it at power-up
        ld a,(cfg_backend)
        cp BK_PICOCART
        ld a,(cfg_boot)
        jr z,selcart
        jp tp_dock0
