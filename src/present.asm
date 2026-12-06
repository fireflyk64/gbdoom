; From the columns' runs to what the screen shows, in four colours (white, two greys, black outlines): per
; 8x8 cell one tile and one of eight fixed palettes.  tools/cells.py, step for step.

SECTION "far", ROM0
; a = which of the junction table's banks, hl = the address in it: a = the tile
FarJunc::
    ld b, a
    ld a, [wBkJunc]
    add b
    ROMBANK
    ld c, [hl]
    ld a, 1
    ROMBANK
    ld a, c
    ret
FarAtlasLookup::
    ld a, BANK(AtlasLookup)
    ROMBANK
    call AtlasLookup
    ld a, 1
    ROMBANK
    ret

SECTION "present", ROMX, BANK[1]
AtlasTiles::
    INCBIN "build/atlas.bin"
FontTiles::
    INCBIN "build/font.bin"
FontTilesEnd::
ExtraTiles::                    ; lines at a cell's right, bottom, both; upright boundaries; junctions
    INCBIN "build/extra.bin"
ExtraTilesEnd::
FixedPals::                     ; colours 0, 1: the fills either side of an edge; 2, 3: black.  The last: all four
    dw WHITE, GREY1, 0, 0
    dw GREY1, WHITE, 0, 0
    dw WHITE, GREY2, 0, 0
    dw GREY2, WHITE, 0, 0
    dw GREY1, GREY1, 0, 0
    dw GREY2, GREY2, 0, 0
    dw WHITE, WHITE, 0, 0
    dw WHITE, GREY1, GREY2, 0
PairPal:                        ; fill of colour 0 * 4 + fill of colour 1 -> palette ($FF: none)
    db 6, 0, 2, $FF,  1, 4, $FF, $FF,  3, $FF, 5, $FF
FillPal:                        ; fill -> a palette whose colour 0 it is
    db 0, 1, 3

; ---- every column: its two lists become one, top to bottom, of (colour, end row); then its 16 bands
Finalize::
    ld hl, COLS
    ld a, l
    ld [wFinBase], a
    ld a, h
    ld [wFinBase + 1], a
    ld hl, SUMM
    ld a, l
    ld [wFinSum], a
    ld a, h
    ld [wFinSum + 1], a
    ld a, NCOL
    ldh [hT2], a
.col
    ld hl, wFinBase
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld b, l                     ; b = the record's low byte
    inc l
    inc l
    ld a, [hl+]
    ld c, a                     ; c = where the next run is written
    ld a, [hl]
    ldh [hT1], a                ; the newest bottom run
    ld d, $FF                   ; d = the last run's colour, e = its end
    ld e, 0
    ld a, c
    cp 4
    jr z, .notop
    add b
    sub 2
    ld l, a
    ld a, [hl+]
    ld d, a
    ld e, [hl]
.notop
    ldh a, [hT1]
    cp 32
    jr nz, .hasbot
    ld a, 128
    jr .gap
.hasbot
    add b
    ld l, a
    ld a, [hl]
.gap                            ; a = where the bottom runs start: rows nothing drew before it are colour 0
    cp e
    jr z, .nogap
    jr c, .nogap
    ld e, a
    ld a, d
    or a
    jr nz, .gnew
    ld a, b
    add c
    dec a
    ld l, a
    ld [hl], e
    jr .nogap
.gnew
    ld a, b
    add c
    ld l, a
    xor a
    ld [hl+], a
    ld [hl], e
    inc c
    inc c
    ld d, 0
.nogap
    ldh a, [hT1]
.bl cp 32
    jr z, .bands
    ldh [hT1], a
    add b
    inc a
    ld l, a
    ld a, [hl]
    inc l                       ; (not hl: the record may end its page)
    ldh [hT0], a                ; its colour
    ldh a, [hT1]
    cp 30
    ld a, 128                   ; it ends where the one below starts
    jr z, .gotye
    ld a, [hl]
.gotye
    ld e, a
    ldh a, [hT0]
    cp d
    jr nz, .bnew
    ld a, b
    add c
    dec a
    ld l, a
    ld [hl], e
    jr .bnext
.bnew
    ld d, a
    ld a, b
    add c
    ld l, a
    ld [hl], d
    inc l
    ld [hl], e
    inc c
    inc c
.bnext
    ldh a, [hT1]
    add 2
    jr .bl
.bands
    ld hl, wFinSum
    ld a, [hl+]
    ld h, [hl]
    ld l, a                     ; hl = the column's 16 bands
    ld a, b
    add 4
    ld c, a
    ld a, [wFinBase + 1]
    ld b, a                     ; bc = its runs
    xor a
    ldh [hT1], a                ; bands written
.run
    ld a, [bc]
    inc c
    ld d, a                     ; colour
    ld a, [bc]
    inc c
    ldh [hT0], a                ; end row
    rrca
    rrca
    rrca
    and $1F
    ld e, a                     ; the band it ends in
    ldh a, [hT1]
    cp e
    jr nc, .nofill
    ldh [hT3], a
    ld a, e
    ldh [hT1], a
    ldh a, [hT3]
    cpl
    inc a
    add e
    ld e, a                     ; whole bands of this colour
    ld a, d
.fill
    ld [hl+], a
    dec e
    jr nz, .fill
.nofill
    ldh a, [hT0]
    and 7
    jr z, .nextrun
    ldh a, [hT0]
    rrca
    rrca
    rrca
    and $1F
    ld e, a
    ldh a, [hT1]
    cp e
    jr nz, .nextrun             ; that band already has its first run
    inc a
    ldh [hT1], a
    ld a, c
    sub 2
    and $1F
    or $80
    ld [hl+], a                 ; a band of several runs: where they start
.nextrun
    ldh a, [hT0]
    cp 128
    jr nz, .run
.next
    ld hl, wFinSum
    ld a, [hl]
    add 16
    ld [hl+], a
    jr nc, .n1
    inc [hl]
.n1 ld hl, wFinBase
    ld a, [hl]
    add 32
    ld [hl+], a
    jr nc, .n2
    inc [hl]
.n2 ldh a, [hT2]
    dec a
    ldh [hT2], a
    jp nz, .col
    ret

; ---- the frame's cells
Classify::
    xor a
    ld [wRow], a
    ld [wDynCount], a
    ld hl, wMapPtr
    ld a, LOW(wMapT)
    ld [hl+], a
    ld [hl], HIGH(wMapT)
.row
    xor a
    ld [wCx], a
    ld hl, wSumPtr              ; the row's band of column 0
    ld a, [wRow]
    ld [hl+], a
    ld [hl], HIGH(SUMM)
.cell
    call Cell
    ld hl, wSumPtr
    ld a, [hl]
    add 64
    ld [hl+], a
    jr nc, .c1
    inc [hl]
.c1 ld hl, wMapPtr
    inc [hl]
    jr nz, .c2
    inc hl
    inc [hl]
.c2 ld hl, wCx
    inc [hl]
    ld a, [hl]
    cp 20
    jr nz, .cell
    ld hl, wMapPtr
    ld a, [hl]
    add 12
    ld [hl+], a
    jr nc, .c3
    inc [hl]
.c3 ld hl, wRow
    inc [hl]
    ld a, [hl]
    cp 16
    jr nz, .row
    ret

; c = tile, a = attributes: into the map
PutCell:
    ld b, a
    ld hl, wMapPtr
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld [hl], c
    inc h
    inc h
    ld [hl], b
    ret

Cell:
    ld hl, wSumPtr
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [hl]
    ld b, a
    bit 7, a
    jr nz, .mixed
    ld d, l
    REPT 3
    ld a, l
    add 16
    ld l, a
    ld a, [hl]
    cp b
    jr nz, .mixed
    ENDR
    ; one surface.  A line at its right or bottom if the cell there is another, whole
    ld l, d
    ld c, 0
    ld a, [wRow]
    cp 15
    jr z, .nb
    inc l
    ld a, [hl]
    dec l
    bit 7, a
    jr nz, .nb
    cp b
    jr z, .nb
    ld c, 2
.nb ld a, [wCx]
    cp 19
    jr z, .nr
    ld de, 64
    add hl, de
    ld a, [hl]
    bit 7, a
    jr nz, .nr
    cp b
    jr z, .nr
    inc c
.nr ld a, b
    and 3
    ld e, a
    ld a, c
    or a
    jr nz, .border
    ld a, e
    add SOLID_TILE
    ld c, a
    ld a, $08 | 7
    jr PutCell
.border
    add BORDER_TILE - 1
    ld c, a
    ld d, 0
    ld hl, FillPal
    add hl, de
    ld a, [hl]
    or $08
    jr PutCell

.mixed                          ; two surfaces either side of one straight edge?  Each column: one run, or two
    ld hl, wSumPtr
    ld a, [hl+]
    ld d, [hl]
    ld e, a                     ; de = the cell's bands
    ld a, [wRow]
    add a
    add a
    add a
    ldh [hT0], a                ; its first row
    add 8
    ldh [hT1], a
    ld a, [wCx]                 ; its four columns' records: 128 bytes from COLS + 128 cx
    rrca
    and $80
    ldh [hT2], a
    ld a, [wCx]
    srl a
    add HIGH(COLS)
    ld b, a
    ld hl, wColTop
.a  ld a, [de]
    bit 7, a
    jr nz, .ar
    ld [hl], a                  ; one surface: top = bottom
    ld c, a
    ld a, l
    add 8
    ld l, a
    ld [hl], c
    sub 8
    ld l, a
    jr .an
.ar and $7F
    ld c, a
    ld a, l
    sub LOW(wColTop)
    swap a
    add a
    add c
    ld c, a
    ldh a, [hT2]
    add c
    ld c, a                     ; bc = the band's first run
    ld a, [bc]
    inc c
    ld [hl], a                  ; top surface
    ld a, l
    add 16
    ld l, a
    ld a, [bc]
    inc c
    ld [hl], a                  ; the row it ends at
    ld a, l
    sub 8
    ld l, a
    ld a, [bc]
    inc c
    ld [hl], a                  ; bottom surface
    ld a, l
    sub 8
    ld l, a
    ld a, [bc]
    ld c, a
    ldh a, [hT1]
    dec a
    cp c
    jp nc, .junction            ; a third run in the band
.an ld a, e
    add 16
    ld e, a
    inc l
    ld a, l
    cp LOW(wColTop) + 4
    jr nz, .a
    ld hl, wColTop              ; d = A: the surface on top, from the first column that changes; e = B, the other
    ld b, 4
.fa ld a, [hl]
    ld d, a
    ld a, l
    add 8
    ld l, a
    ld a, [hl]
    cp d
    jr nz, .gotAB
    ld a, l
    sub 7
    ld l, a
    dec b
    jr nz, .fa
    ld hl, wColTop              ; none changes: A is the first column's, B the first other
    ld d, [hl]
.fb inc l
    ld a, [hl]
    cp d
    jr z, .fb
.gotAB
    ld e, a
    ld a, d
    ld [wColA], a
    ld a, e
    ld [wColB], a
    ld hl, wColTop              ; the columns' heights of A, two to a byte
    ld bc, wKey
.hk call .h
    jp c, .junction
    swap a
    ld [bc], a
    inc l
    call .h
    jp c, .junction
    push hl
    ld h, b
    ld l, c
    or [hl]
    ld [hl], a
    pop hl
    inc l
    inc c
    ld a, l
    cp LOW(wColTop) + 4
    jr nz, .hk
    ; upright (the first n columns all A, the rest all B): its own tile
    ld hl, wKey
    ld a, [hl+]
    ld b, [hl]
    ld c, 0
    cp $80
    jr nz, .v2
    ld a, b
    or a
    jr z, .upright
    jr .edge
.v2 cp $88
    jr nz, .edge
    inc c
    ld a, b
    or a
    jr z, .upright
    inc c
    cp $80
    jr nz, .edge
.upright                        ; tile (fill A * 3 + fill B) * 3 + n - 1
    ld a, d
    and 3
    ld b, a
    add a
    add b
    ld b, a
    ld a, e
    and 3
    add b
    ld b, a
    add a
    add b
    add c
    add VLINE_TILE
    ld c, a
    ld a, $08 | 7
    jp PutCell
.edge
    call FarAtlasLookup
    jr c, .junction
    ld a, [wColA]
    and 3
    ld b, a
    ld a, [wColB]
    and 3
    ld c, a
    bit 0, e
    jr z, .pp
    ld a, b                     ; A is the tile's colour 1
    ld b, c
    ld c, a
.pp ld a, b
    add a
    add a
    add c
    add LOW(PairPal)
    ld l, a
    ld a, HIGH(PairPal)
    adc 0
    ld h, a
    ld a, [hl]
    cp $FF
    jr z, .junction             ; (the two greys)
    ld b, a
    ld a, e
    and $68
    or b
    ld c, d
    jp PutCell

.junction                       ; anything else: a tile learnt for cells like it (tools/junction.py).  What is
    xor a                       ; known of it: each column's top and bottom surfaces, and whether it has a boundary
    ldh [hT3], a
    ld c, 3
.jc call ColEnds
    ldh a, [hT3]
    rla
    ldh [hT3], a
    ld a, c
    add LOW(wColTop)
    ld l, a
    ld h, HIGH(wColTop)
    ld [hl], d
    add 8
    ld l, a
    ld [hl], e
    dec c
    bit 7, c
    jr z, .jc
    ld hl, wColBot              ; where neighbouring columns differ, along the bottom and along the top
    call .vbits
    swap a
    ld b, a
    ldh a, [hT3]
    or b
    ld b, a                     ; b = bottom's bits << 4 | columns with a boundary
    ld hl, wColTop
    call .vbits
    ld c, a
    rrca
    and $80
    or b
    ld e, a                     ; the table address' low byte
    ld a, [wColTop]             ; the corners' fills
    and 3
    ld b, a
    add a
    add b
    ld b, a
    ld a, [wColTop + 3]
    and 3
    add b
    ld b, a
    add a
    add b
    ld b, a
    ld a, [wColBot]
    and 3
    add b
    ld b, a
    add a
    add b
    ld b, a
    ld a, [wColBot + 3]
    and 3
    add b
    ld b, a                     ; 0..80
    and 15
    add a
    add a
    srl c
    or c
    or $40
    ld h, a
    ld l, e
    ld a, b
    swap a
    and 15
    call FarJunc
    add JUNC_TILE
    ld c, a
    ld a, $08 | 7
    jp PutCell
.vbits                          ; hl -> four surfaces: a = bit j set if the j'th differs from the next
    ld d, 0
    ld a, [hl+]
    cp [hl]
    jr z, .vb1
    set 0, d
.vb1
    ld a, [hl+]
    cp [hl]
    jr z, .vb2
    set 1, d
.vb2
    ld a, [hl+]
    cp [hl]
    jr z, .vb3
    set 2, d
.vb3
    ld a, d
    ret

; hl -> wColTop[j], d = A, e = B.  a = the column's rows of A from the top; carry: not a column of an edge A over B
.h  ld a, [hl]
    cp d
    jr nz, .hB
    push hl
    ld a, l
    add 8
    ld l, a
    ld a, [hl]
    cp d
    jr z, .h8
    cp e
    jr nz, .hbad
    ld a, l
    add 8
    ld l, a
    ld a, [hl]
    ld hl, hT0
    sub [hl]
    pop hl
    or a
    ret
.h8 pop hl
    ld a, 8
    or a
    ret
.hbad
    pop hl
    scf
    ret
.hB cp e
    jr nz, .hbad2
    push hl
    ld a, l
    add 8
    ld l, a
    ld a, [hl]
    pop hl
    cp e
    jr nz, .hbad2
    xor a
    ret
.hbad2
    scf
    ret

; the surfaces at the top and bottom of the cell's column c (0..3): d, e; carry if it has a boundary.  Keeps c
ColEnds:
    ld hl, wSumPtr
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, c
    swap a
    add l
    ld l, a
    ld a, [hl]
    bit 7, a
    jr nz, .runs
    ld d, a
    ld e, a
    or a
    ret
.runs
    and $7F
    ld b, a
    ld a, [wCx]
    add a
    add a
    add c
    call ColPtr
    ld a, l
    add b
    ld l, a
    ld a, [hl]
    inc l
    ld d, a
    ld e, a
    ld a, [wRow]
    add a
    add a
    add a
    add 8
    ld b, a
.w  ld a, [hl]                  ; the run that reaches the band's end is the bottom
    inc l
    cp b
    jr nc, .done
    ld e, [hl]
    inc l
    jr .w
.done
    scf
    ret
