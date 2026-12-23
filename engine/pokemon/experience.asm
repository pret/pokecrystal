CalcLevel:
	ld a, [wTempMonSpecies]
	ld [wCurSpecies], a
	call GetBaseData
	ld d, 1
.next_level
	inc d
	ld a, d
	cp LOW(MAX_LEVEL + 1)
	jr z, .got_level
	call CalcExpAtLevel
	push hl
	ld hl, wTempMonExp + 2
	ldh a, [hProduct + 3]
	ld c, a
	ld a, [hld]
	sub c
	ldh a, [hProduct + 2]
	ld c, a
	ld a, [hld]
	sbc c
	ldh a, [hProduct + 1]
	ld c, a
	ld a, [hl]
	sbc c
	pop hl
	jr nc, .next_level

.got_level
	dec d
	ret

AddCaughtMonExp::
	ld a, [wPartyCount]
	dec a
	ld [wCurPartyMon], a
	xor a ; PARTYMON
	ld [wMonType], a
	call CopyMonToTempMon

	; Count participants before calculating experience. Wild battle EXP divides
	; the enemy's base EXP before multiplying by its level.
	ld a, [wBattleParticipantsNotFainted]
	ld b, a
	ld c, PARTY_LENGTH
	ld d, 0
.count_participants
	xor a
	srl b
	adc d
	ld d, a
	dec c
	jr nz, .count_participants

	xor a
	ldh [hMultiplicand + 0], a
	ldh [hMultiplicand + 1], a
	ld a, [wEnemyMonBaseExp]
	ldh [hMultiplicand + 2], a
	ld a, d
	cp 2
	jr c, .base_exp_calculated
	ld a, [wEnemyMonBaseExp]
	ldh [hDividend + 1], a
	xor a
	ldh [hDividend + 0], a
	ld a, d
	ldh [hDivisor], a
	ld b, 2
	call Divide
	ldh a, [hQuotient + 3]
	ldh [hMultiplicand + 2], a
	xor a
	ldh [hMultiplicand + 0], a
	ldh [hMultiplicand + 1], a

.base_exp_calculated
	ld a, [wEnemyMonLevel]
	ldh [hMultiplier], a
	call Multiply
	ld a, 7
	ldh [hDivisor], a
	ld b, 4
	call Divide

	; Apply the same Lucky Egg boost as GiveExperiencePoints.
	ld a, MON_ITEM
	call GetPartyParamLocation
	ld a, [hl]
	cp LUCKY_EGG
	jr nz, .exp_calculated
	ldh a, [hProduct + 2]
	ld b, a
	ldh a, [hProduct + 3]
	ld c, a
	srl b
	rr c
	add c
	ldh [hProduct + 3], a
	ldh a, [hProduct + 2]
	adc b
	ldh [hProduct + 2], a

.exp_calculated
	; Add the calculated experience to the temporary copy so CalcLevel can
	; determine whether the newly caught Pokémon leveled up.
	ld hl, wTempMonExp + 2
	ldh a, [hQuotient + 3]
	add [hl]
	ld [hld], a
	ldh a, [hQuotient + 2]
	adc [hl]
	ld [hld], a
	ld a, [hl]
	ldh a, [hQuotient + 1]
	adc [hl]
	ld [hl], a
	jr nc, .exp_added

	; Saturate at the maximum representable experience.
	ld hl, wTempMonExp
	ld a, $ff
	ld [hli], a
	ld [hli], a
	ld [hl], a

.exp_added
	call CalcLevel
	ld a, d
	ld [wCurPartyLevel], a

	; Store the new experience and level in the party mon.
	ld a, [wCurPartyMon]
	ld hl, wPartyMon1Exp
	ld bc, PARTYMON_STRUCT_LENGTH
	call AddNTimes
	ld d, h
	ld e, l
	ld hl, wTempMonExp
	ld bc, 3
	call CopyBytes
	ld a, [wCurPartyLevel]
	ld hl, wPartyMon1Level
	ld bc, PARTYMON_STRUCT_LENGTH
	call AddNTimes
	ld a, [wCurPartyLevel]
	ld [hl], a

	; Recalculate stats with the existing DVs/stat experience and restore
	; full HP, as a newly caught party member is healthy.
	ld a, [wCurPartyMon]
	ld hl, wPartyMon1MaxHP
	ld bc, PARTYMON_STRUCT_LENGTH
	call AddNTimes
	ld d, h
	ld e, l
	ld a, [wCurPartyMon]
	ld hl, wPartyMon1StatExp
	ld bc, PARTYMON_STRUCT_LENGTH
	call AddNTimes
	dec hl
	ld b, TRUE
	call CalcMonStats

	ld a, [wCurPartyMon]
	ld hl, wPartyMon1HP
	ld bc, PARTYMON_STRUCT_LENGTH
	call AddNTimes
	ld d, h
	ld e, l
	ld a, [wCurPartyMon]
	ld hl, wPartyMon1MaxHP
	ld bc, PARTYMON_STRUCT_LENGTH
	call AddNTimes
	ld bc, 2
	call CopyBytes

	; Keep caught metadata based on the level at which the Pokémon was
	; encountered, not the post-bonus level.
	ld a, [wTempMonLevel]
	ld [wCurPartyLevel], a
	ret

CalcExpAtLevel:
; (a/b)*n**3 + c*n**2 + d*n - e
; BUG: Experience underflow for level 1 Pokémon with Medium-Slow growth rate (see docs/bugs_and_glitches.md)
	ld a, [wBaseGrowthRate]
	add a
	add a
	ld c, a
	ld b, 0
	ld hl, GrowthRates
	add hl, bc
; Cube the level
	call .LevelSquared
	ld a, d
	ldh [hMultiplier], a
	call Multiply

; Multiply by a
	ld a, [hl]
	and $f0
	swap a
	ldh [hMultiplier], a
	call Multiply
; Divide by b
	ld a, [hli]
	and $f
	ldh [hDivisor], a
	ld b, 4
	call Divide
; Push the cubic term to the stack
	ldh a, [hQuotient + 1]
	push af
	ldh a, [hQuotient + 2]
	push af
	ldh a, [hQuotient + 3]
	push af
; Square the level and multiply by the lower 7 bits of c
	call .LevelSquared
	ld a, [hl]
	and $7f
	ldh [hMultiplier], a
	call Multiply
; Push the absolute value of the quadratic term to the stack
	ldh a, [hProduct + 1]
	push af
	ldh a, [hProduct + 2]
	push af
	ldh a, [hProduct + 3]
	push af
	ld a, [hli]
	push af
; Multiply the level by d
	xor a
	ldh [hMultiplicand + 0], a
	ldh [hMultiplicand + 1], a
	ld a, d
	ldh [hMultiplicand + 2], a
	ld a, [hli]
	ldh [hMultiplier], a
	call Multiply
; Subtract e
	ld b, [hl]
	ldh a, [hProduct + 3]
	sub b
	ldh [hMultiplicand + 2], a
	ld b, 0
	ldh a, [hProduct + 2]
	sbc b
	ldh [hMultiplicand + 1], a
	ldh a, [hProduct + 1]
	sbc b
	ldh [hMultiplicand], a
; If bit 7 of c is set, c is negative; otherwise, it's positive
	pop af
	and $80
	jr nz, .subtract
; Add c*n**2 to (d*n - e)
	pop bc
	ldh a, [hProduct + 3]
	add b
	ldh [hMultiplicand + 2], a
	pop bc
	ldh a, [hProduct + 2]
	adc b
	ldh [hMultiplicand + 1], a
	pop bc
	ldh a, [hProduct + 1]
	adc b
	ldh [hMultiplicand], a
	jr .done_quadratic

.subtract
; Subtract c*n**2 from (d*n - e)
	pop bc
	ldh a, [hProduct + 3]
	sub b
	ldh [hMultiplicand + 2], a
	pop bc
	ldh a, [hProduct + 2]
	sbc b
	ldh [hMultiplicand + 1], a
	pop bc
	ldh a, [hProduct + 1]
	sbc b
	ldh [hMultiplicand], a

.done_quadratic
; Add (a/b)*n**3 to (d*n - e +/- c*n**2)
	pop bc
	ldh a, [hProduct + 3]
	add b
	ldh [hMultiplicand + 2], a
	pop bc
	ldh a, [hProduct + 2]
	adc b
	ldh [hMultiplicand + 1], a
	pop bc
	ldh a, [hProduct + 1]
	adc b
	ldh [hMultiplicand], a
	ret

.LevelSquared:
	xor a
	ldh [hMultiplicand + 0], a
	ldh [hMultiplicand + 1], a
	ld a, d
	ldh [hMultiplicand + 2], a
	ldh [hMultiplier], a
	jp Multiply

INCLUDE "data/growth_rates.asm"
