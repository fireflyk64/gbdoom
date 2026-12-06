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
; z: the player's subsector cannot see item de of the mask at hl (a pointer in HRAM).  Keeps de
PvsTest:
    ldh a, [hPvsBank]
    ROMBANK
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld b, d
    ld c, e
    srl b
    rr c
    srl b
    rr c
    srl b
    rr c
    add hl, bc
    ld a, e
    and 7
    add LOW(BitTab)
    ld c, a
    ld b, HIGH(BitTab)
    ld a, [bc]
    and [hl]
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

; ---------------------------------------------------------------- a frame
RenderFrame::
    ldh a, [hFrame]
    inc a
    jr nz, .st
    call ClearVCache
    ld a, 1
.st ldh [hFrame], a
    ld a, 1
    ld [wPhase], a
    call SinCos
    ; this angle's multiplication tables: n * |cos|, n * |sin| for n = 0..255
    ldh a, [hAngle]
    and $C0
    ld e, a
    ldh a, [hAngle + 1]
    ld d, a
    ld hl, wTabAngle
    ld a, [hl+]
    cp e
    jr nz, .tabs
    ld a, [hl]
    cp d
    jr z, .tabsok
.tabs
    ld a, d
    ld [hl-], a
    ld [hl], e
    ldh a, [hCos]
    ld e, a
    ldh a, [hCos + 1]
    ld d, a
    and $80
    ld [wCosNeg], a
    jr z, .cp
    NEG_DE
.cp ld hl, MULC << 8
    call BuildMul
    ldh a, [hSin]
    ld e, a
    ldh a, [hSin + 1]
    ld d, a
    and $80
    ld [wSinNeg], a
    jr z, .sp
    NEG_DE
.sp ld hl, MULS << 8
    call BuildMul
.tabsok
    ; the view's two edges as lines through the player: a point is inside the left one when
    ; (cos + sin) dx + (sin - cos) dy >= 0, the right one when (cos - sin) dx + (sin + cos) dy >= 0 (halved here)
    ldh a, [hCos]
    ld e, a
    ldh a, [hCos + 1]
    ld d, a
    ldh a, [hSin]
    ld c, a
    ldh a, [hSin + 1]
    ld b, a
    ld h, d
    ld l, e
    add hl, bc
    sra h
    rr l
    ld a, l
    ld [wFrLa], a
    ld [wFrRb], a
    ld a, h
    ld [wFrLa + 1], a
    ld [wFrRb + 1], a
    ld a, c
    sub e
    ld l, a
    ld a, b
    sbc d
    ld h, a
    sra h
    rr l
    ld a, l
    ld [wFrLb], a
    ld a, h
    ld [wFrLb + 1], a
    ld a, e
    sub c
    ld l, a
    ld a, d
    sbc b
    ld h, a
    sra h
    rr l
    ld a, l
    ld [wFrRa], a
    ld a, h
    ld [wFrRa + 1], a
    call FindSubsector          ; the eye is 41 above the floor it stands on
    call SsecPtr
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    inc hl
    ldh a, [hBkPvs]
    add [hl]
    ldh [hPvsBank], a
    inc hl
    ld a, [hl+]
    ld h, [hl]
    ld l, a                     ; the row: nodes, then subsectors, then segs
    ld a, l
    ldh [hPvsNode], a
    ld a, h
    ldh [hPvsNode + 1], a
    ld a, [wPvsOffS]
    add l
    ldh [hPvsSsec], a
    ld a, [wPvsOffS + 1]
    adc h
    ldh [hPvsSsec + 1], a
    ld a, [wPvsOffG]
    add l
    ldh [hPvsSeg], a
    ld a, [wPvsOffG + 1]
    adc h
    ldh [hPvsSeg + 1], a
    ld h, d
    ld l, e
    call SegPtr
    ld bc, 4
    add hl, bc
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    call SectorPtr
    ld a, [hl+]
    ld [wPlayerZ], a
    add VIEWZ
    ldh [hViewZ], a
    ld a, [hl]
    ld [wPlayerZ + 1], a
    adc 0
    ldh [hViewZ + 1], a
    ld hl, COLS
    ld b, NCOL
    ld de, 28
.ic xor a
    ld [hl+], a
    ld a, 128
    ld [hl+], a
    ld a, 4
    ld [hl+], a
    ld a, 32
    ld [hl+], a
    add hl, de
    dec b
    jr nz, .ic
    ld a, NCOL
    ldh [hOpen], a
    ld hl, wBspStack
    ld a, [wNNodes]
    ld e, a
    ld a, [wNNodes + 1]
    ld d, a
    dec de
    ld a, e
    ld [hl+], a
    ld a, d
    ld [hl+], a
    ld a, l
    ldh [hBspSP], a
    ld a, h
    ldh [hBspSP + 1], a
.loop
    ldh a, [hOpen]
    or a
    jp z, .done
    ldh a, [hBspSP]
    ld l, a
    ldh a, [hBspSP + 1]
    ld h, a
    ld a, l
    cp LOW(wBspStack)
    jr nz, .pop
    ld a, h
    cp HIGH(wBspStack)
    jr z, .done
.pop
    dec hl
    ld d, [hl]
    dec hl
    ld e, [hl]
    ld a, l
    ldh [hBspSP], a
    ld a, h
    ldh [hBspSP + 1], a
    bit 7, d
    jr nz, .subsector
    ld hl, hPvsNode
    call PvsTest
    jr z, .loop
    ld h, d
    ld l, e
    call NodePtr
    ld a, l
    ld [wNodeRec], a
    ld a, h
    ld [wNodeRec + 1], a
    call NodeSide
    ld [wSide], a
    xor 1                       ; the far side goes under the near side
    call .child
    ld a, [wSide]
    call .child
    jp .loop
.child                          ; a = 0 (right) or 1 (left): onto the stack unless its box is out of view
    ld c, a
    ld hl, wNodeRec
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, c
    add a
    add 8
    add l
    ld l, a                     ; (a record does not cross a page)
    ld a, [hl+]
    ld e, a
    ld d, [hl]
    ld a, [wSide]               ; the side the player is on is not worth the test
    cp c
    jr z, .cpush
    push de
    ld a, c
    add a
    add a
    add a
    add 16
    ld c, a
    ld a, l
    and $E0
    add c
    ld l, a
    ld de, wBox
    ld b, 8
.cb ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .cb
    call BoxOutside
    pop de
    ret c
.cpush
    ldh a, [hBspSP]
    ld l, a
    ldh a, [hBspSP + 1]
    ld h, a
    ld a, e
    ld [hl+], a
    ld a, d
    ld [hl+], a
    ld a, l
    ldh [hBspSP], a
    ld a, h
    ldh [hBspSP + 1], a
    ret
.done
    ld a, 1
    ldh [rSVBK], a
    ret
.subsector
    res 7, d
    ld hl, hPvsSsec
    call PvsTest
    jp z, .loop
    ld h, d
    ld l, e
    call SsecPtr
    ld a, [hl+]
    ld [wSegIdx], a
    ld a, [hl+]
    ld [wSegIdx + 1], a
    ld a, [hl]
    ld [wSegLeft], a
.segs
    ld hl, wSegIdx
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    inc de
    ld a, d
    ld [hl-], a
    ld [hl], e
    dec de
    ld hl, hPvsSeg
    call PvsTest
    jr z, .noseg
    ld h, d
    ld l, e
    call DrawSeg
.noseg
    ld hl, wSegLeft
    dec [hl]
    jr nz, .segs
    jp .loop

; ---------------------------------------------------------------- a vertex in view space
; hl = vertex, de = where its 11 bytes go (flags, tx, tz, sx, s)
Transform:
    ld a, e
    ld [wVDest], a
    ld a, d
    ld [wVDest + 1], a
    ld a, h
    and 3
    add VC_BANK
    ldh [rSVBK], a
    ld a, h
    srl a
    srl a
    ld b, a                     ; tag
    ld a, l
    swap a
    ld e, a
    and $0F
    or $D0
    ld d, a
    ld a, e
    and $F0
    ld e, a                     ; de = the cache slot
    ldh a, [hFrame]
    ld c, a
    ld a, [de]
    cp c
    jr nz, .miss
    inc e
    ld a, [de]
    dec e
    cp b
    jr nz, .miss
    inc e
    inc e
    ld a, [wVDest]
    ld l, a
    ld a, [wVDest + 1]
    ld h, a
    ld b, 11
.h  ld a, [de]
    ld [hl+], a
    inc e
    dec b
    jr nz, .h
    ret
.miss
    ld a, c
    ld [de], a
    inc e
    ld a, b
    ld [de], a
    inc e
    ld a, e
    ld [wVEntry], a
    ld a, d
    ld [wVEntry + 1], a
    call VertexFetch
    ldh a, [hPX]
    ld l, a
    ldh a, [hPX + 1]
    ld h, a
    ld a, c
    sub l
    ld [wDx], a
    ld a, b
    sbc h
    ld [wDx + 1], a
    ldh a, [hPY]
    ld l, a
    ldh a, [hPY + 1]
    ld h, a
    ld a, e
    sub l
    ld [wDy], a
    ld a, d
    sbc h
    ld [wDy + 1], a
    ; tz = dx cos + dy sin
    ld hl, wDx
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    ld a, [wCosNeg]
    ld c, a
    ld b, MULC
    call MulTab
    ld a, l
    ld [wV + V_TZ], a
    ld a, h
    ld [wV + V_TZ + 1], a
    ld a, e
    ld [wV + V_TZ + 2], a
    ld hl, wDy
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    ld a, [wSinNeg]
    ld c, a
    ld b, MULS
    call MulTab
    ld a, [wV + V_TZ]
    add l
    ld [wV + V_TZ], a
    ld a, [wV + V_TZ + 1]
    adc h
    ld [wV + V_TZ + 1], a
    ld a, [wV + V_TZ + 2]
    adc e
    ld [wV + V_TZ + 2], a
    ; tx = dx sin - dy cos
    ld hl, wDx
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    ld a, [wSinNeg]
    ld c, a
    ld b, MULS
    call MulTab
    ld a, l
    ld [wV + V_TX], a
    ld a, h
    ld [wV + V_TX + 1], a
    ld a, e
    ld [wV + V_TX + 2], a
    ld hl, wDy
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    ld a, [wCosNeg]
    ld c, a
    ld b, MULC
    call MulTab
    ld a, [wV + V_TX]
    sub l
    ld [wV + V_TX], a
    ld a, [wV + V_TX + 1]
    sbc h
    ld [wV + V_TX + 2 - 1], a
    ld a, [wV + V_TX + 2]
    sbc e
    ld [wV + V_TX + 2], a
    ; inside the view's 90 degrees: tz > 0, |tx| <= tz
    xor a
    ld [wV], a
    ld hl, wV + V_TZ
    ld a, [hl+]
    ldh [hD0], a
    ld b, a
    ld a, [hl+]
    ldh [hD0 + 1], a
    or b
    ld b, a
    ld a, [hl]
    ldh [hD0 + 2], a
    bit 7, a
    jp nz, .store
    or b
    jp z, .store
    ld hl, wV + V_TX
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ld c, [hl]
    bit 7, c
    jr z, .txp
    xor a
    sub e
    ld e, a
    ld a, 0
    sbc d
    ld d, a
    ld a, 0
    sbc c
    ld c, a
.txp
    ld a, e
    ldh [hN0], a
    ld a, d
    ldh [hN0 + 1], a
    ld a, c
    ldh [hN0 + 2], a
    ldh a, [hD0]
    sub e
    ldh a, [hD0 + 1]
    sbc d
    ldh a, [hD0 + 2]
    sbc c
    jr c, .store
    ld a, 1
    ld [wV], a
    call FracDiv                ; |tx| / tz
    ld a, l
    ldh [hM0], a
    ld a, h
    ldh [hM0 + 1], a
    xor a
    ldh [hM0 + 2], a
    ld c, NCOL / 2
    call Mul8x24
    ld d, e
    ld e, h                     ; de = (NCOL / 2) |tx| / tz, 8.8
    ld hl, NCOL * 128
    ld a, [wV + V_TX + 2]
    bit 7, a
    jr z, .plus
    ld a, l
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    jr .sx
.plus
    add hl, de
.sx ld a, l
    ld [wV + V_SX], a
    ld a, h
    ld [wV + V_SX + 1], a
    xor a                       ; the scale: 80 / tz, u4.12
    ldh [hN0], a
    ldh [hN0 + 2], a
    ld a, 5
    ldh [hN0 + 1], a
    call FracDiv
    bit 7, h
    jr z, .sok
    ld hl, $7FFF
.sok
    ld a, l
    ld [wV + V_S], a
    ld a, h
    ld [wV + V_S + 1], a
.store
    ld a, [wVEntry]
    ld e, a
    ld a, [wVEntry + 1]
    ld d, a
    ld a, [wVDest]
    ld c, a
    ld a, [wVDest + 1]
    ld b, a
    ld hl, wV
.st ld a, [hl+]
    ld [de], a
    inc e
    ld [bc], a
    inc bc
    ld a, l
    cp LOW(wV + 11)
    jr nz, .st
    ret

; hP0..3 = s24 [hl] + s24 [de], and - (32 bits)
Add24:
    ld a, [de]
    add [hl]
    ldh [hP0], a
    inc hl
    inc de
    ld a, [de]
    adc [hl]
    ldh [hP0 + 1], a
    inc hl
    inc de
    ld a, [de]
    ld b, a
    adc [hl]
    ldh [hP0 + 2], a
    push af
    ld a, b
    rla
    sbc a
    ld b, a
    ld a, [hl]
    rla
    sbc a
    ld c, a
    pop af
    ld a, c
    adc b
    ldh [hP0 + 3], a
    ret
Sub24:
    ld a, [de]
    ld b, a
    ld a, [hl+]
    sub b
    ldh [hP0], a
    inc de
    ld a, [de]
    ld b, a
    ld a, [hl+]
    sbc b
    ldh [hP0 + 1], a
    inc de
    ld a, [de]
    ld b, a
    ld a, [hl]
    sbc b
    ldh [hP0 + 2], a
    push af
    ld a, b
    rla
    sbc a
    ld b, a
    ld a, [hl]
    rla
    sbc a
    ld c, a
    pop af
    ld a, c
    sbc b
    ldh [hP0 + 3], a
    ret
PtoU:
    ld hl, wU
    jr PtoHL
PtoW:
    ld hl, wW
PtoHL:
    ldh a, [hP0]
    ld [hl+], a
    ldh a, [hP0 + 1]
    ld [hl+], a
    ldh a, [hP0 + 2]
    ld [hl+], a
    ldh a, [hP0 + 3]
    ld [hl], a
    ret
Abs32:                          ; [hl], 4 bytes
    inc hl
    inc hl
    inc hl
    bit 7, [hl]
    dec hl
    dec hl
    dec hl
    ret z
    xor a
    sub [hl]
    ld [hl+], a
    REPT 3
    ld a, 0
    sbc [hl]
    ld [hl+], a
    ENDR
    ret

; The wall wA..wB crosses an edge of the view; wU, wW are its ends' distances from that edge's plane
; (opposite signs).  hl = the scale where it crosses.
ClipS:
    ld hl, wU
    call Abs32
    ld hl, wW
    call Abs32
    ld hl, wU                   ; w += u
    ld de, wW
    ld a, [de]
    add [hl]
    ld [de], a
    REPT 3
    inc hl
    inc de
    ld a, [de]
    adc [hl]
    ld [de], a
    ENDR
    ld hl, wU + 3               ; both >> 2
    call .shr2
    ld hl, wW + 3
    call .shr2
    ld hl, wU
    ld a, [hl+]
    ldh [hN0], a
    ld a, [hl+]
    ldh [hN0 + 1], a
    ld a, [hl]
    ldh [hN0 + 2], a
    ld hl, wW
    ld a, [hl+]
    ldh [hD0], a
    ld a, [hl+]
    ldh [hD0 + 1], a
    ld a, [hl]
    ldh [hD0 + 2], a
    call FracDiv                ; how far along, 0.16
    push hl
    ld hl, wB + V_TZ
    ld de, wA + V_TZ
    call Sub24                  ; dz
    ldh a, [hP0 + 3]
    ld [wQ], a                  ; its sign
    bit 7, a
    ld hl, hP0
    jr z, .dzp
    xor a
    sub [hl]
    ld [hl+], a
    ld a, 0
    sbc [hl]
    ld [hl+], a
    ld a, 0
    sbc [hl]
    ld [hl], a
.dzp
    ldh a, [hP0]
    ldh [hM0], a
    ldh a, [hP0 + 1]
    ldh [hM0 + 1], a
    ldh a, [hP0 + 2]
    ldh [hM0 + 2], a
    pop bc
    call MulU16xU24             ; hP0+2.. = t |dz| >> 16
    ld hl, wA + V_TZ
    ld a, [wQ]
    bit 7, a
    jr nz, .minus
    ldh a, [hP0 + 2]
    add [hl]
    ldh [hD0], a
    inc hl
    ldh a, [hP0 + 3]
    adc [hl]
    ldh [hD0 + 1], a
    inc hl
    ldh a, [hP0 + 4]
    adc [hl]
    ldh [hD0 + 2], a
    jr .tz
.minus
    ldh a, [hP0 + 2]
    ld b, a
    ld a, [hl+]
    sub b
    ldh [hD0], a
    ldh a, [hP0 + 3]
    ld b, a
    ld a, [hl+]
    sbc b
    ldh [hD0 + 1], a
    ldh a, [hP0 + 4]
    ld b, a
    ld a, [hl]
    sbc b
    ldh [hD0 + 2], a
.tz                             ; hD = tz at the crossing (it lies between the ends', so 24 bits hold it)
    ldh a, [hD0 + 2]
    bit 7, a
    jr nz, .max
    ld b, a
    ldh a, [hD0]
    or b
    ld b, a
    ldh a, [hD0 + 1]
    or b
    jr z, .max
    xor a
    ldh [hN0], a
    ldh [hN0 + 2], a
    ld a, 5
    ldh [hN0 + 1], a
    call FracDiv
    bit 7, h
    ret z
.max
    ld hl, $7FFF
    ret
.shr2
    REPT 2
    srl [hl]
    dec hl
    rr [hl]
    dec hl
    rr [hl]
    dec hl
    rr [hl]
    inc hl
    inc hl
    inc hl
    ENDR
    ret

; ---------------------------------------------------------------- a wall piece
; a = low byte of the edge's place in HRAM, hl = the height it is at
MakeEdge:
    ld [wEdgeDst], a
    ldh a, [hViewZ]
    ld e, a
    ldh a, [hViewZ + 1]
    ld d, a
    ld a, l
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    ld [wEdgeSign], a
    bit 7, h
    jr z, .pos
    NEG_HL
.pos
    ld a, h
    cp HIGH(DHMAX)
    jr c, .ok
    jr nz, .clamp
    ld a, l
    cp LOW(DHMAX)
    jr c, .ok
.clamp
    ld hl, DHMAX
.ok ld a, l
    ld [wEdgeMul], a
    ld a, h
    ld [wEdgeMul + 1], a
    ldh a, [hS0]
    ldh [hM0], a
    ldh a, [hS0 + 1]
    ldh [hM0 + 1], a
    ldh a, [hS0 + 2]
    ldh [hM0 + 2], a
    call MulDh                  ; hP0+2.. = |dh| s0 >> 12
    ld a, [wEdgeDst]
    ld c, a
    ld a, [wEdgeSign]
    bit 7, a
    jr nz, .yadd
    ldh a, [hP0 + 2]            ; y = 64.5 rows - it
    ld e, a
    ld a, $80
    sub e
    ldh [c], a
    inc c
    ldh a, [hP0 + 3]
    ld e, a
    ld a, $40
    sbc e
    ldh [c], a
    inc c
    ldh a, [hP0 + 4]
    ld e, a
    ld a, 0
    sbc e
    ldh [c], a
    inc c
    jr .step
.yadd
    ldh a, [hP0 + 2]
    add $80
    ldh [c], a
    inc c
    ldh a, [hP0 + 3]
    adc $40
    ldh [c], a
    inc c
    ldh a, [hP0 + 4]
    adc 0
    ldh [c], a
    inc c
.step
    push bc
    ld hl, wDsMag
    ld a, [hl+]
    ldh [hM0], a
    ld a, [hl+]
    ldh [hM0 + 1], a
    ld a, [hl]
    ldh [hM0 + 2], a
    call MulDh
    pop bc
    ld a, [wEdgeSign]
    ld e, a
    ld a, [wDsSign]
    xor e
    bit 7, a
    jr nz, .spos
    ldh a, [hP0 + 2]            ; the step is against the height's sign times the scale step's
    ld e, a
    xor a
    sub e
    ldh [c], a
    inc c
    ldh a, [hP0 + 3]
    ld e, a
    ld a, 0
    sbc e
    ldh [c], a
    inc c
    ldh a, [hP0 + 4]
    ld e, a
    ld a, 0
    sbc e
    ldh [c], a
    ret
.spos
    ldh a, [hP0 + 2]
    ldh [c], a
    inc c
    ldh a, [hP0 + 3]
    ldh [c], a
    inc c
    ldh a, [hP0 + 4]
    ldh [c], a
    ret

; hP0+2..hP0+4 = (wEdgeMul * hM) >> 12: a height's distance from the eye (0..4000) times a scale
MulDh:
    ld a, [wEdgeMul + 1]
    or a
    jr nz, .wide
    ld a, [wEdgeMul]            ; under 256: one byte's multiplication, then 12 bits down
    ld c, a
    call Mul8x24                ; d:e:h:l
    ld a, h
    swap a
    and $0F
    ld l, a
    ld a, e
    swap a
    ld h, a
    and $F0
    or l
    ldh [hP0 + 2], a
    ld a, h
    and $0F
    ld l, a
    ld a, d
    swap a
    ld h, a
    and $F0
    or l
    ldh [hP0 + 3], a
    ld a, h
    and $0F
    ldh [hP0 + 4], a
    ret
.wide
    ld hl, wEdgeMul
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld b, h
    ld c, l
    jp MulU16xU24

; the edge's row at this column (0..128) in a, and step it on.  Uses d, e
MACRO EDGE_ROW
    ldh a, [\1 + 3]
    ld e, a
    ldh a, [\1]
    add e
    ldh [\1], a
    ldh a, [\1 + 1]
    ld d, a
    ldh a, [\1 + 4]
    adc d
    ldh [\1 + 1], a
    ldh a, [\1 + 2]
    ld e, a
    ldh a, [\1 + 5]
    adc e
    ldh [\1 + 2], a
    ld a, e
    or a
    jr z, .mid\@
    rla
    sbc a
    cpl
    and 128
    jr .done\@
.mid\@
    ld a, d
    cp 129
    jr c, .done\@
    ld a, 128
.done\@
ENDM

; hl = seg
DrawSeg:
    ld a, 2
    ld [wPhase], a
    call .seg
    ld a, 1
    ld [wPhase], a
    ret
.seg
    call SegPtr
    ld c, LOW(hSeg)
    ld b, 16
.cp ld a, [hl+]
    ldh [c], a
    inc c
    dec b
    jr nz, .cp
    ; seen from behind?  (px - x1) dy - (py - y1) dx <= 0
    ldh a, [hSegV1]
    ld l, a
    ldh a, [hSegV1 + 1]
    ld h, a
    call VertexFetch
    ldh a, [hPX]
    sub c
    ld [wEx], a
    ldh a, [hPX + 1]
    sbc b
    ld [wEx + 1], a
    ldh a, [hPY]
    sub e
    ld [wEy], a
    ldh a, [hPY + 1]
    sbc d
    ld [wEy + 1], a
    ldh a, [hSegFlags]
    rra
    jr c, .vert
    rra
    jr c, .horiz
    ld hl, wEx
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    ld hl, wEy
    ld a, [hl+]
    ld b, [hl]
    ld c, a
    ldh a, [hSegDx]
    ld [wQ], a
    ldh a, [hSegDx + 1]
    ld [wQ + 1], a
    ldh a, [hSegDy]
    ld l, a
    ldh a, [hSegDy + 1]
    ld h, a
    call CrossSign
    ret c
    ret z
    jr .front
.vert                           ; dx = 0: in front if px - x1 has dy's sign
    ld hl, wEx
    ld a, [hl+]
    or [hl]
    ret z
    ldh a, [hSegDy + 1]
    xor [hl]
    bit 7, a
    ret nz
    jr .front
.horiz                          ; dy = 0: in front if py - y1 has not dx's sign
    ld hl, wEy
    ld a, [hl+]
    or [hl]
    ret z
    ldh a, [hSegDx + 1]
    xor [hl]
    bit 7, a
    ret z
.front
    ldh a, [hSegV1]
    ld l, a
    ldh a, [hSegV1 + 1]
    ld h, a
    ld de, wA
    call Transform
    ldh a, [hSegV2]
    ld l, a
    ldh a, [hSegV2 + 1]
    ld h, a
    ld de, wB
    call Transform
    ; the left end
    ld a, [wA]
    or a
    jr z, .clipL
    ld hl, wA + V_SX
    ld de, wSxA
    call .copy4
    jr .right
.clipL                          ; it must come in across the view's left edge
    ld hl, wA + V_TX
    ld de, wA + V_TZ
    call Add24
    ldh a, [hP0 + 3]
    bit 7, a
    ret z
    call PtoU
    ld hl, wB + V_TX
    ld de, wB + V_TZ
    call Add24
    ldh a, [hP0 + 3]
    bit 7, a
    ret nz
    ld b, a
    ldh a, [hP0]
    or b
    ld b, a
    ldh a, [hP0 + 1]
    or b
    ld b, a
    ldh a, [hP0 + 2]
    or b
    ret z
    call PtoW
    call ClipS
    ld a, l
    ld [wSA], a
    ld a, h
    ld [wSA + 1], a
    xor a
    ld [wSxA], a
    ld [wSxA + 1], a
.right
    ld a, [wB]
    or a
    jr z, .clipR
    ld hl, wB + V_SX
    ld de, wSxB
    call .copy4
    jr .span
.clipR                          ; it must leave across the right edge
    ld hl, wA + V_TZ
    ld de, wA + V_TX
    call Sub24
    ldh a, [hP0 + 3]
    bit 7, a
    ret nz
    ld b, a
    ldh a, [hP0]
    or b
    ld b, a
    ldh a, [hP0 + 1]
    or b
    ld b, a
    ldh a, [hP0 + 2]
    or b
    ret z
    call PtoU
    ld hl, wB + V_TZ
    ld de, wB + V_TX
    call Sub24
    ldh a, [hP0 + 3]
    bit 7, a
    ret z
    call PtoW
    call ClipS
    ld a, l
    ld [wSB], a
    ld a, h
    ld [wSB + 1], a
    xor a
    ld [wSxB], a
    ld a, NCOL
    ld [wSxB + 1], a
.span                           ; columns xa..xb-1: those whose middles it covers
    ld a, [wSxA]
    add 127
    ld a, [wSxA + 1]
    adc 0
    ld b, a
    ld a, [wSxB]
    add 127
    ld a, [wSxB + 1]
    adc 0
    ld c, a
    cp b
    ret z
    ret c
    ld a, b
    call ColPtr
    ld de, 31
.nl ld a, [hl+]                 ; leave out closed columns at both ends
    cp [hl]
    jr c, .nlok
    add hl, de
    inc b
    ld a, b
    cp c
    ret z
    jr .nl
.nlok
    ld a, c
    dec a
    call ColPtr
    ld de, -33
.nr ld a, [hl+]
    cp [hl]
    jr c, .nrok
    add hl, de
    dec c
    jr .nr
.nrok
    ld a, b
    ldh [hXa], a
    ld a, c
    ldh [hXb], a
    sub b
    ldh [hCnt], a
    ; the scale's step per column: (sb - sa) / (sxb - sxa)
    ld a, [wSxA]
    ld e, a
    ld a, [wSxA + 1]
    ld d, a
    ld a, [wSxB]
    sub e
    ld l, a
    ld a, [wSxB + 1]
    sbc d
    ld h, a
    xor a
    ld [wDsMag], a
    ld [wDsMag + 1], a
    ld [wDsMag + 2], a
    ld [wDsSign], a
    ld a, h
    cp 1
    jr c, .nods
    jr nz, .dods
    ld a, l
    or a
    jr z, .nods
.dods
    ld a, l
    ldh [hD0], a
    ld a, h
    ldh [hD0 + 1], a
    xor a
    ldh [hD0 + 2], a
    ldh [hN0], a
    ldh [hN0 + 2], a
    inc a
    ldh [hN0 + 1], a
    call FracDiv                ; 1 / width
    ld a, l
    ldh [hM0], a
    ld a, h
    ldh [hM0 + 1], a
    xor a
    ldh [hM0 + 2], a
    ld a, [wSA]
    ld e, a
    ld a, [wSA + 1]
    ld d, a
    ld a, [wSB]
    sub e
    ld c, a
    ld a, [wSB + 1]
    sbc d
    ld b, a
    bit 7, b
    jr z, .dpos
    ld a, $80
    ld [wDsSign], a
    NEG_BC
.dpos
    call MulU16xU24
    ldh a, [hP0 + 1]
    ld [wDsMag], a
    ldh a, [hP0 + 2]
    ld [wDsMag + 1], a
    ldh a, [hP0 + 3]
    ld [wDsMag + 2], a
.nods
    ; the scale at the first column's middle
    ld a, [wSxA]
    ld e, a
    ld a, 128
    sub e
    ld c, a
    ld a, [wSxA + 1]
    ld e, a
    ldh a, [hXa]
    sbc e
    ld b, a
    ld hl, wDsMag
    ld a, [hl+]
    ldh [hM0], a
    ld a, [hl+]
    ldh [hM0 + 1], a
    ld a, [hl]
    ldh [hM0 + 2], a
    call MulU16xU24
    ld a, [wDsSign]
    or a
    jr nz, .s0sub
    ldh a, [hP0 + 1]
    ld l, a
    ld a, [wSA]
    ld e, a
    ldh a, [hP0 + 2]
    add e
    ld h, a
    ld a, [wSA + 1]
    ld e, a
    ldh a, [hP0 + 3]
    adc e
    ld d, a
    ldh a, [hP0 + 4]
    adc 0
    ld e, a
    jr .s0clamp
.s0sub
    ldh a, [hP0 + 1]
    ld e, a
    xor a
    sub e
    ld l, a
    ldh a, [hP0 + 2]
    ld e, a
    ld a, [wSA]
    sbc e
    ld h, a
    ldh a, [hP0 + 3]
    ld e, a
    ld a, [wSA + 1]
    sbc e
    ld d, a
    ldh a, [hP0 + 4]
    ld e, a
    ld a, 0
    sbc e
    ld e, a
.s0clamp
    bit 7, e
    jr z, .s0pos
    ld hl, 0
    ld d, l
    jr .s0store
.s0pos
    ld a, e
    or a
    jr nz, .s0max
    bit 7, d
    jr z, .s0store
.s0max
    ld hl, $FFFF
    ld d, $7F
.s0store
    ld a, l
    ldh [hS0], a
    ld a, h
    ldh [hS0 + 1], a
    ld a, d
    ldh [hS0 + 2], a
    ; the sectors either side
    ldh a, [hSegFront]
    ld l, a
    ldh a, [hSegFront + 1]
    ld h, a
    call SectorPtr
    ld de, wF
    ld b, 7
.cf ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .cf
    ld hl, wF
    ld a, [hl+]
    ld [wFf], a
    ld a, [hl+]
    ld [wFf + 1], a
    ld a, [hl+]
    ld [wFc], a
    ld a, [hl+]
    ld [wFc + 1], a
    ld a, [hl+]
    ldh [hFcol], a
    ld a, [hl]
    ldh [hCcol], a
    ldh a, [hSegBack + 1]
    inc a
    jr nz, .two
    ld c, (1 << F_ONE) | (1 << F_MARKC) | (1 << F_MARKF)
    jp .marks
.two
    ldh a, [hSegBack]
    ld l, a
    ldh a, [hSegBack + 1]
    ld h, a
    call SectorPtr
    ld de, wK
    ld b, 7
.ck ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .ck
    ld a, [wF + 6]              ; sky on both sides: no upper wall
    ld b, a
    ld a, [wK + 6]
    and b
    jr z, .nosky
    ld a, [wK + 2]
    ld [wFc], a
    ld a, [wK + 3]
    ld [wFc + 1], a
.nosky
    ld c, 0
    ld hl, wK + 2               ; the ceilings
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [wFc]
    ld e, a
    ld a, [wFc + 1]
    ld d, a
    call CmpS16
    jr z, .ceq
    set F_MARKC, c
    jr nc, .cdone
    set F_UP, c
    jr .cdone
.ceq
    ld a, [wK + 5]
    ld b, a
    ldh a, [hCcol]
    cp b
    jr z, .cdone
    set F_MARKC, c
.cdone
    ld hl, wK                   ; the floors
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [wFf]
    ld e, a
    ld a, [wFf + 1]
    ld d, a
    call CmpS16
    jr z, .feq
    set F_MARKF, c
    jr c, .fdone
    set F_LO, c
    jr .fdone
.feq
    ld a, [wK + 4]
    ld b, a
    ldh a, [hFcol]
    cp b
    jr z, .fdone
    set F_MARKF, c
.fdone
    ; shut (a door): back floor >= front ceiling, back ceiling <= front floor, back ceiling <= back floor
    ld a, [wFc]                 ; hl = back floor still
    ld e, a
    ld a, [wFc + 1]
    ld d, a
    call CmpS16
    jr nc, .shut
    ld d, h                     ; de = back floor
    ld e, l
    ld hl, wK + 2
    ld a, [hl+]
    ld h, [hl]
    ld l, a                     ; hl = back ceiling
    call CmpS16
    jr c, .shut
    jr z, .shut
    ld d, h
    ld e, l                     ; de = back ceiling
    ld a, [wFf]
    ld l, a
    ld a, [wFf + 1]
    ld h, a
    call CmpS16                 ; front floor < back ceiling?
    jr c, .notshut
.shut
    ld a, c
    or (1 << F_MARKC) | (1 << F_MARKF) | (1 << F_SOLID)
    ld c, a
.notshut
    ld a, c
    ldh [hFl], a
    bit F_UP, c
    jr z, .noup
    ld hl, wK + 2
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, LOW(hEu)
    call MakeEdge
.noup
    ldh a, [hFl]
    bit F_LO, a
    jr z, .nolo
    ld hl, wK
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, LOW(hEl)
    call MakeEdge
.nolo
    ldh a, [hFl]
    ld c, a
.marks
    ld a, [wFf]                 ; a floor at or above the eye is not seen
    ld l, a
    ld a, [wFf + 1]
    ld h, a
    ldh a, [hViewZ]
    ld e, a
    ldh a, [hViewZ + 1]
    ld d, a
    call CmpS16
    jr c, .mf
    res F_MARKF, c
.mf ld a, [wFc]                 ; nor a ceiling at or below it, but the sky is
    ld l, a
    ld a, [wFc + 1]
    ld h, a
    call CmpS16
    jr z, .mc0
    jr nc, .mc
.mc0
    ld a, [wF + 6]
    or a
    jr nz, .mc
    res F_MARKC, c
.mc ld a, c
    ldh [hFl], a
    ld a, [wFc]
    ld l, a
    ld a, [wFc + 1]
    ld h, a
    ld a, LOW(hEt)
    call MakeEdge
    ld a, [wFf]
    ld l, a
    ld a, [wFf + 1]
    ld h, a
    ld a, LOW(hEb)
    call MakeEdge
    ld a, 1
    ldh [rSVBK], a
    ; ---- the columns
    ld a, 3
    ld [wPhase], a
    ldh a, [hXa]
    call ColPtr
.col
    EDGE_ROW hEt
    ldh [hRt], a
    EDGE_ROW hEb
    ldh [hRb], a
    ldh a, [hFl]
    bit F_UP, a
    jr z, .eu
    EDGE_ROW hEu
    ldh [hRu], a
.eu ldh a, [hFl]
    bit F_LO, a
    jr z, .el
    EDGE_ROW hEl
    ldh [hRl], a
.el ld a, [hl+]
    ld d, a                     ; d = ctop
    ld a, [hl-]
    ld e, a                     ; e = cbot
    ld a, d
    cp e
    jp nc, .next
    ldh a, [hRt]                ; b = the wall's first row, c = the row after its last, within what is open
    cp d
    jr nc, .y1
    ld a, d
.y1 cp e
    jr c, .y2
    ld a, e
.y2 ld b, a
    ldh a, [hRb]
    cp b
    jr nc, .y3
    ld a, b
.y3 cp e
    jr c, .y4
    ld a, e
.y4 ld c, a
    ldh a, [hFl]
    bit F_MARKC, a
    jr z, .nc
    ld a, d
    cp b
    jr nc, .nc
    ldh a, [hCcol]
    ld d, a
    ld a, b
    call EmitTop
.nc ldh a, [hFl]
    bit F_MARKF, a
    jr z, .nf
    inc l
    ld a, [hl-]
    ld e, a
    ld a, c
    cp e
    jr nc, .nf
    ldh a, [hFcol]
    ld d, a
    ld a, c
    call EmitBot
.nf ldh a, [hFl]
    bit F_ONE, a
    jr z, .twos
    ld a, b
    cp c
    jr nc, .close
    ldh a, [hSegMcol]
    ld d, a
    ld a, c
    call EmitTop
.close
    ld [hl], 255
    jr .closed
.twos
    bit F_UP, a
    jr z, .noupw
    ldh a, [hRu]                ; the upper wall ends at the back ceiling
    cp b
    jr nc, .u1
    ld a, b
.u1 cp c
    jr c, .u2
    ld a, c
.u2 cp b
    jr z, .u3
    ld e, a
    ldh a, [hSegUcol]
    ld d, a
    ld a, e
    call EmitTop
    jr .updone
.u3 ld [hl], a
    jr .updone
.noupw
    bit F_MARKC, a
    jr z, .updone
    ld [hl], b
.updone
    ldh a, [hFl]
    bit F_LO, a
    jr z, .nolow
    ldh a, [hRl]                ; the lower wall starts at the back floor
    cp c
    jr c, .l1
    ld a, c
.l1 ld e, [hl]
    cp e
    jr nc, .l2
    ld a, e
.l2 cp c
    jr nc, .l3
    ld e, a
    ldh a, [hSegLcol]
    ld d, a
    ld a, e
    call EmitBot
    jr .lodone
.l3 inc l
    ld [hl], a
    dec l
    jr .lodone
.nolow
    bit F_MARKF, a
    jr z, .lodone
    inc l
    ld [hl], c
    dec l
.lodone
    ldh a, [hFl]
    bit F_SOLID, a
    jr z, .chk
    ld [hl], 255
.chk
    ld a, [hl+]
    cp [hl]
    dec hl
    jr c, .next
.closed
    ldh a, [hOpen]
    dec a
    ldh [hOpen], a
.next
    ld a, l
    add 32
    ld l, a
    jr nc, .nx
    inc h
.nx ldh a, [hCnt]
    dec a
    ldh [hCnt], a
    jp nz, .col
    ret
.copy4
    ld b, 4
.c4 ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .c4
    ret

; a run down to row a (colour d) on the column's top list; ctop = a.  hl = the record (kept), bc kept
EmitTop:
    ld [hl], a
    ld e, a
    push hl
    push bc
    ld b, l
    inc l
    inc l
    ld a, [hl+]                 ; hl -> C_BOFF
    ld c, a
    cp 4
    jr z, .new
    add b
    sub 2
    ld l, a
    ld a, [hl]
    cp d
    jr nz, .new2
    inc l
    ld [hl], e                  ; the same colour again: the last run grows
    jr .out
.new2
    ld a, b
    add 3
    ld l, a
.new
    ld a, [hl]
    sub c
    cp 4
    jr c, .full
    ld a, b
    add c
    ld l, a
    ld [hl], d
    inc l
    ld [hl], e
    ld a, b
    add 2
    ld l, a
    ld a, c
    add 2
    ld [hl], a
    jr .out
.full
    ld a, c
    cp 4
    jr z, .out
    add b
    dec a
    ld l, a
    ld [hl], e
.out
    pop bc
    pop hl
    ret

; a run from row a up to the last one's start (colour d) on the bottom list; cbot = a
EmitBot:
    ld e, a
    push hl
    push bc
    ld b, l
    inc l
    ld [hl+], a                 ; hl -> C_TOFF
    ld a, [hl+]
    ld c, a
    ld a, [hl]
    cp 32
    jr z, .new
    add b
    ld l, a
    inc l
    ld a, [hl-]
    cp d
    jr nz, .new2
    ld [hl], e
    jr .out
.new2
    ld a, b
    add 3
    ld l, a
.new
    ld a, [hl]
    sub c
    cp 4
    jr c, .full
    ld a, [hl]
    sub 2
    ld [hl], a
    add b
    ld l, a
    ld [hl], e
    inc l
    ld [hl], d
    jr .out
.full
    ld a, [hl]
    cp 32
    jr z, .out
    add b
    ld l, a
    ld [hl], e
.out
    pop bc
    pop hl
    ret

; carry: the box wBox (top, bottom, left, right: map units) is wholly outside one of the view's two edges.
; In units of 64, rounded so as never to call a box outside that is not.
BoxOutside:
    ld hl, wFrLa
    call .plane
    ret c
    ld hl, wFrRa
.plane                          ; hl -> a, b (words): is a x + b y < 0 at the box's corner furthest along (a, b)?
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld b, a
    push hl
    ld hl, wBox + 4             ; left
    bit 7, b
    jr nz, .x
    inc hl                      ; right
    inc hl
.x  ld a, [hl+]
    ld h, [hl]
    ld l, a
    ldh a, [hPX]
    ld e, a
    ldh a, [hPX + 1]
    ld d, a
    ld a, l
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    call .term
    pop hl
    jr c, .in
    push de
    ld a, [hl+]
    ld c, a
    ld b, [hl]
    ld hl, wBox + 2             ; bottom
    bit 7, b
    jr nz, .y
    dec hl                      ; top
    dec hl
.y  ld a, [hl+]
    ld h, [hl]
    ld l, a
    ldh a, [hPY]
    ld e, a
    ldh a, [hPY + 1]
    ld d, a
    ld a, l
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    call .term
    pop hl
    jr c, .in
    add hl, de
    bit 7, h
    jr z, .in
    scf
    ret
.in or a
    ret
; de = bc (a coefficient, -181..181) * hl / 64, hl rounded away from where the coefficient points;
; carry: hl is too far to say
.term
    ld a, h
    add 30
    cp 60
    jr nc, .far
    add hl, hl
    add hl, hl
    ld a, h                     ; floor(hl / 64)
    bit 7, b
    jr nz, .neg
    inc a
    jr .mul
.neg
    ld l, a
    xor a
    sub c
    ld c, a
    ld a, l
.mul
    ld l, b                     ; the product's sign
    bit 7, a
    jr z, .xp
    cpl
    inc a
    ld h, a
    ld a, l
    xor $80
    ld l, a
    ld a, h
.xp ld b, a
    push hl
    call Mul8x8
    pop hl
    bit 7, l
    jr z, .tdone
    NEG_DE
.tdone
    or a
    ret
.far
    scf
    ret

; the table at hl (a page of low bytes, then a page of high bytes): n * de for n = 0..255 (de = 0..256)
BuildMul:
    ld bc, 0
.l  ld [hl], c
    inc h
    ld [hl], b
    dec h
    ld a, c
    add e
    ld c, a
    ld a, b
    adc d
    ld b, a
    inc l
    jr nz, .l
    ret

; de (signed) * this frame's cos or sin (b = its table's page, c = $80 if it is negative) -> e:h:l (24 bits, signed)
MulTab:
    ld a, d
    xor c
    ldh [hT0], a
    bit 7, d
    jr z, .p
    NEG_DE
.p  ld h, b
    ld l, e
    ld a, [hl]
    inc h
    ld c, [hl]
    ld h, b
    ld l, d
    ld e, a
    ld a, [hl]
    add c
    ld d, a
    inc h
    ld a, [hl]
    adc 0
    ld l, e
    ld h, d
    ld e, a
    ldh a, [hT0]
    rla
    ret nc
    xor a
    sub l
    ld l, a
    ld a, 0
    sbc h
    ld h, a
    ld a, 0
    sbc e
    ld e, a
    ret
