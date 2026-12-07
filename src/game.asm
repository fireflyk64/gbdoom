; The rules, a first part: things picked up, a pistol, enemies that wake, come and shoot.
; (After the GPL source's p_inter.c, p_enemy.c, p_map.c, much simplified.)
DEF PICK_R      EQU 36          ; a pickup is taken within this of the player, each way
DEF WAKE_R      EQU 4           ; an enemy wakes if seen within 1024 (high byte under this)
DEF SCAN_T      EQU 6           ; VBlanks between looks at all the things
DEF FIRE_T      EQU 14          ; ... between shots

SECTION "gvars", WRAM0
wStats::                        ; health, armor, bullets, shells
wHealth:: db
wArmor:: db
wBullets:: db
wShells:: db
wGameTicks:: db                 ; VBlanks since the rules last ran
wScan: db
wCool:: db
wViewDirty:: db                 ; a door moved: the view again
wUseHeld: db
gDoors: ds 4 * 4                ; doors in motion: its record (2; 0: none), state (1 up, 2 open, 3 down), timer
gState: db
gSlotT: dw
gTarget: dw
wThDirty:: db
wHudDirty:: db
wRnd: db
gIdx: db
gRec: dw
gVis: dw
gKind: ds 8
gSightUsed: db
gDx: dw
gDy: dw

SECTION "game", ROM0
InitGame::
    ld hl, wStats
    ld a, 100
    ld [hl+], a
    xor a
    ld [hl+], a
    ld a, 50
    ld [hl+], a
    xor a
    ld [hl+], a
    ld a, 1
    ld [wHudDirty], a
    ld [wThDirty], a
    ld a, $5A
    ld [wRnd], a
    ; the sight: the last sprite, in the middle of the view; its two pictures
    ld hl, $FE00 + 39 * 4
    ld a, 64 + 16 - 8
    ld [hl+], a
    ld a, 64 + 8 - 4
    ld [hl+], a
    ld a, OBJ_TILE0 + 78
    ld [hl+], a
    ld [hl], TH_XATTR
    ld a, TH_BK_FR              ; the pistol's two pictures: VRAM bank 1's sprite tiles
    ROMBANK
    ld a, 1
    ldh [rVBK], a
    ld hl, WeaponTiles
    ld de, $8000
    ld bc, 512
    call Copy
    xor a
    ldh [rVBK], a
    ld hl, SightTiles
    ld de, $8000 + (OBJ_TILE0 + 76) * 16
    ld b, 64
.sx ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .sx
    ; the things: from ROM to RAM, each as its kind starts
    ld a, TH_BK
    ROMBANK
    ld hl, $4000
    ld de, THINGS
    ld b, TH_N
.t  push bc
    ld b, 7
.c  ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .c
    inc hl
    push hl
    ld h, d
    ld l, e
    dec hl
    dec hl
    dec hl
    ld a, [hl]                  ; kind -> its rules: an enemy starts asleep, with its health
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld bc, ThKinds
    add hl, bc
    ld a, [hl]
    cp 2
    ld a, 1
    jr nz, .s
    inc a
.s  ld [de], a
    inc de
    ld bc, 4
    add hl, bc
    ld a, [hl]
    ld [de], a
    ld a, e
    add 8
    ld e, a
    jr nc, .n
    inc d
.n  pop hl
    pop bc
    dec b
    jr nz, .t
    ret

Rnd:                            ; a = a number 0..255
    ld a, [wRnd]
    ld b, a
    add a
    add a
    add b
    inc a
    ld b, a
    ldh a, [rDIV]
    xor b
    ld [wRnd], a
    ret

; the main loop's: what has happened in the VBlanks gone by
Game::
    di
    ld a, [wGameTicks]
    ld b, a
    xor a
    ld [wGameTicks], a
    ei
    ld a, b
    or a
    ret z
    ld a, [wCool]
    sub b
    jr nc, .c1
    xor a
.c1 ld [wCool], a
    ld a, [wScan]
    add b
    ld [wScan], a
    ; ---- the pistol: button A
    ldh a, [hJoy]
    bit 4, a
    jr z, .nofire
    ld a, [wCool]
    or a
    jr nz, .nofire
    ld a, [wBullets]
    or a
    jr z, .nofire
    dec a
    ld [wBullets], a
    ld a, FIRE_T
    ld [wCool], a
    ld a, 1
    ld [wHudDirty], a
    call Shoot
.nofire
    push bc
    call Doors
    pop bc
    ld a, [wScan]
    cp SCAN_T
    ret c
    xor a
    ld [wScan], a
    ; ---- every thing in turn
    ld a, [wSsec]               ; what the player's subsector sees
    ld e, a
    ld a, [wSsec + 1]
    ld d, a
    ld hl, TH_VIS
    ld b, TH_VISW
.vw add hl, de
    dec b
    jr nz, .vw
    ld a, l
    ld [gVis], a
    ld a, h
    ld [gVis + 1], a
    xor a
    ld [gIdx], a
    ld [gSightUsed], a
    ld hl, THINGS
.thing
    ld a, l
    ld [gRec], a
    ld a, h
    ld [gRec + 1], a
    ld de, T_STATE
    add hl, de
    ld a, [hl]
    or a
    jp z, .next
    ; its kind's rules
    LDHL16 gRec
    ld de, T_KIND
    add hl, de
    ld l, [hl]
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld de, ThKinds
    add hl, de
    ld de, gKind
    ld b, 8
.ck ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .ck
    ld a, [gKind]
    or a
    jp z, .next
    cp 3
    jr nz, .live
    LDHL16 gRec                 ; falling: now it lies there
    ld de, T_KIND
    add hl, de
    ld a, [gKind + 5]
    ld [hl], a
    ld a, 1
    ld [wThDirty], a
    jp .next
.live
    ; where it is from the player
    LDHL16 gRec
    ldh a, [hPX]
    ld e, a
    ldh a, [hPX + 1]
    ld d, a
    ld a, [hl+]
    sub e
    ld [gDx], a
    ld a, [hl+]
    sbc d
    ld [gDx + 1], a
    ldh a, [hPY]
    ld e, a
    ldh a, [hPY + 1]
    ld d, a
    ld a, [hl+]
    sub e
    ld [gDy], a
    ld a, [hl+]
    sbc d
    ld [gDy + 1], a
    ld a, [gKind]
    dec a
    jr nz, .enemy
    ; ---- a pickup: near enough, and wanted
    LDHL16 gDx
    call .abs
    ld a, h
    or a
    jp nz, .next
    ld a, l
    cp PICK_R
    jp nc, .next
    LDHL16 gDy
    call .abs
    ld a, h
    or a
    jp nz, .next
    ld a, l
    cp PICK_R
    jp nc, .next
    ld a, [gKind + 1]
    ld e, a
    ld d, 0
    ld hl, wStats
    add hl, de
    ld a, [gKind + 3]           ; already at its most: left lying
    ld b, a
    ld a, [hl]
    cp b
    jp nc, .next
    ld c, a
    ld a, [gKind + 2]
    add c
    jr c, .cap
    cp b
    jr c, .set
.cap
    ld a, b
.set
    ld [hl], a
    call .gone
    jp .next
.enemy
    ; ---- an enemy: asleep until seen; then it comes on, and now and then shoots
    ld a, TH_BK
    ROMBANK
    ld a, [gIdx]
    ld c, a
    rrca
    rrca
    rrca
    and $1F
    ld e, a
    ld d, 0
    LDHL16 gVis
    add hl, de
    ld a, c
    and 7
    ld e, a
    ld a, [hl]
    ld hl, BitTab
    add hl, de
    and [hl]
    ld c, a                     ; not 0: in sight
    LDHL16 gRec
    ld de, T_STATE
    add hl, de
    ld a, [hl]
    cp 2
    jr nz, .awake
    ld a, c
    or a
    jp z, .next
    ld a, [gDx + 1]
    add WAKE_R
    cp 2 * WAKE_R
    jp nc, .next
    ld a, [gDy + 1]
    add WAKE_R
    cp 2 * WAKE_R
    jp nc, .next
    ld a, [gSightUsed]          ; and with a clear line to the player (one such look a turn: it is dear)
    or a
    jp nz, .next
    inc a
    ld [gSightUsed], a
    call .tsight
    jp c, .next
    LDHL16 gRec
    ld de, T_STATE
    add hl, de
    ld [hl], 3
    jp .next
.awake
    cp 3
    jp nz, .next
    push bc
    ; a step of 8 towards the player along each way it is more than 48 off
    LDHL16 gRec
    ld a, [hl+]
    ld [wNX], a
    ld a, [hl+]
    ld [wNX + 1], a
    ld a, [hl+]
    ld [wNY], a
    ld a, [hl]
    ld [wNY + 1], a
    LDHL16 gDx
    ld de, wNX
    call .toward
    LDHL16 gDy
    ld de, wNY
    call .toward
    call TryMove
    jr c, .stay
    LDHL16 gRec
    ld a, [wNX]
    ld [hl+], a
    ld a, [wNX + 1]
    ld [hl+], a
    ld a, [wNY]
    ld [hl+], a
    ld a, [wNY + 1]
    ld [hl], a
    ld a, 1
    ld [wThDirty], a
.stay
    LDHL16 gRec                 ; its other step
    ld de, T_KIND
    add hl, de
    ld a, [gKind + 6]
    ld [hl], a
    ld a, 1
    ld [wThDirty], a
    pop bc
    ld a, c                     ; in sight and within 768: one look in twenty it shoots, and hits half the time:
    or a                        ;   3 to 10 off the player
    jp z, .next
    ld a, [gDx + 1]
    add 3
    cp 6
    jp nc, .next
    ld a, [gDy + 1]
    add 3
    cp 6
    jp nc, .next
    call Rnd
    cp 12
    jp nc, .next
    call Rnd
    rrca
    jp c, .next
    call .tsight
    jp c, .next
    LDHL16 gRec                 ; its firing picture
    ld de, T_KIND
    add hl, de
    ld a, [gKind + 7]
    ld [hl], a
    call Rnd
    and 7
    add 3
    ld b, a
    ld a, [wArmor]              ; armor takes a third of it
    or a
    jr z, .hp
    ld c, a
    ld a, b
    srl a
    srl a
    inc a
    ld d, a
    ld a, c
    sub d
    jr nc, .ar
    xor a
.ar ld [wArmor], a
    ld a, b
    sub d
    ld b, a
.hp ld a, [wHealth]
    sub b
    jr z, .dead
    jr c, .dead
    ld [wHealth], a
    ld a, 1
    ld [wHudDirty], a
.next
    LDHL16 gRec
    ld de, 16
    add hl, de
    ld a, [gIdx]
    inc a
    ld [gIdx], a
    cp TH_N
    jp nz, .thing
    ret
.dead                           ; the player is dead: the level again
    jp Start
.tsight                         ; carry: no clear line between the thing and the player
    LDHL16 gRec
    ld de, gTx
    ld b, 4
.ts ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .ts
    jp Sight
.abs
    bit 7, h
    ret z
    NEG_HL
    ret
.gone
    LDHL16 gRec
    ld de, T_STATE
    add hl, de
    ld [hl], 0
    ld a, 1
    ld [wThDirty], a
    ld [wHudDirty], a
    ret
.toward                         ; hl = how far the thing is from the player this way, de = its place to change
    push hl
    call .abs
    ld a, h
    or a
    jr nz, .far
    ld a, l
    cp 48
    jr nc, .far
    pop hl
    ret
.far
    pop hl
    bit 7, h
    ld bc, 8                    ; it is on the low side: up
    jr nz, .mv
    ld bc, -8
.mv ld a, [de]
    add c
    ld [de], a
    inc de
    ld a, [de]
    adc b
    ld [de], a
    ret

; the pistol's shot: the nearest enemy shown that is in the middle of the view takes 5, 10 or 15
Shoot:
    ld a, [wShownN]
    or a
    ret z
    ld b, a
    ld hl, wShown
.s  push bc
    ld a, [hl+]
    ld c, a                     ; which thing
    ld a, [wShownHead]
    ld e, a
    ld a, [wHead]
    sub e
    ld e, a                     ; turned since the list was made
    ld a, [hl+]
    sub 96
    sub e                       ; pixels right of the middle
    bit 7, a
    jr z, .p
    cpl
    inc a
.p  ld d, a
    ld a, [hl+]
    push hl
    ld e, a
    ld a, d
    ld d, 0
    ld hl, ShootTol
    add hl, de
    cp [hl]
    jr nc, .no
    ld l, c                     ; in line: an enemy, alive?
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld de, THINGS + T_STATE
    add hl, de
    ld a, [hl]
    cp 2
    jr c, .no
    push hl                     ; a wall between: the shot is spent on it
    ld de, -T_STATE
    add hl, de
    ld de, gTx
    ld b, 4
.tx ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .tx
    call Sight
    pop hl
    jr c, .spent
    ld [hl], 3
    inc hl
    push hl
    call Rnd
    and 3
    jr nz, .d
    inc a
.d  ld b, a
    add a
    add a
    add b                       ; 5, 10 or 15
    ld b, a
    pop hl
    ld a, [hl]
    sub b
    jr z, .kill
    jr c, .kill
    ld [hl], a
    jr .hit
.kill
    dec hl                      ; its body lies there
    ld [hl], 1
    dec hl
    dec hl
    dec hl                      ; the kind
    push hl
    ld l, [hl]
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld de, ThKinds + 5
    add hl, de
    ld a, [hl]
    pop hl
    ld [hl], a
.hit
    ld a, 1
    ld [wThDirty], a
    pop hl
    pop bc
    ret
.spent
    pop hl
    pop bc
    ret
.no pop hl
    pop bc
    dec b
    jp nz, .s
    ret
ShootTol:                       ; by the size shown: how far from the middle of the view still hits
    db 3, 4, 5, 7, 10, 15, 20

; in VBlank: the bar's numbers when they have changed (not while the map is being copied)
HudStats::
    ld a, [wHudDirty]
    or a
    ret z
    ld a, [wPresent]
    cp 2
    ret z
    xor a
    ld [wHudDirty], a
    ldh [rVBK], a
    ld hl, $9800 + 4
    call .line
    ld hl, $9C00 + 4
.line
    ld de, wStats
    ld a, 18                    ; H
    call .num
    ld a, 11                    ; A
    call .num
    ld a, 12                    ; B
.num
    ld [hl+], a
    ld a, [de]
    inc de
    ld b, 0
.h  cp 100
    jr c, .t
    sub 100
    inc b
    jr .h
.t  ld c, a
    ld a, b
    inc a
    ld [hl+], a
    ld a, c
    ld b, 0
.u  cp 10
    jr c, .o
    sub 10
    inc b
    jr .u
.o  ld c, a
    ld a, b
    inc a
    ld [hl+], a
    ld a, c
    inc a
    ld [hl+], a
    xor a
    ld [hl+], a
    ret

; ---- doors.  Button B by one opens it (2 a VBlank up to its height), it waits, and comes down again
; b = VBlanks gone by
Doors:
    ld a, b
    ld [gDx], a
    ldh a, [hJoy]
    bit 5, a
    jr nz, .held
    xor a
    ld [wUseHeld], a
    jp .move
.held
    ld a, [wUseHeld]
    or a
    jp nz, .move
    inc a
    ld [wUseHeld], a
    ld hl, DoorRecs             ; a door within 80 each way
    ld b, N_DOORS
.find
    push bc
    push hl
    ldh a, [hPX]
    ld e, a
    ldh a, [hPX + 1]
    ld d, a
    ld a, [hl+]
    sub e
    ld c, a
    ld a, [hl+]
    sbc d
    ld b, a
    push hl
    ld h, b
    ld l, c
    call Game.abs
    ld a, h
    or a
    ld a, l
    pop hl
    jr nz, .nx
    cp 80
    jr nc, .nx
    ldh a, [hPY]
    ld e, a
    ldh a, [hPY + 1]
    ld d, a
    ld a, [hl+]
    sub e
    ld c, a
    ld a, [hl+]
    sbc d
    ld b, a
    push hl
    ld h, b
    ld l, c
    call Game.abs
    ld a, h
    or a
    ld a, l
    pop hl
    jr nz, .nx
    cp 80
    jr nc, .nx
    ld a, [hl+]
    and [hl]
    inc a
    jp z, Start                 ; the way out: (for now) the level again
    pop de
    pop bc
    call .open
    jr .move
.nx pop hl
    pop bc
    ld de, 8
    add hl, de
    dec b
    jr nz, .find
.move                           ; every door in motion
    ld hl, gDoors
    ld b, 4
.d  push bc
    push hl
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    or e
    jp z, .dn
    ld a, [hl+]
    ld [gState], a
    ld a, l
    ld [gSlotT], a
    ld a, h
    ld [gSlotT + 1], a
    ld hl, 4
    add hl, de
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld b, a
    ld a, [hl+]
    ld [gTarget], a
    ld a, [hl]
    ld [gTarget + 1], a
    ld h, b
    ld l, c
    call SectorPtr              ; its floor, its ceiling (as the view and the walking read them)
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a
    ld a, [hl+]
    ld c, a
    ld a, [hl-]
    ld b, a
    push hl
    ld a, [gState]
    cp 2
    jr z, .wait
    jr nc, .down
    ld a, [gDx]                 ; up
    add a
    add c
    ld c, a
    ld a, b
    adc 0
    ld b, a
    ld hl, gTarget
    ld a, c
    sub [hl]
    inc hl
    ld a, b
    sbc [hl]
    bit 7, a
    jr nz, .store
    ld a, [gTarget]
    ld c, a
    ld a, [gTarget + 1]
    ld b, a
    LDHL16 gSlotT
    ld [hl], 255                ; open: it waits
    dec hl
    ld [hl], 2
    jr .store
.down
    ld a, [gDx]
    add a
    ld l, a
    ld a, c
    sub l
    ld c, a
    ld a, b
    sbc 0
    ld b, a
    ld a, e
    sub c
    ld a, d
    sbc b
    bit 7, a
    jr nz, .store
    ld b, d                     ; shut: its place is free
    ld c, e
    LDHL16 gSlotT
    dec hl
    xor a
    ld [hl-], a
    ld [hl-], a
    ld [hl], a
.store
    pop hl
    ld [hl], c
    inc hl
    ld [hl], b
    ld a, 1
    ld [wViewDirty], a
    jr .dn0
.wait
    pop hl
    LDHL16 gSlotT
    ld a, [gDx]
    ld b, a
    ld a, [hl]
    sub b
    ld [hl], a
    jr nc, .dn0
    dec hl
    ld [hl], 3
.dn0
    ld a, 1
    ldh [rSVBK], a
.dn pop hl
    ld de, 4
    add hl, de
    pop bc
    dec b
    jp nz, .d
    ret
.open                           ; de = the door's record: in motion already (coming down: up again)? else a free place
    ld hl, gDoors
    ld b, 4
.o1 ld a, [hl+]
    cp e
    jr nz, .o2
    ld a, [hl]
    cp d
    jr nz, .o2
    inc hl
    ld a, [hl]
    cp 3
    ret nz
    ld [hl], 1
    ret
.o2 inc hl
    inc hl
    inc hl
    dec b
    jr nz, .o1
    ld hl, gDoors
    ld b, 4
.o3 ld a, [hl+]
    or [hl]
    jr z, .o4
    inc hl
    inc hl
    inc hl
    dec b
    jr nz, .o3
    ret
.o4 ld [hl], d
    dec hl
    ld [hl], e
    inc hl
    inc hl
    ld [hl], 1
    ret

DoorRecs:                       ; where to stand (x, y), the sector, how high it opens
    INCBIN "build/th_doors.bin"
SightTiles:
    INCBIN "build/th_cross.bin"
ThKinds::                       ; per kind: class, which number, how much, up to; health; its body's kind
    INCBIN "build/th_kinds.bin"
