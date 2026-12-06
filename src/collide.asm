; Walking: the player is a 32-unit box that may not cross a one-sided line, a line flagged as blocking,
; or an opening it does not fit (56 high, a step of 24).  As Doom's P_CheckPosition, without things.

DEF RADIUS EQU 16

; a = clamp((hl - de) >> shift, 0, c - 1)
BlockCoord:
    ld a, l
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    bit 7, h
    jr z, .pos
    xor a
    ret
.pos
    ld a, [wBmShift]
    ld b, a
.s  srl h
    rr l
    dec b
    jr nz, .s
    ld a, h
    or a
    jr nz, .max
    ld a, l
    cp c
    ret c
.max
    ld a, c
    dec a
    ret

; carry: the player cannot stand at wNX, wNY
TryMove::
    ld hl, wNX
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld de, -RADIUS
    add hl, de
    ld a, l
    ld [wBoxL], a
    ld a, h
    ld [wBoxL + 1], a
    ld de, 2 * RADIUS
    add hl, de
    ld a, l
    ld [wBoxR], a
    ld a, h
    ld [wBoxR + 1], a
    ld hl, wNY
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld de, -RADIUS
    add hl, de
    ld a, l
    ld [wBoxB], a
    ld a, h
    ld [wBoxB + 1], a
    ld de, 2 * RADIUS
    add hl, de
    ld a, l
    ld [wBoxT], a
    ld a, h
    ld [wBoxT + 1], a
    ld a, [wBkBmap]
    ROMBANK
    ld hl, $4000                ; the grid: origin x, y, columns, rows, shift
    ld de, wBmOx
    ld b, 7
.h  ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .h
    ; the blocks the box touches
    ld hl, wBoxL
    call .x
    ld [wBx0], a
    ld hl, wBoxR
    call .x
    ld [wBx1], a
    ld hl, wBoxB
    call .y
    ld [wBy], a
    ld hl, wBoxT
    call .y
    ld [wBy1], a
.row
    ld a, [wBx0]
    ld [wBx], a
.blk
    ld a, [wBy]
    ld b, a
    ld a, [wBmCols]
    ld c, a
    call Mul8x8
    ld a, [wBx]
    ld l, a
    ld h, 0
    add hl, de
    add hl, hl
    ld de, $4008
    add hl, de
    ld a, [hl+]
    ld h, [hl]
    ld l, a                     ; the block's lines
.line
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    and e
    inc a
    jr z, .next
    push hl
    ld h, d
    ld l, e
    call CheckLine
    pop hl
    ret c
    jr .line
.next
    ld hl, wBx
    ld a, [wBx1]
    cp [hl]
    jr z, .rowdone
    inc [hl]
    jr .blk
.rowdone
    ld hl, wBy
    ld a, [wBy1]
    cp [hl]
    jr z, .free
    inc [hl]
    jr .row
.free
    or a
    ret
.x  ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [wBmOx]
    ld e, a
    ld a, [wBmOx + 1]
    ld d, a
    ld a, [wBmCols]
    ld c, a
    jp BlockCoord
.y  ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [wBmOy]
    ld e, a
    ld a, [wBmOy + 1]
    ld d, a
    ld a, [wBmRows]
    ld c, a
    jp BlockCoord

; hl = (wLine + a's word) ; de = a word at RAM address in de'... small loaders
MACRO LDW_HL                    ; hl = [\1]
    ld hl, \1
    ld a, [hl+]
    ld h, [hl]
    ld l, a
ENDM
MACRO LDW_DE                    ; de = [\1]
    ld a, [\1]
    ld e, a
    ld a, [\1 + 1]
    ld d, a
ENDM

; carry: line hl stops the box.  Leaves the blockmap's bank set
CheckLine:
    ld a, h
    srl a
    srl a
    ld b, a
    ld a, [wBkLine]
    call Ptr16
    ld de, wLine
    ld b, 13
.c  ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .c
    ld a, [wBkBmap]
    ROMBANK
    ; the line's box against the player's
    LDW_HL wLine                ; x1
    LDW_DE wLine + 4            ; dx
    push hl
    add hl, de                  ; x2
    pop bc
    bit 7, d
    jr z, .xo
    ld d, h                     ; dx < 0: swap
    ld e, l
    ld h, b
    ld l, c
    ld b, d
    ld c, e
.xo ; bc = left, hl = right
    push hl
    LDW_HL wBoxR
    ld d, b
    ld e, c
    call CmpS16
    pop de
    jp c, .no
    jp z, .no
    LDW_HL wBoxL
    call CmpS16
    jp nc, .no
    LDW_HL wLine + 2            ; y1
    LDW_DE wLine + 6            ; dy
    push hl
    add hl, de
    pop bc
    bit 7, d
    jr z, .yo
    ld d, h
    ld e, l
    ld h, b
    ld l, c
    ld b, d
    ld c, e
.yo ; bc = bottom, hl = top
    push hl
    LDW_HL wBoxT
    ld d, b
    ld e, c
    call CmpS16
    pop de
    jp c, .no
    jp z, .no
    LDW_HL wBoxB
    call CmpS16
    jp nc, .no
    ld a, [wLine + 8]
    and 6
    jr nz, .touch               ; along an axis: the boxes overlapping is the box across the line
    ; sloped: two opposite corners on the same side?
    ld a, [wLine + 5]
    ld b, a
    ld a, [wLine + 7]
    xor b
    bit 7, a
    jr nz, .negslope
    LDW_DE wBoxL
    LDW_HL wBoxT
    call .side
    push af
    LDW_DE wBoxR
    LDW_HL wBoxB
    call .side
    jr .cmp
.negslope
    LDW_DE wBoxR
    LDW_HL wBoxT
    call .side
    push af
    LDW_DE wBoxL
    LDW_HL wBoxB
    call .side
.cmp
    ld b, a
    pop af
    cp b
    jr nz, .touch
.no or a
    ret
.touch
    ld a, [wLine + 8]
    rra
    ret c                       ; a wall
    ; an opening: between the higher floor and the lower ceiling
    LDW_HL wLine + 9
    call SectorPtr
    ld de, wF
    ld b, 4
.f  ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .f
    LDW_HL wLine + 11
    call SectorPtr
    ld de, wK
    ld b, 4
.k  ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .k
    ld a, 1
    ldh [rSVBK], a
    LDW_HL wF                   ; the floors: bc = the higher
    LDW_DE wK
    call CmpS16
    jr nc, .f1
    ld h, d
    ld l, e
.f1 ld b, h
    ld c, l
    LDW_HL wF + 2               ; the ceilings: hl = the lower
    LDW_DE wK + 2
    call CmpS16
    jr c, .c1
    ld h, d
    ld l, e
.c1 push hl
    ld a, l                     ; top - bottom < 56?
    sub c
    ld l, a
    ld a, h
    sbc b
    ld h, a
    ld de, 56
    call CmpS16
    pop hl
    ret c
    LDW_DE wPlayerZ
    ld a, l                     ; top - z < 56?
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    push de
    ld de, 56
    call CmpS16
    pop de
    ret c
    ld a, c                     ; bottom - z > 24?
    sub e
    ld l, a
    ld a, b
    sbc d
    ld h, a
    ld de, 25
    call CmpS16
    ccf
    ret
; a = which side of the line the point (de = x, hl = y) is on (0 or 1)
.side
    push hl
    ld a, [wLine]               ; x - x1
    ld l, a
    ld a, [wLine + 1]
    ld h, a
    ld a, e
    sub l
    ld e, a
    ld a, d
    sbc h
    ld d, a
    pop hl
    ld a, [wLine + 2]           ; y - y1
    ld c, a
    ld a, [wLine + 3]
    ld b, a
    ld a, l
    sub c
    ld c, a
    ld a, h
    sbc b
    ld b, a
    ld a, [wLine + 4]
    ld [wQ], a
    ld a, [wLine + 5]
    ld [wQ + 1], a
    LDW_HL wLine + 6
    call CrossSign              ; (x - x1) dy - (y - y1) dx
    ld a, 0
    rla
    ret
