; The view from stored places (tools/edgepack.py, tools/edgeview.py, line for line): every 22 units the level
; has a place whose whole turn is stored as edges: at each of the 80 cell boundaries, the surfaces down the
; column and the rows where they change.  The place nearest the player is unpacked when he comes to it; a cell
; column is made from the two boundaries either side of it.  Turning is the scroll register; only the columns
; that come into the window are made for it.
DEF BUF0        EQU $A000       ; cart RAM: two places unpacked: 80 columns each, 32 bytes a column: rows, split,
DEF BUF2        EQU $B400       ; (three now: 0 for a place made from key places, 1 and 2 for key places)
DEF BUF1        EQU $AA00       ;   surfaces (16), rows (14)
DEF MREC        EQU $B400       ; ... and the columns the view is made from: A's, mixed with B's
DEF TFLAG0      EQU $B400       ; cart RAM bank 1: beside the two buffers' twins (the ready-made cells, 32 bytes a
DEF TFLAG1      EQU $B480       ;   cell column), a flag a column: it has them
DEF CEDGE       EQU $BE00       ; the block's colours: colour 0 * 16 + colour 1 -> the palette for an edge;
DEF CUP         EQU $BF00       ;   left * 16 + right -> palette | slots, for an upright line
DEF NWIN        EQU 18          ; cells drawn: the 16 or 17 seen and a margin to turn into
DEF LcosTab     EQU $4800
DEF ExpTab      EQU $5200
DEF AtanTab     EQU $6A00
DEF EdgeTab     EQU $7400

MACRO LDHL16H
    ldh a, [\1]
    ld l, a
    ldh a, [\1 + 1]
    ld h, a
ENDM
MACRO LDDE16H
    ldh a, [\1]
    ld e, a
    ldh a, [\1 + 1]
    ld d, a
ENDM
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

SECTION "ehram", HRAM          ; the column code's busiest
eL: dw
eR: dw
eY0: db
eCy: db
eMap: dw
tJs: dw
tEnd: db
tLim: db
eBand: db
eB0: db
eB1: db
tStart: db
hLrows: db                      ; the list in hand: where its entry 0's row is in L's record, in R's
hRrows: db
SECTION "evars", WRAM0
wHead:: dw                      ; where the player looks: pixels along the strip, 0..1279 (two turns)
wPlace:: dw                     ; A: the place nearest the player; the doors it sees that are open (a bit each);
eAv: db                         ;   B: the next place along the way he is off A (0: none), its doors;
eB: dw                          ;   how far he is from A to B, in sixteenths (0..8)
eBv: db
eMix: db
eBi: db                         ;   the block of the grid he is in: its palettes and colour tables are loaded
eBj: db
eLastSt: ds 9                   ; ... as they were when the window was last made
eSlot: ds 9                     ; the three buffers: the place in each (2), its doors open
eSeenFor:: dw                    ; the place the things' seen flags were last taken from
eMask0: ds 16                   ; per buffer: which things its place sees
eMask1: ds 16
eMask2: ds 16
eSa: db                         ; the buffers A and B are in
eSb: db
uBase: db                       ; unpacking: the buffer's high byte, the doors whose patches go on
uVar: db
eGi: dw                         ; the point of the grid the player is at
eGj: dw
eChild: db                      ; the place is made from key places: these (eChB $FFFF: one only), in these buffers
eChA: dw
eChB: dw
eBufA: db
eBufB: db
eKeyLast: db                    ; the buffer the last key place shown was in
eOx: db
eOy: db
tPatch: ds 4
eHave: ds 3                     ; per buffer: the blocks of its place that are unpacked (a bit each)
uBuf: db
uK: db
uNext: db
uWant: db
uMiss: db
nC0:: db                        ; the first cell drawn (0..159)
nCx: db                         ; ... in the panorama (0..79)
nDrew:: db
nKa: db                         ; the cell columns of the window being drawn this time: from, to before
nKb: db
nNewPlace: db
nLastC0: db
nDelta: db
eK: db
eM: db
eNL: db
eNR: db
eSplit: db
eP: db                          ; surfaces they share from the top, from the bottom
eQ: db
eTopN: db                       ; joined edges above the band, and one past the last below it
eEnd: db
eJT: db                         ; the first edge of the top list not yet wholly above the row; of the bottom list
eJB: db
eDom: dw
tTile: db
tFlags: db
tZa: db
tZb: db
tMin: db
tMax: db
tT: db
tRep: db
tPQ: db
tReg: db                        ; the row loop is in a list (tJs, tEnd, tLim hold)
tFlagLo: db
tRecBase: db
tYl: db
tYr: db
tRec: dw

SECTION "ctab", WRAM0, ALIGN[6]
cLocal: ds 32                   ; the block's colours: a level colour -> one of its 16,
cFill: ds 16                    ;   one of its 16 -> palette | slot << 3 (a slot is palette index 0, 1 or 3)
wPalRAM:: ds 64                 ;   and its eight palettes
wPal7:: ds 8                    ; the last palette as the screen has it (the bar's line borrows it)
wPalWant:: db                   ; the palettes are of a block whose first picture is not yet drawn,
wPalArm:: db                    ;   ... is on its way to the screen: at its flip they are loaded
wPalDirty:: db

SECTION "eedges", WRAM0, ALIGN[6]
eYl: ds 16                      ; the joined edges: row at the left boundary, at the right,
eYr: ds 16
eZa: ds 16                      ;   the surface above, below
eZb: ds 16

SECTION "erng", WRAM0, ALIGN[5]
eFirst: ds 16                   ; the cell rows a joined edge crosses: from,
eLast: ds 16                    ;   to before

SECTION "edges", ROM0
RenderHybrid::
    di
    LDHL16 wHead
    ei
    ld bc, 1212                 ; the window: from 68 pixels left of the middle, rounded down to a cell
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
    ld a, [wTest]               ; (a view being checked is of where the player was put, as it is)
    or a
    jr nz, .zok
    LDHL16 wPlayerZ             ; ... or the highest floor under his box, if that is higher
    LDDE16 wBoxFloor
    call CmpS16
    jr nc, .zok
    ld a, e
    ld [wPlayerZ], a
    add VIEWZ
    ldh [hViewZ], a
    ld a, d
    ld [wPlayerZ + 1], a
    adc 0
    ldh [hViewZ + 1], a
.zok
    xor a
    ld [nNewPlace], a
    call Places
    ; what to draw: all the window at a new place (or when a view is being checked); the columns that came
    ; into it if the player only turned; else nothing
    ld a, [nC0]
    ld hl, nLastC0
    ld b, [hl]
    ld [hl], a
    sub b
    jr nc, .d1
    add 160
.d1 ld [nDelta], a
    ld a, [wTest]
    ld hl, nNewPlace
    or [hl]
    jr nz, .full
    ld a, [nDelta]
    or a
    jr nz, .moved
    ld [nDrew], a
    ret
.moved
    ld b, a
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
.full
    xor a
    ld [nKa], a
    ld a, NWIN
    ld [nKb], a
.wn ld a, 1
    ld [nDrew], a
    ld a, 3
    ld [wPhase], a
    ld a, [nKa]                 ; the columns' records: one more boundary than cell columns
    ld b, a
    ld a, [nKb]
    sub b
    inc a
    ld c, a
    ld a, [nCx]
    add b
    cp 80
    jr c, .bm
    sub 80
.bm ld b, a
    call NeedBlocks
    ld a, [eMix]                ; a place's own picture is made straight from its buffer; a mixed one from the
    or a                        ;   columns BuildM mixes
    jr nz, .mx
    ld a, [eSa]
    call BufHigh
    jr .rb
.mx call BuildM
    ld a, HIGH(MREC)
.rb ld [tRecBase], a
    ld a, HY_BK_TAB
    ROMBANK
    ld a, [nKa]
    ld [eK], a
.col
    ld a, [nCx]
    ld hl, eK
    add [hl]
    cp 80
    jr c, .l1
    sub 80
.l1 ld b, a
IF E_TILES
    ld a, [eMix]                ; a place's own picture: a wall-end column's cells are stored ready-made
    or a
    jr nz, .calc
    ld a, 1
    ld [rRAMB], a
    ld a, [eSa]
    or a
    ld a, LOW(TFLAG0)
    jr z, .cf
    ld a, LOW(TFLAG1)
.cf add b
    ld l, a
    ld h, HIGH(TFLAG0)
    ld a, [hl]
    or a
    jr z, .nocache
    push bc
    ld l, b
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, [eSa]
    or a
    ld a, HIGH(BUF0)
    jr z, .cb
    ld a, HIGH(BUF1)
.cb add h
    ld d, a
    ld e, l
    ld a, [nC0]
    ld hl, eK
    add [hl]
    and 31
    ld l, a
    ld h, HIGH(wMapT)
    ld c, 16
.tc ld a, [de]
    ld [hl], a
    set 4, e
    ld a, [de]
    res 4, e
    inc e
    inc h
    inc h
    ld [hl], a
    dec h
    dec h
    ld a, l
    add 32
    ld l, a
    jr nc, .t1
    inc h
.t1 dec c
    jr nz, .tc
    pop bc
    xor a
    ld [rRAMB], a
    jp .colnext
.nocache
    xor a
    ld [rRAMB], a
.calc
    ld a, b
ENDC
    call .rec
    ld a, l
    ldh [eL], a
    ld a, h
    ldh [eL + 1], a
    ld a, b
    inc a
    cp 80
    jr c, .r1
    xor a
.r1 call .rec
    ld a, l
    ldh [eR], a
    ld a, h
    ldh [eR + 1], a
    ld a, [nC0]
    ld hl, eK
    add [hl]
    and 31
    ld [eM], a
    call ColumnAny
.colnext
    ld hl, eK
    inc [hl]
    ld a, [nKb]
    cp [hl]
    jp nz, .col
    ret
.rec                            ; a = column -> hl = its record
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, [tRecBase]
    add h
    ld h, a
    ret

; which places: the nearest (A), the next one along the way the player is off it (B), and how far he is
; between them (eMix sixteenths, 0..8).  Each is unpacked into one of two buffers when it is not in one already
Places:
    ld a, 7
    ld [wPhase], a
    ldh a, [hPX]
    sub LOW((E_GX0 - E_G / 2) & $FFFF)
    ld e, a
    ldh a, [hPX + 1]
    sbc HIGH((E_GX0 - E_G / 2) & $FFFF)
    ld d, a
    ld bc, E_RECIP
    call MulU16
    ldh a, [hP0 + 2]
    ld [eGi], a
    ldh a, [hP0 + 3]
    ld [eGi + 1], a
    ldh a, [hPY]
    sub LOW((E_GY0 - E_G / 2) & $FFFF)
    ld e, a
    ldh a, [hPY + 1]
    sbc HIGH((E_GY0 - E_G / 2) & $FFFF)
    ld d, a
    ld bc, E_RECIP
    call MulU16
    ldh a, [hP0 + 2]
    ld [eGj], a
    ldh a, [hP0 + 3]
    ld [eGj + 1], a
    call GridAt
    ld a, e
    and d
    inc a
    ret z                       ; no place here: all stays as it was
    xor a
    ld [eMix], a
    ld [eB], a
    ld [eB + 1], a
    ld [eBv], a
    call .rec
    ld a, [wDoorMask]
    and b
    ld c, a                     ; the doors it sees that are open now
    ld a, [eChild]
    or a
    jr z, .key
    ld a, c
    or a
    jr z, .child
    LDDE16 eChA                 ; made from key places, and a door they see is open: the first of them instead
    call .rec
    ld a, [wDoorMask]
    and b
    ld c, a
.key                            ; a key place: in buffer 1 or 2 (its doors' patches part of what is unpacked)
    ld a, e
    ld [wPlace], a
    ld a, d
    ld [wPlace + 1], a
    ld a, c
    ld [eAv], a
    call FindSlot
    jr nc, .kgot
    ld a, [eKeyLast]
    cp 1
    ld a, 2
    jr z, .kl
    ld a, 1
.kl push af
    call LoadSlot
    pop af
.kgot
    ld [eKeyLast], a
    ld [eSa], a
    jp .changed
.child                          ; made from key places: they in buffers 1 and 2, it in buffer 0
    ld a, e
    ld [wPlace], a
    ld a, d
    ld [wPlace + 1], a
    xor a
    ld [eAv], a
    LDDE16 eChA
    ld c, 0
    call FindSlot
    jr nc, .agot
    push de
    LDDE16 eChB                 ; (into the buffer the other is not in)
    ld c, 0
    call FindSlot
    pop de
    jr c, .a1
    cp 1
    ld a, 2
    jr z, .al
.a1 ld a, 1
.al push af
    ld c, 0
    call LoadSlot
    pop af
.agot
    ld [eBufA], a
    LDDE16 eChB
    ld a, e
    and d
    inc a
    jr nz, .hasb
    ld a, $FF
    ld [eBufB], a
    jr .cslot
.hasb
    ld c, 0
    call FindSlot
    jr nc, .bgot
    ld a, [eBufA]
    cp 1
    ld a, 2
    jr z, .bl
    ld a, 1
.bl push af
    ld c, 0
    call LoadSlot
    pop af
.bgot
    ld [eBufB], a
.cslot
    LDDE16 wPlace
    ld hl, eSlot
    ld a, [hl+]
    cp e
    jr nz, .cload
    ld a, [hl+]
    cp d
    jr nz, .cload
    ld a, [hl]
    or a
    jr z, .cgot
.cload
    xor a
    ld c, a
    call LoadSlot
.cgot
    xor a
    ld [eSa], a
.changed                        ; other than last time?  Then the whole window again
    call Block
    ld hl, wPlace
    ld de, eLastSt
    ld b, 9
    ld c, 0
.cmp
    ld a, [de]
    cp [hl]
    jr z, .same
    ld a, [hl]
    ld [de], a
    inc c
.same
    inc hl
    inc de
    dec b
    jr nz, .cmp
    push bc
    call SeenFromPlace
    pop bc
    ld a, c
    or a
    ret z
    ld a, 1
    ld [nNewPlace], a
    ret
.rec                            ; de = a place -> b = the doors it sees; eChild, eChA, eChB from its record.  Keeps de
    call RecOf
    inc hl
    ld a, [hl+]
    and $FE
    ld b, a
    inc hl
    inc hl
    ld a, [hl+]
    ld [eChA], a
    ld a, [hl+]
    ld c, a
    and $7F
    ld [eChA + 1], a
    ld a, c
    and $80
    ld [eChild], a
    ld a, [hl+]
    ld [eChB], a
    ld a, [hl]
    ld [eChB + 1], a
    ret

; the block of the grid the player is in: if it is another (and has colours), its tables and palettes
Block:
    ld bc, 0                    ; (one block: the whole level has one set of palettes, so no colour ever changes)
    ld hl, eBi
    ld a, [hl+]
    cp b
    jr nz, .new
    ld a, [hl]
    cp c
    ret z
.new
    ld a, E_BK_BLK
    ROMBANK
    ld a, c
    add $40
    ld h, a
    ld a, b
    add a
    add a
    ld l, a
    ld a, [hl+]
    ld d, a
    ld a, [hl+]
    ld e, a
    ld a, [hl]
    ld h, a
    ld l, e
    or e
    ret z                       ; no such block: the last one's colours stay
    ld a, b
    ld [eBi], a
    ld a, c
    ld [eBj], a
    ld a, d
    add E_BK_BLKD
    ROMBANK
    ld de, cLocal               ; a level colour -> one of the block's 16; a colour -> palette | slot << 3
    ld b, 48
    call .cp
    ld de, CEDGE                ; colour 0 * 16 + colour 1 -> palette; left * 16 + right -> palette, slots
    ld b, 0
    call .cp
    ld b, 0
    call .cp
    ld de, wPalRAM
    ld b, 64
    call .cp
    ld a, 1                     ; (they go to the screen with the first picture drawn in them: Main, VBlank)
    ld [wPalWant], a
    ret
.cp ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .cp
    ret

; the things that have not moved are seen or not as the nearest place has it stored: no looking for them.
; (Not while a door is open: the places were made with the doors shut.  Then, and for enemies awake, the rules
; look for themselves: game.asm's SeeOne.)
SeenFromPlace:
    ld a, [wDoorMask]
    or a
    ret nz
    ld hl, wPlace
    ld de, eSeenFor
    ld a, [de]
    cp [hl]
    jr nz, .new
    inc hl
    inc de
    ld a, [de]
    cp [hl]
    ret z
.new
    ld hl, wPlace
    ld de, eSeenFor
    ld a, [hl+]
    ld [de], a
    inc de
    ld a, [hl]
    ld [de], a
    ld a, [eSa]
    swap a
    add LOW(eMask0)
    ld e, a
    ld a, HIGH(eMask0)
    adc 0
    ld d, a
    ld hl, THINGS + T_STATE
    ld b, TH_N
    ld c, 1                     ; the bit
.t  ld a, [hl]
    or a
    jr z, .nx
    cp 3
    jr z, .nx
    ld a, [de]
    and c
    jr z, .z
    ld a, 1
.z  push hl
    inc hl
    inc hl
    inc hl
    cp [hl]
    jr z, .eq
    ld [hl], a
    ld a, 1
    ld [wThDirty], a
.eq pop hl
.nx ld a, l
    add 16
    ld l, a
    jr nc, .nc
    inc h
.nc rlc c
    jr nc, .nb
    inc de
.nb dec b
    jr nz, .t
    ret

GridAt:                         ; the point (eGi, eGj) of the grid -> de = the place it shows ($FFFF: none)
    ld a, [eGj]                 ; (1024 bytes a row, 16 rows a bank)
    ld b, a
    swap a
    and 15
    ld c, a
    ld a, [eGj + 1]
    rrca
    jr nc, .j
    set 4, c
.j  ld a, c
    add E_BK_GRID
    ROMBANK
    LDHL16 eGi
    add hl, hl
    ld a, b
    and 15
    add a
    add a
    add $40
    add h
    ld h, a
    ld a, [hl+]
    ld e, a
    ld d, [hl]
    ret

RecOf:                          ; de = a place -> hl = its 8-byte record (its bank set)
    ld a, d
    rrca
    rrca
    rrca
    and $1F
    add E_BK_REC
    ROMBANK
    ld a, d
    and 7
    ld h, a
    ld l, e
    add hl, hl
    add hl, hl
    add hl, hl
    set 6, h
    ret

FindSlot:                       ; de = a key place, c = its doors open -> carry clear and a = the buffer (1, 2) it is in
    ld b, 1                     ;   Keeps de, c
    call .is
    jr z, .y
    ld b, 2
    call .is
    jr z, .y
    scf
    ret
.y  ld a, b
    or a
    ret
.is ld a, b
    call SlotPtr
    ld a, [hl+]
    cp e
    ret nz
    ld a, [hl+]
    cp d
    ret nz
    ld a, [hl]
    cp c
    ret
SlotPtr:                        ; a = a buffer -> hl = its three bytes of eSlot
    ld l, a
    add a
    add l
    add LOW(eSlot)
    ld l, a
    ld a, HIGH(eSlot)
    adc 0
    ld h, a
    ret
HavePtr:                        ; a = a buffer -> hl = its byte of eHave
    add LOW(eHave)
    ld l, a
    ld a, HIGH(eHave)
    adc 0
    ld h, a
    ret
BufHigh:                        ; a = a buffer -> a = the high byte of where it is
    or a
    jr nz, .n0
    ld a, HIGH(BUF0)
    ret
.n0 dec a
    ld a, HIGH(BUF1)
    ret z
    ld a, HIGH(BUF2)
    ret

; the columns the view is made from: A's, with the rows of those B has the same surfaces in moved eMix
; sixteenths of the way to B's.  b = the first column, c = how many
BuildM:
.c  push bc
    ld l, b
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, [eSa]
    call .base
    add h
    ld d, a
    ld e, l
    push hl
    ld a, h
    add HIGH(MREC)
    ld h, a
    REPT 32
    ld a, [de]
    inc e
    ld [hl+], a
    ENDR
    pop hl
    ld a, [eMix]
    or a
    jp z, .next
    ld a, [eSb]
    call .base
    add h
    ld d, a
    ld e, l
    ld a, h
    add HIGH(MREC)
    ld h, a
    ld a, [de]
    cp [hl]
    jp nz, .next
    or a
    jp z, .next
    ldh [hT0], a
    ld b, a
    inc b
    inc e
    inc e
    inc l
    inc l
.sc ld a, [de]
    cp [hl]
    jp nz, .next
    inc e
    inc l
    dec b
    jr nz, .sc
    ld a, e
    and $E0
    or 18
    ld e, a
    ld a, l
    and $E0
    or 18
    ld l, a
.rw ld a, [de]
    sub [hl]
    jr z, .r0
    ld c, a
    rla
    sbc a
    ld b, a
    push hl
    ld h, b
    ld l, c
    ld a, [eMix]
    dec a
    jr z, .m1
.ml add hl, bc
    dec a
    jr nz, .ml
.m1 ld bc, 8
    add hl, bc
    REPT 4
    sra h
    rr l
    ENDR
    ld a, l
    pop hl
    add [hl]
    ld [hl], a
.r0 inc e
    inc l
    ldh a, [hT0]
    dec a
    ldh [hT0], a
    jr nz, .rw
.next
    pop bc
    inc b
    ld a, b
    cp 80
    jr c, .w
    ld b, 0
.w  dec c
    jp nz, .c
    ret
.base                           ; a = a buffer -> a = its high byte
    or a
    ld a, HIGH(BUF0)
    ret z
    ld a, HIGH(BUF1)
    ret

MixTab:                         ; how far off the grid's point (0..11) -> sixteenths of the way to the next:
    db 0, 0, 0, 0, 0, 0, 8, 8, 8, 8, 8, 8   ; the place's own picture, or one half way (finer steps cost more
                                            ; pictures than there is time to draw)

EdgesInit::
    ld a, $FF
    ld hl, wPlace
    ld b, 9 + 9 + 9 + 2
.i  ld [hl+], a
    dec b
    jr nz, .i
    ret

; de = a place, c = its doors that are open, a = the buffer: unpack it there (tools/edgepack.py), patches over
; a buffer is given to a place (a = the buffer, de = the place, c = its doors open): which things it sees is
; read; its columns are unpacked a block of 16 at a time when the view first needs them (NeedBlocks)
LoadSlot:
    ld [uBuf], a
    call SlotPtr
    ld a, e
    ld [hl+], a
    ld a, d
    ld [hl+], a
    ld [hl], c
    ld a, [uBuf]
    call HavePtr
    ld [hl], 0
    call RecOf
    ld a, [hl+]
    ld b, a
    ld a, [hl+]
    and 1
    ld c, a
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, b                     ; (the places' banks may be past 255: the ninth bank bit)
    ld [rROMB0], a
    ld a, c
    ld [rROMB1], a
    ld a, [uBuf]
    swap a
    add LOW(eMask0)
    ld e, a
    ld a, HIGH(eMask0)
    adc 0
    ld d, a
    ld b, TH_MASKW
.mk ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .mk
    xor a
    ld [rROMB1], a
    ret

; the blocks of columns the view needs of the places it is made from: b = the first column, c = how many.
; Keeps bc
NeedBlocks:
    push bc
    ld a, b
    add c
    dec a
    cp 80
    jr c, .e
    sub 80
.e  swap a
    and 15
    ld e, a                     ; the last block
    ld a, b
    swap a
    and 15                      ; the first
    ld d, 0
.m  ld c, a
    add LOW(BlkBit)
    ld l, a
    ld a, HIGH(BlkBit)
    adc 0
    ld h, a
    ld a, [hl]
    or d
    ld d, a
    ld a, c
    cp e
    jr z, .got
    inc a
    cp 5
    jr c, .m
    xor a
    jr .m
.got
    ld a, d
    ld [uWant], a
    ld a, [eSa]
    call .slot
    pop bc
    ret
.slot
    ld [uBuf], a
    call HavePtr
    ld a, [hl]
    cpl
    ld hl, uWant
    and [hl]
    ret z
    ld [uMiss], a
    xor a
.k  ld [uK], a
    ld hl, uMiss
    srl [hl]
    jr nc, .nk
    ld a, [eSa]                 ; (a place made from key places takes their blocks first, in their buffers)
    ld [uBuf], a
    call UnpackBlock
.nk ld a, [uK]
    inc a
    cp 5
    jr c, .k
    ret
BlkBit: db 1, 2, 4, 8, 16

UnpackBlock:                    ; block uK of the place of buffer uBuf
    ld a, [uK]
    inc a
    swap a
    cp 80
    jr c, .nx
    xor a
.nx ld [uNext], a               ; (the first column of the block after)
    ld a, [uBuf]
    or a
    jp z, ChildBlock
    call BufHigh
    ld [uBase], a
    ld a, [uBuf]
    call SlotPtr
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ld a, [hl]
    ld [uVar], a
    call RecOf
    ld a, [hl+]
    ld b, a
    ld a, [hl+]
    and 1
    ld c, a
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    push de
    ld de, tPatch               ; (where its patches are: kept while the record's bank is here)
    REPT 4
    ld a, [hl+]
    ld [de], a
    inc de
    ENDR
    pop de
    ld a, b
    ld [rROMB0], a
    ld a, c
    ld [rROMB1], a
    ld a, [uK]                  ; where the block is: after the things' bits
    add a
    add TH_MASKW
    ld l, a
    ld h, 0
    add hl, de
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    ld a, [uK]
    add a
    ld hl, uBase
    add [hl]
    ld h, a
    ld l, 0
    ld a, 16
    ldh [hT2], a
.ucol
    ld a, l
    ld [tRec], a
    ld a, h
    ld [tRec + 1], a
    ld a, [de]
    inc de
    bit 7, a
    jr z, .usame
    ld b, a                     ; surfaces of its own: rows, split; the surfaces; the rows
    and 15
    ld c, a
    ld [hl+], a
    ld a, b
    swap a
    and 7
    ld [hl+], a
    ld b, c
    inc b
.us ld a, [de]
    inc de
    ld [hl+], a
    dec b
    jr nz, .us
    ld a, l                     ; (what it shares with its left neighbour: byte 17 of its record)
    and $E0
    or 17
    ld l, a
    ld a, [de]
    inc de
    ld [hl+], a
    ld a, c
    or a
    jp z, .unext
    ld b, c
.ur ld a, [de]
    inc de
    ld [hl+], a
    dec b
    jr nz, .ur
    jr .unext
.usame                          ; its left neighbour's surfaces: that record again, then its rows moved
    ld c, a
    push de
    ld d, h
    ld a, l
    sub 32
    ld e, a
    jr nc, .u1
    dec d
.u1 ld a, c
    ld [hl+], a
    xor a
    ld [hl+], a
    inc e
    inc e
    ld b, c
    inc b
.uc ld a, [de]
    inc e
    ld [hl+], a
    dec b
    jr nz, .uc
    ld a, c
    or a
    jr z, .u3
    ld a, e
    and $E0
    or 18
    ld e, a
    ld a, l
    and $E0
    or 18
    ld l, a
    ld b, c
.ud ld a, [de]
    inc e
    ld [hl+], a
    dec b
    jr nz, .ud
.u3 pop de
    ld a, c
    or a
    jr z, .unext
    ldh [hT0], a
    LDHL16 tRec
    ld a, l
    add 18
    ld l, a
    push hl
    ld a, c                     ; the rows that could not be given as a nibble follow the nibbles
    inc a
    srl a
    ld l, a
    ld h, 0
    add hl, de
    ld b, h
    ld c, l
    pop hl
    xor a
    ldh [hT1], a
.un ldh a, [hT1]
    xor 1
    ldh [hT1], a
    jr z, .lo
    ld a, [de]
    swap a
    jr .nb
.lo ld a, [de]
    inc de
.nb and 15
    cp 8
    jr nz, .dl
    ld a, [bc]
    inc bc
    jr .st
.dl jr c, .pos
    or $F0
.pos
    add [hl]
.st ld [hl+], a
    ldh a, [hT0]
    dec a
    ldh [hT0], a
    jr nz, .un
    ld d, b
    ld e, c
.unext
    LDHL16 tRec
    ld bc, 32
    add hl, bc
    ldh a, [hT2]
    dec a
    ldh [hT2], a
    jp nz, .ucol
IF E_TILES
    ; ---- its wall-end columns' cells, ready-made: to cart RAM bank 1 (a flag a column, then 16 tiles, 16 attributes)
    ld a, 1
    ld [rRAMB], a
    ld a, [uBase]
    cp HIGH(BUF0)
    ld a, LOW(TFLAG0)
    jr z, .tf
    ld a, LOW(TFLAG1)
.tf ld [tFlagLo], a
    ld b, a
    ld a, [uK]
    swap a
    add b
    ld l, a
    ld h, HIGH(TFLAG0)
    xor a
    ld b, 16
.tz ld [hl+], a
    dec b
    jr nz, .tz
.te ld a, [de]
    inc de
    cp $FF
    jr z, .tdone
    ld c, a
    ld a, [tFlagLo]
    add c
    ld l, a
    ld h, HIGH(TFLAG0)
    ld [hl], 1
    ld l, c                     ; its 32 bytes: at 32 * column in the buffer's twin
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, [uBase]
    add h
    ld h, a
    ld a, 16
    ldh [hT1], a
.tr ld a, [de]                 ; a run: tile; palette, bank, flips and rows - 1 (3: the rows follow)
    inc de
    ld c, a
    ld a, [de]
    inc de
    ld b, a
    and $30
    add a
    ldh [hT0], a
    ld a, b
    and $0F
    push bc
    ld b, a
    ldh a, [hT0]
    or b
    pop bc
    ldh [hT0], a
    ld a, b
    rlca
    rlca
    and 3
    inc a
    cp 4
    jr nz, .tn
    ld a, [de]
    inc de
.tn ld b, a
    ldh a, [hT1]
    sub b
    ldh [hT1], a
.tw ld [hl], c
    set 4, l
    ldh a, [hT0]
    ld [hl], a
    res 4, l
    inc l
    dec b
    jr nz, .tw
    ldh a, [hT1]
    or a
    jr nz, .tr
    jr .te
.tdone
    xor a
    ld [rRAMB], a
ENDC
    ; ---- the patches of its doors that are open
    ld a, [uVar]
    or a
    jp z, .pdone
    ld hl, tPatch
    ld a, [hl+]
    ld [rROMB0], a
    ld a, [hl+]
    and 1
    ld [rROMB1], a
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    or h
    jp z, .pdone
.pl ld a, [hl+]                 ; which door; how many bytes follow
    or a
    jp z, .pdone
    ld b, a
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ld a, 1
.sh add a
    dec b
    jr nz, .sh
    ld b, a
    ld a, [uVar]
    and b
    jr nz, .apply
    add hl, de
    jr .pl
.apply
    ld a, [hl+]
    ldh [hT2], a
.pc ld a, [hl+]                 ; a column: its record over the one unpacked, if it is of this block (or the
    ld c, a                     ;   first of the next: the cell column between them is this block's)
    swap a
    and 15
    ld b, a
    ld a, [uK]
    cp b
    jr z, .pin
    ld a, [uNext]
    cp c
    jr z, .pin
    ld a, [hl+]
    and 15
    add a
    add 2
    add l
    ld l, a
    jr nc, .pn
    inc h
    jr .pn
.pin
    ld a, c
IF E_TILES
    push hl                     ; (the ready-made cells of the cell columns either side of it no longer hold)
    push af
    ld c, a
    ld a, 1
    ld [rRAMB], a
    ld a, [uBase]
    cp HIGH(BUF0)
    ld a, LOW(TFLAG0)
    jr z, .pf
    ld a, LOW(TFLAG1)
.pf ld b, a
    add c
    ld l, a
    ld h, HIGH(TFLAG0)
    ld [hl], 0
    ld a, c
    or a
    jr nz, .pg
    ld a, 80
.pg dec a
    add b
    ld l, a
    ld [hl], 0
    xor a
    ld [rRAMB], a
    pop af
    pop hl
ENDC
    push hl
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, [uBase]
    add h
    ld d, a
    ld e, l
    pop hl
    ld a, [hl+]
    ld b, a
    and 15
    ld c, a
    ld [de], a
    inc e
    ld a, b
    swap a
    and 7
    ld [de], a
    inc e
    ld b, c
    inc b
.ps ld a, [hl+]
    ld [de], a
    inc e
    dec b
    jr nz, .ps
    ld a, e
    and $E0
    or 17
    ld e, a
    ld a, [hl+]
    ld [de], a
    inc e
    ld a, c
    or a
    jr z, .pn
    ld b, c
.pr ld a, [hl+]
    ld [de], a
    inc e
    dec b
    jr nz, .pr
.pn ldh a, [hT2]
    dec a
    ldh [hT2], a
    jp nz, .pc
    jp .pl
.pdone
    xor a
    ld [rROMB1], a
    ld a, [uK]
    add LOW(BlkBit)
    ld l, a
    ld a, HIGH(BlkBit)
    adc 0
    ld h, a
    ld b, [hl]
    ld a, [uBuf]
    call HavePtr
    ld a, [hl]
    or b
    ld [hl], a
    ret

; block uK of the place in buffer 0, made from its key places' (edgepack.pack_child)
ChildBlock:
    ld a, [eBufA]
    call .parent
    ld a, [eBufB]
    cp $FF
    call nz, .parent
    xor a
    ld [uBuf], a
    LDDE16 eSlot
    call RecOf
    ld a, [hl+]
    ld b, a
    ld a, [hl+]
    and 1
    ld c, a
    ld a, [hl+]
    ld e, a
    ld d, [hl]
    ld a, b
    ld [rROMB0], a
    ld a, c
    ld [rROMB1], a
    ld a, [uK]
    add a
    add TH_MASKW
    ld l, a
    ld h, 0
    add hl, de
    ld a, [hl+]
    ld d, [hl]
    ld e, a
    ld a, [uK]
    add a
    add HIGH(BUF0)
    ld h, a
    ld l, 0
    ld a, 16
    ldh [hT2], a
.item
    ld a, [de]
    inc de
    bit 7, a
    jr nz, .own
    ld b, a
    and $60
    cp $60
    jr z, .ext
    ld a, b                     ; a run of columns as a key place has them (or the mean of the two)
    and 31
    inc a
    ld c, a
    ld a, b
    swap a
    rrca
    and 3
    ld b, a
.run
    push bc
    ld a, b
    call .make
    pop bc
    call .adv
    dec c
    jr nz, .run
    jr .more
.ext                            ; one column: from where, its split, its rows moved
    push bc
    ld a, b
    and 7
    call .make
    pop bc
    bit 3, b
    jr z, .nosp
    ld a, [de]                  ; its split, and what it shares with its left neighbour
    inc de
    inc l
    ld [hl], a
    ld a, l
    add 16
    ld l, a
    ld a, [de]
    inc de
    ld [hl], a
    ld a, l
    sub 17
    ld l, a
.nosp
    bit 4, b
    call nz, .moved
    call .adv
    jr .more
.own                            ; a column of its own: rows, split; the surfaces; the rows
    ld b, a
    push hl
    and 15
    ld c, a
    ld [hl+], a
    ld a, b
    swap a
    and 7
    ld [hl+], a
    ld b, c
    inc b
.os ld a, [de]
    inc de
    ld [hl+], a
    dec b
    jr nz, .os
    pop hl
    push hl
    ld a, l
    or 17
    ld l, a
    ld a, [de]
    inc de
    ld [hl+], a
    ld a, c
    or a
    jr z, .oe
    ld b, c
.ow ld a, [de]
    inc de
    ld [hl+], a
    dec b
    jr nz, .ow
.oe pop hl
    call .adv
.more
    ldh a, [hT2]
    or a
    jr nz, .item
    xor a
    ld [rROMB1], a
    ld a, [uK]
    add LOW(BlkBit)
    ld l, a
    ld a, HIGH(BlkBit)
    adc 0
    ld h, a
    ld a, [eHave]
    or [hl]
    ld [eHave], a
    ret
.adv
    ld a, l
    add 32
    ld l, a
    jr nc, .a1
    inc h
.a1 ldh a, [hT2]
    dec a
    ldh [hT2], a
    ret
.parent                         ; a = a key place's buffer: its block uK there
    ld [uBuf], a
    call HavePtr
    ld b, [hl]
    ld a, [uK]
    add LOW(BlkBit)
    ld l, a
    ld a, HIGH(BlkBit)
    adc 0
    ld h, a
    ld a, [hl]
    and b
    ret nz
    jp UnpackBlock
.make                           ; a = from where (0..7): that column's record to hl.  Keeps hl, de
    push de
    push hl
    ld c, a
    add a
    add LOW(.tab)
    ld e, a
    ld a, HIGH(.tab)
    adc 0
    ld d, a
    ld a, [de]
    ld b, a                     ; whose: 0 A, 1 B, 2 its own
    inc de
    ld a, [de]                  ; which: this column, the one before, the one after
    ld d, h
    bit 7, a
    jr z, .po
    add l
    jr c, .ok
    dec d
    jr .ok
.po add l
    jr nc, .ok
    inc d
.ok ld e, a
    ld a, b
    cp 2
    jr z, .cp
    or a
    ld a, [eBufA]
    jr z, .bb
    ld a, [eBufB]
.bb cp 1
    ld a, HIGH(BUF1) - HIGH(BUF0)
    jr z, .dd
    ld a, HIGH(BUF2) - HIGH(BUF0)
.dd add d
    ld d, a
.cp ld b, 32
.c1 ld a, [de]
    inc e
    ld [hl+], a
    dec b
    jr nz, .c1
    ld a, c
    cp 2
    jr nz, .md
    pop hl                      ; the mean of the two key places' rows
    push hl
    ld a, [eBufB]
    cp 1
    ld a, HIGH(BUF1) - HIGH(BUF0)
    jr z, .d2
    ld a, HIGH(BUF2) - HIGH(BUF0)
.d2 add h
    ld d, a
    ld a, l
    or 18
    ld l, a
    ld e, a
    ld b, 14
.m1 ld a, [de]
    add [hl]
    rra
    ld [hl+], a
    inc e
    dec b
    jr nz, .m1
.md pop hl
    pop de
    ret
.tab
    db 0, 0, 1, 0, 0, 0, 0, $E0, 0, $20, 1, $E0, 1, $20, 2, $E0
.moved                          ; the record at hl: its rows moved by the nibbles at de (8: the row itself, after them)
    ld a, [hl]
    or a
    ret z
    push hl
    ldh [hT0], a
    inc a
    srl a
    ld c, a
    ld b, 0
    ld a, l
    or 18
    ld l, a
    push hl
    ld h, d
    ld l, e
    add hl, bc
    ld b, h
    ld c, l
    pop hl
    xor a
    ldh [hT1], a
.un ldh a, [hT1]
    xor 1
    ldh [hT1], a
    jr z, .lo
    ld a, [de]
    swap a
    jr .nb
.lo ld a, [de]
    inc de
.nb and 15
    cp 8
    jr nz, .dl
    ld a, [bc]
    inc bc
    jr .st
.dl jr c, .ps
    or $F0
.ps add [hl]
.st ld [hl+], a
    ldh a, [hT0]
    dec a
    ldh [hT0], a
    jr nz, .un
    ld d, b
    ld e, c
    pop hl
    ret

CellColumnSame:                 ; (from ColumnAny: the surfaces are the same down both)
    ld a, 1
    jp CellColumn.ent

; ---------------------------------------------------------------- a cell column from its two boundaries
; Most cell columns have the same surfaces down both boundaries, and no two of their edges in one cell: those
; are done here, straight from the two records.  The rest: CellColumn, which does every case
ColumnAny:
    LDHL16H eL
    LDDE16H eR
    ld a, [de]
    cp [hl]
    jp nz, CellColumn
    ld [eNL], a
    ld b, a                     ; the same surfaces?
    inc b
    inc l
    inc l
    inc e
    inc e
.sc ld a, [de]
    cp [hl]
    jp nz, CellColumn
    inc l
    inc e
    dec b
    jr nz, .sc
    ld a, [eNL]
    or a
    jr z, .walk
    ldh [hT1], a                ; the cell rows each edge crosses: from, to before; each from where the last ended
    xor a
    ldh [hT0], a
    ld a, l
    and $E0
    or 18
    ld l, a
    ld a, e
    and $E0
    or 18
    ld e, a
    ld c, LOW(eFirst)
.pr ld a, [de]
    ld b, [hl]
    cp b
    jr nc, .o1
    ld b, a
    ld a, [hl]
.o1 add 7                       ; a = the lower end, b = the upper
    rrca
    rrca
    rrca
    and $1F
    push hl
    ld h, HIGH(eFirst)
    ld l, c
    set 4, l
    ld [hl], a
    res 4, l
    ld a, b
    rrca
    rrca
    rrca
    and $1F
    ld [hl], a
    ld b, a
    ldh a, [hT0]
    ld l, a
    ld a, b
    cp l
    set 4, l
    pop hl
    jp c, CellColumnSame        ; it begins in a cell the one above is still in: the long way
    push hl
    ld h, HIGH(eFirst)
    ld l, c
    set 4, l
    ld a, [hl]
    pop hl
    ldh [hT0], a
    inc l
    inc e
    inc c
    ldh a, [hT1]
    dec a
    ldh [hT1], a
    jr nz, .pr
.walk
    xor a
    ldh [eY0], a
    ldh [eCy], a
    ld [eJT], a
    ld a, [eM]
    ldh [eMap], a
    ld a, HIGH(wMapT)
    ldh [eMap + 1], a
.edge
    ld a, [eJT]
    ld c, a
    ld a, [eNL]
    cp c
    jp z, .under
    ld h, HIGH(eFirst)          ; the rows above it: the surface over it
    ld a, LOW(eFirst)
    or c
    ld l, a
    ld a, [hl]
    cp 16
    jr c, .f1
    ld a, 16
.f1 ld b, a
    ldh a, [eCy]
    ld d, a
    ld a, b
    sub d
    jr c, .cr
    jr z, .cr
    ld b, a
    call .surf
    call FillRows
    ldh a, [eCy]
    cp 16
    ret z
.cr ld a, [eJT]                 ; the rows it crosses: its tile in each
    ld c, a
    LDHL16H eL
    ld a, l
    add 18
    add c
    ld l, a
    ld a, [hl]
    ld [tYl], a
    LDHL16H eR
    ld a, l
    add 18
    add c
    ld l, a
    ld a, [hl]
    ld [tYr], a
.rw ld a, [eJT]
    ld c, a
    ld h, HIGH(eLast)
    ld a, LOW(eLast)
    or c
    ld l, a
    ldh a, [eCy]
    cp [hl]
    jr nc, .nx
    cp 16
    ret z
    call .look
    cp $FE
    jr c, .tile
    push af
    call .surf                  ; all above it: the surface over it; all below: the one under
    pop bc
    inc b
    jr z, .fl
    inc l
    ld a, [hl]
.fl call EmitFill
    jr .adv
.tile
    push de
    call .surf
    ld b, a
    inc l
    ld c, [hl]
    pop de
    call EmitEdge
.adv
    ld hl, eMap
    ld a, [hl]
    add 32
    ld [hl+], a
    jr nc, .a1
    inc [hl]
.a1 ld hl, eCy
    inc [hl]
    ldh a, [eY0]
    add 8
    ldh [eY0], a
    jr .rw
.nx ld hl, eJT
    inc [hl]
    jp .edge
.under                          ; under the last edge: the last surface
    ldh a, [eCy]
    ld b, a
    ld a, 16
    sub b
    ret z
    ld b, a
    call .surf
    jp FillRows
.surf                           ; -> a = L's surface eJT (hl at it)
    LDHL16H eL
    ld a, [eJT]
    add 2
    add l
    ld l, a
    ld a, [hl]
    ret
.look                           ; the edge (tYl, tYr) against the cell row at eY0: as ELook
    ld a, [tYl]
    call ELook.ix
    ld d, a
    ld a, [tYr]
    call ELook.ix
    add a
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

CellColumn:
    xor a
.ent
    ld b, a
    LDHL16H eL
    ld a, [hl]
    ld [eNL], a
    LDHL16H eR
    ld a, [hl+]
    ld [eNR], a
    ld a, [hl]
    ld [eSplit], a
    ld a, l                     ; the surfaces they share from the top and from the bottom: stored with R (byte
    add 16                      ;   17 of its record: edgepack.pq) when its surfaces are not L's
    ld l, a
    ld a, [hl]
    ld [tPQ], a
    swap a
    and 15
    ld c, a
    ld a, b
    or a
    jr z, .pe
    ld a, [eNL]                 ; (the same surfaces down both)
    inc a
    ld c, a
.pe ld a, c
    ld [eP], a
    ld a, [eNL]
    ld b, a
    ld a, [eNR]
    cp b
    jr nz, .diff
    inc a
    cp c
    jr nz, .diff
    xor a                       ; the same down both: every edge joined
    ldh [eBand], a
    ld [eQ], a
    ld a, b
    ld [eTopN], a
    ld [eEnd], a
    jr .lists
.diff
    ld a, 1
    ldh [eBand], a
    ld a, [tPQ]
    and 15
    ld c, a
.se ld a, c
    ld [eQ], a
    ld a, [eP]
    or a
    jr z, .t0
    dec a
.t0 ld [eTopN], a
    ld b, a
    ld a, c
    or a
    jr z, .b0
    dec a
.b0 add b
    ld [eEnd], a
.lists
    ld a, [eTopN]               ; the joined edges above
    or a
    jr z, .bots
    ld b, a
    ld c, 0
.tl ld d, c
    ld e, c
    push bc
    call .edge
    pop bc
    inc c
    dec b
    jr nz, .tl
.bots                           ; ... and below: counted from the columns' ends
    ld a, [eEnd]
    ld hl, eTopN
    sub [hl]
    jr z, .band
    ld b, a
    ld c, [hl]
.bl ld a, [eNL]
    sub b
    ld d, a
    ld a, [eNR]
    sub b
    ld e, a
    push bc
    call .edge
    pop bc
    inc c
    dec b
    jr nz, .bl
.band
    ldh a, [eBand]
    or a
    jp z, .rows
    ld a, [eEnd]                ; the rows of the edges that are not joined: the band runs from the first to the last
    ld hl, eTopN
    sub [hl]
    ld c, a
    ld b, [hl]
    xor a
    ldh [eB0], a
    ld [tMax], a
    ld a, 128
    ldh [eB1], a
    ld a, 255
    ld [tMin], a
    ld a, [eNL]
    sub c
    ld d, a
    ld a, [eNR]
    sub c
    ld e, a
    ld a, b
    cp d
    jr nc, .nl
    LDHL16H eL
    ld a, l
    add 18
    add b
    ld l, a
    ld a, [hl]
    ld [tMin], a
    LDHL16H eL
    ld a, l
    add 17
    add d
    ld l, a
    ld a, [hl]
    ld [tMax], a
.nl ld a, b
    cp e
    jr nc, .nr
    LDHL16H eR
    ld a, l
    add 18
    add b
    ld l, a
    ld a, [hl]
    ld hl, tMin
    cp [hl]
    jr nc, .x1
    ld [hl], a
.x1 LDHL16H eR
    ld a, l
    add 17
    add e
    ld l, a
    ld a, [hl]
    ld hl, tMax
    cp [hl]
    jr c, .nr
    ld [hl], a
.nr ld a, [tMin]
    inc a
    jr z, .rows
    ld a, [eP]
    or a
    jr z, .q1
    ld a, [tMin]
    ldh [eB0], a
.q1 ld a, [eQ]
    or a
    jr z, .rows
    ld a, [tMax]
    ldh [eB1], a
.rows
    xor a
    ldh [eY0], a
    ldh [eCy], a
    ld [eJT], a
    ld [tReg], a
    ld a, [eTopN]
    ld [eJB], a
    ld a, [eM]
    ldh [eMap], a
    ld a, HIGH(wMapT)
    ldh [eMap + 1], a
.row
    ldh a, [eBand]
    or a
    jr z, .top
    ldh a, [eY0]
    add 8
    ld b, a
    ldh a, [eB0]
    cp b
    jr nc, .top
    ldh a, [eY0]
    ld b, a
    ldh a, [eB1]
    cp b
    jr z, .bot
    jr c, .bot
    call BandCell
    jp .nextrow
.top
    xor a
    ldh [tStart], a
    ld a, 16                    ; the rows this list has to itself: down to the band, if there is one
    ldh [tLim], a
    ldh a, [eBand]
    or a
    jr z, .t1
    ldh a, [eB0]
    rrca
    rrca
    rrca
    and $1F
    ldh [tLim], a
.t1 ldh a, [eL]                 ; (the list's rows and surfaces are the records' own: where its entry 0 is)
    add 18
    ldh [hLrows], a
    ldh a, [eR]
    add 18
    ldh [hRrows], a
    ld hl, eJT
    ld a, [eTopN]
    jr .slope
.bot
    ld a, [eTopN]
    ldh [tStart], a
    ld a, 16
    ldh [tLim], a
    ld a, [eEnd]
    ld b, a
    ld a, [eNL]
    sub b
    add 18
    ld c, a
    ldh a, [eL]
    add c
    ldh [hLrows], a
    ld a, [eNR]
    sub b
    add 18
    ld c, a
    ldh a, [eR]
    add c
    ldh [hRrows], a
    ld hl, eJB
    ld a, [eEnd]
.slope
    ldh [tEnd], a
    ld a, l
    ldh [tJs], a
    ld a, h
    ldh [tJs + 1], a
    ld a, 1
    ld [tReg], a
.sl ld c, [hl]                  ; rows wholly between edges are filled in a run; a row an edge crosses, alone
    ldh a, [tEnd]
    cp c
    jr z, .under
    ld h, HIGH(eFirst)
    ld a, LOW(eFirst)
    or c
    ld l, a
    ldh a, [eCy]
    cp [hl]
    jr c, .over
    set 4, l
    cp [hl]
    jr c, .one
    LDHL16H tJs                  ; the edge is wholly above: the next
    inc [hl]
    jr .sl
.one
    call SlopeCell.cross
    jr .nextrow
.over                           ; above edge c: its upper surface, down to where it first crosses (or the list's end)
    ld b, [hl]
    ldh a, [tLim]
    cp b
    jr nc, .o2
    ld b, a
.o2 ldh a, [eCy]
    ld d, a
    ld a, b
    sub d
    ld b, a
    ldh a, [hLrows]
    add c
    sub 16
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ld a, [hl]
    jr .run
.under                          ; under every edge of the list: the last one's lower surface, or what L has
    ldh a, [eCy]
    ld d, a
    ldh a, [tLim]
    sub d
    ld b, a
    ldh a, [tStart]
    cp c
    jr z, .un
    dec c
    ldh a, [hLrows]
    add c
    sub 15
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ld a, [hl]
    jr .run
.un push bc
    ldh a, [eY0]
    add 4
    ld c, a
    LDHL16H eL
    call At
    pop bc
.run
    call FillRows
    ldh a, [eCy]
    cp 16
    jp nz, .again
    ret
.again                          ; the next row is the same list's, short of its end: straight on
    ld a, [tReg]
    or a
    jp z, .row
    ldh a, [tLim]
    ld b, a
    ldh a, [eCy]
    cp b
    jp nc, .row
    LDHL16H tJs
    jp .sl
.nextrow
    ld hl, eMap
    ld a, [hl]
    add 32
    ld [hl+], a
    jr nc, .nc
    inc [hl]
.nc ld hl, eCy
    inc [hl]
    ldh a, [eY0]
    add 8
    ldh [eY0], a
    cp 128
    jp nz, .again
    ret
.edge                           ; joined edge c of the list (L's row d, R's row e): the cell rows it crosses, from,
    ldh a, [eL]                 ;   to before (so most rows need no table)
    add 18
    add d
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ld b, [hl]
    ldh a, [eR]
    add 18
    add e
    ld l, a
    ldh a, [eR + 1]
    ld h, a
    ld e, [hl]
    ld a, b
    cp e
    jr c, .o1
    ld b, e
    ld e, a
.o1 ld a, e
    add 7
    rrca
    rrca
    rrca
    and $1F
    ld e, a
    ld a, b
    rrca
    rrca
    rrca
    and $1F
    ld b, a
    ld h, HIGH(eFirst)
    ld a, LOW(eFirst)
    or c
    ld l, a
    ld [hl], b
    set 4, l
    ld [hl], e
    ret

; joined edge c against the cell row at eY0: d = its tile, a = e = its bank and flips, bit 0: what is above it
; is colour 1; $FF: the cell is all above it, $FE: all below.  Keeps c
ELook:
    ldh a, [hLrows]
    add c
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ldh a, [eY0]
    ld e, a
    ld a, [hl]                  ; a row -> where in the table: row - eY0 + 8, 0..24
    add 8
    sub e
    jr nc, .p1
    xor a
.p1 cp 25
    jr c, .q1
    ld a, 24
.q1 ld d, a
    ldh a, [hRrows]
    add c
    ld l, a
    ldh a, [eR + 1]
    ld h, a
    ld a, [hl]
    add 8
    sub e
    jr nc, .p2
    xor a
.p2 cp 25
    jr c, .q2
    ld a, 24
.q2
    add a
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
.ix add 8                       ; a row -> where in the table: row - eY0 + 8, 0..24
    ld b, a
    ldh a, [eY0]
    cp b
    jr nc, .z0
    cpl
    inc a
    add b
    cp 25
    ret c
    ld a, 24
    ret
.z0 xor a
    ret

; a = a surface, b = how many cell rows from the one at eMap are all it
FillRows:
    push bc
    call FillOf
    pop bc
    ld c, d
    LDHL16H eMap
    ld d, b
.f  ld [hl], c
    inc h
    inc h
    ld [hl], e
    dec h
    dec h
    ld a, l
    add 32
    ld l, a
    jr nc, .n
    inc h
.n  dec b
    jr nz, .f
    ld a, l
    ldh [eMap], a
    ld a, h
    ldh [eMap + 1], a
    ldh a, [eCy]
    add d
    ldh [eCy], a
    ld a, d
    add a
    add a
    add a
    ld b, a
    ldh a, [eY0]
    add b
    ldh [eY0], a
    ret

; hl = a boundary's record, c = a row -> a = the surface it has there
At:
    ld b, [hl]
    inc l
    inc l
    ld d, h
    ld e, l
    ld a, l
    add 16
    ld l, a
    inc b
.l  dec b
    jr z, .done
    ld a, c
    cp [hl]
    jr c, .done
    inc l
    inc e
    jr .l
.done
    ld a, [de]
    ret

; ... and e = the row that surface ends at (128: the column's end)
AtN:
    ld b, [hl]
    inc l
    inc l
    ld d, h
    ld e, l
    ld a, l
    add 16
    ld l, a
    inc b
.l  dec b
    jr z, .last
    ld a, c
    cp [hl]
    jr c, .done
    inc l
    inc e
    jr .l
.done
    ld a, [de]
    ld e, [hl]
    ret
.last
    ld a, [de]
    ld e, 128
    ret

; a = a surface -> a = its colour among the block's 16; h = the tables' page.  Uses l
Local:
    rrca
    rrca
    and $1F
    or LOW(cLocal)
    ld l, a
    ld h, HIGH(cLocal)
    ld a, [hl]
    ret

EmitEdge:                       ; d = tile, e = flags, b = the surface above, c = below
    ld h, HIGH(cLocal)
    ld a, b
    rrca
    rrca
    and $1F
    or LOW(cLocal)
    ld l, a
    ld b, [hl]
    ld a, c
    rrca
    rrca
    and $1F
    or LOW(cLocal)
    ld l, a
    ld c, [hl]
    bit 0, e
    jr z, .ab
    ld a, b
    ld b, c
    ld c, a
.ab ld a, b
    swap a
    or c
    ld l, a
    ld h, HIGH(CEDGE)
    ld a, e
    and $F8
    or [hl]
    ld e, a
    LDHL16H eMap
    ld [hl], d
    inc h
    inc h
    ld [hl], e
    ret

; a = a surface -> d = the tile that is all its colour, e = its attributes
FillOf:
    call Local
    or LOW(cFill)
    ld l, a
    ld a, [hl]
    ld d, a
    and 7
    or 8
    ld e, a
    ld a, d
    rrca
    rrca
    rrca
    and 3
    cp 2
    jr nz, .s
    inc a
.s  add SOLID_TILE
    ld d, a
    ret

EmitFill:                       ; a = the surface
    call FillOf
    LDHL16H eMap
    ld [hl], d
    inc h
    inc h
    ld [hl], e
    ret

; a cell where the two boundaries agree: the joined edges of the list from [hl] to before a
SlopeCell:
    ldh [tEnd], a
    ld a, l
    ldh [tJs], a
    ld a, h
    ldh [tJs + 1], a
.adv
    LDHL16H tJs
    ld c, [hl]
    ldh a, [tEnd]
    cp c
    jp z, .past
    ld h, HIGH(eFirst)
    ld a, LOW(eFirst)
    or c
    ld l, a
    ldh a, [eCy]
    cp [hl]
    jr c, .above
    set 4, l
    cp [hl]
    jr nc, .below
.cross                          ; (edge c is known to cross the row; tJs, tEnd set)
    call ELook
    cp $FE
    jr z, .below
    cp $FF
    jr z, .above
    ld a, d
    ld [tTile], a
    ld a, e
    ld [tFlags], a
    ldh a, [hLrows]
    add c
    sub 16
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ld a, [hl+]
    ld [tZa], a
    ld a, [hl]
    ld [tZb], a
.more                           ; and the edges under it that cross the cell too: the last one's lower surface
    inc c
    ldh a, [tEnd]
    cp c
    jr z, .emit
    ld h, HIGH(eFirst)
    ld a, LOW(eFirst)
    or c
    ld l, a
    ldh a, [eCy]
    cp [hl]
    jr c, .emit
    set 4, l
    cp [hl]
    jr nc, .more
    call ELook
    cp $FF
    jr z, .emit
    cp $FE
    jr z, .more
    ldh a, [hLrows]
    add c
    sub 15
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ld a, [hl]
    ld [tZb], a
    jr .more
.emit
    ld a, [tTile]
    ld d, a
    ld a, [tFlags]
    ld e, a
    ld a, [tZa]
    ld b, a
    ld a, [tZb]
    ld c, a
    jp EmitEdge
.below
    LDHL16H tJs
    inc [hl]
    jp .adv
.above                          ; all above edge c: the surface over it
    ldh a, [hLrows]
    add c
    sub 16
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ld a, [hl]
    jp EmitFill
.past                           ; under every edge of the list: the surface under the last; no list: what L has
    ldh a, [tStart]
    cp c
    jr z, .none
    dec c
    ldh a, [hLrows]
    add c
    sub 15
    ld l, a
    ldh a, [eL + 1]
    ld h, a
    ld a, [hl]
    jp EmitFill
.none
    ldh a, [eY0]
    add 4
    ld c, a
    LDHL16H eL
    call At
    jp EmitFill

; a cell in the band where the boundaries differ
BandCell:
    ld a, [eSplit]              ; the greater part: L's if the wall's end is in the right half
    cp 2
    jr nc, .dl
    LDHL16H eR
    jr .dd
.dl LDHL16H eL
.dd ld a, l
    ld [eDom], a
    ld a, h
    ld [eDom + 1], a
    ld b, [hl]
    ld a, l
    add 18
    ld l, a
    ld c, 0
    ldh a, [eY0]
    ld d, a
.f  ld a, b                     ; its first row under the cell's top
    cp c
    jr z, .nocut
    ld a, d
    cp [hl]
    jr c, .found
    inc l
    inc c
    jr .f
.found
    ld a, d
    add 8
    ld e, a
    ld a, [hl]
    cp e
    jr nc, .nocut
    sub d                       ; in the cell: an edge, level
    add 8
    ld [tT], a
    push hl
    LDHL16 eDom
    ld a, l
    add 2
    add c
    ld l, a
    ld a, [hl]
    ld [tZa], a
    pop hl
.lc inc c                       ; under the last of its rows in the cell
    ld a, b
    cp c
    jr z, .le
    inc l
    ld a, [hl]
    cp e
    jr c, .lc
.le LDHL16 eDom
    ld a, l
    add 2
    add c
    ld l, a
    ld c, [hl]
    ld a, [tT]
    ld d, a
    add a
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
    ld e, [hl]
    ld a, [tZa]
    ld b, a
    jp EmitEdge
.nocut                          ; no edge: what each boundary has at the cell's middle, an upright line between
    ldh a, [eY0]
    add 4
    ld c, a
    LDHL16H eL
    call AtN
    ld [tZa], a
    ld a, e
    ld [tRep], a
    ldh a, [eY0]
    add 4
    ld c, a
    LDHL16H eR
    call AtN
    ld c, a
    ld hl, tRep                 ; the cells under it are the same while neither boundary's surface ends, in the band:
    ld a, [hl]                  ;   how many (written after this one, below)
    cp e
    jr c, .r1
    ld a, e
.r1 ld b, a
    ldh a, [eB1]
    cp b
    jr c, .r2
    ld a, b
.r2 ld b, a
    ldh a, [eY0]
    add 8
    ld e, a
    ld a, b
    sub e
    jr nc, .r3
    xor a
.r3 rrca
    rrca
    rrca
    and $1F
    ld [hl], a
    ld a, [tZa]
    ld b, a
    call .cell
    ld a, [tRep]
    or a
    ret z
    ld b, a
    LDHL16H eMap
    ld d, [hl]
    inc h
    inc h
    ld e, [hl]
    dec h
    dec h
.rl ld a, l
    add 32
    ld l, a
    jr nc, .r4
    inc h
.r4 ld [hl], d
    inc h
    inc h
    ld [hl], e
    dec h
    dec h
    dec b
    jr nz, .rl
    ld a, l
    ldh [eMap], a
    ld a, h
    ldh [eMap + 1], a
    ld a, [tRep]
    ld b, a
    ldh a, [eCy]
    add b
    ldh [eCy], a
    ld a, b
    add a
    add a
    add a
    ld b, a
    ldh a, [eY0]
    add b
    ldh [eY0], a
    ret
.cell
    ld a, [eSplit]
    or a
    jr nz, .s1
    ld a, c
    jp EmitFill
.s1 cp 4
    jr z, .fa
    ld a, b
    cp c
    jr z, .fa
    ld a, b                     ; an upright line: the palette with both colours, and where in it each is
    call Local
    ld b, a
    ld a, c
    call Local
    ld c, a
    ld a, b
    swap a
    or c
    ld l, a
    ld h, HIGH(CUP)
    ld e, [hl]
    ld a, e
    and 7
    or 8
    ld d, a
    ld a, e
    rrca
    rrca
    rrca
    and 3
    ld b, a
    add a
    add b
    ld b, a
    ld a, e
    swap a
    rrca
    and 3
    add b
    ld b, a
    add a
    add b
    ld b, a
    ld a, [eSplit]
    add b
    add VLINE_TILE - 1
    ld e, a
    LDHL16H eMap
    ld [hl], e
    inc h
    inc h
    ld [hl], d
    ret
.fa ld a, b
    jp EmitFill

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


SECTION "pairtab", ROM0, ALIGN[4]
PairTab:                        ; colour 0's fill * 4 + colour 1's -> the palette with that pair
    INCBIN "build/hy_pair.bin"
