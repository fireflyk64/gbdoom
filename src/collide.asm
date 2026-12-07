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
    cp 7
    jr nz, .any
    ld a, l                     ; blocks of 128: the usual
    rlca
    ld a, h
    adc a
    jr c, .max
    cp c
    ret c
    jr .max
.any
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
    xor a
    ld [wTmFloor], a
    ld a, $80
    ld [wTmFloor + 1], a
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
.boxed                          ; (Sight comes in here, its ray's box set)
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
    call LineCheck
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
    ld [wBot], a
    sub e
    ld l, a
    ld a, b
    ld [wBot + 1], a
    sbc d
    ld h, a
    ld de, 25
    call CmpS16
    ccf
    ret c
    LDW_HL wTmFloor             ; the highest floor the box is over: where he would stand (as Doom's tmfloorz)
    LDW_DE wBot
    call CmpS16
    jr nc, .keep
    ld a, e
    ld [wTmFloor], a
    ld a, d
    ld [wTmFloor + 1], a
.keep
    or a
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

; ---------------------------------------------------------------- lines of sight
SECTION "sightvars", WRAM0
wSightMode:: db                 ; not 0: the blocks' lines are tried against a ray, not the box
wTmFloor:: dw                   ; the highest floor under the box last tried
wBoxFloor:: dw                  ; ... under the player's box where he is
wBot: dw
gRay:: ds 8                     ; from x, y; dx, dy
gTx:: dw                        ; to
gTy:: dw
gS: ds 4
gE: ds 4

SECTION "sight", ROM0
LineCheck:
    ld a, [wSightMode]
    or a
    jp z, CheckLine
; carry: line hl stops the ray: a wall, or a doorway that is shut, with the ray's ends either side of it
; and its own ends either side of the ray
SightLine:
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
    ld a, [wLine + 8]           ; (most lines are open doorways: those cost nothing more)
    rra
    jr c, .sides
    LDW_HL wLine + 9
    call .shut
    jr c, .sides
    LDW_HL wLine + 11
    call .shut
    jp nc, .no
.sides
    LDW_DE gRay
    LDW_HL gRay + 2
    call CheckLine.side
    push af
    LDW_DE gTx
    LDW_HL gTy
    call CheckLine.side
    ld b, a
    pop af
    cp b
    jp z, .no
    ld hl, wLine
    ld de, gS
    ld b, 4
.s  ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .s
    ld a, [gS]
    add [hl]
    ld [gE], a
    inc hl
    ld a, [gS + 1]
    adc [hl]
    ld [gE + 1], a
    inc hl
    ld a, [gS + 2]
    add [hl]
    ld [gE + 2], a
    inc hl
    ld a, [gS + 3]
    adc [hl]
    ld [gE + 3], a
    ld hl, gRay
    ld de, wLine
    ld b, 8
.r  ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .r
    LDW_DE gS
    LDW_HL gS + 2
    call CheckLine.side
    push af
    LDW_DE gE
    LDW_HL gE + 2
    call CheckLine.side
    ld b, a
    pop af
    cp b
    jr z, .no
    scf
    ret
.no or a
    ret
.shut                           ; hl = a sector: carry if its ceiling is at or under its floor
    call SectorPtr
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ld a, [hl+]
    ld c, a
    ld b, [hl]
    ld a, 1
    ldh [rSVBK], a
    ld a, e
    sub c
    ld a, d
    sbc b
    bit 7, a
    jr nz, .open
    scf
    ret
.open
    or a
    ret

; carry: there is no clear line from the player to (gTx, gTy)
Sight::
    ld hl, gRay
    ldh a, [hPX]
    ld [hl+], a
    ld e, a
    ldh a, [hPX + 1]
    ld [hl+], a
    ld d, a
    ldh a, [hPY]
    ld [hl+], a
    ldh a, [hPY + 1]
    ld [hl+], a
    ld a, [gTx]
    sub e
    ld [hl+], a
    ld a, [gTx + 1]
    sbc d
    ld [hl+], a
    ldh a, [hPY]
    ld e, a
    ldh a, [hPY + 1]
    ld d, a
    ld a, [gTy]
    sub e
    ld [hl+], a
    ld a, [gTy + 1]
    sbc d
    ld [hl], a
    ; the ray's box
    LDW_HL gRay
    LDW_DE gTx
    call CmpS
    jr c, .x
    push hl
    ld h, d
    ld l, e
    pop de
.x  ld a, l
    ld [wBoxL], a
    ld a, h
    ld [wBoxL + 1], a
    ld a, e
    ld [wBoxR], a
    ld a, d
    ld [wBoxR + 1], a
    LDW_HL gRay + 2
    LDW_DE gTy
    call CmpS
    jr c, .y
    push hl
    ld h, d
    ld l, e
    pop de
.y  ld a, l
    ld [wBoxB], a
    ld a, h
    ld [wBoxB + 1], a
    ld a, e
    ld [wBoxT], a
    ld a, d
    ld [wBoxT + 1], a
    ld a, 1
    ld [wSightMode], a
    call TryMove.boxed
    push af
    xor a
    ld [wSightMode], a
    pop af
    ret
