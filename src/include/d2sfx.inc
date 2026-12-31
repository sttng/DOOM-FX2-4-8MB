includeonce
;
;	(this port) DOOM II MONSTER SOUNDS
;
;	The cartridge's sound set has none of the DOOM II monsters' own sounds.
;	tools/wad2soundfx.py (DOOM2SFX) gives each one the WAD has an effect
;	number past the driver's 106 ($6A-$7F, TurboExtraFirst in rlsound.inc):
;	a turbo sound streamed into BWave 30 at 4 kHz, played with effect $2F's
;	record (TurboExtraEffect), its volume step chosen by the 65816
;	(rlsound.asm _RLIRQUpdateSounds).  The numbers are in
;	data/RLDATA/MUSIC/D2SFX.INC; a sound the data set lacks (0: the
;	cartridge's data, a WAD without it) keeps the cartridge sound that stood
;	in for it.
;
;	%d2sfx(name, number, stand-in) sets !sx<name> to sx<name> (its record,
;	rlsound3.asm %d2sfxrecord) or to the stand-in's record.
;
	!D2SFX_SSSIT = 0
	!D2SFX_SSDTH = 0
	!D2SFX_KNTSIT = 0
	!D2SFX_KNTDTH = 0
	!D2SFX_BSPSIT = 0
	!D2SFX_BSPDTH = 0
	!D2SFX_MANSIT = 0
	!D2SFX_MNPAIN = 0
	!D2SFX_MANDTH = 0
	!D2SFX_SKESIT = 0
	!D2SFX_SKEDTH = 0
	!D2SFX_PESIT = 0
	!D2SFX_PEPAIN = 0
	!D2SFX_PEDTH = 0
	!D2SFX_VILSIT = 0
	!D2SFX_VIPAIN = 0
	!D2SFX_VILDTH = 0
	!D2SFX_KEENPN = 0
	!D2SFX_KEENDT = 0
	if getfilestatus("data/RLDATA/MUSIC/D2SFX.INC") == 0
	incsrc "data/RLDATA/MUSIC/D2SFX.INC"
	endif

macro d2sfx(name, number, standin)
	if <number> != 0
	!sx<name> = sx<name>
	else
	!sx<name> = <standin>
	endif
endmacro

;	(PC: the sight, pain and death sounds; the attacks keep the cartridge's)
	%d2sfx(WolfSSAwake, !D2SFX_SSSIT, sxSoldierAwake)
	%d2sfx(WolfSSDie, !D2SFX_SSDTH, sxSoldierDie)
	%d2sfx(HellKnightAwake, !D2SFX_KNTSIT, sxBaronOfHellAwake)
	%d2sfx(HellKnightDie, !D2SFX_KNTDTH, sxBaronOfHellDie)
	%d2sfx(ArachnotronAwake, !D2SFX_BSPSIT, sxSpiderDemonAwake)
	%d2sfx(ArachnotronDie, !D2SFX_BSPDTH, sxSpiderDemonDie)
	%d2sfx(MancubusAwake, !D2SFX_MANSIT, sxBaronOfHellAwake)
	%d2sfx(MancubusDamage, !D2SFX_MNPAIN, sxDemonDamage)
	%d2sfx(MancubusDie, !D2SFX_MANDTH, sxCacoDemonDie)
	%d2sfx(RevenantAwake, !D2SFX_SKESIT, sxSergeantAwake)
	%d2sfx(RevenantDie, !D2SFX_SKEDTH, sxTrooperDie)
	%d2sfx(PainElementalAwake, !D2SFX_PESIT, sxCacoDemonAwake)
	%d2sfx(PainElementalDamage, !D2SFX_PEPAIN, sxCacoDemonDamage)
	%d2sfx(PainElementalDie, !D2SFX_PEDTH, sxCacoDemonDie)
	%d2sfx(ArchVileAwake, !D2SFX_VILSIT, sxBaronOfHellAwake)
	%d2sfx(ArchVileDamage, !D2SFX_VIPAIN, sxDemonDamage)
	%d2sfx(ArchVileDie, !D2SFX_VILDTH, sxBaronOfHellDie)
	%d2sfx(KeenDamage, !D2SFX_KEENPN, sxSoldierDamage)
	%d2sfx(KeenDie, !D2SFX_KEENDT, sxSoldierDie)

;	A sound's record: the cartridge's distance steps ($80, $D0, $FF), each with
;	the sound's number (the 65816 lowers the two far steps' volume as the
;	cartridge's quieter effect records did).
macro d2sfxrecord(name, number)
	if <number> != 0
sx<name>:
	db $80
	db <number>
	db $D0
	db <number>
	db $FF
	db <number>
	endif
endmacro
