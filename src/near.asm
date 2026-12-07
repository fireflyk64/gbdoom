; The hybrid renderer (tools/hybrid.py, line for line): the far things are a stored panorama, as cells; the near
; walls are written over it as cells straight from their edges.  The picture is a strip of the cylinder round
; the player: 8 pixels a cell, 80 cells a turn; the map column of strip cell c (0..159, two turns) is c & 31,
; so turning is the scroll register alone.
DEF FAR_T       EQU $B000       ; cart RAM: the place's panorama, 16 rows of 80 (+ the first 24 again) tiles
DEF FAR_A       EQU $B800       ;   and attributes
DEF FAR_W       EQU 104
DEF STATE       EQU $D400       ; WRAM bank 1: per map column 16 cells' states
DEF ACACHE      EQU $A000       ; cart RAM: per vertex, the frame it was worked out in and its angle
DEF ST_CLOSED   EQU $40         ; $80 | u << 2 | fill: an edge waiting for its other colour (u: it is colour 1)
                                ; $C0 | side << 2 | n: an upright boundary waiting for its other side
DEF NWIN        EQU 20          ; cells drawn: the 16 or 17 seen and a margin to turn into
DEF LcosTab     EQU $4800
DEF ExpTab      EQU $5200
DEF AtanTab     EQU $6A00
DEF EdgeTab     EQU $7400
DEF NONE        EQU $FF

MACRO LDHL16
    ld a, [\1]
    ld l, a
    ld a, [\1 + 1]
    ld h, a
ENDM
MACRO LDDE16
    ld a, [\1]
    ld e, a
    ld a, [\1 + 1]
    ld d, a
ENDM
MACRO LDBC16
    ld a, [\1]
    ld c, a
    ld a, [\1 + 1]
    ld b, a
ENDM

SECTION "nvars", WRAM0
wHead:: dw                      ; where the player looks: pixels along the strip, 0..1279 (two turns)
wPlace:: dw                     ; the place whose panorama is loaded
nC0:: db                        ; the first cell drawn (0..159)
nCx: db                         ; ... in the panorama (0..79)
nLeft: dw                       ; ... as an angle (half pixels, 0..1279)
nSegIdx: dw
nTa: dw
nSpan: dw
nCa: db                         ; the 2-pixel columns of the window the seg covers
nCb: db
nUx: dw                         ; the seg's direction (1.14), the angle straight at it
nUy: dw
nTn: dw
nAx: dw
nAy: dw
nLkd: dw
nHasBack: db
nTop: db
nBot: db
nNE: db                         ; edges: sign of (height - eye), 256 log2 of the rows it is from the middle at distance 1
nNZ: db
nEdge: ds 12                    ; per edge: the sign, then the log (2)
nEK: ds 16                      ; per edge, for its tile's either sense: the cell's state, its palette (0, -: no cell)
nZone: ds 5                     ; what is above, between and below them: a surface (| $80: a flat), or NONE
nYl: ds 4                       ; the edges' rows + 64 at the cell column's left and right
nYr: ds 4
nFirst: ds 4                    ; the rows (+ 8) of cells each edge crosses: first, one past the last
nEnd: ds 4
nPhi: dw
nLc: dw
nK: db
nK1: db
nPart: db                       ; 0: the whole cell column; $80 | right << 6 | n: its left n columns, or from n on
nMinor: db                      ; ... and that is the lesser part
nRow: db
nZi: db
nJ: db
nBase: db
nM: db
nKa: db                         ; the cell columns of the window being drawn this time: from, to before
nKb: db
nNewPlace: db
nDelta: db
nLastC0: db
nLastPos: ds 4
nStale: db                      ; halves of the window not drawn since the player last stepped: 1 left, 2 right
nHalf: db
nDrew:: db
nOpen: db                       ; columns of the window not yet closed
nValid: db
nDone: ds 32                    ; per map column: all its cells are closed
nStLo: db
nStHi: db
nTile: db
nAttr: db
nZa: db
nZb: db
nKnown: db

SECTION "nbounds", WRAM0, ALIGN[6]
nTopB: ds 32                    ; per map column: its first row still open,
nBotB: ds 32                    ;   one past its last

SECTION "near", ROM0
RenderHybrid::
    ldh a, [hFrame]
    inc a
    jr nz, .st
    ld hl, ACACHE
    ld de, 4
.ca ld [hl], 0
    add hl, de
    ld a, h
    cp HIGH(FAR_T)
    jr nz, .ca
    ld a, 1
.st ldh [hFrame], a
    di
    LDHL16 wHead
    ei
    ld bc, 1204                 ; the window: from 76 pixels left of the middle, rounded down to a cell
    add hl, bc
    REPT 3
    srl h
    rr l
    ENDR
    ld a, h
    or a
    jr nz, .sub
    ld a, l
    cp 160
    jr c, .c0
.sub
    ld a, l
    sub 160
.c0 ld [nC0], a
    cp 80
    jr c, .cx
    sub 80
.cx ld [nCx], a
    ld a, [nC0]
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, h
    cp 5
    jr c, .lf
    sub 5
    ld h, a
.lf ld a, l
    ld [nLeft], a
    ld a, h
    ld [nLeft + 1], a
    call FindSubsector          ; the eye is 41 above the floor it stands on
    ld a, l
    ld [wSsec], a
    ld a, h
    ld [wSsec + 1], a
    call SsecPtr
    ld a, [hl+]
    ld h, [hl]
    ld l, a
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
    ld a, 1
    ldh [rSVBK], a
    ld a, 7
    ld [wPhase], a
    xor a
    ld [nNewPlace], a
    call PlaceFar
    ; what to draw: the columns that came into the window if the player only turned; half of the window, the
    ; halves by turns, when he stepped or the far picture changed; all of it if both (or a view is being
    ; checked); nothing if nothing changed
    ld a, [nC0]
    ld hl, nLastC0
    ld b, [hl]
    ld [hl], a
    sub b
    jr nc, .d1
    add 160
.d1 ld [nDelta], a              ; how many cells the window moved along the strip
    ld hl, nLastPos
    ld c, LOW(hPX)
    ld d, 0
    REPT 2
    ldh a, [c]
    cp [hl]
    jr z, @ + 3
    inc d
    ld [hl+], a
    inc c
    ENDR
    inc c                       ; (hPYf lies between)
    REPT 2
    ldh a, [c]
    cp [hl]
    jr z, @ + 3
    inc d
    ld [hl+], a
    inc c
    ENDR
    ld a, [wViewDirty]          ; (a door moved: as if he had stepped)
    ld e, a
    xor a
    ld [wViewDirty], a
    ld a, [nNewPlace]
    or d
    or e
    jr z, .still
    ld a, 3                     ; he stepped, or the far picture is another: both halves are old
    ld [nStale], a
.still
    ld a, [wTest]
    or a
    jr nz, .full
    ld a, [nDelta]
    or a
    jr z, .same
    ld b, a                     ; the window moved: if that is all, only the columns that came into it
    ld a, [nStale]
    or a
    jr nz, .full
    ld a, b
    cp NWIN
    jr nc, .fromleft
    ld a, NWIN
    sub b
    ld [nKa], a
    ld a, NWIN
    ld [nKb], a
    jr .wn
.fromleft
    ld a, 160
    sub b
    cp NWIN
    jr nc, .full
    ld [nKb], a
    xor a
    ld [nKa], a
    jr .wn
.same
    ld a, [nStale]
    or a
    jr nz, .half
    ld [nDrew], a               ; nothing to do
    ret
.half
    ld a, [nHalf]
    xor 1
    ld b, a
    inc a
    ld c, a                     ; its bit: 1 the left half, 2 the right
    ld a, [nStale]
    and c
    jr nz, .gh
    ld a, b                     ; that one is fresh: the other
    xor 1
    ld b, a
    inc a
    ld c, a
.gh ld a, b
    ld [nHalf], a
    ld a, c
    cpl
    ld c, a
    ld a, [nStale]
    and c
    ld [nStale], a
    ld a, b
    or a
    jr nz, .rh
    xor a
    ld [nKa], a
    ld a, NWIN / 2
    ld [nKb], a
    jr .wn
.rh ld a, NWIN / 2
    ld [nKa], a
    ld a, NWIN
    ld [nKb], a
    jr .wn
.full
    xor a
    ld [nKa], a
    ld [nStale], a
    ld a, NWIN
    ld [nKb], a
.wn ld a, 1
    ld [nDrew], a
    ld a, 8
    ld [wPhase], a
    call CopyFar
    ld hl, nDone
    xor a
    ld b, 32
.cn ld [hl+], a
    dec b
    jr nz, .cn
    ld hl, nTopB
    ld b, 32
.ct ld [hl+], a
    dec b
    jr nz, .ct
    ld a, 16
    ld b, 32
.cb ld [hl+], a
    dec b
    jr nz, .cb
    ld a, [nKa]
    ld b, a
    ld a, [nKb]
    sub b
    ld [nOpen], a
    xor a
    ld hl, STATE
    ld b, 64
.cs
    REPT 8
    ld [hl+], a
    ENDR
    dec b
    jr nz, .cs
    ; the draw script for this subsector and this eighth of a turn (tools/script.py)
    ldh a, [hAngle + 1]
    add $08
    swap a
    and 15
    ld c, a
    ld hl, wSsec
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld b, 0
    add hl, bc                  ; subsector * 16 + direction: a 4-byte entry each
    ld a, h
    swap a
    and $0F
    ld b, a
    ld a, [wBkScrT]
    call Ptr4
    ld a, [wBkScr]
    add [hl]
    ld [wScrBank], a
    inc hl
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [wScrBank]
    ROMBANK
    ld a, [hl+]                 ; its length, then its words
    ld e, a
    ld a, [hl+]
    ld d, a
    ld a, l
    ld [wScrPtr], a
    ld a, h
    ld [wScrPtr + 1], a
    add hl, de
    ld a, l
    ld [wScrEnd], a
    ld a, h
    ld [wScrEnd + 1], a
    ld hl, wBspStack
    ld a, l
    ldh [hBspSP], a
    ld a, h
    ldh [hBspSP + 1], a
.next
    ld a, [nOpen]               ; every column closed: the walls behind cannot show
    or a
    jp z, .done
    ld hl, wScrPtr
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [wScrEnd]
    cp l
    jr nz, .word
    ld a, [wScrEnd + 1]
    cp h
    jr nz, .word
    ; the end of this stretch: on to the one waiting, if any
    ldh a, [hBspSP]
    ld l, a
    ldh a, [hBspSP + 1]
    ld h, a
    ld a, l
    cp LOW(wBspStack)
    jr nz, .pop
    ld a, h
    cp HIGH(wBspStack)
    jp z, .done
.pop
    ld de, wScrEnd + 1
    REPT 4
    dec hl
    ld a, [hl]
    ld [de], a
    dec de
    ENDR
    ld a, l
    ldh [hBspSP], a
    ld a, h
    ldh [hBspSP + 1], a
    jr .next
.word
    ld a, [wScrBank]
    ROMBANK
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    bit 7, d
    jr nz, .test
    ld a, l
    ld [wScrPtr], a
    ld a, h
    ld [wScrPtr + 1], a
    ld h, d
    ld l, e
    call NearSeg
    jr .next
.test                           ; a node whose line crosses the subsector: its two sides, nearer first
    res 7, d
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld b, a                     ; A's length
    push de
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a                     ; B's length
    ld a, l
    ld [wScrPtr], a             ; A's start
    ld a, h
    ld [wScrPtr + 1], a
    add hl, bc
    ld a, l
    ld [wScrAE], a              ; A's end, B's start
    ld a, h
    ld [wScrAE + 1], a
    add hl, de
    ld a, l
    ld [wScrBE], a
    ld a, h
    ld [wScrBE + 1], a
    pop hl
    call NodePtr
    call NodeSide
    or a
    jp z, .next                 ; right of it: A then B, as they lie
    ldh a, [hBspSP]             ; left: B, then A, then what follows B
    ld l, a
    ldh a, [hBspSP + 1]
    ld h, a
    ld a, [wScrBE]
    ld [hl+], a
    ld a, [wScrBE + 1]
    ld [hl+], a
    ld a, [wScrEnd]
    ld [hl+], a
    ld a, [wScrEnd + 1]
    ld [hl+], a
    ld a, [wScrPtr]
    ld [hl+], a
    ld a, [wScrPtr + 1]
    ld [hl+], a
    ld a, [wScrAE]
    ld [hl+], a
    ld a, [wScrAE + 1]
    ld [hl+], a
    ld a, l
    ldh [hBspSP], a
    ld a, h
    ldh [hBspSP + 1], a
    ld hl, wScrAE
    ld a, [hl+]
    ld [wScrPtr], a
    ld a, [hl]
    ld [wScrPtr + 1], a
    ld hl, wScrBE
    ld a, [hl+]
    ld [wScrEnd], a
    ld a, [hl]
    ld [wScrEnd + 1], a
    jp .next
.done
    jp Settle


; hl = heading in pixels -> hAngle (0 east, counter-clockwise, 65536 a turn): -(102.5 * heading)
HeadAngle::
    di
    LDHL16 wHead
    ei
    ld d, h
    ld e, l
    add hl, hl
    ld b, h
    ld c, l
    add hl, hl
    add hl, bc
    ld b, h
    ld c, l                     ; 6 x
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, bc                  ; 102 x
    srl d
    rr e
    add hl, de
    xor a
    sub l
    ldh [hAngle], a
    ld a, 0
    sbc h
    ldh [hAngle + 1], a
    ret

; ---------------------------------------------------------------- the far panorama
; the block of the map the player is in says which place's panorama to show; unpack it if it is another
PlaceFar:
    ldh a, [hPX]
    sub LOW(HY_MINX & $FFFF)
    ld e, a
    ldh a, [hPX + 1]
    sbc HIGH(HY_MINX & $FFFF)
    ld d, a
    ld a, e
    rlca
    rlca
    rlca
    and 7
    ld l, a
    ld a, d
    add a
    add a
    add a
    or l
    and $FE
    ld l, a                     ; 2 * (x >> 6)
    ldh a, [hPY]
    sub LOW(HY_MINY & $FFFF)
    ld e, a
    ldh a, [hPY + 1]
    sbc HIGH(HY_MINY & $FFFF)
    ld d, a
    ld a, e
    rlca
    rlca
    and 3
    ld h, a
    ld a, d
    add a
    add a
    or h
    add $40
    ld h, a                     ; $4000 + 256 * (y >> 6)
    ld a, HY_BK_BLOCK
    ROMBANK
    ld a, [hl+]
    ld e, a
    ld d, [hl]
    and d
    inc a
    ret z                       ; none here: the last one stays
    ld hl, wPlace
    ld a, [hl+]
    cp e
    jr nz, .load
    ld a, [hl]
    cp d
    ret z
.load
    ld a, 1
    ld [nNewPlace], a
    ld hl, wPlace
    ld a, e
    ld [hl+], a
    ld [hl], d
    ld h, d
    ld l, e
    add hl, hl
    add hl, hl
    set 6, h
    ld a, HY_BK_PREC
    ROMBANK
    ld a, [hl+]
    add HY_BK_FAR
    ld b, a
    ld a, [hl+]
    ld e, a
    ld d, [hl]
    ld a, b
    ROMBANK
    ld hl, FAR_T
    ld a, 16
.row
    ldh [hT2], a
    push hl
    ld b, 80
.run
    ld a, [de]
    inc de
    bit 7, a
    jr nz, .lit
    inc a
    ld c, a
    ld a, b
    sub c
    ld b, a
    ld a, [de]
    inc de
    ldh [hT0], a
    ld a, [de]
    inc de
    ldh [hT1], a
.rp ldh a, [hT0]
    ld [hl], a
    set 3, h
    ldh a, [hT1]
    ld [hl], a
    res 3, h
    inc hl
    dec c
    jr nz, .rp
    jr .chk
.lit
    and $7F
    inc a
    ld c, a
    ld a, b
    sub c
    ld b, a
.lp ld a, [de]
    inc de
    ld [hl], a
    set 3, h
    ld a, [de]
    inc de
    ld [hl], a
    res 3, h
    inc hl
    dec c
    jr nz, .lp
.chk
    ld a, b
    or a
    jr nz, .run
    pop bc                      ; the row's first cells again after its last
    push de
    ld e, FAR_W - 80
.pad
    ld a, [bc]
    ld [hl], a
    set 3, h
    set 3, b
    ld a, [bc]
    ld [hl], a
    res 3, h
    res 3, b
    inc bc
    inc hl
    dec e
    jr nz, .pad
    pop de
    ldh a, [hT2]
    dec a
    jr nz, .row
    ret

; the window's cells of the panorama into the map
CopyFar:
    ld a, [nKa]
    ld b, a
    ld a, [nC0]
    add b
    and 31
    ld e, a
    ld d, HIGH(wMapT)
    ld a, [nKb]
    sub b
    ld c, a                     ; cells a row
    ld a, 32
    sub e
    cp c
    jr c, .n1
    ld a, c
.n1 ldh [hRt], a                ; cells before the map's row wraps
    ld b, a
    ld a, c
    sub b
    ldh [hRb], a
    ld a, [nKa]
    ld b, a
    ld a, [nCx]
    add b
    ld l, a
    ld h, HIGH(FAR_T)
    ld c, 16
.row
    push bc
    push hl
    push de
    call .seg
    pop de
    pop hl
    push hl
    push de
    set 3, h
    inc d
    inc d
    call .seg
    pop de
    pop hl
    ld bc, FAR_W
    add hl, bc
    ld a, e
    add 32
    ld e, a
    jr nc, .nc
    inc d
.nc pop bc
    dec c
    jr nz, .row
    ret
.seg
    ldh a, [hRt]
    ld b, a
.s1 ld a, [hl+]
    ld [de], a
    inc e
    dec b
    jr nz, .s1
    ldh a, [hRb]
    or a
    ret z
    ld b, a
    ld a, e
    sub 32
    ld e, a
.s2 ld a, [hl+]
    ld [de], a
    inc e
    dec b
    jr nz, .s2
    ret

; ---------------------------------------------------------------- angles
; bc = v >= 1 -> hl = 256 log2 v.  The table's bank is set.  Uses a, d
Ilog:
    ld d, 0
.n  ld a, b
    cp 4
    jr c, .t
    srl b
    rr c
    inc d
    jr .n
.t  ld h, b
    ld l, c
    add hl, hl
    set 6, h
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, h
    add d
    ld h, a
    ret

; hl = vertex -> bc = its angle from the player (half pixels of the strip, 0 east, clockwise)
VertAngle:
    push hl
    add hl, hl
    add hl, hl
    ld a, h
    or HIGH(ACACHE)
    ld h, a
    ldh a, [hFrame]
    cp [hl]
    jr nz, .miss
    inc l
    ld a, [hl+]
    ld c, a
    ld b, [hl]
    pop hl
    ret
.miss
    ld [hl], a
    inc l
    pop de
    push hl
    ld h, d
    ld l, e
    call VertexFetch
    ldh a, [hPX]
    ld l, a
    ldh a, [hPX + 1]
    ld h, a
    ld a, c
    sub l
    ld c, a
    ld a, b
    sbc h
    ld b, a
    ldh a, [hPY]
    ld l, a
    ldh a, [hPY + 1]
    ld h, a
    ld a, e
    sub l
    ld e, a
    ld a, d
    sbc h
    ld d, a
    call Polar
    pop hl
    ld a, c
    ld [hl+], a
    ld [hl], b
    ret

; bc, de = a point from the player (x, y) -> bc = its angle, hl = 256 log2 of how far it is.
; Leaves the tables' bank set
Polar::
    ld a, HY_BK_TAB
    ROMBANK
    xor a
    ldh [hT0], a                ; bit 0: dx < 0, bit 1: dy < 0, bit 2: |dy| > |dx|
    bit 7, b
    jr z, .px
    NEG_BC
    ld a, 1
    ldh [hT0], a
.px bit 7, d
    jr z, .py
    NEG_DE
    ldh a, [hT0]
    or 2
    ldh [hT0], a
.py ld a, c
    sub e
    ld a, b
    sbc d
    jr nc, .ns
    ld h, b
    ld l, c
    ld b, d
    ld c, e
    ld d, h
    ld e, l
    ldh a, [hT0]
    or 4
    ldh [hT0], a
.ns ld a, d                     ; bc the greater, de the lesser
    or e
    jr z, .zero
    push de
    call Ilog
    pop bc
    push hl
    call Ilog
    pop de
    push de
    ld a, e
    sub l
    ld l, a
    ld a, d
    sbc h
    ld h, a
    cp 10
    jr c, .ok
    ld hl, 2559
.ok ld bc, AtanTab
    add hl, bc
    ld c, [hl]
    ld b, 0
    ld h, b                     ; along the ray it is the greater / cos of that angle
    ld l, c
    add hl, hl
    ld de, LcosTab
    add hl, de
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    pop de
    ld a, e
    sub l
    ld l, a
    ld a, d
    sbc h
    ld h, a
    jr .oct
.zero
    ld hl, 0
    ld a, b
    or c
    jr z, .z1
    call Ilog
.z1 ld bc, 0
.oct
    ldh a, [hT0]
    bit 2, a
    jr z, .o1
    ld a, LOW(320)
    sub c
    ld c, a
    ld a, HIGH(320)
    sbc b
    ld b, a
.o1 ldh a, [hT0]
    bit 0, a
    jr z, .o2
    ld a, LOW(640)
    sub c
    ld c, a
    ld a, HIGH(640)
    sbc b
    ld b, a
.o2 ldh a, [hT0]
    bit 1, a
    ret nz
    ld a, b                     ; y up on the map, the strip clockwise: 1280 - a, 0 staying 0
    or c
    ret z
    ld a, LOW(1280)
    sub c
    ld c, a
    ld a, HIGH(1280)
    sbc b
    ld b, a
    ret

; signed: flags of hl - de (carry: hl < de)
CmpS:
    ld a, d
    xor $80
    ld b, a
    ld a, h
    xor $80
    cp b
    ret nz
    ld a, l
    cp e
    ret

; ---------------------------------------------------------------- a near wall
NearSeg:                        ; hl = seg
    ld a, 2
    ld [wPhase], a
    ld a, l
    ld [nSegIdx], a
    ld a, h
    ld [nSegIdx + 1], a
    call SegPtr
    ld c, LOW(hSeg)
    REPT 12
    ld a, [hl+]
    ldh [c], a
    inc c
    ENDR
    ldh a, [hSegV1]
    ld l, a
    ldh a, [hSegV1 + 1]
    ld h, a
    call VertAngle
    ld a, c
    ld [nTa], a
    ld a, b
    ld [nTa + 1], a
    ldh a, [hSegV2]
    ld l, a
    ldh a, [hSegV2 + 1]
    ld h, a
    call VertAngle
    ld hl, nTa
    ld a, c
    sub [hl]
    ld e, a
    inc hl
    ld a, b
    sbc [hl]
    ld d, a
    jr nc, .sp
    ld hl, 1280
    add hl, de
    ld d, h
    ld e, l
.sp ld a, d                     ; its span: seen from in front it runs clockwise, under half a turn
    or e
    ret z
    ld a, d
    cp 2
    jr c, .front
    ret nz
    ld a, e
    cp $80
    ret nc
.front
    LDBC16 nLeft
    ld a, [nTa]
    sub c
    ld l, a
    ld a, [nTa + 1]
    sbc b
    ld h, a
    jr nc, .ra
    ld bc, 1280
    add hl, bc
.ra ld a, h                     ; from half a turn past the window's middle on: it starts left of the window
    cp HIGH(640 + 8 * NWIN)
    jr c, .in
    jr nz, .wrap
    ld a, l
    cp LOW(640 + 8 * NWIN)
    jr c, .in
.wrap
    ld bc, -1280
    add hl, bc
.in inc hl
    inc hl
    push hl
    bit 7, h
    jr z, .cap
    xor a
    jr .ca
.cap
    srl h
    rr l
    srl h
    rr l
    ld a, l
    cp 4 * NWIN
    jr c, .ca
    pop hl
    ret
.ca ld [nCa], a
    pop hl
    add hl, de
    bit 7, h
    ret nz
    srl h
    rr l
    srl h
    rr l
    ld a, h
    or a
    jr nz, .c96
    ld a, l
    cp 4 * NWIN + 1
    jr c, .cb
.c96
    ld a, 4 * NWIN
.cb ld b, a                     ; and no further than the part of the window being drawn
    ld a, [nKb]
    add a
    add a
    cp b
    jr nc, .k1
    ld b, a
.k1 ld a, b
    ld [nCb], a
    ld a, [nKa]
    add a
    add a
    ld c, a
    ld a, [nCa]
    cp c
    jr nc, .k2
    ld a, c
    ld [nCa], a
.k2 cp b
    ret nc
    srl a                       ; is any of its cell columns still open?
    srl a
    ld c, a
    ld a, b
    dec a
    srl a
    srl a
    sub c
    inc a
    ld b, a
    ld a, [nC0]
    add c
    ld c, a
.dn ld a, c
    and 31
    add LOW(nDone)
    ld l, a
    ld a, HIGH(nDone)
    adc 0
    ld h, a
    ld a, [hl]
    or a
    jr z, .some
    inc c
    dec b
    jr nz, .dn
    ret
.some
    ; its direction and the angle straight at it
    LDHL16 nSegIdx
    ld a, h
    rrca
    rrca
    rrca
    and $1F
    add HY_BK_SEG2
    ROMBANK
    ld a, h
    and 7
    ld h, a
    add hl, hl
    add hl, hl
    add hl, hl
    set 6, h
    ld de, nUx
    ld b, 6
.c2 ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .c2
    ; how far in front of it the player is, in quarters: (ux * ay - uy * ax) >> 12
    ldh a, [hSegV1]
    ld l, a
    ldh a, [hSegV1 + 1]
    ld h, a
    call VertexFetch
    ldh a, [hPX]
    ld l, a
    ldh a, [hPX + 1]
    ld h, a
    ld a, c
    sub l
    ld [nAx], a
    ld a, b
    sbc h
    ld [nAx + 1], a
    ldh a, [hPY]
    ld l, a
    ldh a, [hPY + 1]
    ld h, a
    ld a, e
    sub l
    ld [nAy], a
    ld a, d
    sbc h
    ld [nAy + 1], a
    ldh a, [hSegFlags]
    and 3
    jr z, .mul
    rrca
    jr c, .upright
    LDHL16 nAy                  ; along x: 4 * ay, or less it
    ld a, [nUx + 1]
    jr .four
.upright
    LDHL16 nAx                  ; along y: -4 * ax, or 4 * ax
    ld a, [nUy + 1]
    cpl
.four
    bit 7, a
    jr z, .f4
    NEG_HL
.f4 bit 7, h
    ret nz
    add hl, hl
    add hl, hl
    ld b, h
    ld c, l
    ld a, b
    or a
    jr nz, .dok
    ld a, c
    cp 8
    ret c
    jr .dok
.mul
    LDDE16 nUx
    LDBC16 nAy
    call SMul16
    ld hl, wQ
    ld c, LOW(hP0)
    REPT 4
    ldh a, [c]
    ld [hl+], a
    inc c
    ENDR
    LDDE16 nUy
    LDBC16 nAx
    call SMul16
    ld hl, wQ
    ldh a, [hP0]
    ld b, a
    ld a, [hl+]
    sub b
    ldh a, [hP0 + 1]
    ld b, a
    ld a, [hl+]
    sbc b
    ld c, a
    ldh a, [hP0 + 2]
    ld b, a
    ld a, [hl+]
    sbc b
    ld e, a
    ldh a, [hP0 + 3]
    ld b, a
    ld a, [hl]
    sbc b
    ld d, a
    bit 7, d
    ret nz
    ld a, c
    swap a
    and $0F
    ld c, a
    ld a, e
    swap a
    and $F0
    or c
    ld c, a
    ld a, e
    swap a
    and $0F
    ld b, a
    ld a, d
    swap a
    and $F0
    or b
    ld b, a
    or a
    jr nz, .dok
    ld a, c
    cp 8
    ret c
.dok
    ld a, HY_BK_TAB
    ROMBANK
    call Ilog
    ld a, LOW(HY_LK)
    sub l
    ld [nLkd], a
    ld a, HIGH(HY_LK)
    sbc h
    ld [nLkd + 1], a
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
    xor a
    ld [nHasBack], a
    ldh a, [hSegBack]
    ld l, a
    ldh a, [hSegBack + 1]
    ld h, a
    and l
    inc a
    jr z, .nb
    call SectorPtr
    ld de, wK
    ld b, 7
.ck ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .ck
    ld a, 1
    ld [nHasBack], a
.nb ld a, 1
    ldh [rSVBK], a
    ; the front's ceiling and floor; sky on both sides: no wall between the two
    ld hl, wF
    ld a, [hl+]
    ld [wFf], a
    ld a, [hl+]
    ld [wFf + 1], a
    ld a, [hl+]
    ld [wFc], a
    ld a, [hl+]
    ld [wFc + 1], a
    ld a, [nHasBack]
    or a
    jr z, .tb
    ld a, [wF + 6]
    or a
    jr z, .tb
    ld a, [wK + 6]
    or a
    jr z, .tb
    ld a, [wK + 2]
    ld [wFc], a
    ld a, [wK + 3]
    ld [wFc + 1], a
.tb ; the ceiling shows if it is above the eye (or sky), the floor if below
    ld a, NONE
    ld [nTop], a
    ld [nBot], a
    ld a, [wF + 6]
    or a
    jr nz, .top
    ldh a, [hViewZ]
    ld l, a
    ldh a, [hViewZ + 1]
    ld h, a
    LDDE16 wFc
    call CmpS                   ; viewz < fc ?
    jr nc, .bot
.top
    ld a, [wF + 5]
    or $80
    ld [nTop], a
.bot
    LDHL16 wFf
    ldh a, [hViewZ]
    ld e, a
    ldh a, [hViewZ + 1]
    ld d, a
    call CmpS                   ; ff < viewz ?
    jr nc, .zn
    ld a, [wF + 4]
    or $80
    ld [nBot], a
.zn xor a
    ld [nNE], a
    ld [nNZ], a
    ld a, [nHasBack]
    or a
    jr nz, .two
    ldh a, [hSegMcol]
    jr .solid
.two
    LDHL16 wFf                  ; closed: the back's ceiling at or under the front's floor,
    LDDE16 wK + 2
    call CmpS                   ; ff < bc ?
    jr nc, .shut
    LDHL16 wK                   ; its floor at or over the front's ceiling,
    LDDE16 wFc
    call CmpS                   ; bf < fc ?
    jr nc, .shut
    LDHL16 wK                   ; or no room in it
    LDDE16 wK + 2
    call CmpS                   ; bf < bc ?
    jr c, .portal
.shut
    ldh a, [hSegUcol]
.solid
    push af
    ld a, [nTop]
    call AddZone
    LDHL16 wFc
    call AddEdge
    pop af
    call AddZone
    LDHL16 wFf
    call AddEdge
    ld a, [nBot]
    call AddZone
    jp .draw
.portal
    LDHL16 wK + 2
    LDDE16 wFc
    call CmpS                   ; bc < fc: a wall above the opening
    jr nc, .noup
    ld a, [nTop]
    call AddZone
    LDHL16 wFc
    call AddEdge
    ldh a, [hSegUcol]
    call AddZone
    LDHL16 wK + 2
    call AddEdge
    ld a, NONE
    call AddZone
    jr .low
.noup
    ld a, [nTop]
    cp NONE
    jr z, .same
    ld a, [wF + 5]
    ld b, a
    ld a, [wK + 5]
    cp b
    jr z, .same
    ld a, [nTop]                ; another ceiling goes on from here: a line
    call AddZone
    LDHL16 wFc
    call AddEdge
.same
    ld a, NONE
    call AddZone
.low
    LDHL16 wFf
    LDDE16 wK
    call CmpS                   ; ff < bf: a wall below the opening
    jr nc, .nolow
    LDHL16 wK
    call AddEdge
    ldh a, [hSegLcol]
    call AddZone
    LDHL16 wFf
    call AddEdge
    ld a, [nBot]
    call AddZone
    jr .draw
.nolow
    ld a, [nBot]
    cp NONE
    jr z, .draw
    ld a, [wF + 4]
    ld b, a
    ld a, [wK + 4]
    cp b
    jr z, .draw
    LDHL16 wFf
    call AddEdge
    ld a, [nBot]
    call AddZone
.draw
    ld a, [nNE]
    or a
    ret z
    ld a, 3
    ld [wPhase], a
    ld c, 0
.pz ld b, 0
    ld hl, nZone
    add hl, bc
    ld a, [hl+]
    ld d, a
    ld e, [hl]
    ld a, c
    add a
    add a
    add LOW(nEK)
    ld l, a
    ld a, HIGH(nEK)
    adc 0
    ld h, a
    push bc
    call EdgeKinds
    pop bc
    inc c
    ld a, [nNE]
    cp c
    jr nz, .pz
    ; the cell columns it covers, the edges' rows at each boundary between them
    ld a, [nCa]
    srl a
    srl a
    ld [nK], a
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    LDBC16 nLeft
    add hl, bc
    LDBC16 nTn
    ld a, l
    sub c
    ld l, a
    ld a, h
    sbc b
    ld h, a
    bit 7, h
    jr z, .p1
    ld bc, 1280
    add hl, bc
.p1 ld a, h
    cp 5
    jr c, .p2
    sub 5
    ld h, a
.p2 ld a, l
    ld [nPhi], a
    ld a, h
    ld [nPhi + 1], a
    ld a, [nCb]
    dec a
    srl a
    srl a
    ld [nK1], a
    xor a
    ld [nValid], a              ; nYr is not yet the rows at this column's left
.col
    ld a, [nC0]                 ; a column all closed: nothing to work out for it
    ld hl, nK
    add [hl]
    and 31
    add LOW(nDone)
    ld l, a
    ld a, HIGH(nDone)
    adc 0
    ld h, a
    ld a, [hl]
    or a
    jr z, .need
    xor a
    ld [nValid], a
    call PhiStep
    jp .skip
.need
    ld a, [nValid]
    or a
    call z, Rows
    ld hl, nYr
    ld de, nYl
    REPT 4
    ld a, [hl+]
    ld [de], a
    inc de
    ENDR
    call PhiStep
    call Rows
    ld a, 1
    ld [nValid], a
    ld a, [nK]
    add a
    add a
    ld b, a
    ld a, [nCa]
    sub b
    jr nc, .n0
    xor a
.n0 ld c, a                     ; the first of this cell column's four columns it covers
    ld a, [nCb]
    sub b
    cp 4
    jr c, .n1
    ld a, 4
.n1 ld e, a                     ; one past the last
    xor a
    ld [nMinor], a
    ld d, a
    ld a, c
    or a
    jr nz, .hasn0
    ld a, e
    cp 4
    jr z, .go
    or $80
    ld d, a
    ld a, e
    cp 2
    jr nc, .go
    ld a, 1
    ld [nMinor], a
    jr .go
.hasn0
    ld a, e
    cp 4
    jr z, .right
    sub c
    cp 2
    jr c, .skip                 ; both its ends in one cell column: nothing if a sliver, else all of it
    jr .go
.right
    ld a, c
    or $C0
    ld d, a
    ld a, c
    cp 3
    jr c, .go
    ld a, 1
    ld [nMinor], a
.go ld a, d
    ld [nPart], a
    call ColumnFast
.skip
    ld hl, nK
    ld a, [nK1]
    cp [hl]
    ret z
    inc [hl]
    jp .col

PhiStep:                        ; on to the next cell boundary's angle
    LDHL16 nPhi
    ld bc, 16
    add hl, bc
    ld a, h
    cp 5
    jr c, .p3
    sub 5
    ld h, a
.p3 ld a, l
    ld [nPhi], a
    ld a, h
    ld [nPhi + 1], a
    ret

AddZone:                        ; a = what is there
    ld hl, nNZ
    ld e, [hl]
    inc [hl]
    ld d, 0
    ld hl, nZone
    add hl, de
    ld [hl], a
    ret

AddEdge:                        ; hl = its height
    ldh a, [hViewZ]
    ld c, a
    ldh a, [hViewZ + 1]
    ld b, a
    ld a, l
    sub c
    ld c, a
    ld a, h
    sbc b
    ld b, a
    ld a, [nNE]
    ld e, a
    add a
    add e
    ld e, a
    ld d, 0
    ld hl, nEdge
    add hl, de
    ld a, b
    or c
    jr nz, .nzr
    ld [hl], 0
    jr .inc
.nzr
    bit 7, b
    jr z, .pos
    ld [hl], $FF
    NEG_BC
    jr .lg
.pos
    ld [hl], 1
.lg push hl
    call Ilog
    ld a, [nLkd]
    add l
    ld c, a
    ld a, [nLkd + 1]
    adc h
    ld b, a
    pop hl
    inc hl
    ld [hl], c
    inc hl
    ld [hl], b
.inc
    ld hl, nNE
    inc [hl]
    ret

; what an edge's cells are, from the zones either side (d above, e below), for its tile's either sense -> at hl
EdgeKinds:
    ld a, d
    cp NONE
    jr z, .aun
    ld a, e
    cp NONE
    jr z, .bun
    ld a, d
    and 3
    ld d, a
    ld a, e
    and 3
    ld e, a
    push hl
    ld a, d
    add a
    add a
    add e
    add LOW(PairTab)
    ld l, a
    ld h, HIGH(PairTab)
    ld b, [hl]
    ld a, e
    add a
    add a
    add d
    add LOW(PairTab)
    ld l, a
    ld c, [hl]
    pop hl
    ld a, ST_CLOSED
    ld [hl+], a
    ld a, b
    ld [hl+], a
    ld a, ST_CLOSED
    ld [hl+], a
    ld [hl], c
    ret
.aun
    ld a, e
    cp NONE
    jr z, .dead
    and 3
    or $80
    ld [hl+], a
    ld [hl], 0
    inc hl
    or 4
    ld [hl+], a
    ld [hl], 0
    ret
.bun
    ld a, d
    and 3
    or $84
    ld [hl+], a
    ld [hl], 0
    inc hl
    and $83
    ld [hl+], a
    ld [hl], 0
    ret
.dead
    xor a
    ld [hl+], a
    ld [hl+], a
    ld [hl+], a
    ld [hl], a
    ret

; the edges' rows (+ 64) at the cell boundary whose angle from the wall's normal is nPhi -> nYr
Rows:
    LDHL16 nPhi
    add hl, hl
    ld bc, LcosTab
    add hl, bc
    ld a, [hl+]
    ldh [hEt], a
    ld a, [hl]
    ldh [hEt + 1], a
    ld hl, nEdge
    ld de, nYr
    ld a, [nNE]
    ldh [hCnt], a
.e  ld a, [hl+]
    or a
    jr z, .mid
    ld b, a
    ldh a, [hEt]
    add [hl]
    ld c, a
    inc hl
    ldh a, [hEt + 1]
    adc [hl]
    inc hl
    push hl
    bit 7, a
    jr nz, .zero
    cp 12
    jr c, .ix
    ld a, $0B
    ld c, $FF
.ix ld l, c
    ld h, a
    add hl, hl
    ld a, h
    add HIGH(ExpTab)
    ld h, a
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    bit 7, b
    jr nz, .below
    ld a, LOW(2056)
    sub l
    ld l, a
    ld a, HIGH(2056)
    sbc h
    jr nc, .sh
    xor a
    jr .put
.below
    ld a, l
    add LOW(2056)
    ld l, a
    ld a, h
    adc HIGH(2056)
.sh cp $10
    jr c, .s4
    ld a, 255
    jr .put
.s4 swap a
    and $F0
    ld h, a
    ld a, l
    swap a
    and $0F
    or h
.put
    pop hl
.st ld [de], a
    inc de
    ldh a, [hCnt]
    dec a
    ldh [hCnt], a
    jr nz, .e
    ret
.zero
    ld a, 128
    jr .put
.mid
    inc hl
    inc hl
    ld a, 128
    jr .st

; edge c at this row: d = its tile, a = e = its bank and flips, bit 0: what is above it is colour 1;
; $FF: the cell is all above it, $FE: all below.  Keeps c
EdgeLook:
    ld b, 0
    ld hl, nYl
    add hl, bc
    ld a, [nBase]
    ld e, a
    ld a, [hl]
    sub e
    jr nc, .l1
    xor a
.l1 cp 25
    jr c, .l2
    ld a, 24
.l2 ld d, a
    ld hl, nYr
    add hl, bc
    ld a, [hl]
    sub e
    jr nc, .r1
    xor a
.r1 cp 25
    jr c, .r2
    ld a, 24
.r2 add a
    ld e, a
    ld a, d
    rrca
    rrca
    and $C0
    or e
    ld l, a
    ld a, d
    srl a
    srl a
    add HIGH(EdgeTab)
    ld h, a
    ld a, [hl+]
    ld d, a
    ld a, [hl]
    ld e, a
    ret

; the rows (+ 8) of cells each edge crosses in this cell column: nFirst, nEnd
Ranges:
    ld c, 0
.rg ld b, 0
    ld hl, nYl
    add hl, bc
    ld d, [hl]
    ld hl, nYr
    add hl, bc
    ld e, [hl]
    ld a, d
    cp e
    jr c, .o
    ld d, e
    ld e, a
.o  ld a, d
    rrca
    rrca
    rrca
    and $1F
    ld hl, nFirst
    add hl, bc
    ld [hl], a
    ld a, e
    add 7
    rra
    srl a
    srl a
    ld hl, nEnd
    add hl, bc
    ld [hl], a
    inc c
    ld a, [nNE]
    cp c
    jr nz, .rg
    ret


; one cell column of the wall, the usual way: all its width in the column, no two edges in one cell.
; Anything else: Column, which does what tools/hybrid.py says case by case
ColumnFast:
    ld a, [nC0]
    ld hl, nK
    add [hl]
    and 31
    ld [nM], a
    swap a
    ld b, a
    and $F0
    ld l, a
    ld [nStLo], a
    ld a, b
    and 1
    add HIGH(STATE)
    ld h, a
    ld [nStHi], a
    push hl
    call Ranges
    ld a, [nNE]
    dec a
    jr z, .ok
    ld b, a
    ld hl, nEnd
    ld de, nFirst + 1
.dj ld a, [de]
    cp [hl]
    jp c, .overlap
    inc hl
    inc de
    dec b
    jr nz, .dj
.ok pop hl
    ld a, [nM]                  ; the rows of the column still open: from its first to before its last
    or LOW(nTopB)
    ld e, a
    ld d, HIGH(nTopB)
    ld a, [de]
    ld b, a
    set 5, e
    ld a, [de]
    add 8
    ldh [hBot], a
    ld a, l
    or b
    ld l, a
    ld a, b
    rrca
    rrca
    rrca
    ld c, a
    and $E0
    ld e, a
    ld a, [nM]
    or e
    ldh [hMp], a
    ld a, c
    and 1
    add HIGH(wMapT)
    ldh [hMp + 1], a
    ld a, b
    add 8
    ldh [hRow], a
    xor a
    ldh [hZ], a
.zone                           ; the rows wholly in zone z
    ldh a, [hZ]
    ld c, a
    ld a, [nNE]
    cp c
    jr z, .zb
    ld a, c
    add LOW(nFirst)
    ld e, a
    ld a, HIGH(nFirst)
    adc 0
    ld d, a
    ld a, [de]
    ld e, a
    ldh a, [hBot]
    cp e
    jr c, .lim
    ld a, e
    jr .lim
.zb ldh a, [hBot]
.lim
    ld e, a
    ldh a, [hRow]
    ld d, a
    ld a, e
    sub d
    jp c, .edge
    jp z, .edge
    ld b, a
    ld a, e
    ldh [hRow], a
    ld a, c
    add LOW(nZone)
    ld e, a
    ld a, HIGH(nZone)
    adc 0
    ld d, a
    ld a, [de]
    cp NONE
    jr nz, .fill
    ld a, l                     ; nothing of the wall there: past them
    add b
    ld l, a
.sk ldh a, [hMp]
    add 32
    ldh [hMp], a
    jr nc, .s2
    ldh a, [hMp + 1]
    inc a
    ldh [hMp + 1], a
.s2 dec b
    jr nz, .sk
    jp .edge
.fill
    ld [nKnown], a
    ld d, a
    ld a, [nPart]
    or a
    jr z, .whole
    bit 7, d
    jp z, .vpart
    ld a, [nMinor]
    or a
    jp nz, .mflat
.whole
    ld a, d
    and 3
    add SOLID_TILE
    ld c, a
    ldh a, [hMp]
    ld e, a
    ldh a, [hMp + 1]
    ld d, a
.f  ld a, [hl]
    or a
    jr nz, .fo
    ld [hl], ST_CLOSED
    ld a, c
    ld [de], a
    inc d
    inc d
    ld a, $0F
    ld [de], a
    dec d
    dec d
.fn inc l
    ld a, e
    add 32
    ld e, a
    jr nc, .f2
    inc d
.f2 dec b
    jr nz, .f
    ld a, e
    ldh [hMp], a
    ld a, d
    ldh [hMp + 1], a
    jp .edge
.fo bit 7, a
    jr z, .fn
    push hl
    push de
    push bc
    ld b, a
    ld [hl], ST_CLOSED
    ld h, d
    ld l, e
    ld a, [nKnown]
    ld c, a
    call SettleCell
    pop bc
    pop de
    pop hl
    jr .fn
.vpart                          ; the wall ends in this column: its open cells wait for what is beside it
    ld a, [nPart]
    ld e, a
    and 7
    ld c, a
    ld a, e
    and $40
    swap a
    or c
    or $C0
    ld c, a
    ldh a, [hMp]
    ld e, a
    ldh a, [hMp + 1]
    add 2
    ld d, a
.v  ld a, [hl]
    or a
    jr nz, .vo
    ld [hl], c
    ld a, [nKnown]
    ld [de], a
.vn inc l
    ld a, e
    add 32
    ld e, a
    jr nc, .v2
    inc d
.v2 dec b
    jr nz, .v
    ld a, e
    ldh [hMp], a
    ld a, d
    sub 2
    ldh [hMp + 1], a
    jr .edge
.vo bit 7, a
    jr z, .vn
    push hl
    push de
    push bc
    ld b, a
    ld [hl], ST_CLOSED
    ld h, d
    dec h
    dec h
    ld l, e
    ld a, [nKnown]
    ld c, a
    call SettleCell
    pop bc
    pop de
    pop hl
    jr .vn
.mflat                          ; a floor or ceiling in the lesser part of the column: only cells that wait take it
    ldh a, [hMp]
    ld e, a
    ldh a, [hMp + 1]
    ld d, a
.m  ld a, [hl]
    bit 7, a
    jr z, .mn
    push hl
    push de
    push bc
    ld b, a
    ld [hl], ST_CLOSED
    ld h, d
    ld l, e
    ld a, [nKnown]
    ld c, a
    call SettleCell
    pop bc
    pop de
    pop hl
.mn inc l
    ld a, e
    add 32
    ld e, a
    jr nc, .m2
    inc d
.m2 dec b
    jr nz, .m
    ld a, e
    ldh [hMp], a
    ld a, d
    ldh [hMp + 1], a
.edge                           ; the rows edge z crosses
    ldh a, [hZ]
    ld c, a
    ld a, [nNE]
    cp c
    jp z, .exit
    ldh a, [hBot]
    ld e, a
    ldh a, [hRow]
    cp e
    jp nc, .exit
    ld a, c
    add LOW(nEnd)
    ld e, a
    ld a, HIGH(nEnd)
    adc 0
    ld d, a
    ld a, [de]
    ld e, a
    ldh a, [hBot]
    cp e
    jr c, .e0
    ld a, e
.e0 ldh [hLim], a
.er ldh a, [hRow]
    ld b, a
    ldh a, [hLim]
    cp b
    jp z, .nextz
    jp c, .nextz
    ld a, [hl]
    or a
    jr z, .eopen
    cp ST_CLOSED
    jp z, .enext
    push hl                     ; a cell that waits: the long way
    ld a, b
    ld [nRow], a
    ldh a, [hZ]
    ld [nZi], a
    call RowBody
    pop hl
    jp .enext
.eopen
    ld a, [nMinor]              ; an edge in the lesser part of a cell: left out
    or a
    jp nz, .enext
    push hl
    ld a, b
    dec a
    add a
    add a
    add a
    ld [nBase], a
    ldh a, [hZ]
    ld c, a
    call EdgeLook
    cp $FE
    jr nc, .special
    and 1
    add a
    ld b, a
    ld a, c
    add a
    add a
    add b
    add LOW(nEK)
    ld l, a
    ld a, HIGH(nEK)
    adc 0
    ld h, a
    ld a, [hl+]
    or a
    jr z, .edead
    ld b, a
    ld c, [hl]
    pop hl
    ld [hl], b
    push hl
    ldh a, [hMp]
    ld l, a
    ldh a, [hMp + 1]
    ld h, a
    ld [hl], d
    inc h
    inc h
    ld a, e
    and $F8
    or c
    ld [hl], a
.edead
    pop hl
    jr .enext
.special                        ; the cell is all above the edge (zone z) or all below it (the next)
    ld b, a
    ld a, [nPart]
    or a
    jr z, .spw
    pop hl                      ; ... at a wall's end: the long way
    push hl
    ldh a, [hRow]
    ld [nRow], a
    ldh a, [hZ]
    ld [nZi], a
    call RowBody
    pop hl
    jp .enext
.spw
    ld a, b
    cp $FF
    jr z, .sp
    inc c
.sp ld hl, nZone
    ld b, 0
    add hl, bc
    ld a, [hl]
    pop hl
    cp NONE
    jr z, .enext
    ld [hl], ST_CLOSED
    and 3
    add SOLID_TILE
    ld d, a
    push hl
    ldh a, [hMp]
    ld l, a
    ldh a, [hMp + 1]
    ld h, a
    ld [hl], d
    inc h
    inc h
    ld [hl], $0F
    pop hl
.enext
    inc l
    ldh a, [hMp]
    add 32
    ldh [hMp], a
    jr nc, .e2
    ldh a, [hMp + 1]
    inc a
    ldh [hMp + 1], a
.e2 ldh a, [hRow]
    inc a
    ldh [hRow], a
    jp .er
.nextz
    ldh a, [hZ]
    inc a
    ldh [hZ], a
    jp .zone
.exit                           ; draw the column's open rows in from both ends; none left: the column is done
    ld a, [nM]
    or LOW(nTopB)
    ld e, a
    ld d, HIGH(nTopB)
    ld a, [de]
    ld b, a
    set 5, e
    ld a, [de]
    ld c, a
    ld a, [nStHi]
    ld h, a
.t1 ld a, b
    cp c
    jr z, .shut
    ld a, [nStLo]
    or b
    ld l, a
    ld a, [hl]
    cp ST_CLOSED
    jr nz, .t2
    inc b
    jr .t1
.t2 ld a, c
    dec a
    ld l, a
    ld a, [nStLo]
    or l
    ld l, a
    ld a, [hl]
    cp ST_CLOSED
    jr nz, .t3
    dec c
    jr .t2
.t3 ld a, c
    ld [de], a
    res 5, e
    ld a, b
    ld [de], a
    ret
.shut
    ld a, [nM]
    add LOW(nDone)
    ld l, a
    ld a, HIGH(nDone)
    adc 0
    ld h, a
    ld [hl], 1
    ld hl, nOpen
    dec [hl]
    ret
.overlap
    pop hl
    jp Column.go

; one cell column of the wall: nYl, nYr, nZone, nPart
Column:
    ld a, [nC0]
    ld hl, nK
    add [hl]
    and 31
    ld c, a
    swap a
    ld b, a
    and $F0
    ld l, a
    ld a, b
    and 1
    add HIGH(STATE)
    ld h, a
    ld a, c
    ld [nM], a
    ld a, l
    ld [nStLo], a
    ld a, h
    ld [nStHi], a
    ld b, 16
.sc ld a, [hl+]
    cp ST_CLOSED
    jr nz, .live
    dec b
    jr nz, .sc
    ld a, [nM]                  ; every cell closed: no wall behind need look at this column again
    add LOW(nDone)
    ld l, a
    ld a, HIGH(nDone)
    adc 0
    ld h, a
    ld [hl], 1
    ret
.live
    call Ranges
.go
    ld a, 8
    ld [nRow], a
    xor a
    ld [nZi], a
.zone                           ; the rows wholly in zone z: down to where edge z first crosses a cell
    ld a, [nZi]
    ld c, a
    ld a, [nNE]
    cp c
    ld a, 24
    jr z, .lim
    ld b, 0
    ld hl, nFirst
    add hl, bc
    ld a, [hl]
    cp 24
    jr c, .lim
    ld a, 24
.lim
    ld e, a
    ld a, [nRow]
    cp e
    jr nc, .edge
    ld b, 0
    ld hl, nZone
    add hl, bc
    ld a, [hl]
    cp NONE
    jr z, .skipz
    push de
    call FillRun                ; a = what fills them, e = the row to stop at
    pop de
.skipz
    ld a, e
    ld [nRow], a
.edge
    ld a, [nZi]
    ld c, a
    ld a, [nNE]
    cp c
    ret z
    ld a, [nRow]
    cp 24
    ret nc
    ld b, 0
    ld hl, nEnd
    add hl, bc
    ld a, [hl]
    cp 24
    jr c, .er
    ld a, 24
.er ld hl, nRow                 ; the rows edge z crosses, one by one
    cp [hl]
    jr z, .nextz
    jr c, .nextz
    push af
    call EdgeRow
    ld hl, nRow
    inc [hl]
    pop af
    jr .er
.nextz
    ld hl, nZi
    inc [hl]
    jr .zone

; a cell edge nZi crosses.  The usual case here: an open cell, the wall's whole width in it, no other edge
EdgeRow:
    ld a, [nPart]
    or a
    jp nz, RowBody
    ld a, [nRow]
    sub 8
    ld hl, nStLo
    or [hl]
    ld l, a
    ld a, [nStHi]
    ld h, a
    ld a, [hl]
    or a
    jr z, .open
    cp ST_CLOSED
    ret z
    jp RowBody
.open
    push hl
    ld a, [nZi]
    inc a
    ld c, a
    ld a, [nNE]
    cp c
    jr z, .one
    ld b, 0
    ld hl, nFirst
    add hl, bc
    ld a, [nRow]
    cp [hl]
    jr c, .one
    pop hl
    jp RowBody
.one
    ld a, [nRow]
    dec a
    add a
    add a
    add a
    ld [nBase], a
    ld a, [nZi]
    ld c, a
    call EdgeLook
    cp $FE
    jr c, .tile
    pop hl
    jp RowBody
.tile
    ld a, e
    and 1
    add a
    ld b, a
    ld a, c
    add a
    add a
    add b
    add LOW(nEK)
    ld l, a
    ld a, HIGH(nEK)
    adc 0
    ld h, a
    ld a, [hl+]
    or a
    jr z, .dead
    ld b, a
    ld c, [hl]
    pop hl
    ld [hl], b
    call MapHL
    ld [hl], d
    inc h
    inc h
    ld a, e
    and $F8
    or c
    ld [hl], a
    ret
.dead
    pop hl
    ret

; rows nRow .. e - 1 of the cell column are all surface a: the open cells among them get its fill
FillRun:
    ld [nKnown], a
    ld a, [nPart]
    or a
    jr z, .fast
.slow                           ; a wall's end in the column: cell by cell
    ld a, [nRow]
    cp e
    ret nc
    push de
    sub 8
    ld hl, nStLo
    or [hl]
    ld l, a
    ld a, [nStHi]
    ld h, a
    ld a, [hl]
    or a
    jr z, .sopen
    cp ST_CLOSED
    jr z, .snext
    call RowBody
    jr .snext
.sopen
    ld a, [nKnown]
    bit 7, a
    jr nz, .sflat
    ld a, [nPart]               ; it waits for what is beside it
    ld b, a
    and 7
    ld c, a
    ld a, b
    and $40
    swap a
    or c
    or $C0
    ld [hl], a
    call MapHL
    inc h
    inc h
    ld a, [nKnown]
    ld [hl], a
    jr .snext
.sflat
    ld a, [nMinor]
    or a
    jr nz, .snext
    ld [hl], ST_CLOSED
    call MapHL
    ld a, [nKnown]
    and 3
    add SOLID_TILE
    ld [hl], a
    inc h
    inc h
    ld [hl], $0F
.snext
    pop de
    ld hl, nRow
    inc [hl]
    jr .slow
.fast
    ld a, [nRow]
    ld b, a
    ld a, e
    sub b
    ld b, a                     ; how many
    ld a, [nKnown]
    and 3
    add SOLID_TILE
    ld c, a
    call MapHL
    ld d, h
    ld e, l
    ld a, [nRow]
    sub 8
    ld hl, nStLo
    or [hl]
    ld l, a
    ld a, [nStHi]
    ld h, a
.f  ld a, [hl]
    or a
    jr nz, .other
    ld [hl], ST_CLOSED
    ld a, c
    ld [de], a
    inc d
    inc d
    ld a, $0F
    ld [de], a
    dec d
    dec d
.fn inc l
    ld a, e
    add 32
    ld e, a
    jr nc, .f2
    inc d
.f2 dec b
    jr nz, .f
    ret
.other
    bit 7, a
    jr z, .fn                   ; closed
    push hl                     ; waiting: now it knows
    push de
    push bc
    ld b, a
    ld [hl], ST_CLOSED
    ld h, d
    ld l, e
    ld a, [nKnown]
    ld c, a
    call SettleCell
    pop bc
    pop de
    pop hl
    jr .fn

; one cell of the wall's column, row nRow (+ 8): whichever of its edges cross it
RowBody:
    ld a, [nRow]
    dec a
    add a
    add a
    add a
    ld [nBase], a               ; 8 * (row - 1): an edge's row less this is 0..24 across the cell's table
    ld a, [nRow]
    sub 8
    ld hl, nStLo
    or [hl]
    ld l, a
    ld a, [nStHi]
    ld h, a
    ld a, [hl]
    cp ST_CLOSED
    ret z
    push hl
.adv
    ld a, [nZi]
    ld c, a
    ld a, [nNE]
    cp c
    jr z, .fillz
    ld b, 0
    ld hl, nEnd
    add hl, bc
    ld a, [nRow]
    cp [hl]
    jr c, .try
    ld hl, nZi
    inc [hl]
    jr .adv
.try
    ld a, [nNE]
    cp c
    jr z, .fillz
    ld b, 0
    ld hl, nFirst
    add hl, bc
    ld a, [nRow]
    cp [hl]
    jr c, .fillz
    call EdgeLook
    cp $FF
    jr z, .fillz
    cp $FE
    jr nz, .cross
    inc c
    jr .try
.fillz                          ; no edge in the cell: what zone c is
    ld b, 0
    ld hl, nZone
    add hl, bc
    ld a, [hl]
    cp NONE
    jp z, .pnext
    ld [nKnown], a
    jp .wantF
.cross
    ld a, d
    ld [nTile], a
    ld a, e
    ld [nAttr], a
    ld b, 0
    ld hl, nZone
    add hl, bc
    ld a, [hl]
    ld [nZa], a
    ld a, c
    ld [nJ], a
.more
    inc c
    ld a, [nNE]
    cp c
    jr z, .last
    ld b, 0
    ld hl, nFirst
    add hl, bc
    ld a, [nRow]
    cp [hl]
    jr c, .last
    call EdgeLook
    cp $FF
    jr z, .last
    cp $FE
    jr z, .more
    ld a, c
    ld [nJ], a
    jr .more
.last
    ld a, [nJ]
    inc a
    ld c, a
    ld b, 0
    ld hl, nZone
    add hl, bc
    ld a, [hl]
    ld [nZb], a
    ld b, a
    ld a, [nZa]
    cp NONE
    jr nz, .kn
    ld a, b
    cp NONE
    jp z, .pnext
.kn ld [nKnown], a
    ; ---- an edge wanted
    pop hl
    push hl
    ld a, [hl]
    bit 7, a
    jp nz, .settle
    ld a, [nPart]
    or a
    jr z, .e1
    ld a, [nMinor]
    or a
    jp nz, .pnext
.e1 ld a, [nZa]
    cp NONE
    jr z, .pendA
    ld a, [nZb]
    cp NONE
    jr z, .pendB
    ld a, [nZa]
    and 3
    ld b, a
    ld a, [nZb]
    and 3
    ld c, a
    ld a, [nAttr]
    rrca
    jr nc, .ab
    ld a, b
    ld b, c
    ld c, a
.ab ld a, b
    add a
    add a
    add c
    ld e, a
    ld d, 0
    ld hl, PairTab
    add hl, de
    ld a, [nAttr]
    and $F8
    or [hl]
    ld e, a
    pop hl
    push hl
    ld [hl], ST_CLOSED
    call MapHL
    ld a, [nTile]
    ld [hl], a
    inc h
    inc h
    ld [hl], e
    jp .pnext
.pendA
    ld a, [nAttr]
    and 1
    jr .pend
.pendB
    ld a, [nAttr]
    and 1
    xor 1
.pend
    add a
    add a
    ld b, a
    ld a, [nKnown]
    and 3
    or b
    or $80
    pop hl
    push hl
    ld [hl], a
    call MapHL
    ld a, [nTile]
    ld [hl], a
    inc h
    inc h
    ld a, [nAttr]
    and $F8
    ld [hl], a
    jp .pnext
    ; ---- a fill wanted
.wantF
    pop hl
    push hl
    ld a, [hl]
    bit 7, a
    jr nz, .settle
    ld a, [nPart]
    or a
    jr z, .fill
    ld a, [nKnown]
    bit 7, a
    jr nz, .minor
    ld a, [nPart]               ; a wall's end in the cell: it waits for what is beside it
    ld b, a
    and 7
    ld c, a
    ld a, b
    and $40
    swap a
    or c
    or $C0
    ld [hl], a
    call MapHL
    inc h
    inc h
    ld a, [nKnown]
    ld [hl], a
    jr .pnext
.minor
    ld a, [nMinor]
    or a
    jr nz, .pnext
.fill
    ld [hl], ST_CLOSED
    call MapHL
    ld a, [nKnown]
    and 3
    add SOLID_TILE
    ld [hl], a
    inc h
    inc h
    ld [hl], $0F
    jr .pnext
.settle                         ; the cell was waiting: now it knows
    ld b, a
    ld [hl], ST_CLOSED
    call MapHL
    ld a, [nKnown]
    ld c, a
    call SettleCell
.pnext
    pop hl
    ret

MapHL:                          ; -> hl = the map's tile cell of column nM, row nRow
    ld a, [nRow]
    sub 8
    rrca
    rrca
    rrca
    ld h, a
    ld a, [nM]
    ld l, a
    ld a, h
    and $E0
    or l
    ld l, a
    ld a, h
    and 1
    add HIGH(wMapT)
    ld h, a
    ret

; a waiting cell (hl: its tile in the map, b: its state) gets what is behind or beside it: surface c
SettleCell:
    bit 6, b
    jr nz, .v
    ld a, c
    and 3
    ld c, a
    ld a, b
    and 3
    ld d, a
    bit 2, b
    jr z, .u0
    ld a, d
    add a
    add a
    add c
    jr .pp
.u0 ld a, c
    add a
    add a
    add d
.pp ld e, a
    ld d, 0
    push hl
    ld hl, PairTab
    add hl, de
    ld a, [hl]
    pop hl
    inc h
    inc h
    or [hl]
    ld [hl], a
    ret
.v  inc h
    inc h
    ld d, [hl]                  ; its own surface was kept here
    bit 2, b
    jr nz, .r
    ld e, c
    jr .lr
.r  ld e, d
    ld d, c
.lr ld a, d                     ; d left, e right: one surface: no line
    cp e
    jr nz, .line
    and 3
    add SOLID_TILE
    jr .put
.line
    ld a, d
    and 3
    ld d, a
    add a
    add d
    ld d, a
    ld a, e
    and 3
    add d
    ld d, a
    add a
    add d
    ld d, a
    ld a, b
    and 3
    add d
    add VLINE_TILE - 1
.put
    ld [hl], $0F
    dec h
    dec h
    ld [hl], a
    ret

; what still waits has the far panorama behind it
Settle:
    ld a, 4
    ld [wPhase], a
    ld a, [nKa]
    ld [nK], a
.col
    ld a, [nC0]
    ld hl, nK
    add [hl]
    and 31
    ld c, a
    swap a
    ld b, a
    and $F0
    ld l, a
    ld a, b
    and 1
    add HIGH(STATE)
    ld h, a
    ld b, 16
.cell
    bit 7, [hl]
    jr z, .n
    push hl
    push bc
    ld a, l
    and 15
    ld e, a
    ld a, [hl]
    ldh [hT0], a
    ld [hl], ST_CLOSED
    ld d, 0
    ld hl, Row104
    add hl, de
    add hl, de
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [nCx]
    ld d, a
    ld a, [nK]
    add d
    add l
    ld l, a
    jr nc, .f1
    inc h
.f1 ld d, [hl]                  ; the far cell's tile, attributes -> its fill
    set 3, h
    ld a, [hl]
    bit 3, a
    jr z, .pal
    ld b, a
    ld h, HIGH(FarFill)
    ld l, d
    ld a, [hl]
    cp $FF
    jr nz, .got
    ld a, b
.pal
    and 7
    add LOW(Pal0)
    ld l, a
    ld h, HIGH(Pal0)
    ld a, [hl]
.got
    or $FC
    ld d, a
    ld a, e
    rrca
    rrca
    rrca
    ld b, a
    and $E0
    or c
    ld l, a
    ld a, b
    and 1
    add HIGH(wMapT)
    ld h, a
    ldh a, [hT0]
    ld b, a
    ld c, d
    call SettleCell
    pop bc
    pop hl
.n  inc l
    dec b
    jr nz, .cell
    ld hl, nK
    inc [hl]
    ld a, [nKb]
    cp [hl]
    jp nz, .col
    ret

Row104:
    FOR N, 16
    dw FAR_T + N * FAR_W
    ENDR
SECTION "pairtab", ROM0, ALIGN[4]
PairTab:                        ; colour 0's fill * 4 + colour 1's -> the palette with that pair
    INCBIN "build/hy_pair.bin"
SECTION "pal0", ROM0, ALIGN[3]
Pal0:                           ; a palette's colour 0 as a fill
    db 0, 1, 0, 2, 1, 2, 0, 0
SECTION "farfill", ROM0, ALIGN[8]
FarFill:                        ; a tile of VRAM bank 1 -> the fill it stands for ($FF: its palette's colour 0)
    INCBIN "build/hy_ffill.bin"
