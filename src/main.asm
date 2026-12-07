; gbdoom: Doom levels on the Game Boy Color, drawn as a tilemap of filled-edge tiles.
; The Python in tools/engine.py and tools/cells.py is the reference: this code does the same
; arithmetic in the same order, and tools/check.py compares the two.

INCLUDE "hardware.inc"
INCLUDE "build/data.inc"

DEF NCOL        EQU 80          ; columns, each 2 pixels wide
DEF COLS        EQU $A000       ; cart RAM: the columns' records, 32 bytes each
DEF SUMM        EQU $B400       ; cart RAM: per column its 16 bands of 8 rows: a colour, or $80|offset of the band's first run
DEF MULC        EQU $AC          ; cart RAM pages: n * |cos| (low bytes, high bytes), and
DEF MULS        EQU $AE          ;   n * |sin|, for this frame's angle
DEF SOLID_TILE  EQU 76          ; VRAM bank 1: four one-colour tiles
DEF BORDER_TILE EQU 80          ; a fill with a line at its right (+0), bottom (+1), both (+2)
DEF VLINE_TILE  EQU 83          ; 27 upright boundaries
DEF JUNC_TILE   EQU 110         ; 146 junctions
DEF WHITE       EQU $7FFF
DEF GREY1       EQU $56B5
DEF GREY2       EQU $318C
DEF DYN_TILE    EQU 80          ; (unused now: the old pool of drawn tiles)
DEF DYN_N       EQU 176
DEF UP_BUDGET   EQU 96          ; tiles of 16 bytes one VBlank has time to copy
DEF VIEWZ       EQU 41
DEF DHMAX       EQU 4000

; a column's record
DEF C_TOP   EQU 0               ; first open row (255: closed)
DEF C_BOT   EQU 1               ; one past the last open row
DEF C_TOFF  EQU 2               ; where the next top run goes (4..)
DEF C_BOFF  EQU 3               ; the newest bottom run (..32)

; hFl bits
DEF F_MARKC EQU 0
DEF F_MARKF EQU 1
DEF F_SOLID EQU 2
DEF F_UP    EQU 3
DEF F_LO    EQU 4
DEF F_ONE   EQU 5

MACRO NEG_HL
    xor a
    sub l
    ld l, a
    sbc a
    sub h
    ld h, a
ENDM
MACRO NEG_DE
    xor a
    sub e
    ld e, a
    sbc a
    sub d
    ld d, a
ENDM
MACRO NEG_BC
    xor a
    sub c
    ld c, a
    sbc a
    sub b
    ld b, a
ENDM
MACRO ROMBANK                   ; a = bank
    ld [rROMB0], a
ENDM

; ---------------------------------------------------------------- memory
SECTION "hram", HRAM
hM0:: ds 3                      ; multiplicand
hP0:: ds 5                      ; product
hN0:: ds 3                      ; dividend
hD0:: ds 3                      ; divisor
hPXf:: db                       ; the player: 16.8 map units
hPX:: dw
hPYf:: db
hPY:: dw
hAngle:: dw                     ; 0..65535, 0 east, counter-clockwise
hSin:: dw                       ; * 256
hCos:: dw
hViewZ:: dw
hFrame:: db                     ; stamps the vertex cache
hOpen:: db                      ; columns not yet closed
hBkVert:: db
hBkSeg:: db
hBkSsec:: db
hBkNode:: db
hBkSect:: db
hBkPvs:: db
hPvsBank:: db                   ; the player's subsector's visibility row: bank, and its three masks
hPvsNode:: dw
hPvsSsec:: dw
hPvsSeg:: dw
hBspSP:: dw
hSeg::                          ; the seg being drawn (16 bytes, as in ROM)
hSegV1:: dw
hSegV2:: dw
hSegFront:: dw
hSegBack:: dw
hSegUcol:: db
hSegMcol:: db
hSegLcol:: db
hSegFlags:: db
hSegDx:: dw
hSegDy:: dw
hEt:: ds 6                      ; edges: y (s16.8, +0.5 row), step
hEb:: ds 6
hEu:: ds 6
hEl:: ds 6
hS0:: ds 3                      ; scale at the first column, u4.20
hXa:: db
hXb:: db
hCnt:: db
hFl:: db
hCcol:: db
hFcol:: db
hRt:: db
hRb:: db
hRu:: db
hRl:: db
hT0:: db
hT1:: db
hT2:: db
hT3:: db
hJoy:: db
hMp:: dw                        ; the hybrid renderer's column: the map's tile cell of the row being done,
hRow:: db                       ;   the row (+ 8), the zone, where the edge's rows end
hZ:: db
hLim:: db
hBot:: db

SECTION "stack", WRAM0[$C000]
wStack:: ds 256
wStackTop::
wBspStack:: ds 256

SECTION "palstate", WRAM0[$C200]
wPal:: ds 32                    ; 8 palettes x 4 colours ($FF: free)
wUsed:: ds 32                   ; pinned by this row
wDirty:: ds 8                   ; rewritten for this row
wLate:: ds 8                    ; used by the row above
wS:: ds 8                       ; the cell's colours
wSIdx:: ds 8                    ; ... and their index in the chosen palette ($FF: none)
wColN:: ds 8                    ; per column of the cell: runs, top colour, bottom colour, first run's rows
wColTop:: ds 8
wColBot:: ds 8
wColH:: ds 8
wKey:: ds 2
wC0:: db                        ; the cell's first two colours
wC1:: db

SECTION "dbg", WRAM0[$C500]
wDbg:: ds 64
wDbgN:: db

SECTION "colpals", WRAM0[$C600]
wColPals:: ds 64                ; colour -> the palettes that have it, a bit each

SECTION "colbuf", WRAM0[$C400]
wColBuf:: ds 128                ; per column of the cell 16 bytes: (colour, rows) until 8 rows

SECTION "where", WRAM0[$C300]
wWhere:: ds 64                  ; colour -> a slot it was last seen in
wPosInS:: ds 64                 ; colour -> its place in wS ($FF: not there)
wColors:: ds 128                ; the level's colours, RGB555

SECTION "vars", WRAM0
wLCDC:: db
wPresent:: db                   ; 0 idle, 1 drawn tiles to copy, 2 the map to copy, 3 flip
wDLCur:: db                     ; high byte of the display list being shown
wDLPtr:: dw                     ; the interrupt's place in it
wTicks:: db                     ; VBlanks since the last flip
wFrameTicks:: db                ; ... that the last frame took
wUpPos:: db
wUpLeft:: db
wDynStart:: db                  ; this frame's first pool tile
wDynCount:: db
wDynMax:: db
wTest:: db                      ; nonzero: the player is placed from outside (tools/check.py)
wFrames:: db                    ; frames drawn
wPhase:: db                     ; what the main loop is at (tools/prof.cjs samples it)
wSegIdx:: dw
wSegLeft:: db
wNSsec:: dw
wNNodes:: dw
wNodeRec:: dw
wTabAngle:: dw                  ; the angle the multiplication tables are for
wCosNeg:: db
wSinNeg:: db
wSide:: db
wBox:: ds 8
wFrLa:: dw
wFrLb:: dw
wFrRa:: dw
wFrRb:: dw
wBkLine:: db
wBkBmap:: db
wBkJunc:: db
wBkScrT:: db                    ; the draw scripts: their table's bank, their first bank
wBkScr:: db
wSsec:: dw                      ; the subsector the player is in
wScrBank:: db
wScrPtr:: dw
wScrEnd:: dw
wScrAE:: dw
wScrBE:: dw
wPlayerZ:: dw                   ; the floor the player stands on
wNX:: dw                        ; where the player would step to
wNY:: dw
wNXf:: db
wNYf:: db
wStepX:: ds 3                   ; one step, 16.8
wStepY:: ds 3
wSteps:: db
wMoveTicks:: db                 ; VBlanks since the player was last moved; the odd one left over
wMoveOdd:: db
wVbl:: db                       ; counts VBlanks
wSlide:: ds 2
wSlideLine:: ds 4
wBoxL:: dw
wBoxR:: dw
wBoxB:: dw
wBoxT:: dw
wBmOx:: dw                      ; the blockmap's header, as in ROM
wBmOy:: dw
wBmCols:: db
wBmRows:: db
wBmShift:: db
wBx0:: db
wBx1:: db
wBx:: db
wBy:: db
wBy1:: db
wLine:: ds 13                   ; x1, y1, dx, dy, flags (1 blocks, 2 dx = 0, 4 dy = 0), front, back
wPvsOffS:: dw
wPvsOffG:: dw
wEx:: dw
wEy:: dw
wQ:: ds 4
wU:: ds 4
wW:: ds 4
wA:: ds 11                      ; transformed vertices: flags, tx s24, tz s24, sx u8.8, s u4.12
wB:: ds 11
wV:: ds 11
wVEntry:: dw
wVDest:: dw
wDx:: dw
wDy:: dw
wSxA:: dw
wSA:: dw
wSxB:: dw
wSB:: dw
wDsMag:: ds 3
wDsSign:: db
wF:: ds 7                       ; front sector: floor, ceil, fcol, ccol, sky
wK:: ds 7                       ; back sector
wFc:: dw
wFf:: dw
wEdgeDst:: db
wEdgeMul:: dw
wEdgeSign:: db
; the classifier's
wRow:: db
wCx:: db
wNLate:: db
wNEarly:: db
wSN:: db
wSumPtr:: dw
wMapPtr:: dw
wDLW:: dw
wLast:: db
wColA:: db
wColB:: db
wBestK:: db
wBest:: db
wFull:: db
wMask:: db
wRoom:: db
wHave:: db
wOk:: db
wFinBase:: dw
wLastSolid:: db
wSolidTile:: db
wSolidAttr:: db
wFinSum:: dw

DEF V_FLAGS EQU 0
DEF V_TX    EQU 1
DEF V_TZ    EQU 4
DEF V_SX    EQU 7
DEF V_S     EQU 9

SECTION "dl0", WRAM0[$C800]
wDL0:: ds 128                  ; a display list: 64 bytes of row 0's palettes, then
SECTION "dl1", WRAM0[$CC00]     ;   [line][count (+$80: the status bar's tiles)] count x [BCPS][8 bytes] ... [$FF]
wDL1:: ds 128

SECTION "staging", WRAMX[$D000], BANK[1]
wMapT:: ds 512                  ; the view's 16 rows of 32 tile numbers
wMapA:: ds 512                  ; ... and attributes
wUpT:: ds 512                   ; the copy of them VBlank sends to the screen
wUpA:: ds 512
wDyn:: ds 16                    ; (the first renderer's drawn tiles: no longer used)

DEF SECT_BANK   EQU 2           ; WRAM bank 2 at $D000: the sectors, 8 bytes each
DEF VC_BANK     EQU 3           ; WRAM banks 3..6: the vertex cache, 16 bytes a slot

; ---------------------------------------------------------------- vectors
SECTION "vblank", ROM0[$40]
    jp VBlankISR
SECTION "stat", ROM0[$48]
    jp StatISR
SECTION "entry", ROM0[$100]
    nop
    jp Start
    ds $150 - @, 0

SECTION "main", ROM0[$150]
Start:
    di
    ld sp, wStackTop
.wv ldh a, [rLY]
    cp 144
    jr c, .wv
    xor a
    ldh [rLCDC], a
    ldh a, [rKEY1]
    bit 7, a
    jr nz, .fast
    ld a, $30
    ldh [rP1], a
    ld a, 1
    ldh [rKEY1], a
    stop
.fast
    ld a, $0A
    ld [rRAMG], a
    xor a
    ld [$4000], a
    ld a, 1
    ldh [rSVBK], a
    ; clear HRAM and the unbanked WRAM above the stack
    ld hl, $FF80
    ld b, $7F
    xor a
.ch ld [hl+], a
    dec b
    jr nz, .ch
    ld hl, wBspStack
    ld bc, $D000 - wBspStack
    call Fill0
    ld hl, wPosInS
    ld b, 64
    ld a, $FF
.cp ld [hl+], a
    dec b
    jr nz, .cp
    ; the vertex cache's stamps
    call ClearVCache
    ; VRAM
    ld a, 1
    ROMBANK
    xor a
    ldh [rVBK], a
    ld hl, AtlasTiles           ; the view's tiles: numbers 0..127 at $9000, 128..255 at $8800, in both banks
    ld de, $9000                ; ($8000..$87FF is the sprites')
    ld bc, 128 * 16
    call Copy
    ld de, $8800
    ld bc, 128 * 16
    call Copy
    ld a, 1
    ldh [rVBK], a
    ld de, $9000
    ld bc, (N_ATLAS - 256) * 16
    call Copy
    ld hl, $9000 + SOLID_TILE * 16
    ld c, 0
.solid
    ld b, 8
.s1 xor a
    bit 0, c
    jr z, .s2
    dec a
.s2 ld [hl+], a
    xor a
    bit 1, c
    jr z, .s3
    dec a
.s3 ld [hl+], a
    dec b
    jr nz, .s1
    inc c
    bit 2, c
    jr z, .solid
    ; both maps: solid tile 0 (bank 1), palette 0
    ld hl, $9800
    ld bc, $800
.m1 ld a, $08
    ld [hl+], a
    dec bc
    ld a, b
    or c
    jr nz, .m1
    xor a
    ldh [rVBK], a
    ld hl, $9800
    ld bc, $800
.m0 ld a, SOLID_TILE
    ld [hl+], a
    dec bc
    ld a, b
    or c
    jr nz, .m0
    ld a, 1
    ldh [rVBK], a
    ld hl, ExtraTiles
    ld de, $9000 + BORDER_TILE * 16
    ld bc, (128 - BORDER_TILE) * 16
    call Copy
    ld de, $8800
    ld bc, ExtraTilesEnd - ExtraTiles - (128 - BORDER_TILE) * 16
    call Copy
    xor a
    ldh [rVBK], a
    ld hl, FontTiles            ; the bar's letters: with the sprites' tiles
    ld de, $8000
    ld bc, FontTilesEnd - FontTiles
    call Copy
    ; the status bar: rows 16 and 17 of both maps, the font's tiles, palette 7
    ld hl, $9800                ; (rows 0 and 1: what the scroll comes round to under the view)
    call .bar
    ld hl, $9C00
    call .bar
    ; the panel right of the view: the window, 4 cells of black down the first map's rows 0..15
    ld hl, $9800
    ld c, 16
.pn ld a, 1
    ldh [rVBK], a
    ld a, $0F
    REPT 4
    ld [hl+], a
    ENDR
    xor a
    ldh [rVBK], a
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, SOLID_TILE + 2        ; (index 2: black in every palette)
    REPT 4
    ld [hl+], a
    ENDR
    ld de, 28
    add hl, de
    dec c
    jr nz, .pn
    ld a, 128
    ldh [rSCY], a
    ld a, 128 + 7
    ldh [rWX], a
    xor a
    ldh [rWY], a
    ; palettes black
    ld a, $80
    ldh [rBCPS], a
    ld b, 64
    xor a
.pb ldh [rBCPD], a
    dec b
    jr nz, .pb
    call LoadLevel
    ld a, $80
    ld [wBoxFloor + 1], a
    call InitGame
    ld a, $FF
    ld [wTabAngle], a
    call EdgesInit
    ld a, LOW(HY_HEAD0)
    ld [wHead], a
    ld a, HIGH(HY_HEAD0)
    ld [wHead + 1], a
    ; an empty display list to show until the first frame is ready
    ld a, 1                     ; both display lists: the fixed palettes, and the status bar's line
    ROMBANK
    ld hl, FixedPals
    ld de, wDL0
    ld bc, 64
    call Copy
    ld hl, FixedPals
    ld de, wDL1
    ld bc, 64
    call Copy
    ld a, $80                   ; the view's palettes, the sprites'
    ldh [rBCPS], a
    ld hl, FixedPals
    ld b, 64
.fp ld a, [hl+]
    ldh [rBCPD], a
    dec b
    jr nz, .fp
    ld a, $80
    ldh [rOCPS], a
    ld hl, ObjPals
    ld b, 64
.op ld a, [hl+]
    ldh [rOCPD], a
    dec b
    jr nz, .op
    ld hl, $FE00
    xor a
    ld b, 160
.oc ld [hl+], a
    dec b
    jr nz, .oc
    ld a, HIGH(wDL0)
    ld [wDLCur], a
    ld hl, wDL0 + 64
    call HudEntry
    ld hl, wDL1 + 64
    call HudEntry
    ld a, DYN_N
    ld [wDynMax], a
    ld a, LCDCF_ON | LCDCF_BGON | LCDCF_WINON | LCDCF_OBJON | LCDCF_OBJ16
    ld [wLCDC], a
    ldh [rLCDC], a
    ld a, STATF_LYC
    ldh [rSTAT], a
    ld a, $FF
    ldh [rLYC], a
    xor a
    ldh [rIF], a
    ld a, IEF_VBLANK | IEF_STAT
    ldh [rIE], a
    ei
    jp Main

.bar
    push hl
    ld a, 1
    ldh [rVBK], a
    ld b, 64
    ld a, 7
.b1 ld [hl+], a
    dec b
    jr nz, .b1
    xor a
    ldh [rVBK], a
    pop hl
    ld b, 64
.b0 ld [hl+], a
    dec b
    jr nz, .b0
    ret

; the status bar's display-list entry at hl, and the list's end
HudEntry:
    ld a, 127
    ld [hl+], a
    ld a, $81
    ld [hl+], a
    ld a, $80 | 56
    ld [hl+], a
    ld de, HudPal
    ld b, 8
.h  ld a, [de]
    inc de
    ld [hl+], a
    dec b
    jr nz, .h
    ld a, $FF
    ld [hl+], a
    ret
HudPal:
    dw WHITE, GREY1, GREY2, 0

Fill0:                          ; hl, bc = count
    xor a
    ld [hl+], a
    dec bc
    ld a, b
    or c
    jr nz, Fill0
    ret

Copy:                           ; hl -> de, bc bytes
    ld a, [hl+]
    ld [de], a
    inc de
    dec bc
    ld a, b
    or c
    jr nz, Copy
    ret

ClearVCache:
    ld a, VC_BANK
.bank
    ldh [rSVBK], a
    ld hl, $D000
    ld de, 16
.l  ld [hl], 0
    add hl, de
    bit 5, h                    ; $E000
    jr z, .l
    inc a
    cp VC_BANK + 4
    jr nz, .bank
    ld a, 1
    ldh [rSVBK], a
    ret

LoadLevel:
    ld a, LEVEL_BANK
    ROMBANK
    ld hl, LevelHeader
    ld c, LOW(hBkVert)
    ld b, 6
.b  ld a, [hl+]
    ldh [c], a
    inc c
    dec b
    jr nz, .b
    inc hl                      ; vertexes, segs: not needed
    inc hl
    inc hl
    inc hl
    ld a, [hl+]
    ld [wNSsec], a
    ld a, [hl+]
    ld [wNSsec + 1], a
    ld a, [hl+]
    ld [wNNodes], a
    ld a, [hl+]
    ld [wNNodes + 1], a
    inc hl
    inc hl
    ld a, [hl+]
    ldh [hPX], a
    ld a, [hl+]
    ldh [hPX + 1], a
    ld a, [hl+]
    ldh [hPY], a
    ld a, [hl+]
    ldh [hPY + 1], a
    ld a, [hl+]
    ldh [hAngle], a
    ld a, [hl+]
    ldh [hAngle + 1], a
    ld de, wPvsOffS
    ld b, 4
.po ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .po
    ld a, [hl+]
    ld [wBkLine], a
    ld a, [hl+]
    ld [wBkBmap], a
    ld a, [hl+]
    ld [wBkJunc], a
    ld a, [hl+]
    ld [wBkScrT], a
    ld a, [hl+]
    ld [wBkScr], a
    ld de, wColors
    ld bc, 128
    call Copy
    ld a, SECT_BANK
    ldh [rSVBK], a
    ldh a, [hBkSect]
    ROMBANK
    ld hl, $4000
    ld de, $D000
    ld bc, N_SECTORS * 8
    call Copy
    ld a, 1
    ldh [rSVBK], a
    ret

; ---------------------------------------------------------------- interrupts
VBlankISR:
    push af
    push bc
    push de
    push hl
    ld a, [wPresent]
    cp 3
    jr nz, .noflip
    xor a
    ld [wPresent], a
    ld a, [wLCDC]
    xor LCDCF_BG9C00
    ld [wLCDC], a
    ld a, [wPalArm]             ; the picture now shown is the first in a new block's palettes: they change with it
    or a
    jr z, .nopal
    xor a
    ld [wPalArm], a
    inc a
    ld [wPalDirty], a
.nopal
    ld a, [wDLCur]
    xor HIGH(wDL0) ^ HIGH(wDL1)
    ld [wDLCur], a
    ld hl, wTicks
    ld a, [hl]
    ld [hl], 0
    ld [wFrameTicks], a
    call HudNumber
.noflip
IF DEF(DEBUG_DL)
    xor a
    ld [wDbgN], a
ENDC
    ld a, [wLCDC]
    ldh [rLCDC], a
    ld hl, wGameTicks
    inc [hl]
    ld hl, wMoveTicks
    inc [hl]
    ld hl, wVbl
    inc [hl]
    ld a, $10                   ; the buttons, then the pad; turning is the scroll register alone
    ldh [rP1], a
    ldh a, [rP1]
    ldh a, [rP1]
    cpl
    and $0F
    swap a
    ld b, a
    ld a, $20
    ldh [rP1], a
    ldh a, [rP1]
    ldh a, [rP1]
    cpl
    and $0F
    or b
    ldh [hJoy], a
    ld b, a
    ld a, $30
    ldh [rP1], a
    ld a, [wTest]
    or a
    jr nz, .scx
    ld hl, wHead
    bit 0, b                    ; right: clockwise, along the strip
    jr z, .tl
    ld a, [hl]
    add 3
    ld [hl+], a
    ld a, [hl]
    adc 0
    cp 5
    jr c, .t1
    sub 5
.t1 ld [hl-], a
.tl bit 1, b
    jr z, .scx
    ld a, [hl]
    sub 3
    ld [hl+], a
    ld a, [hl]
    sbc 0
    jr nc, .t2
    add 5
.t2 ld [hl-], a
.scx
    ld a, [wHead]
    sub 64                      ; the view is the screen's left 128 pixels
    ldh [rSCX], a
    ld hl, wPalRAM              ; the view's palettes when the block of the map changed; else the last one,
    ld a, [wPalDirty]           ;   which the bar's line borrows
    or a
    ld b, 64
    ld a, $80
    jr nz, .pl
    ld hl, wPal7
    ld b, 8
    ld a, $80 | 56
.pl ldh [rBCPS], a
.pw ld a, [hl+]
    ldh [rBCPD], a
    dec b
    jr nz, .pw
    ld a, [wPalDirty]
    or a
    jr z, .pk
    xor a
    ld [wPalDirty], a
    ld hl, wPalRAM + 56
    ld de, wPal7
    ld b, 8
.p7 ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .p7
.pk
    call SpritesVBlank
    call HudStats
    ld a, [wDLCur]
    ld h, a
    ld l, 64                    ; (the palettes are fixed: loaded once)
    ld a, [hl+]
    ldh [rLYC], a
    ld a, l
    ld [wDLPtr], a
    ld a, h
    ld [wDLPtr + 1], a
    ld a, [wPresent]
    or a
    jp z, .done
    ldh a, [rSVBK]
    push af
    ld a, 1
    ldh [rSVBK], a
    ld d, UP_BUDGET
    ld a, [wPresent]
    dec a
    jr nz, .map
.dyn
    ld a, [wUpLeft]
    or a
    jr z, .dyndone
    ld b, a
    ld a, [wUpPos]
    ld c, a
    ld a, DYN_N
    sub c
    cp b
    jr c, .p1
    ld a, b
.p1 cp d
    jr c, .p2
    ld a, d
.p2 or a
    jr z, .out                  ; no time left in this VBlank
    ld b, a                     ; tiles in this piece
    ld h, 0
    ld l, c
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, h
    add HIGH(wDyn)
    ldh [rHDMA1], a
    ld a, l
    ldh [rHDMA2], a
    ld a, h
    add HIGH($8000 + DYN_TILE * 16)
    ldh [rHDMA3], a
    ld a, l
    ldh [rHDMA4], a
    ld a, 1
    ldh [rVBK], a
    ld a, b
    dec a
    ldh [rHDMA5], a
    xor a
    ldh [rVBK], a
    ld a, c
    add b
    cp DYN_N
    jr c, .nw
    sub DYN_N
.nw ld [wUpPos], a
    ld a, [wUpLeft]
    sub b
    ld [wUpLeft], a
    ld a, d
    sub b
    ld d, a
    jr .dyn
.dyndone
    ld a, 2
    ld [wPresent], a
    ld a, d
    cp 64
    jr c, .out
.map
    ld a, [wLCDC]
    and LCDCF_BG9C00
    ld b, HIGH($9C00) + 2       ; the view is the map's rows 16..31
    jr z, .mp
    ld b, HIGH($9800) + 2
.mp ld a, HIGH(wUpT)
    ldh [rHDMA1], a
    xor a
    ldh [rHDMA2], a
    ld a, b
    ldh [rHDMA3], a
    xor a
    ldh [rHDMA4], a
    ld a, 31
    ldh [rHDMA5], a
    ld a, 1
    ldh [rVBK], a
    ld a, HIGH(wUpA)
    ldh [rHDMA1], a
    xor a
    ldh [rHDMA2], a
    ld a, b
    ldh [rHDMA3], a
    xor a
    ldh [rHDMA4], a
    ld a, 31
    ldh [rHDMA5], a
    xor a
    ldh [rVBK], a
    ld a, 3
    ld [wPresent], a
.out
    pop af
    ldh [rSVBK], a
.done
    ld hl, wTicks
    inc [hl]
    pop hl
    pop de
    pop bc
    pop af
    reti

; the last frame's VBlanks, as two digits in the status bar (both maps; VBlank)
HudNumber:
    ld b, 0
.t  cp 10
    jr c, .u
    sub 10
    inc b
    jr .t
.u  inc a                       ; the font: ' ' then '0'..
    ld [$9800 + 23], a
    ld [$9C00 + 23], a
    ld a, b
    inc a
    ld [$9800 + 22], a
    ld [$9C00 + 22], a
    ret

; LY = LYC: a display-list entry is due in this line's HBlank
StatISR:
    push af
    push bc
    push hl
    ld hl, wDLPtr
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld c, LOW(rBCPD)
.wait
    ldh a, [rSTAT]
    and 3
    jr nz, .wait
IF DEF(DEBUG_DL)
    push hl
    ld hl, wDbgN
    ld a, [hl]
    inc [hl]
    add LOW(wDbg)
    ld l, a
    ld h, HIGH(wDbg)
    ldh a, [rLY]
    ld [hl], a
    pop hl
ENDC
    ld a, [hl+]
    ld b, a
    bit 7, a
    jr z, .pal
    ld a, [wLCDC]               ; the status bar's tiles are at $9000
    and ~LCDCF_WINON
    or LCDCF_BG8000
    ldh [rLCDC], a
    ld a, 32                    ; the bar: the map's rows 0 and 1 from column 4
    ldh [rSCX], a
    res 7, b
.pal
    ld a, [hl+]
    ldh [rBCPS], a
    REPT 8
    ld a, [hl+]
    ldh [c], a
    ENDR
    dec b
    jr nz, .pal
    ld a, [hl+]                 ; the next entry's line
    ld b, a
    cp $FF
    jr z, .ret
    ldh a, [rLY]
    inc a
    cp b
    jr c, .ret                  ; it is later than the next line: come back for it
.leave                          ; it is the next line (or this one already): stay for its HBlank
    ldh a, [rSTAT]
    and 3
    jr z, .leave
    jr .wait
.ret
    ld a, b
    ldh [rLYC], a
    ld a, l
    ld [wDLPtr], a
    ld a, h
    ld [wDLPtr + 1], a
    pop hl
    pop bc
    pop af
    reti

; ---------------------------------------------------------------- the main loop
Main:
    ld a, [wTest]               ; 0: play.  1: draw one frame from where the player was put, then 2: wait
    cp 2
    jr nz, .run
    halt
    jr Main
.run
    push af
    call HeadAngle
    pop af
    or a
    jr nz, .nogame
    call Move
    call Game
.nogame
.go                             ; (the renderer waits for the last map to be copied before it writes this one)
    ld a, 1
    ld [wPhase], a
    call RenderHybrid
    call Things
    ld a, [nDrew]
    or a
    jr nz, .drew
    ld [wPhase], a              ; nothing changed: nothing to show
    halt
    jp Main
.drew
    ld a, 6
    ld [wPhase], a
.wq ld a, [wPresent]            ; (the copy before this one still waits for its VBlank)
    cp 2
    jr nz, .set
    halt
    jr .wq
.set
    xor a
    ld [wPhase], a
    ld hl, wMapT                ; the map as drawn goes to a second copy for VBlank to send to the screen:
    ld de, wUpT                 ;   the next picture can be drawn at once
    ld b, 0
.cu
    REPT 4
    ld a, [hl+]
    ld [de], a
    inc de
    ENDR
    dec b
    jr nz, .cu
    ld a, [wPalWant]            ; (a new block's palettes go with this picture)
    or a
    jr z, .np
    xor a
    ld [wPalWant], a
    inc a
    ld [wPalArm], a
.np ld a, 2
    ld [wPresent], a
    ld hl, wFrames
    inc [hl]
    ld a, [wTest]
    or a
    jr z, Main
    ld a, 2
    ld [wTest], a
    jr Main

; the pad: turn, walk
Move:
    di                          ; the VBlanks gone by since the last time (with the odd one kept from then)
    ld a, [wMoveTicks]
    ld b, a
    xor a
    ld [wMoveTicks], a
    ei
    ld a, b
    cp 17
    jr c, .t2
    ld a, 16
.t2 ld b, a
    ldh a, [hJoy]
    ld c, a
    ld a, c                     ; (turning is the interrupt's: 60 times a second)
    and $0C
    jr nz, .walk
    ld [wMoveOdd], a
    ret
.walk
    ; walking: 5 units per VBlank, in steps of 10: a step for every two VBlanks
    ld a, [wMoveOdd]
    add b
    ld b, a
    and 1
    ld [wMoveOdd], a
    ld a, b
    srl a
    ret z
    ld [wSteps], a
    ld de, 10
    bit 2, c                    ; up
    jr nz, .fw
    ld de, -10
.fw push de
    call SinCos
    pop de
    push de
    ldh a, [hCos]
    ld c, a
    ldh a, [hCos + 1]
    ld b, a
    call MulS9                  ; e:h:l = 10 cos (16.8)
    ld a, l
    ld [wStepX], a
    ld a, h
    ld [wStepX + 1], a
    ld a, e
    ld [wStepX + 2], a
    pop de
    ldh a, [hSin]
    ld c, a
    ldh a, [hSin + 1]
    ld b, a
    call MulS9
    ld a, l
    ld [wStepY], a
    ld a, h
    ld [wStepY + 1], a
    ld a, e
    ld [wStepY + 2], a
.step
    call .tox                   ; both ways at once
    call .toy
    call TryMove
    jr nc, .take
    ld hl, wLine + 4            ; (the line that stopped it: Slide may want it)
    ld de, wSlideLine
    REPT 4
    ld a, [hl+]
    ld [de], a
    inc de
    ENDR
    call .tox                   ; along the wall: x alone
    call .keepy
    call TryMove
    jr c, .ty
    call .went
    jr nz, .take
.ty call .keepx                 ; y alone
    call .toy
    call TryMove
    jr c, .sl
    call .went
    jr nz, .take
.sl call Slide                  ; a wall across both ways: along it
    jr c, .stuck
.take
    ld a, [wNXf]
    ldh [hPXf], a
    ld a, [wNX]
    ldh [hPX], a
    ld a, [wNX + 1]
    ldh [hPX + 1], a
    ld a, [wNYf]
    ldh [hPYf], a
    ld a, [wNY]
    ldh [hPY], a
    ld a, [wNY + 1]
    ldh [hPY + 1], a
    ld a, [wTmFloor]            ; he stands on the highest floor his box is over, not the one under his middle:
    ld [wBoxFloor], a           ;   stepping off a ledge, he is on it until all of him is past
    ld a, [wTmFloor + 1]
    ld [wBoxFloor + 1], a
.stuck
    ld hl, wSteps
    dec [hl]
    jr nz, .step
    ret
.went                           ; not zero: the place tried is not where he is
    ld hl, wNXf
    ldh a, [hPXf]
    xor [hl]
    ld b, a
    ld hl, wNX
    ldh a, [hPX]
    xor [hl]
    or b
    ld b, a
    ld hl, wNYf
    ldh a, [hPYf]
    xor [hl]
    or b
    ld b, a
    ld hl, wNY
    ldh a, [hPY]
    xor [hl]
    or b
    ret
.tox
    ld hl, wStepX
    ldh a, [hPXf]
    add [hl]
    ld [wNXf], a
    inc hl
    ldh a, [hPX]
    adc [hl]
    ld [wNX], a
    inc hl
    ldh a, [hPX + 1]
    adc [hl]
    ld [wNX + 1], a
    ret
.toy
    ld hl, wStepY
    ldh a, [hPYf]
    add [hl]
    ld [wNYf], a
    inc hl
    ldh a, [hPY]
    adc [hl]
    ld [wNY], a
    inc hl
    ldh a, [hPY + 1]
    adc [hl]
    ld [wNY + 1], a
    ret
.keepx
    ldh a, [hPXf]
    ld [wNXf], a
    ldh a, [hPX]
    ld [wNX], a
    ldh a, [hPX + 1]
    ld [wNX + 1], a
    ret
.keepy
    ldh a, [hPYf]
    ld [wNYf], a
    ldh a, [hPY]
    ld [wNY], a
    ldh a, [hPY + 1]
    ld [wNY + 1], a
    ret

; every way was stopped: a step of up to 7.5 along the line that stopped the whole step, the way the step leans.
; Carry: that is stopped too (or the step is square to the line)
Slide:
    ld hl, wSlideLine
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ld a, [hl+]
    ld h, [hl]
    ld l, a                     ; de, hl = the line's dx, dy: halved until both are under 16
    ld b, 12
.sh push hl
    call .small
    jr nc, .big
    ld h, d
    ld l, e
    call .small
    jr nc, .big
    pop hl
    jr .ok
.big
    pop hl
    sra h
    rr l
    sra d
    rr e
    dec b
    jr nz, .sh
.ok ld a, e
    ld [wSlide], a
    ld a, l
    ld [wSlide + 1], a
    ld hl, 0                    ; which way along it: the sign of step . line
    ld a, [wStepX + 1]
    ld b, a
    ld a, [wSlide]
    call .acc
    ld a, [wStepY + 1]
    ld b, a
    ld a, [wSlide + 1]
    call .acc
    ld a, h
    or l
    scf
    ret z
    bit 7, h
    jr z, .go
    ld hl, wSlide
    xor a
    sub [hl]
    ld [hl+], a
    xor a
    sub [hl]
    ld [hl], a
.go ld a, [wSlide]              ; half of it (it is under 16 each way): true to the line's lie
    sra a
    ld e, a
    ld a, 0
    rra
    ld b, a
    ld a, e
    rla
    sbc a
    ld d, a
    ldh a, [hPXf]
    add b
    ld [wNXf], a
    ldh a, [hPX]
    adc e
    ld [wNX], a
    ldh a, [hPX + 1]
    adc d
    ld [wNX + 1], a
    ld a, [wSlide + 1]
    sra a
    ld e, a
    ld a, 0
    rra
    ld b, a
    ld a, e
    rla
    sbc a
    ld d, a
    ldh a, [hPYf]
    add b
    ld [wNYf], a
    ldh a, [hPY]
    adc e
    ld [wNY], a
    ldh a, [hPY + 1]
    adc d
    ld [wNY + 1], a
    jp TryMove
.small                          ; carry: |hl| < 16
    bit 7, h
    jr z, .p
    ld a, l
    cpl
    ld l, a
    ld a, h
    cpl
    ld h, a
    inc hl
.p  ld a, h
    or a
    ret nz
    ld a, l
    cp 16
    ret
.acc                            ; hl += b * a, both small and signed
    or a
    ret z
    ld c, a
    ld a, b
    bit 7, c
    jr z, .a1
    cpl
    inc a
    ld b, a
    ld a, c
    cpl
    inc a
    ld c, a
.a1 ld a, b
    ld e, a
    rla
    sbc a
    ld d, a
.a2 add hl, de
    dec c
    jr nz, .a2
    ret

INCLUDE "src/math.asm"
INCLUDE "src/render.asm"
INCLUDE "src/collide.asm"
INCLUDE "src/edges.asm"
INCLUDE "src/things.asm"
INCLUDE "src/game.asm"

SinTable:
    INCBIN "build/sin.bin"
SECTION "bits", ROM0, ALIGN[3]
BitTab::
    db 1, 2, 4, 8, 16, 32, 64, 128

SECTION "squares", ROM0, ALIGN[8]
SqLo::                          ; floor(n * n / 4), n = 0..511: low bytes, then high bytes
    INCBIN "build/sq.bin"

INCLUDE "src/present.asm"

SECTION "atlas", ROMX[$4000], BANK[2]
L4T1:                           ; heights h0, h1 in one byte -> 162 * (9 h0 + h1): low bytes, high bytes
    INCBIN "build/l4t1.bin"
L4T2:                           ; heights h2, h3 -> 2 * (9 h2 + h3)
    INCBIN "build/l4t2.bin"
L4Tab:                          ; per four heights: tile, flags ($FF: no tile is that edge)
    INCBIN "build/l4.bin"

; the tile whose four 2-pixel columns have wKey's heights: carry clear, d = tile number, e = bank/flips and
; bit 0: the top colour is index 1
AtlasLookup::
    ld a, [wKey]
    ld l, a
    ld h, HIGH(L4T1)
    ld e, [hl]
    inc h
    ld d, [hl]
    ld a, [wKey + 1]
    ld l, a
    inc h
    ld a, [hl]
    add e
    ld l, a
    ld a, d
    adc 0
    ld h, a
    ld de, L4Tab
    add hl, de
    ld a, [hl+]
    ld d, a
    ld e, [hl]
    ld a, e
    inc a
    jr z, .miss
    or a
    ret
.miss
    scf
    ret

INCLUDE "build/level.asm"
