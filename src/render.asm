; The view: walk the BSP front to back; each wall piece steps its edges across its columns and
; leaves colour runs in the columns' records.  tools/engine.py, line for line.

; ---- where things are in ROM / RAM
NodePtr:                        ; hl = node -> hl = its 32 bytes (ROM bank set)
    ld a, h
    srl a
    ld b, a
    ldh a, [hBkNode]
    add b
    ROMBANK
    ld a, h
    and 1
    ld h, a
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    set 6, h
    ret
SegPtr:                         ; hl = seg -> hl = its 16 bytes
    ld a, h
    srl a
    srl a
    ld b, a
    ldh a, [hBkSeg]
Ptr16:
    add b
    ROMBANK
    ld a, h
    and 3
    ld h, a
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    set 6, h
    ret
SsecPtr:                        ; hl = subsector -> hl = first seg (2), count (1), its visibility row's bank (1), address (2)
    ld a, h
    rrca
    rrca
    rrca
    and $1F
    ld b, a
    ldh a, [hBkSsec]
    add b
    ROMBANK
    ld a, h
    and 7
    ld h, a
    add hl, hl
    add hl, hl
    add hl, hl
    set 6, h
    ret
VertexFetch:                    ; hl = vertex -> bc = x, de = y
    ld a, h
    swap a
    and $0F
    ld b, a
    ldh a, [hBkVert]
    call Ptr4
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld b, a
    ld a, [hl+]
    ld e, a
    ld d, [hl]
    ret
Ptr4:
    add b
    ROMBANK
    ld a, h
    and $0F
    ld h, a
    add hl, hl
    add hl, hl
    set 6, h
    ret
SectorPtr:                      ; hl = sector -> hl = its 8 bytes in WRAM (bank set): floor, ceil, fcol, ccol, sky
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, h
    or $D0
    ld h, a
    ld a, SECT_BANK
    ldh [rSVBK], a
    ret
ColPtr:                         ; a = column -> hl = its record.  Keeps bc, de
    ld l, a
    rrca
    rrca
    rrca
    and $1F
    add HIGH(COLS)
    ld h, a
    ld a, l
    and 7
    swap a
    add a
    ld l, a
    ret

; ---- which side of a node's line the player is on: a = 0 (right child first) or 1.  hl = the node
NodeSide:
    push hl
    ld bc, 12
    add hl, bc
    ld a, [hl]
    pop hl
    ld b, a
    and 3
    jr z, .general
    dec a
    jr nz, .horiz
    ld a, [hl+]                 ; a vertical line: x against it
    ld e, a
    ld d, [hl]
    ldh a, [hPX]
    ld l, a
    ldh a, [hPX + 1]
    ld h, a
    jr .cmp
.horiz
    inc hl
    inc hl
    ld a, [hl+]
    ld e, a
    ld d, [hl]
    ldh a, [hPY]
    ld l, a
    ldh a, [hPY + 1]
    ld h, a
.cmp                            ; hl = the player's, de = the line's
    push bc
    call CmpS16
    pop bc
    jr z, .le
    jr c, .le
    ld a, b                     ; beyond it
    rrca
    rrca
    cpl
    and 1
    ret
.le ld a, b
    rrca
    rrca
    and 1
    ret
.general                        ; side = (py - ny) * dx < dy * (px - nx) ? 0 : 1
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ldh a, [hPX]
    sub e
    ld [wQ], a
    ldh a, [hPX + 1]
    sbc d
    ld [wQ + 1], a
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ldh a, [hPY]
    sub e
    ld e, a
    ldh a, [hPY + 1]
    sbc d
    ld d, a
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld b, a
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    push hl
    ld h, b
    ld l, c
    pop bc
    call CrossSign
    ld a, 1
    ret nc
    xor a
    ret

; hl = the subsector the player is in
FindSubsector:
    ld a, [wNNodes]
    ld l, a
    ld a, [wNNodes + 1]
    ld h, a
    dec hl
.l  call NodePtr
    push hl
    call NodeSide
    pop hl
    ld bc, 8
    add hl, bc
    or a
    jr z, .r
    inc hl
    inc hl
.r  ld a, [hl+]
    ld h, [hl]
    ld l, a
    bit 7, h
    jr z, .l
    res 7, h
    ret

