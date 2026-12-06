; Arithmetic.  Everything is magnitudes and a sign, truncating toward zero, as tools/engine.py's smul().

; c * hM (24 bits) -> d:e:h:l.  Keeps nothing but the stack.
Mul8x24::
    ld hl, 0
    ld d, h
    ld e, h
    ld b, 8
.loop
    add hl, hl
    rl e
    rl d
    sla c
    jr nc, .skip
    ldh a, [hM0]
    add l
    ld l, a
    ldh a, [hM0 + 1]
    adc h
    ld h, a
    ldh a, [hM0 + 2]
    adc e
    ld e, a
    jr nc, .skip
    inc d
.skip
    dec b
    jr nz, .loop
    ret

; bc * hM (24 bits) -> hP0..hP0+4 (40 bits)
MulU16xU24::
    push bc
    call Mul8x24
    ld a, l
    ldh [hP0], a
    ld a, h
    ldh [hP0 + 1], a
    ld a, e
    ldh [hP0 + 2], a
    ld a, d
    ldh [hP0 + 3], a
    xor a
    ldh [hP0 + 4], a
    pop bc
    ld a, b
    or a
    ret z
    ld c, b
    call Mul8x24
    ldh a, [hP0 + 1]
    add l
    ldh [hP0 + 1], a
    ldh a, [hP0 + 2]
    adc h
    ldh [hP0 + 2], a
    ldh a, [hP0 + 3]
    adc e
    ldh [hP0 + 3], a
    ld a, 0
    adc d
    ldh [hP0 + 4], a
    ret

; de * bc, signed -> hP0..hP0+3 (32 bits, two's complement)
SMul16::
    ld a, d
    xor b
    push af
    bit 7, d
    jr z, .dp
    NEG_DE
.dp bit 7, b
    jr z, .bp
    NEG_BC
.bp ld a, e
    ldh [hM0], a
    ld a, d
    ldh [hM0 + 1], a
    xor a
    ldh [hM0 + 2], a
    call MulU16xU24
    pop af
    rla
    ret nc
    ld hl, hP0
    xor a
    sub [hl]
    ld [hl+], a
    REPT 3
    ld a, 0
    sbc [hl]
    ld [hl+], a
    ENDR
    ret

; de = b * c (unsigned): a quarter of the square of the sum, less that of the difference.  Keeps bc
Mul8x8::
    ld a, b
    add c
    ld l, a
    ld h, HIGH(SqLo)
    jr nc, .s
    inc h
.s  ld e, [hl]
    inc h
    inc h
    ld d, [hl]
    ld a, b
    sub c
    jr nc, .d
    cpl
    inc a
.d  ld l, a
    ld h, HIGH(SqLo)
    ld a, e
    sub [hl]
    ld e, a
    inc h
    inc h
    ld a, d
    sbc [hl]
    ld d, a
    ret

; de (signed) * bc (signed, -256..256) -> e:h:l (24 bits, two's complement)
MulS9::
    ld a, d
    xor b
    push af
    bit 7, d
    jr z, .dp
    NEG_DE
.dp bit 7, b
    jr z, .bp
    NEG_BC
.bp bit 0, b
    jr z, .small
    ld l, 0                     ; * 256
    ld h, e
    ld e, d
    jr .sign
.small
    ld b, e
    push de
    call Mul8x8
    pop hl
    ld b, h
    push de
    call Mul8x8
    pop hl
    ld a, h
    add e
    ld h, a
    ld a, d
    adc 0
    ld e, a
.sign
    pop af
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

; hl = floor(hN * 65536 / hD), both 24 bits unsigned; $FFFF when hN >= hD.
; A divisor of more than 16 bits loses its low 8 (and so does the dividend).
FracDiv::
    ldh a, [hN0]
    ld l, a
    ldh a, [hN0 + 1]
    ld h, a
    ldh a, [hN0 + 2]
    ld c, a
    ldh a, [hD0]
    ld e, a
    ldh a, [hD0 + 1]
    ld d, a
    ldh a, [hD0 + 2]
    ld b, a
    ld a, l
    sub e
    ld a, h
    sbc d
    ld a, c
    sbc b
    jr nc, .max
    ld a, b
    or a
    jr z, .go
    ld l, h                     ; hl = n >> 8, de = d >> 8
    ld h, c
    ld e, d
    ld d, b
    ld a, l
    sub e
    ld a, h
    sbc d
    jr nc, .max
.go call .byte
    ld a, c
    cpl
    push af
    call .byte
    ld a, c
    cpl
    ld l, a
    pop af
    ld h, a
    ret
.max
    ld hl, $FFFF
    ret
.byte                           ; 8 quotient bits into c, inverted.  hl = remainder, de = divisor
    REPT 8
    add hl, hl
    jr c, .ov\@
    ld a, l
    sub e
    ld b, a
    ld a, h
    sbc d
    jr c, .q\@
    ld h, a
    ld l, b
    jr .q\@
.ov\@
    ld a, l
    sub e
    ld l, a
    ld a, h
    sbc d
    ld h, a
    or a
.q\@
    rl c
    ENDR
    ret

; carry: hl < de (signed); z: equal
CmpS16::
    ld a, h
    xor d
    bit 7, a
    jr nz, .diff
    ld a, h
    cp d
    ret nz
    ld a, l
    cp e
    ret
.diff
    ld a, d
    cp h
    ret

; hSin, hCos from hAngle
SinCos::
    ldh a, [hAngle]
    ld l, a
    ldh a, [hAngle + 1]
    ld h, a
    add hl, hl                  ; h = angle >> 7; the index is angle >> 6
    add hl, hl
    ld e, h
    ldh a, [hAngle + 1]
    rlca
    rlca
    and 3
    ld d, a                     ; de = angle >> 6
    push de
    call SinLookup
    ld a, l
    ldh [hSin], a
    ld a, h
    ldh [hSin + 1], a
    pop de
    inc d                       ; + 256
    call SinLookup
    ld a, l
    ldh [hCos], a
    ld a, h
    ldh [hCos + 1], a
    ret

; hl = 256 * sin(2 pi de / 1024)
SinLookup:
    ld a, d
    and 3
    ld d, a
    ld h, 0
    bit 0, d
    ld a, e
    jr z, .fwd
    cpl
    inc a                       ; 256 - e
    jr nz, .fwd
    inc h
.fwd
    ld l, a
    add hl, hl
    ld bc, SinTable
    add hl, bc
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    bit 1, d
    ret z
    NEG_HL
    ret

; de * bc (unsigned) -> hP0..hP0+3
MulU16::
    ld a, e
    ldh [hM0], a
    ld a, d
    ldh [hM0 + 1], a
    xor a
    ldh [hM0 + 2], a
    jp MulU16xU24

; The sign of de * hl - bc * wQ (signed 16-bit numbers; wQ a word): carry if negative, z if zero.
; Only multiplies when the signs do not settle it.
CrossSign::
    ld a, d
    or e
    jr z, .p1zero
    ld a, h
    or l
    jr z, .p1zero
    ld a, d
    xor h
    and $80
    ldh [hT0], a                ; sign of the first product
    jr .second
.p1zero
    ld a, 1
    ldh [hT0], a                ; (zero)
.second
    push hl
    ld hl, wQ
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, b
    or c
    jr z, .p2zero
    ld a, h
    or l
    jr z, .p2zero
    ld a, b
    xor h
    and $80
    jr .have
.p2zero
    ld a, 1
.have
    ldh [hT1], a
    ; hT0, hT1: $00 positive, $80 negative, $01 zero
    ld a, [hT0]
    cp 1
    jr nz, .p1nz
    pop af                      ; first is zero: the sign is against the second's
    ldh a, [hT1]
    cp 1
    ret z                       ; both zero: z, no carry
    xor $80
    rla                         ; carry if the second is positive
    ld a, 1
    inc a                       ; nz, carry kept
    ret
.p1nz
    ld a, [hT1]
    cp 1
    jr nz, .both
    pop af
    ldh a, [hT0]
    rla
    ld a, 1
    inc a
    ret
.both
    ldh a, [hT0]
    ld l, a
    ldh a, [hT1]
    cp l
    jr z, .mags
    pop af
    ldh a, [hT0]                ; opposite signs: the first's
    rla
    ld a, 1
    inc a
    ret
.mags                           ; the same sign: compare the magnitudes
    pop hl
    push bc
    bit 7, d
    jr z, .a1
    NEG_DE
.a1 bit 7, h
    jr z, .a2
    NEG_HL
.a2 ld b, h
    ld c, l
    call MulU16
    call PtoQ2
    pop de
    ld hl, wQ
    ld a, [hl+]
    ld b, [hl]
    ld c, a
    bit 7, d
    jr z, .a3
    NEG_DE
.a3 bit 7, b
    jr z, .a4
    NEG_BC
.a4 call MulU16
    ; |first| in wU, |second| in hP: first - second
    ld hl, wU
    ldh a, [hP0]
    ld b, a
    ld a, [hl+]
    sub b
    ld c, a
    ldh a, [hP0 + 1]
    ld b, a
    ld a, [hl+]
    sbc b
    ld d, a
    ldh a, [hP0 + 2]
    ld b, a
    ld a, [hl+]
    sbc b
    ld e, a
    ldh a, [hP0 + 3]
    ld b, a
    ld a, [hl]
    sbc b
    jr c, .less
    or c
    or d
    or e
    ret z                       ; equal
    ldh a, [hT0]                ; |first| > |second|: the common sign
    rla
    ld a, 1
    inc a
    ret
.less
    ldh a, [hT0]                ; the other way
    xor $80
    rla
    ld a, 1
    inc a
    ret
PtoQ2:
    ld hl, wU
    ldh a, [hP0]
    ld [hl+], a
    ldh a, [hP0 + 1]
    ld [hl+], a
    ldh a, [hP0 + 2]
    ld [hl+], a
    ldh a, [hP0 + 3]
    ld [hl], a
    ret
