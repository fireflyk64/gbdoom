; Things as hardware sprites (tools/things.py made their pictures: seven sizes, three colours).
; The nearest few that the player's subsector can see are shown; sprite n's picture is tile 48 + 2n of bank 0.
DEF TH_MAX      EQU 6           ; things shown at once
DEF OBJ_TILE0   EQU 48
DEF OBJ_UP      EQU 24          ; sprites' pictures one VBlank loads
DEF THINGS      EQU $D900       ; WRAM bank 1: the things, 16 bytes each: x, y, kind, floor, state, health, timer
DEF T_KIND      EQU 4
DEF T_STATE     EQU 7           ; 0 gone, 1 there, 2 an enemy asleep, 3 awake
DEF T_HEALTH    EQU 8
DEF T_SEEN      EQU 10
DEF N_MISSILES  EQU 4           ; fireballs in flight: the records after the level's things; +8, +9: their step a VBlank

SECTION "tvars", WRAM0
wOamCur:: db                    ; which of the two sprite tables is shown
wOamReady:: db                  ; the other is made and waits for a VBlank (with wSprLen blocks of pictures)
wSprLen:: db
wSprDst:: dw
tLast: ds 5                     ; where the player was and looked when the table was made
tIdx: db
tWhen: db
tVis: dw
tKind: db
tPick: db
wShownN:: db
wShownHead:: db
wShown:: ds TH_MAX * 3
tFloor: dw
tLogD: dw
tSx: db
tFy: db
tClass: db
tN: db
tCand: ds TH_MAX * 6            ; log distance (2; high $FF: used), kind, x + 32, feet's row, size
tObjN: db
tD0: db                         ; sprites whose pictures are to load: first, last
tD1: db
tFr: ds 8                       ; the frame: sprites wide, tall, x offset, y offset, tiles (address, bank), palette
tRow: db
tCol: db
tY: db
tX: db
tSrc: ds 3
tOam: dw
wObjHave: ds 40 * 3             ; what picture each sprite's tiles hold: bank, address

SECTION "oamA", WRAM0, ALIGN[8]
wOamA:: ds 164                  ; 40 sprites as OAM has them, then the heading they are for (2), how many (1)
SECTION "oamB", WRAM0, ALIGN[8]
wOamB:: ds 164
SECTION "sprbuf", WRAM0, ALIGN[8]
wSprBuf:: ds OBJ_UP * 32

SECTION "things", ROM0
; in VBlank: a new table (and its pictures) if one waits and the map is not being copied this time;
; then the sprites to OAM, moved by as much as the player has turned since the table was made
SpritesVBlank::
    ld a, [wCool]               ; the sight: a burst for a moment after a shot
    cp FIRE_T - 3
    ld a, OBJ_TILE0 + 78
    jr c, .x1
    ld a, OBJ_TILE0 + 76
.x1 ld hl, $FE00 + 39 * 4       ; (the last sprite, in the middle of the view)
    ld [hl], 64 + 16 - 8
    inc l
    ld [hl], 64 + 8 - 4
    inc l
    ld [hl+], a
    ld [hl], TH_XATTR
    ld a, [wCool]               ; the pistol: sprites 30..37, 4 by 2 at the bottom of the view; its second
    cp FIRE_T - 4               ;   picture while it fires
    ld b, 0
    jr c, .w0
    ld b, 16
.w0 ld hl, $FE00 + 30 * 4
    ld c, 112
.wr ld d, 56
.wc ld a, c
    ld [hl+], a
    ld a, d
    ld [hl+], a
    ld a, b
    ld [hl+], a
    ld a, $0F
    ld [hl+], a
    inc b
    inc b
    ld a, d
    add 8
    ld d, a
    cp 56 + 32
    jr nz, .wc
    ld a, c
    add 16
    ld c, a
    cp 112 + 32
    jr nz, .wr
    ld a, [wOamReady]
    or a
    jr z, .adj
    ld a, [wPresent]
    cp 2
    jr z, .adj
    ld a, [wSprLen]
    or a
    jr z, .nt
    ld b, a
    xor a
    ldh [rVBK], a
    ld [wSprLen], a
    ld a, HIGH(wSprBuf)
    ldh [rHDMA1], a
    xor a
    ldh [rHDMA2], a
    ld a, [wSprDst + 1]
    ldh [rHDMA3], a
    ld a, [wSprDst]
    ldh [rHDMA4], a
    ld a, b
    dec a
    ldh [rHDMA5], a
.nt ld a, [wOamCur]
    xor 1
    ld [wOamCur], a
    xor a
    ld [wOamReady], a
    call .buf
    ld de, $FE00
    ld c, 30
.fc ld a, [hl+]
    ld [de], a
    inc e
    ld a, [hl+]
    sub b
    cp 129                      ; under the panel, or off the left: not shown
    jr c, .f1
    xor a
.f1 ld [de], a
    inc e
    ld a, [hl+]
    ld [de], a
    inc e
    ld a, [hl+]
    ld [de], a
    inc e
    dec c
    jr nz, .fc
    ret
.adj
    call .buf
    ld a, c
    or a
    ret z
    ld de, $FE01
.ax inc l
    ld a, [hl]
    sub b
    cp 129
    jr c, .a1
    xor a
.a1 ld [de], a
    ld a, l
    add 3
    ld l, a
    ld a, e
    add 4
    ld e, a
    dec c
    jr nz, .ax
    ret
.buf                            ; -> hl = the table shown, b = how far the player has turned since, c = its sprites
    ld h, HIGH(wOamA)
    ld a, [wOamCur]
    or a
    jr z, .b0
    ld h, HIGH(wOamB)
.b0 ld l, 160
    ld a, [wHead]
    sub [hl]
    ld b, a
    inc l
    inc l
    ld c, [hl]
    ld l, 0
    ret

; the main loop's: if the player moved or turned a cell's worth, the sprite table again
Things::
    ld a, [wOamReady]
    or a
    ret nz
    ld a, [wThDirty]            ; a thing moved or went: the table again whatever
    or a
    jr z, .same
    xor a
    ld [wThDirty], a
    dec a
    ld [tLast + 4], a
.same
    ld a, [wHead]               ; turning brings things in at once; walking, the table is made again every third
    and $F8                     ;   VBlank at the most
    ld hl, tLast + 4
    cp [hl]
    jr nz, .now
    ld a, [wVbl]
    ld hl, tWhen
    sub [hl]
    cp 3
    ret c
.now
    ld a, [wVbl]
    ld [tWhen], a
    ld hl, tLast
    ld d, 0
    ldh a, [hPX]
    cp [hl]
    jr z, @ + 3
    inc d
    ld [hl+], a
    ldh a, [hPX + 1]
    cp [hl]
    jr z, @ + 3
    inc d
    ld [hl+], a
    ldh a, [hPY]
    cp [hl]
    jr z, @ + 3
    inc d
    ld [hl+], a
    ldh a, [hPY + 1]
    cp [hl]
    jr z, @ + 3
    inc d
    ld [hl+], a
    ld a, [wHead]
    and $F8
    cp [hl]
    jr z, @ + 3
    inc d
    ld [hl], a
    ld a, d
    or a
    ret z
    ; which things this subsector can see: TH_VIS + subsector * TH_VISW
    ld a, [wSsec]
    ld e, a
    ld a, [wSsec + 1]
    ld d, a
    ld hl, TH_VIS
    ld b, TH_VISW
.vw add hl, de
    dec b
    jr nz, .vw
    ld a, l
    ld [tVis], a
    ld a, h
    ld [tVis + 1], a
    xor a
    ld [tN], a
    ld [tIdx], a
.thing
    ld a, [tIdx]
    ld c, a
    ld l, c                     ; its record: 16 bytes in RAM
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld de, THINGS
    add hl, de
    ldh a, [hPX]                ; from the player
    ld e, a
    ldh a, [hPX + 1]
    ld d, a
    ld a, [hl+]
    sub e
    ld c, a
    ld a, [hl+]
    sbc d
    ld b, a
    push bc
    ldh a, [hPY]
    ld e, a
    ldh a, [hPY + 1]
    ld d, a
    ld a, [hl+]
    sub e
    ld e, a
    ld a, [hl+]
    sbc d
    ld d, a
    ld a, [hl+]
    ld [tKind], a
    ld a, [hl+]
    ld [tFloor], a
    ld a, [hl+]
    ld [tFloor + 1], a
    ld a, [hl+]                 ; gone?  Else: has a clear line to it been found (the rules look, a thing a turn)?
    or a
    jr z, .gone
    inc hl
    inc hl
    ld a, [hl]
.gone
    pop bc
    or a
    jp z, .next
    ld a, b                     ; not within 1024 either way: too far
    add 4
    cp 8
    jp nc, .next
    ld a, d
    add 4
    cp 8
    jp nc, .next
    call Polar                  ; bc = its angle, hl = log of how far
    ld a, [SprThr]              ; further than the smallest picture is for
    sub l
    ld a, [SprThr + 1]
    sbc h
    jp c, .next
    ld a, l
    ld [tLogD], a
    ld a, h
    ld [tLogD + 1], a
    ; where along the strip from the middle of the view: (angle - 2 * heading), in half pixels
    di
    LDHL16 wHead
    ei
    add hl, hl
    ld a, h
    cp 5
    jr c, .h1
    sub 5
    ld h, a
.h1 ld a, c
    sub l
    ld l, a
    ld a, b
    sbc h
    ld h, a
    jr nc, .h2
    ld bc, 1280
    add hl, bc
.h2 ld a, h                     ; half a turn or more: the other way round
    cp HIGH(640)
    jr c, .h3
    jr nz, .h4
    ld a, l
    cp LOW(640)
    jr c, .h3
.h4 ld bc, -1280
    add hl, bc
.h3 ld bc, 192                  ; within 96 pixels of the middle (a little past the view's edges)
    add hl, bc
    ld a, h
    or a
    jr z, .inx
    dec a
    jp nz, .next
    ld a, l
    cp LOW(384)
    jp nc, .next
.inx
    srl h                       ; pixels + 96; the view's middle is at 64: x + 32
    rr l
    ld a, l
    ld [tSx], a
    ; the size: how many of the thresholds it is nearer than
    ld hl, SprThr + 2
    ld c, 0
    ld b, 6
.sz ld a, [tLogD]
    sub [hl]
    inc hl
    ld a, [tLogD + 1]
    sbc [hl]
    inc hl
    jr nc, .s1
    inc c
.s1 dec b
    jr nz, .sz
    ld a, c
    ld [tClass], a
    ; its feet's row: 64 - (floor - eye) * K / distance
    ldh a, [hViewZ]
    ld c, a
    ldh a, [hViewZ + 1]
    ld b, a
    ld a, [tFloor]
    sub c
    ld c, a
    ld a, [tFloor + 1]
    sbc b
    ld b, a
    or c
    ld a, 64
    jr z, .fy
    ld a, b
    ldh [hT1], a                ; its sign
    bit 7, b
    jr z, .ab
    NEG_BC
.ab call Ilog
    ld a, [tLogD]
    ld c, a
    ld a, [tLogD + 1]
    ld b, a
    ld a, l
    sub c
    ld l, a
    ld a, h
    sbc b
    ld h, a
    ld bc, TH_LKU
    add hl, bc
    ld a, 64
    bit 7, h
    jr nz, .fy
    ld a, h
    cp 12
    jr c, .ex
    ld hl, 3071
.ex add hl, hl
    ld bc, ExpTab
    add hl, bc
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, h                     ; sixteenths of a row -> rows, no more than 64: a thing close by (its picture
    cp 4                        ;   as big as there is) stands on the view's bottom edge, not under it
    jr c, .e1
    ld a, 64
    jr .e2
.e1 swap a
    and $F0
    ld h, a
    ld a, l
    swap a
    and $0F
    or h
    cp 64
    jr c, .e2
    ld a, 64
.e2 ld b, a
    ldh a, [hT1]
    bit 7, a
    ld a, 64
    jr z, .up
    add b                       ; below the eye
    jr .fy
.up sub b
    jp c, .next                 ; its feet above the view's top: not shown
.fy ld [tFy], a
    ld a, [tKind]               ; enemies and what they throw come before the furniture: as if four times nearer
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld bc, ThKinds
    add hl, bc
    ld a, [hl]
    cp 2
    jr c, .plain
    ld a, [tLogD + 1]
    sub 2
    jr nc, .pr
    xor a
.pr ld [tLogD + 1], a
.plain
    ; among the nearest? a free place, or the furthest one's if this is nearer
    ld a, [tN]
    cp TH_MAX
    jr nc, .full
    ld e, a
    inc a
    ld [tN], a
    ld a, e
    add a
    ld d, a
    add a
    add d
    ld e, a
    ld d, 0
    ld hl, tCand
    add hl, de
    jr .put
.full
    ld hl, tCand                ; the furthest of them
    ld de, 6
    ld b, TH_MAX
    ld c, 0
    push hl
.fm ld a, [hl+]
    ld a, [hl-]
    cp c
    jr c, .f2
    ld c, a
    inc sp
    inc sp
    push hl
.f2 add hl, de
    dec b
    jr nz, .fm
    pop hl
    ld a, [tLogD]               ; (by the high byte and then the low)
    sub [hl]
    inc hl
    ld a, [tLogD + 1]
    sbc [hl]
    dec hl
    jr nc, .next
.put
    ld a, [tLogD]
    ld [hl+], a
    ld a, [tLogD + 1]
    ld [hl+], a
    ld a, [tIdx]
    ld [hl+], a
    ld a, [tSx]
    ld [hl+], a
    ld a, [tFy]
    ld [hl+], a
    ld a, [tClass]
    ld [hl], a
.next
    ld hl, tIdx
    inc [hl]
    ld a, [hl]
    cp TH_N + N_MISSILES
    jp nz, .thing
    ; ---- the table: the nearest first, while there are sprites left
    ld h, HIGH(wOamB)
    ld a, [wOamCur]
    or a
    jr z, .tb
    ld h, HIGH(wOamA)
.tb ld l, 0
    ld a, l
    ld [tOam], a
    ld a, h
    ld [tOam + 1], a
    xor a
    ld [tObjN], a
    ld [wShownN], a
    ld [tD1], a
    dec a
    ld [tD0], a
.pick
    ld hl, tCand
    ld de, 6
    ld a, [tN]
    or a
    jp z, .rest
    ld b, a
    ld c, $FF                   ; the nearest not yet taken
    push hl
.pk inc hl
    ld a, [hl-]
    cp c
    jr nc, .p2
    ld c, a
    inc sp
    inc sp
    push hl
.p2 add hl, de
    dec b
    jr nz, .pk
    pop hl
    ld a, c
    inc a
    jp z, .rest                 ; all taken
    inc hl
    ld [hl], $FF
    inc hl
    ld a, [hl+]                 ; which thing: its kind is in its record
    ld [tPick], a
    push hl
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld de, THINGS + 4
    add hl, de
    ld c, [hl]
    pop hl
    ld a, [hl+]
    ld [tSx], a
    ld a, [hl+]
    ld [tFy], a
    ld a, [hl]                  ; size
    ld [tClass], a
    ld l, c                     ; its frame: TH frames + (kind * 7 + size) * 8
    ld h, 0
    ld d, h
    ld e, l
    add hl, hl
    add hl, hl
    add hl, hl
    ld b, a
    ld a, l
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    ld e, b
    add hl, de
    add hl, hl
    add hl, hl
    add hl, hl
    set 6, h
    ld a, TH_BK_FR
    ROMBANK
    ld de, tFr
    ld b, 8
.cf ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .cf
    ld a, [tFr]                 ; enough sprites left for it?
    ld b, a
    ld a, [tFr + 1]
    ld c, a
    xor a
.mu add b
    dec c
    jr nz, .mu
    ld b, a
    ld a, [tObjN]
    add b
    cp 31                       ; (the last ten sprites are the weapon's and the sight's)
    jp nc, .rest
    ld a, [wShownN]             ; for the weapon: what is shown, nearest first: which, where across, how big
    ld e, a
    inc a
    ld [wShownN], a
    ld a, e
    add a
    add e
    ld e, a
    ld d, 0
    ld hl, wShown
    add hl, de
    ld a, [tPick]
    ld [hl+], a
    ld a, [tSx]
    ld [hl+], a
    ld a, [tClass]
    ld [hl], a
    ld hl, tFr + 4
    ld de, tSrc + 1
    ld a, [hl+]
    ld [de], a
    inc de
    ld a, [hl+]
    ld [de], a
    ld a, [hl]
    add TH_BK_TILES
    ld [tSrc], a
    ld a, [tFy]                 ; the top row's Y as OAM has it: feet - y offset + 16
    ld hl, tFr + 3
    sub [hl]
    add 16
    ld [tY], a
    xor a
    ld [tRow], a
.row
    ld a, [tSx]                 ; X as OAM has it: x - x offset + 8  (x is kept + 32)
    ld hl, tFr + 2
    sub [hl]
    sub 24
    ld [tX], a
    xor a
    ld [tCol], a
.col
    LDHL16 tOam
    ld a, [tY]
    ld [hl+], a
    ld a, [tX]
    ld [hl+], a
    ld a, [tObjN]
    add a
    add OBJ_TILE0
    ld [hl+], a
    ld a, [tFr + 7]
    ld [hl+], a
    ld a, l
    ld [tOam], a
    ; does the sprite hold this picture already?
    ld a, [tObjN]
    ld e, a
    add a
    add e
    ld e, a
    ld d, 0
    ld hl, wObjHave
    add hl, de
    ld de, tSrc
    ld b, 0
    REPT 3
    ld a, [de]
    cp [hl]
    jr z, @ + 4
    ld [hl], a
    inc b
    inc hl
    inc de
    ENDR
    ld a, b
    or a
    jr z, .have
    ld a, [tObjN]
    ld hl, tD0
    cp [hl]
    jr nc, .d1
    ld [hl], a
.d1 ld hl, tD1
    cp [hl]
    jr c, .have
    ld [hl], a
.have
    ld hl, tSrc + 1             ; on to the next 32 bytes
    ld a, [hl]
    add 32
    ld [hl+], a
    jr nc, .nc
    inc [hl]
.nc ld hl, tObjN
    inc [hl]
    ld a, [tX]
    add 8
    ld [tX], a
    ld hl, tCol
    inc [hl]
    ld a, [tFr]
    cp [hl]
    jr nz, .col
    ld a, [tY]
    add 16
    ld [tY], a
    ld hl, tRow
    inc [hl]
    ld a, [tFr + 1]
    cp [hl]
    jp nz, .row
    jp .pick
.rest                           ; the sprites not used: off the screen
    LDHL16 tOam
    ld a, [tObjN]
    ld b, a
    ld a, 30
    sub b
    jr z, .tail
    ld b, a
    xor a
.hd ld [hl+], a
    ld [hl+], a
    ld [hl+], a
    ld [hl+], a
    dec b
    jr nz, .hd
.tail
    ld l, 160
    ld a, [wHead]
    ld [wShownHead], a
    ld [hl+], a
    inc l
    ld a, [tObjN]
    ld [hl], a
    ; ---- the pictures that are new, OBJ_UP sprites of them at a time
    ld a, [tD0]
    inc a
    jp z, .done
    dec a
    ld c, a                     ; first
    ld a, [tD1]
    sub c
    inc a
    cp OBJ_UP + 1
    jr c, .n1
    ld a, OBJ_UP
.n1 ld b, a                     ; how many now
    push bc
    ld de, wSprBuf
.ul push bc
    ld a, c
    add a
    add c
    ld c, a
    ld b, 0
    ld hl, wObjHave
    add hl, bc
    ld a, [hl+]
    ROMBANK
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld b, 32
.cp ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .cp
    pop bc
    inc c
    dec b
    jp nz, .ul
    pop bc
    ld a, b
    add a
    ld [wSprLen], a
    ld l, c                     ; $8000 + (OBJ_TILE0 + 2 * first) * 16
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld de, $8000 + OBJ_TILE0 * 16
    add hl, de
    ld a, l
    ld [wSprDst], a
    ld a, h
    ld [wSprDst + 1], a
    ; those there was no room for this time: not shown, and asked for again
    ld a, c
    add b
    ld c, a
    ld a, [tD1]
    inc a
    sub c
    jr z, .done
    jr c, .done
    ld b, a
    ld a, $FF
    ld [tLast + 4], a
.lf push bc
    ld a, c
    add a
    add c
    ld e, a
    ld d, 0
    ld hl, wObjHave
    add hl, de
    ld [hl], $FF
    ld h, HIGH(wOamB)
    ld a, [wOamCur]
    or a
    jr z, .l2
    ld h, HIGH(wOamA)
.l2 ld a, c
    add a
    add a
    ld l, a
    ld [hl], 0
    pop bc
    inc c
    dec b
    jr nz, .lf
.done
    ld a, 1
    ld [wOamReady], a
    ret

SprThr:                         ; log distances: beyond the first, nothing; nearer than each of the next six, a size up
    INCBIN "build/th_thr.bin"
ObjPals::
    INCBIN "build/th_opal.bin"
