asar 1.90
;**********************************************************************
;*                                                                    *
;*                   P R O J E C T :   REALITY_ENGINE                 *
;*                                                                    *
;*              MUSIC DRIVER (the sound CPU's program)                *
;*                                                                    *
;**********************************************************************
;
;	Sculptured Software's SPC700 music driver of the cartridge, taken apart:
;	the cartridge's MUSIC_D.C (sound RAM $0700-$1EDF, 6112 bytes) as source,
;	with this port's changes (marked "this port").  tools/music/drvasm.py
;	assembles it (asar) and packs it for the ROM (tools/build.sh:
;	build/gen/MUSIC_D.C, which musicdrv.asm includes).
;
;	The 1995 cartridge and The Ultimate DOOM hold the same driver, byte for
;	byte.  It is stamped as Randy Linden's build for DOOM: in the 1995
;	cartridge the boot code that loads it is followed by "SNDDRVR", $01 $03,
;	"DOOM    ", "RANDYL" (The Ultimate DOOM dropped the stamp).  The DOOM-FX
;	source release has the SNES side only (musicdrv.a; its music.i calls
;	this the Sculptured Software music driver).
;
;	!ORIGINAL = 1 assembles the cartridge's driver byte for byte, without
;	this port's changes (drvasm.py --check: the same as the data set's
;	MUSIC_D.C).
;
;	Names: Sub_, L_ and D_ labels have their address in the cartridge's
;	driver; the other names, and all the notes, are this port's reading of
;	the code.  Every address inside the driver is a label here, also where
;	the code changes itself (the jumps of the song's commands, the track
;	pointer of SongByte) and in the DSP list's address of Init, so code can
;	be put in or taken out.  Fixed by what is outside: the driver starts at
;	$0700 (musicdrv.asm) and must end before $1EE0, where the modules load;
;	it has no room left.
;
;	THIS PORT'S CHANGES
;
;	The driver's main loop did one of each per pass: one queued command,
;	one song step, one voice update.  A pass takes most of a 20 ms tick as
;	it is: the voice update 13 ms, a song step 2 or more, the volume ramp 1.
;	And it waits in TurboLoop while the SNES sends a streamed sound's block,
;	2.4 ms each.  Every pass longer than a tick lost the ticks after the
;	first, so the music slowed down whenever sounds were streamed, by up to
;	a third while all four slots load.  And at a pass per tick a fight's
;	sound commands (four for a streamed sound) pile up in the queue of 32:
;	full, the driver does not answer, and sounds start late or find no free
;	slot.
;
;	  * The song keeps its tempo: the timer 1 ticks are counted and each
;	    gets its song step (Song).  A step that starts or ends a note is
;	    followed by a voice update before the next step, as in the driver's
;	    own order: the update frees the ended note's voice and keys the new
;	    note on (two such steps in a row lost notes: no voice for the second
;	    one's).  That update is made at once, tick or no tick, so the notes
;	    of a step made late do not wait for the next tick as well.  Steps
;	    without notes are made as they fall due.  With 8 ticks owed, further
;	    ones are dropped.
;	  * The two timers tick together, and the song's ticks are read again
;	    before a voice update.  In the driver's loop a tick that came
;	    between the two reads had its voice update before its step: the
;	    step 13 ms late, its notes keyed on a tick late (about a dozen times
;	    a minute).
;	  * A song's first step is made at once, as in the driver's loop.  It
;	    sets the song's tracks up and takes several ticks: those are dropped
;	    (the driver's loop made one step for them all).  Ticks from while no
;	    song runs are dropped.
;	  * All the queued commands are run (RunCommands), as passes with
;	    nothing else to do did anyway, a millisecond apart.
;
;	The voice update still runs once per pass, less often under load.  The
;	new code is where the loop's tick code was and where the driver image
;	had a leftover piece of its source text (Song).

	norom
	arch spc700

	!ORIGINAL ?= 0	; 1: the cartridge's driver, without this port's changes

;
;	>>>   THE SOUND CPU'S REGISTERS   <<<
;
	!TEST = $F0
	!CONTROL = $F1
	!DSPADDR = $F2
	!DSPDATA = $F3
	!CPUIO0 = $F4	; The SNES's ports
	!CPUIO1 = $F5
	!CPUIO2 = $F6
	!CPUIO3 = $F7
	!T0TARGET = $FA
	!T1TARGET = $FB
	!T2TARGET = $FC
	!T0OUT = $FD	; Timer 0: ticks since the last read (the voice update's)
	!T1OUT = $FE	; Timer 1 (the song's)
	!T2OUT = $FF	; Timer 2 (the volume ramp's)
;
;	>>>   VARIABLES (DIRECT PAGE)   <<<
;
	!Running = $07.1	; Started (DCOM_RUN)
	!SongOff = $07.4	; The song is stopped
	!QueueFull = $08.1	; 32 commands wait
	!Listening = $08.3	; Commands are taken from the ports
	!Tempo = $CB	; 0: a step on every tick; another value is added
	!TempoSum = $CC	;  up, and the step is made on the carry
	!Queued = $E8	; Commands in the queue
	!QueueIn = $E9	; Where the next one goes
	!QueueOut = $EA	; The next one to run
	!Serial = $EB	; The serial number of the last command taken
	if !ORIGINAL == 0
;	(this port: bytes the driver does not use, cleared with the rest by Init)
	!Owed = $ED	; Timer 1 ticks owed to the song
	!Note = $EE.0	; A step started or ended a note since the last voice update
	!Begun = $EE.7	; The song's first step is made
	endif

	org 0
	base $0700


;
;	* * * * * * *       START       * * * * * * *
;
;	The SNES uploads the driver to $0700 and starts it there (musicdrv.asm
;	_APUUploadRun0), again after every module it loads.
;
Start:
	clrp
	mov x,#$FF
	mov sp,x
	mov !T0TARGET,#$A0	; 50 ticks a second (8000 Hz / 160)
	mov !T1TARGET,#$A0	; The same
	mov !T2TARGET,#$20	; 2000 a second (64000 Hz / 32)
	mov !CONTROL,#$87
	call Init	; RAM, DSP registers
	mov $26,#$00
	mov $27,#$1F
	mov !CPUIO2,#$01
	set1 !Listening

;
;	* * * * * * *       THE MAIN LOOP       * * * * * * *
;
MainLoop:
	call TakeCommands	; Takes commands from the ports into its queue (as every poll does)
	if !ORIGINAL
	call RunCommand	; Runs ONE queued command
	else
	call RunCommands	; (this port) Every queued command
	endif
	bbc !Running,MainLoop	; Not started yet (DCOM_RUN)
	mov y,#$10
	call VolumeRamp	; The volume ramp
	if !ORIGINAL
	bbs !SongOff,.voices	; The song is stopped
	mov a,!T1OUT	; Timer 1 ticks since the last read (50 a second)
	beq .voices
	mov a,!Tempo	; The tempo
	beq .step
	clrc
	adc a,!TempoSum
	mov !TempoSum,a
	bcc .voices
.step:
	call SongStep	; ONE song step, whatever the count read
.voices:
	mov a,!T0OUT	; Timer 0, the same rate
	beq MainLoop
	call VoiceUpdate	; ONE voice update
	bra MainLoop
	else
;
;	(this port)
;
	call Song	; The song's steps
	mov a,!T0OUT	; Timer 0: a voice update is due,
	bne .update
	bbc !Note,MainLoop	;  or a step has started or ended a note
.update:
	call Song	; A tick that came between the two reads: its step first
	call VoiceUpdate	; One voice update
	clr1 !Note
	bra MainLoop
;
;	>>>   THE SONG STARTS OR ENDS A NOTE (this port)   <<<
;
NoteOnHook:
	set1 !Note
	jmp NoteOn
NoteOffHook:
	set1 !Note
	jmp NoteOff
	endif

;
;	* * * * * * *       THE VOLUME RAMP       * * * * * * *
;
;	When timer 2 has ticked: at most y steps of each of the 21 volume
;	registers towards its value at $0228+x.  a: how many are not there yet
;	(1 without a tick).
;
VolumeRamp:
	mov a,!T2OUT
	bne L_0751
	mov a,#$01
	ret

L_0751:
	mov $3D,y
	mov $3C,#$00
	mov x,#$14
L_0758:
	mov a,!CPUIO2
	beq L_075F
	call TakeCommands
L_075F:
	mov y,$3D
	mov a,RampRegs+x
	mov !DSPADDR,a
	mov a,$0228+x
	mov $3E,!DSPDATA
L_076C:
	cmp a,$3E
	beq L_077F
	bcs L_077B
	dec $3E
L_0774:
	dec y
	bne L_076C
	inc $3C
	bra L_077F

L_077B:
	inc $3E
	bra L_0774

L_077F:
	mov !DSPDATA,$3E
	dec x
	bpl L_0758
	mov a,$3C
	ret

;
;	* * * * * * *       BACK TO THE LOADER       * * * * * * *
;
;	DCOM_RELOAD (and command $48): the sound is stopped, and the IPL ROM
;	takes the SNES's next upload.
;
Cmd_48:
	set1 $08.7
	bra L_078E

Cmd_RELOAD:
	clr1 $08.7
L_078E:
	clr1 !Listening
	mov y,#$80
	call Cmd_STOP_SOUND
	call Sub_10D1
	mov !DSPADDR,#$6C
	mov !DSPDATA,#$3F
	bbs $08.7,L_07AD
	mov x,#$00	; The boot code's loader, from its copy at $FE80,
L_07A3:
	mov a,$FE80+x	;  back into the direct page
	mov (x+),a
	cmp x,#$61
	bcc L_07A3
	pcall $C0	; The IPL ROM's loader: the next upload, then its jump (to Start)
L_07AD:
	jmp Start

;
;	* * * * * * *       TABLES       * * * * * * *
;
D_07B0:
	db $FF,$D6,$A0,$80,$6B,$50,$40,$36
	db $28,$20,$1B,$14,$10,$0E,$0B,$08
	db $06,$05,$04,$03,$02,$01

D_07C6:
	db $1D,$1C,$1B,$1A,$19,$18,$17,$16
	db $15,$14,$13,$12,$11,$10,$0F,$0E
	db $0D,$0C,$0A,$09,$06,$00

D_07DC:
	db $08,$18,$28,$38,$48,$58,$68,$78

D_07E4:
	db $07,$17,$27,$37,$47,$57,$67,$77

D_07EC:
	db $04,$14,$24,$34,$44,$54,$64,$74

D_07F4:
	db $02,$12,$22,$32,$42,$52,$62,$72

;	The 21 volume registers of the ramp: VOL(L) and VOL(R) of the 8 voices,
;	EVOL(L), EVOL(R), EFB, MVOL(L), MVOL(R)
RampRegs:
	db $00,$10,$20,$30,$40,$50,$60,$70
	db $01,$11,$21,$31,$41,$51,$61,$71
	db $2C,$3C,$0D,$0C,$1C

;	1 << voice
VoiceBits:
	db $01,$02,$04,$08,$10,$20,$40,$80

;	All but the voice's bit
VoiceMasks:
	db $FE,$FD,$FB,$F7,$EF,$DF,$BF,$7F

D_0821:
	db $7D,$2C,$3C,$0D,$0F,$1F,$2F,$3F
	db $4F,$5F,$6F,$7F

;
;	* * * * * * *       THE VOICE UPDATE       * * * * * * *
;
;	Envelopes, pitch, volume, key on.
;
VoiceUpdate:
	call TakeCommands
	mov $47,#$00
	mov $59,#$00
	mov !DSPADDR,#$7C
	mov a,!DSPDATA
	and a,$5C
	mov $56,a
	mov !DSPDATA,#$00
	mov x,#$07
L_0844:
	call TakeCommands
	mov $2A,x
	mov a,x
	clrc
	adc a,#$10
	mov $2F,a
	mov a,VoiceBits+x
	mov $48,a
	eor a,#$FF
	mov $49,a
	mov a,$65+x
	mov $4B,a
	set1 $08.5
	bbs $4B.1,L_0867
	mov a,$FCEC+x
	jmp L_0875

L_0867:
	mov y,$2F
	mov a,$04E3+y
	bne L_0870
	clr1 $08.5
L_0870:
	call Sub_1260
	mov x,$2A
L_0875:
	cmp a,$FCF4+x
	bne L_0887
	call Sub_141E
	mov a,$61
	and a,$5A
	and a,$48
	bne L_08C8
	bra L_08CB

L_0887:
	mov $FCF4+x,a
	or $47,$48
	call Sub_141E
	mov a,x
	asl a
	mov x,a
	mov a,$0104
	mov $014B+x,a
	mov a,$0105
	mov $014C+x,a
	mov x,$2A
	mov a,$62
	and a,#$20
	beq L_08AC
	and $57,$49
	bra L_08AF

L_08AC:
	or $57,$48
L_08AF:
	bbc $08.5,L_08BD
	mov a,$62
	and a,#$40
	beq L_08BD
	or $61,$48
	bra L_08C0

L_08BD:
	and $61,$49
L_08C0:
	mov a,$61
	or a,$5A
	and a,$48
	beq L_08CB
L_08C8:
	or $59,$48
L_08CB:
	dec x
	bmi L_08D1
	jmp L_0844

L_08D1:
	mov a,$5A
	and a,$57
	or a,$58
	mov $58,a
	and a,$58
	or a,$59
	mov $5B,a
	mov !DSPADDR,#$5C
	mov !DSPDATA,a
	mov x,#$07
L_08E6:
	call TakeCommands
	mov $2A,x
	mov a,VoiceBits+x
	mov $48,a
	mov a,x
	clrc
	adc a,#$18
	mov $2F,a
	mov a,$03A2
	bne L_090D
	mov a,$65+x
	mov $4B,a
	bbs $4B.3,L_0908
	mov a,$FCE4+x
	jmp L_090D

L_0908:
	call Sub_1260
	mov x,$2A
L_090D:
	clrc
	adc a,$039A+x
	bmi L_0919
	bvs L_0919
	cmp a,#$65
	bmi L_0924
L_0919:
	mov a,$039A+x
	bmi L_0922
	mov a,#$64
	bra L_0924

L_0922:
	mov a,#$00
L_0924:
	mov y,a
	mov a,$0143+x
	mov $3E,a
	mul ya
	mov x,#$64
	div ya,x
	mov x,$2A
	bbc $4B.3,L_0947
	mov $3C,a
	push y
	mov y,$2F
	mov a,$03C3+y
	pop y
	bne L_0942
	mov a,$3C
	bra L_0947

L_0942:
	mov a,$3E
	setc
	sbc a,$3C
L_0947:
	mov $3C,a
	mov $0228+x,a
	mov a,$3E
	setc
	sbc a,$3C
	mov $0230+x,a
	dec x
	bmi L_095A
	jmp L_08E6

L_095A:
	mov x,#$07
L_095C:
	call TakeCommands
	mov $2A,x
	mov a,x
	clrc
	adc a,#$08
	mov $2F,a
	mov a,$65+x
	mov $4B,a
	mov a,x
	asl a
	mov x,a
	mov a,$FCD5+x
	mov $46,a
	mov a,$FCD4+x
	mov $45,a
	bbc $4B.2,L_0990
	push x
	set1 $08.2
	call Sub_1260
	clr1 $08.2
	pop x
	addw ya,$45
	setc
	sbc a,#$B0
	mov $45,a
	mov a,y
	sbc a,#$04
	mov $46,a
L_0990:
	mov a,$014C+x
	mov y,a
	mov a,$014B+x
	addw ya,$45
	movw $3C,ya
	mov y,$D9+x
	mov a,$D8+x
	addw ya,$3C
	bbs $4B.6,L_09A7
	call Sub_14A0
L_09A7:
	movw $3C,ya
	mov a,$2A
	asl a
	mov x,a
	mov a,$015C+x
	mov y,a
	mov a,$015B+x
	addw ya,$3C
	mov x,$2A
	mov $0133+x,a
	mov a,y
	mov $013B+x,a
	dec x
	bpl L_095C
	mov !DSPADDR,#$5C
	mov !DSPDATA,#$00
	mov x,#$07
L_09CA:
	call TakeCommands
	mov $2A,x
	mov a,x
	clrc
	adc a,#$00
	mov $2F,a
	mov a,VoiceBits+x
	mov $48,a
	eor a,#$FF
	mov $49,a
	mov a,$65+x
	mov $4B,a
	bbs $4B.0,L_09EC
	mov a,$0123+x
	mov y,a
	jmp L_09F9

L_09EC:
	call Sub_1260
	mov y,a
	mov x,$2A
	bbc $07.5,L_09F9
	mov a,#$00
	mov $6D+x,a
L_09F9:
	mov a,#$80
	cbne $6D+x,L_0A02
	mov a,$5E
	bra L_0A04

L_0A02:
	mov a,$5D
L_0A04:
	mul ya
	mov a,$0392+x
	mul ya
	mov a,y
	mov $012B+x,a
	mov $3B,#$C0
	mov a,D_07DC+x
	mov !DSPADDR,a
	mov a,y
	setc
	sbc a,!DSPDATA
	bcs L_0A21
	mov $3B,#$80
	eor a,#$FF
	inc a
L_0A21:
	mov $40,a
	mov a,$48
	and a,$55
	bne L_0A2F
	mov a,$54
	and a,$48
	bne L_0A52
L_0A2F:
	mov a,$40
	lsr a
	bne L_0A3C
	cmp y,#$00
	bne L_0A3C
	mov a,#$82
	bra L_0A4A

L_0A3C:
	mov y,#$15
L_0A3E:
	cmp a,D_07B0+y
	bcc L_0A45
	dbnz y,L_0A3E
L_0A45:
	mov a,D_07C6+y
	or a,$3B
L_0A4A:
	cmp a,$FCCC+x
	beq L_0A90
	mov y,a
	bra L_0A69

L_0A52:
	mov $3B,#$00
	mov a,$40
	cmp a,#$60
	bcc L_0A69
	cmp y,#$60
	bcc L_0A63
	mov y,#$DF
	bra L_0A69

L_0A63:
	cmp y,#$20
	bcs L_0A69
	mov y,#$9E
L_0A69:
	and $54,$49
	mov a,RampRegs+x
	mov !DSPADDR,a
	mov a,$0228+x
	push a
	mov a,$48
	and a,$55
	pop a
	bne L_0A85
	mov !DSPDATA,a
	inc !DSPADDR
	mov a,$0230+x
	mov !DSPDATA,a
L_0A85:
	mov a,D_07E4+x
	mov !DSPADDR,a
	mov !DSPDATA,y
	mov a,y
	mov $FCCC+x,a
L_0A90:
	mov a,D_07F4+x
	mov !DSPADDR,a
	mov y,a
	mov a,$0133+x
	mov !DSPDATA,a
	inc y
	mov !DSPADDR,y
	mov a,$013B+x
	mov !DSPDATA,a
	dec x
	bmi L_0AA9
	jmp L_09CA

L_0AA9:
	mov !DSPADDR,#$4C
	mov !DSPDATA,$5B
	mov a,$5B
	eor a,#$FF
	mov $5C,a
	and $56,$5C
	and $58,$5C
	mov $5A,#$00
	call TakeCommands
	mov y,#$07
	mov x,#$0E
L_0AC5:
	call TakeCommands
	mov a,$006D+y
	beq L_0AFE
	mov a,$0065+y
	mov $4B,a
	bbc $4B.7,L_0ADC
	mov a,VoiceBits+y
	and a,$56
	bne L_0AF9
L_0ADC:
	mov a,$006D+y
	cmp a,#$80
	bne L_0AFE
	mov a,$0246+y
	and a,#$02
	bne L_0AFE
	dec $76+x
	mov a,$76+x
	cbne $05,L_0AF3
	dec $77+x
L_0AF3:
	mov a,$76+x
	or a,$77+x
	bne L_0AFE
L_0AF9:
	mov a,#$80
	call NoteOff
L_0AFE:
	dec x
	dec x
	dec y
	bpl L_0AC5
	call TakeCommands
	mov y,$0243
	beq L_0B5F
	dbnz $CD,L_0B5F
	mov $CD,y
	mov a,$023B
	mov x,$CE
	bmi L_0B24
	clrc
	adc a,$CF
	bcs L_0B20
	cmp a,#$7F
	bcc L_0B32
L_0B20:
	mov a,#$7F
	bra L_0B2D

L_0B24:
	setc
	sbc a,$CF
	beq L_0B2D
	bcs L_0B32
	mov a,#$00
L_0B2D:
	mov y,#$00
	mov $0243,y
L_0B32:
	mov x,a
	cmp a,$0244
	bcc L_0B3B
	mov a,$0244
L_0B3B:
	mov $0238,a
	mov a,x
	mov $023B,a
	mov $023C,a
	cmp a,$0245
	bcc L_0B4D
	mov a,$0245
L_0B4D:
	mov $0239,a
	mov a,$0243
	bne L_0B5F
	mov1 c,$0007.2
	bcc L_0B5F
	mov y,#$80
	jmp Cmd_STOP_SOUND

L_0B5F:
	ret

;
;	* * * * * * *       A QUEUED COMMAND       * * * * * * *
;
;	Runs one queued command.
;
RunCommand:
	clr1 !QueueFull
	mov a,!Queued
	beq L_0B95
	dec a
	mov !Queued,a
	mov x,!QueueOut
	mov a,QueueCommand+x
	and a,#$FE
	mov $32,a
	mov a,QueueParam1+x
	mov $33,a
	mov a,QueueParam2+x
	mov $34,a
	inc x
	cmp x,#$20
	bne L_0B83
	mov x,#$00
L_0B83:
	mov !QueueOut,x
	mov a,$32
	mov x,a
	and a,#$FE
	cmp x,#$4D
	bcs L_0B95
	mov a,$33
	mov y,$34
	call Sub_0B96	; The command's handler (a, y: its parameters)
L_0B95:
	ret

Sub_0B96:
	jmp (CommandTable+x)

;
;	* * * * * * *       THE PORTS' COMMANDS       * * * * * * *
;
;	Command $0C: three bytes of the sound RAM into the ports.
;
Cmd_0C:
	push y
	push x
	movw ya,!CPUIO0
	movw $1A,ya
	mov x,!CPUIO2
	mov !CONTROL,#$B7
	mov y,#$00
	mov a,($1A)+y
	mov !CPUIO0,a
	inc y
	mov a,($1A)+y
	mov !CPUIO1,a
	inc y
	mov a,($1A)+y
	mov !CPUIO3,a
	mov !CPUIO2,x
	pop x
	pop y
	pop a
	ret

;
;	>>>   TAKE A COMMAND FROM THE PORTS   <<<
;
;	Polled from everywhere.  Port 2 holds the SNES's serial number (answered
;	with the same number), port 3 the command, ports 0 and 1 its parameters.
;
TakeCommands:
	bbc !Listening,L_0BE5
	cmp !CPUIO2,$03
	beq L_0BE5
	cmp !CPUIO2,!Serial
	beq L_0BE5
	push a
	mov a,!CPUIO2
	beq L_0BE4
	cbne !CPUIO2,L_0BE4
	mov a,!CPUIO3
	cmp a,#$22	; DCOM_SLOW_BLAST: a streamed sound's blocks
	beq TurboLoop
	bbs !QueueFull,L_0BE4
	mov !Serial,!CPUIO2
	bra L_0BE6

;	(not reached)
	mov a,!CPUIO2
	mov !CONTROL,#$B7
	mov !CPUIO2,a
L_0BE4:
	pop a
L_0BE5:
	ret

L_0BE6:
	cmp a,#$0C	; Command $0C: at once
	beq Cmd_0C
	cmp a,#$48	; Command $48: at once
	bne L_0BF1
	jmp Cmd_48

L_0BF1:
	cmp a,#$0E	; DCOM_RELOAD: at once
	bne L_0BF8
	jmp Cmd_RELOAD

L_0BF8:
	cmp a,#$02	; DCOM_RUN: at once
	bne L_0C11
	push x
	push y
	mov a,!CPUIO2
	mov !CONTROL,#$B7
	push a
	clr1 !Listening
	call Cmd_RUN
	set1 !Listening
	pop a
	mov !CPUIO2,a
	pop y
	bra L_0C3C

L_0C11:
	push x	; The others into the queue
	mov x,!QueueIn
	mov QueueCommand+x,a
	mov a,!CPUIO0
	mov QueueParam1+x,a
	mov a,!CPUIO1
	mov QueueParam2+x,a
	mov a,!CPUIO2
	mov !CONTROL,#$B7
	mov !CPUIO2,a
	inc x
	cmp x,#$20
	bne L_0C2F
	mov x,#$00
L_0C2F:
	mov !QueueIn,x
	mov a,!Queued
	inc a
	mov !Queued,a
	cmp a,#$20	; The queue is full: no more are taken
	bne L_0C3C
	set1 !QueueFull
L_0C3C:
	pop x
	pop a
	jmp TakeCommands

;	(not reached)
	ret

;
;	>>>   DCOM_SLOW_BLAST: A STREAMED SOUND'S BLOCKS   <<<
;
;	The address comes in ports 0 and 1, then three bytes at a time in ports
;	0, 1 and 3.  A serial number with bit 7 brings the next address; an
;	address below $0100 ends it.  The driver does nothing else meanwhile.
;
TurboLoop:
	push y
	push x
	mov !Serial,!CPUIO2
L_0C47:
	movw ya,!CPUIO0
	movw $1A,ya
	mov x,!CPUIO2
	mov !CPUIO2,x
	cmp y,#$00
	beq L_0C70
	mov y,#$00
L_0C55:
	cmp x,!CPUIO2
	beq L_0C55
	mov a,!CPUIO0
	mov ($1A)+y,a
	mov a,!CPUIO1
	inc y
	mov ($1A)+y,a
	mov a,!CPUIO3
	mov x,!CPUIO2
	bmi L_0C47
	mov !CPUIO2,x
	inc y
	mov ($1A)+y,a
	inc y
	bra L_0C55

L_0C70:
	mov a,!CPUIO2
	mov !CONTROL,#$B7
	mov !CPUIO2,a
	pop x
	pop y
	pop a
	jmp TakeCommands

;	(not reached)
	ret

;
;	* * * * * * *       THE COMMANDS       * * * * * * *
;
;	a, y: the command's parameters (CommandTable).
;
Cmd_RUN:
	call Sub_10F6
	call Sub_10EC
	set1 !Running
	ret

Cmd_16:
	mov $03A2,a
	ret

Cmd_14:
	mov a,#$00
	mov $0243,a
	ret

Cmd_FADEIN:
	mov x,#$01
	clr1 $07.2
	bra L_0C99

L_0C97:
	mov x,#$FF
L_0C99:
	mov $0243,a
	mov $CD,a
	mov $CF,y
	mov $CE,x
	ret

Cmd_08:
	push a
	mov a,y
	and a,#$7F
	mov $023E,a
	pop a
	clr1 $08.4
	bra L_0CB4

Cmd_26:
	mov $0240,y

Cmd_START_EFFECT:
	set1 $08.4
L_0CB4:
	jmp L_0D4A

Cmd_START_SONG:
	call Sub_1C90
	mov a,$1EFC
	mov $068B,a
	mov a,$1EFD
	mov $068C,a
	or a,$068B
	beq L_0CEB
L_0CCB:
	call SongStep
	mov a,$068B
	setc
	sbc a,#$01
	mov $068B,a
	mov a,$068C
	sbc a,#$00
	mov $068C,a
	bcs L_0CCB
	mov x,#$07
	mov a,#$00
L_0CE5:
	mov $0143+x,a
	dec x
	bpl L_0CE5
L_0CEB:
	ret

;	DCOM_STOP_SONG
StopSong:
	mov y,#$FF

Cmd_STOP_SOUND:
	mov x,#$07
	cmp y,#$80
	beq L_0CF8
	cmp y,#$FF
	bne L_0D00
L_0CF8:
	set1 !SongOff
	mov $87,#$00
	mov $0C,#$FF
L_0D00:
	mov $75,a
L_0D02:
	cmp y,#$80
	beq L_0D21
	mov a,$D0+x
	cmp a,#$FF
	beq L_0D3C
	cmp a,#$00
	bpl L_0D16
	cmp y,#$FF
	beq L_0D21
	bra L_0D3C

L_0D16:
	cmp y,#$00
	bne L_0D21
	mov a,$011B+x
	cmp a,$75
	bne L_0D3C
L_0D21:
	mov a,D_07E4+x
	mov !DSPADDR,a
	mov !DSPDATA,#$9F
	mov a,D_07EC+x
	mov a,#$00
	mov $0123+x,a
	mov $6D+x,a
	mov $65+x,a
	mov a,VoiceBits+x
	or a,$5A
	mov $5A,a
L_0D3C:
	dec x
	bpl L_0D02
	ret

Cmd_10:
	clr1 $07.2
	jmp L_0C97

Cmd_FADE_AND_STOP:
	set1 $07.2
	jmp L_0C97

L_0D4A:
	mov y,#$0E
	mov $75,a
	call Sub_0FFF
	movw $24,ya
	mov y,#$00
	mov a,($24)+y
	mov $50,a
	incw $24
L_0D5B:
	mov y,#$07
	mov a,($24)+y
	and a,$0C
	mov $51,a
	mov y,#$06
	mov a,($24)+y
	mov $52,a
	mov $53,#$80
	mov x,#$07
	call Sub_0E25
	bpl L_0D76
	jmp L_0DF7

L_0D76:
	bbs $08.4,L_0D80
	mov a,#$02
	or a,$0246+x
	bra L_0D85

L_0D80:
	mov a,#$FD
	and a,$0246+x
L_0D85:
	mov $0246+x,a
	mov a,#$80
	mov $6D+x,a
	mov a,$023E
	mov $D0+x,a
	mov a,$023F
	mov $0392+x,a
	mov a,$0240
	mov $039A+x,a
	mov a,$038E
	mov $0F,a
	mov a,$0390
	mov $0E,a
	mov a,$038F
	mov $10,a
	mov a,$0391
	mov $11,a
	mov a,x
	asl a
	mov y,a
	mov a,#$00
	mov $015B+y,a
	mov $015C+y,a
	mov $023D,a
	mov a,$0241
	mov $00D8+y,a
	mov a,$0242
	mov $00D9+y,a
	mov a,$75
	mov $011B+x,a
	mov y,#$02
	mov a,($24)+y
	mov $4C,a
	inc y
	mov a,($24)+y
	mov $4D,a
	mov y,#$04
	mov a,($24)+y
	mov $4E,a
	inc y
	mov a,($24)+y
	mov $4F,a
	mov y,#$01
	mov a,($24)+y
	push a
	mov y,#$00
	mov a,($24)+y
	set1 $07.0
	pop y
	clr1 $07.3
	call NoteOn
L_0DF7:
	clrc
	adc $24,#$08
	bcc L_0DFF
	inc $25
L_0DFF:
	dec $50
	beq L_0E06
	jmp L_0D5B

L_0E06:
	mov a,#$00
	mov $023E,a
	mov $0241,a
	mov $0242,a
	mov $0240,a
	mov $038E,a
	mov $0390,a
	mov $038F,a
	mov $0391,a
	dec a
	mov $023F,a
	ret

Sub_0E25:
	mov $0B,#$01
	bbs $09.0,Sub_0E2E
	mov $0B,#$00

Sub_0E2E:
	bbs $0B.4,L_0E8B
	mov y,#$07
	mov $3C,#$FF
	mov $3D,#$FF
	bbc $0B.3,L_0E44
	cmp x,#$08
	bcs L_0E8B
	mov y,#$00
	bra L_0E4D

L_0E44:
	call TakeCommands
	mov a,$53
	and a,$51
	beq L_0E6C
L_0E4D:
	mov a,$6D+x
	beq L_0E92
	mov a,$52
	bbs $0B.0,L_0E5C
	cmp a,$12+x
	bcs L_0E92
	bra L_0E6C

L_0E5C:
	cmp a,$12+x
	beq L_0E6C
	bcc L_0E6C
	mov a,$12+x
	cmp a,$3D
	bcs L_0E6C
	mov $3D,a
	mov $3C,x
L_0E6C:
	bbc $0B.2,L_0E7B
	asl $53
	bne L_0E78
	mov $53,#$01
	mov x,#$FF
L_0E78:
	inc x
	bra L_0E85

L_0E7B:
	lsr $53
	bne L_0E84
	mov $53,#$80
	mov x,#$08
L_0E84:
	dec x
L_0E85:
	dec y
	bpl L_0E44
	bbs $0B.0,L_0E8E
L_0E8B:
	mov a,#$FF
	ret

L_0E8E:
	mov x,$3C
	bmi L_0E8B
L_0E92:
	bbc $0B.1,L_0E99
	mov a,$6D+x
	bne L_0E8B
L_0E99:
	mov a,$52
	mov $12+x,a
	mov a,#$00
	ret

;
;	>>>   A NOTE'S START: A VOICE ALLOCATED AND SET UP   <<<
;
NoteOn:
	mov $2A,x
	mov $4A,x
	push a
	mov a,$0246+x
	and a,#$FE
	mov $0246+x,a
	bbs $07.3,L_0EB8
	mov a,D_07E4+x
	mov !DSPADDR,a
	mov !DSPDATA,#$9F
L_0EB8:
	mov a,y
	mov $0143+x,a
	mov a,x
	asl a
	mov x,a
	mov a,$4E
	mov $FCD4+x,a
	mov a,$4F
	mov $FCD5+x,a
	mov a,$4C
	mov $76+x,a
	mov a,$4D
	mov $77+x,a
	pop a
	mov y,#$02
	call Sub_0FFF
	movw $22,ya
	mov x,$4A
	mov a,VoiceBits+x
	mov $63,a
	eor a,#$FF
	mov $64,a
	mov a,$55
	bbs $07.3,L_0EEE
	and a,VoiceMasks+x
	bra L_0EF1

L_0EEE:
	or a,VoiceBits+x
L_0EF1:
	mov $55,a
	mov y,#$00
	mov a,($22)+y
	mov $65+x,a
	mov $4B,a
	mov !DSPADDR,#$2D
	and a,#$20
	beq L_0F07
	or !DSPDATA,$63
	bra L_0F0A

L_0F07:
	and !DSPDATA,$64
L_0F0A:
	bbs $07.3,L_0F5D
	bcs L_0F5D
	bbc $4B.4,L_0F57
	bbc $08.0,L_0F1A
	mov a,$0106
	bra L_0F1E

L_0F1A:
	mov y,#$05
	mov a,($22)+y
L_0F1E:
	mov y,#$0C
	call Sub_0FFF
	mov y,#$00
L_0F25:
	mov a,D_0821+y
	mov !DSPADDR,a
	mov a,($2B)+y
	cmp y,#$01
	beq L_0F38
	cmp y,#$03
	beq L_0F43
	cmp y,#$02
	bne L_0F48
L_0F38:
	mov $0243+y,a
	cmp a,$023B
	bcc L_0F43
	mov a,$023B
L_0F43:
	mov $0237+y,a
	bra L_0F4A

L_0F48:
	mov !DSPDATA,a
L_0F4A:
	inc y
	cmp y,#$0C
	bcc L_0F25
	mov !DSPADDR,#$4D
	or !DSPDATA,$63
	bra L_0F5D

L_0F57:
	mov !DSPADDR,#$4D
	and !DSPDATA,$64
L_0F5D:
	mov a,$4A
	clrc
	adc a,#$00
	mov $2F,a
	mov y,#$01
	mov a,($22)+y
	bbs $4B.0,L_0F73
	mov x,$4A
	mov $0123+x,a
	jmp L_0F7E

L_0F73:
	mov y,#$04
	call Sub_0FFF
	mov $0D,$0F
	call Sub_1190
L_0F7E:
	mov a,$4A
	clrc
	adc a,#$08
	mov $2F,a
	bbc $4B.2,L_0F9B
	mov y,#$03
	mov a,($22)+y
	mov y,#$06
	call Sub_0FFF
	mov $0D,$10
	set1 $08.2
	call Sub_1190
	clr1 $08.2
L_0F9B:
	mov a,$4A
	clrc
	adc a,#$18
	mov $2F,a
	bbs $07.3,L_0FFC
	mov y,#$04
	mov a,($22)+y
	bbs $4B.3,L_0FB4
	mov x,$4A
	mov $FCE4+x,a
	jmp L_0FD5

L_0FB4:
	mov y,#$08
	call Sub_0FFF
	mov $0D,$11
	call Sub_1190
	mov y,$2F
	mov a,$04E3+y
	beq L_0FD0
	mov a,$03C3+y
	bne L_0FD0
	mov a,#$FF
	jmp L_0FD2

L_0FD0:
	mov a,#$00
L_0FD2:
	mov $03C3+y,a
L_0FD5:
	mov a,$4A
	clrc
	adc a,#$10
	mov $2F,a
	mov y,#$02
	mov a,($22)+y
	bbs $4B.1,L_0FEB
	mov x,$4A
	mov $FCEC+x,a
	jmp L_0FF6

L_0FEB:
	mov y,#$0A
	call Sub_0FFF
	mov $0D,$0E
	call Sub_1190
L_0FF6:
	or $5A,$63
	or $54,$63
L_0FFC:
	clr1 $07.3
	ret

Sub_0FFF:
	call TakeCommands
	mov $21,#$00
	asl a
	rol $21
	clrc
	adc a,$1EE0+y
	mov $20,a
	mov a,$21
	adc a,$1EE1+y
	mov $21,a
	mov y,#$01
	mov a,($20)+y
	mov $2C,a
	dec y
	mov a,($20)+y
	mov $2B,a
	mov y,$2C
	ret

;
;	* * * * * * *       THE COMMAND QUEUE       * * * * * * *
;
;	32 commands with their two parameters (QueueIn, QueueOut, Queued).  The
;	driver image has pieces of its source text in this room.
;
QueueCommand:
	db "CurStereoPan+X,A",$0D,$0A
	db "           dec"

QueueParam1:
	db " A",$0D,$0A
	db "           mov PlayChan+X,A",$0D

QueueParam2:
	db $0A
	db "           mov PlayCurVelocity+"

;
;	* * * * * * *       INITIALIZE       * * * * * * *
;
Init:
	call Sub_10D1
	mov x,#DspInit&$FF	; The DSP registers' first values
	mov y,#DspInit>>8
	call DspWrites
	mov a,#$00
	mov x,a
	mov y,a
L_1091:
	mov $0100+x,a
	mov (x+),a
	cmp x,#$F0
	bcc L_1091
	mov x,a
L_109A:
	mov $0200+x,a
	mov $0300+x,a
	mov $0400+x,a
	mov $0500+x,a
	mov $0600+x,a
	mov $FC00+x,a
	mov $FD00+x,a
	mov $FF00+x,a
	inc x
	bne L_109A
	mov a,#$FF
	mov $56,a
	mov $58,a
	mov $61,a
	mov $57,a
	mov $5C,a
	mov $5D,a
	mov $5E,a
	mov $023F,a
	mov $05,a
	mov $06,a
	mov $0C,a
	set1 !SongOff
	ret

Sub_10D1:
	mov x,#$14
	mov a,#$00
L_10D5:
	mov $0228+x,a
	dec x
	bpl L_10D5
L_10DB:
	mov $3C,#$10
	mov y,#$10
	call VolumeRamp
	cmp a,#$00
	beq L_10EB
	dec $3C
	bne L_10DB
L_10EB:
	ret

Sub_10EC:
	mov a,#$7F
	mov $023B,a
	mov $023C,a
	bra L_10DB

Sub_10F6:
	mov a,$1EE1	; The common module's header: the echo buffer's page
	mov !DSPADDR,#$6D
	mov !DSPDATA,a
	cmp a,#$FF
	beq L_111D
	mov $01,a
	mov a,#$00
	mov y,a
	mov $00,a
L_1109:
	mov ($00)+y,a
	dbnz y,L_1109
	inc $01
	cmp $01,#$FC
	bne L_1109
	mov !DSPADDR,#$6C
	mov a,#$DF
	and a,!DSPDATA
	mov !DSPDATA,a
L_111D:
	ret

;
;	>>>   DSP REGISTERS FROM A LIST (x, y: ITS ADDRESS)   <<<
;
DspWrites:
	mov $00,x
	mov $01,y
	mov y,#$00
L_1124:
	mov a,($00)+y
	cmp a,#$FF
	beq L_1134
	mov !DSPADDR,a
	inc y
	mov a,($00)+y
	mov !DSPDATA,a
	inc y
	bne L_1124
L_1134:
	ret

;	Register, value pairs for DspWrites; $FF ends the list
DspInit:
	db $3D,$00,$4D,$00,$0D,$00,$7D,$00
	db $0F,$00,$1F,$00,$2F,$00,$3F,$00
	db $4F,$00,$5F,$00,$6F,$00,$7F,$00
	db $6D,$FF,$2C,$00,$3C,$00,$0C,$00
	db $1C,$00,$5D,$02,$5C,$00,$2D,$00
	db $04,$08,$14,$08,$24,$08,$34,$08
	db $44,$08,$54,$08,$64,$08,$74,$08
	db $07,$00,$17,$00,$27,$00,$37,$00
	db $47,$00,$57,$00,$67,$00,$77,$00
	db $05,$00,$15,$00,$25,$00,$35,$00
	db $45,$00,$55,$00,$65,$00,$75,$00
	db $7C,$00,$FF

Sub_1190:
	call TakeCommands
	mov x,$2F
	mov y,#$07
	mov a,($2B)+y
	mov $04E3+x,a
	dec y
	dec y
	mov a,($2B)+y
	mov $0403+x,a
	dec y
	mov a,($2B)+y
	mov $04C3+x,a
	dec y
	mov a,($2B)+y
	mov $0423+x,a
	dec y
	mov a,($2B)+y
	mov $0443+x,a
	dec y
	mov a,($2B)+y
	mov $0483+x,a
	dec y
	mov a,($2B)+y
	mov $0463+x,a
	mov y,$2F
	mov a,$2B
	clrc
	adc a,#$08
	mov $0543+y,a
	mov a,$2C
	adc a,#$00
	mov $0563+y,a
	mov a,$0423+y
	mov x,#$00
	mov y,$0D
	beq L_11FE
	mul ya
	mov $3C,y
	mov $3D,a
	mov x,#$05
L_11E2:
	lsr $3C
	ror a
	dec x
	bne L_11E2
	mov y,$3C
	cmp y,#$00
	bne L_11F6
	cmp a,#$00
	beq L_11FC
	mov x,$3D
	bra L_11FE

L_11F6:
	mov x,#$01
	mov a,#$FF
	bra L_11FE

L_11FC:
	mov x,a
	inc a
L_11FE:
	mov y,$2F
	mov $0423+y,a
	mov a,x
	eor a,#$FF
	or a,#$E0
	mov $03A3+y,a
	mov a,#$FF
	mov $03E3+y,a
	call TakeCommands
	mov x,a
	mov a,$0443+y
	mov y,a
	mov a,x
	mul ya
	movw $43,ya
	bbs $07.0,L_1225
	movw ya,$05
	movw $43,ya
	bra L_122F

L_1225:
	movw ya,$4C
	subw ya,$43
	bcs L_122D
	movw ya,$4C
L_122D:
	mov $44,y
L_122F:
	mov y,$2F
	mov $0583+y,a
	mov a,$44
	mov $05A3+y,a
	mov a,$0423+y
	inc a
	bne L_1240
	dec a
L_1240:
	mov $0503+y,a
	cmp a,#$03
	bcs L_124C
	mov a,#$00
	mov $04C3+y,a
L_124C:
	mov a,#$01
	mov $04A3+y,a
	dec a
	mov $0523+y,a
	mov $FF44+y,a
	mov $FF64+y,a
	mov $39,a
	jmp L_1332

Sub_1260:
	mov y,$2F
	clr1 $07.5
	mov a,$04C3+y
	mov $39,a
	mov a,$04A3+y
	beq L_12B0
	mov a,$03A3+y
	clrc
	adc a,$03E3+y
	mov $03E3+y,a
	bcc L_1292
	mov a,$0503+y
	mov $3A,a
	beq L_1284
	dec a
	bne L_1287
L_1284:
	mov a,$0423+y
L_1287:
	mov $0503+y,a
	cmp $3A,#$02
	bcc L_1297
L_128F:
	jmp L_1332

L_1292:
	mov $39,#$00
	bra L_128F

L_1297:
	mov y,$2F
	mov a,$0523+y
	inc a
	cmp a,$0403+y
	bcc L_12BD
	dec a
	cmp a,$0483+y
	bne L_12AB
	jmp L_132C

L_12AB:
	mov a,#$00
	mov $04A3+y,a
L_12B0:
	set1 $07.5
	mov a,$FF24+y
	push a
	mov a,$FF04+y
	pop y
	jmp L_13E3

L_12BD:
	mov $0523+y,a
	mov a,$05A3+y
	or a,$0583+y
	beq L_1332
	mov x,$2A
	mov a,$0246+x
	and a,#$02
	beq L_12F5
	mov a,#$01
	cmp a,$6D+x
	bne L_12DA
	bbs !SongOff,L_12E3
L_12DA:
	mov y,$2A
	mov a,$0246+y
	and a,#$01
	beq L_1320
L_12E3:
	mov a,#$00
	mov $0076+y,a
	mov $0077+y,a
	mov y,$2F
	mov $0583+y,a
	mov $05A3+y,a
	bra L_1316

L_12F5:
	mov a,$0583+y
	setc
	sbc a,$0423+y
	mov $0583+y,a
	mov $43,a
	mov a,$05A3+y
	sbc a,#$00
	bcs L_130F
	mov a,#$00
	mov $0583+y,a
	mov $43,a
L_130F:
	mov $05A3+y,a
	or a,$43
	bne L_1320
L_1316:
	mov a,$0483+y
	cmp a,$0403+y
	bcc L_132F
	set1 $07.5
L_1320:
	mov y,$2F
	mov a,$0523+y
	cmp a,$0483+y
	bcc L_1332
	beq L_1332
L_132C:
	mov a,$0463+y
L_132F:
	mov $0523+y,a
L_1332:
	mov y,$2F
	mov x,$39
	beq L_1354
	cmp $3A,#$03
	bcc L_1354
	mov a,$FF04+y
	mov $35,a
	mov a,$FF24+y
	mov $36,a
	mov a,$FF44+y
	mov $37,a
	mov a,$FF64+y
	mov $38,a
	jmp L_13D1

L_1354:
	mov a,$0543+y
	mov $2D,a
	mov a,$0563+y
	mov $2E,a
	mov a,$0523+y
	mov y,a
	bbs $08.2,L_136C
	mov a,($2D)+y
	mov y,#$40
	mul ya
	bra L_137C

L_136C:
	mov y,#$02
	mul ya
	addw ya,$2D
	movw $2D,ya
	mov y,#$01
	mov a,($2D)+y
	dec y
	push a
	mov a,($2D)+y
	pop y
L_137C:
	mov x,$39
	beq L_13D5
	cmp $3A,#$02
	beq L_13D5
	movw $3C,ya
	mov y,$2F
	mov a,$FF24+y
	mov $36,a
	mov a,$FF04+y
	mov $35,a
	mov y,$36
	setc
	subw ya,$3C
	movw $37,ya
	mov a,#$00
	rol a
	mov $3C,a
	bne L_13A9
	eor $37,#$FF
	eor $38,#$FF
	incw $37
L_13A9:
	mov y,$2F
	mov a,$0423+y
	mov x,a
	movw ya,$37
	call Sub_13EE
	mov $37,a
	mov $38,x
	cmp $3C,#$01
	bne L_13C5
	eor $37,#$FF
	eor $38,#$FF
	incw $37
L_13C5:
	mov y,$2F
	mov a,$37
	mov $FF44+y,a
	mov a,$38
	mov $FF64+y,a
L_13D1:
	movw ya,$35
	addw ya,$37
L_13D5:
	movw $35,ya
	mov y,$2F
	mov $FF04+y,a
	mov a,$36
	mov $FF24+y,a
	movw ya,$35
L_13E3:
	bbs $08.2,L_13ED
	mov x,#$40
	div ya,x
	mov y,#$00
	movw $35,ya
L_13ED:
	ret

Sub_13EE:
	cmp x,#$00
	bne L_13F6
	dec x
	mov a,x
	mov y,a
	ret

L_13F6:
	setp
	mov $01,y
	cmp x,$01
	beq L_13FF
	bcs L_1419
L_13FF:
	mov $00,a
	mov a,y
	mov y,#$00
	div ya,x
	mov $02,a
	mov y,a
	mov a,x
	mul ya
	mov $03,a
	mov a,$01
	setc
	sbc a,$03
	mov y,a
	mov a,$00
	div ya,x
	mov x,$02
	clrp
	ret

L_1419:
	div ya,x
	mov x,#$00
	clrp
	ret

Sub_141E:
	push x
	mov a,$FCF4+x
	mov y,#$04
	mul ya
	addw ya,$26
	movw $00,ya
	mov a,D_07EC+x
	mov !DSPADDR,a
	mov a,x
	asl a
	asl a
	mov x,a
	mov a,$0202+x
	mov $0226,a
	mov a,$0203+x
	mov $0227,a
	mov !DSPDATA,#$09
	mov y,#$00
	mov a,($00)+y
	mov $0200+x,a
	inc y
	mov a,($00)+y
	mov $0201+x,a
	inc y
	mov a,($00)+y
	mov $0202+x,a
	inc y
	mov a,($00)+y
	mov $0203+x,a
	mov y,#$01
	mov a,($00)+y
	mov $3F,a
	dec y
	mov a,($00)+y
	setc
	sbc a,#$03
	mov $3E,a
	sbc $3F,#$00
	mov a,($3E)+y
	mov $0104,a
	inc y
	mov a,($3E)+y
	mov $0105,a
	inc y
	mov a,($3E)+y
	mov $62,a
	bpl L_1491
	and a,#$1F
	mov !DSPADDR,#$6C
	and !DSPDATA,#$E0
	or a,!DSPDATA
	mov !DSPDATA,a
	mov !DSPADDR,#$3D
	or !DSPDATA,$48
	bra L_1497

L_1491:
	mov !DSPADDR,#$3D
	and !DSPDATA,$49
L_1497:
	pop x
	mov a,D_07EC+x
	mov !DSPADDR,a
	mov !DSPDATA,x
	ret

Sub_14A0:
	clrc
	adc a,#$A0
	mov x,a
	mov a,y
	adc a,#$05
	mov y,a
	mov a,x
	cmp y,#$0A
	bcc L_14B3
	bne L_14B9
	cmp a,#$50
	bcs L_14B9
L_14B3:
	mov $42,#$FF
	jmp L_14CF

L_14B9:
	cmp y,#$80
	bcc L_14CC
	mov $42,#$00
	clrc
	adc a,#$20
	mov x,a
	mov a,y
	adc a,#$DF
	mov y,a
	mov a,x
	jmp L_14CF

L_14CC:
	mov $42,#$0A
L_14CF:
	mov x,#$F0
	div ya,x
	cmp $42,#$FF
	bne L_14D9
	mov $42,a
L_14D9:
	mov a,PitchLow+y
	mov $3C,a
	mov a,PitchHigh+y
	mov $3D,a
	mov a,#$0A
	setc
	sbc a,$42
	beq L_14F1
	mov y,a
L_14EB:
	lsr $3D
	ror $3C
	dbnz y,L_14EB
L_14F1:
	movw ya,$3C
	ret

;
;	* * * * * * *       PITCH TABLE       * * * * * * *
;
;	The pitch of a semitone's 20 steps over an octave, 240 values from
;	$2000: the low bytes,
PitchLow:
	db $00,$18,$2F,$47,$5F,$77,$8F,$A7
	db $BF,$D8,$F0,$08,$21,$39,$52,$6B
	db $83,$9C,$B5,$CE,$E7,$00,$19,$33
	db $4C,$65,$7F,$98,$B2,$CC,$E5,$FF
	db $19,$33,$4D,$67,$82,$9C,$B6,$D1
	db $EB,$06,$20,$3B,$56,$71,$8C,$A7
	db $C2,$DD,$F9,$14,$2F,$4B,$67,$82
	db $9E,$BA,$D6,$F2,$0E,$2A,$46,$63
	db $7F,$9C,$B8,$D5,$F2,$0F,$2B,$48
	db $66,$83,$A0,$BD,$DB,$F8,$16,$34
	db $51,$6F,$8D,$AB,$C9,$E7,$06,$24
	db $43,$61,$80,$9E,$BD,$DC,$FB,$1A
	db $39,$59,$78,$97,$B7,$D7,$F6,$16
	db $36,$56,$76,$96,$B7,$D7,$F7,$18
	db $39,$59,$7A,$9B,$BC,$DD,$FF,$20
	db $41,$63,$84,$A6,$C8,$EA,$0C,$2E
	db $50,$72,$95,$B7,$DA,$FC,$1F,$42
	db $65,$88,$AB,$CF,$F2,$16,$39,$5D
	db $81,$A5,$C9,$ED,$11,$35,$5A,$7E
	db $A3,$C8,$ED,$12,$37,$5C,$81,$A6
	db $CC,$F2,$17,$3D,$63,$89,$AF,$D6
	db $FC,$22,$49,$70,$97,$BE,$E5,$0C
	db $33,$5A,$82,$AA,$D1,$F9,$21,$49
	db $71,$9A,$C2,$EB,$13,$3C,$65,$8E
	db $B7,$E0,$0A,$33,$5D,$87,$B0,$DA
	db $04,$2F,$59,$84,$AE,$D9,$04,$2F
	db $5A,$85,$B0,$DC,$07,$33,$5F,$8B
	db $B7,$E3,$0F,$3C,$68,$95,$C2,$EF
	db $1C,$49,$77,$A4,$D2,$00,$2E,$5C
	db $8A,$B8,$E7,$15,$44,$73,$A2,$D1

;	and the high bytes
PitchHigh:
	db $20,$20,$20,$20,$20,$20,$20,$20
	db $20,$20,$20,$21,$21,$21,$21,$21
	db $21,$21,$21,$21,$21,$22,$22,$22
	db $22,$22,$22,$22,$22,$22,$22,$22
	db $23,$23,$23,$23,$23,$23,$23,$23
	db $23,$24,$24,$24,$24,$24,$24,$24
	db $24,$24,$24,$25,$25,$25,$25,$25
	db $25,$25,$25,$25,$26,$26,$26,$26
	db $26,$26,$26,$26,$26,$27,$27,$27
	db $27,$27,$27,$27,$27,$27,$28,$28
	db $28,$28,$28,$28,$28,$28,$29,$29
	db $29,$29,$29,$29,$29,$29,$29,$2A
	db $2A,$2A,$2A,$2A,$2A,$2A,$2A,$2B
	db $2B,$2B,$2B,$2B,$2B,$2B,$2B,$2C
	db $2C,$2C,$2C,$2C,$2C,$2C,$2C,$2D
	db $2D,$2D,$2D,$2D,$2D,$2D,$2E,$2E
	db $2E,$2E,$2E,$2E,$2E,$2E,$2F,$2F
	db $2F,$2F,$2F,$2F,$2F,$30,$30,$30
	db $30,$30,$30,$30,$31,$31,$31,$31
	db $31,$31,$31,$32,$32,$32,$32,$32
	db $32,$32,$33,$33,$33,$33,$33,$33
	db $33,$34,$34,$34,$34,$34,$34,$35
	db $35,$35,$35,$35,$35,$35,$36,$36
	db $36,$36,$36,$36,$37,$37,$37,$37
	db $37,$37,$38,$38,$38,$38,$38,$38
	db $39,$39,$39,$39,$39,$39,$3A,$3A
	db $3A,$3A,$3A,$3A,$3B,$3B,$3B,$3B
	db $3B,$3B,$3C,$3C,$3C,$3C,$3C,$3C
	db $3D,$3D,$3D,$3D,$3D,$3E,$3E,$3E
	db $3E,$3E,$3E,$3F,$3F,$3F,$3F,$3F

;
;	* * * * * * *       THE SONG       * * * * * * *
;
;	One step of the song: every track's.
;
SongStep:
	call Sub_174E
	mov $88,#$00
	mov a,$87
	beq L_16FE
	mov a,$86
	dec a
	mov $89,a
L_16E3:
	call TakeCommands
	mov x,$88
	mov a,$0107+x
	bmi Sub_16F7
	mov x,a
	mov $89,a
	mov a,$0366+x
	mov x,a
	jmp (TrackSteps+x)

Sub_16F7:
	inc $88
	cmp $88,$86
	bne L_16E3
L_16FE:
	ret

;
;	>>>   A NOTE'S END: THE VOICE RELEASED   <<<
;
NoteOff:
	mov $3C,a
	mov a,$0065+y
	and a,#$80
	beq L_1710
	mov a,$0012+y
	dec a
	mov $0012+y,a
	ret

L_1710:
	mov a,$006D+y
	cmp a,$3C
	bne L_171E
	mov a,$0012+y
	lsr a
	mov $0012+y,a
L_171E:
	ret

Cmd_00:
	call TakeCommands
	mov x,$89
	dec $B5+x
	bne Sub_16F7
	bra L_1746

Sub_172A:
	call TakeCommands
	mov x,$89
	dec $B5+x
	bne Sub_16F7
L_1733:
	mov a,#$04
	mov $0366+x,a
	jmp Sub_183A

Sub_173B:
	call Sub_1794

Sub_173E:
	mov a,#$00
	mov $02C6+x,a
	mov $02DA+x,a
L_1746:
	mov a,#$06
	mov $0366+x,a
	jmp Sub_17CC

Sub_174E:
	bbc $07.6,L_1780
	clr1 $07.6
	mov x,$86
	beq L_1780
	mov a,#$FF
	dec x
L_175A:
	mov $0107+x,a
	dec x
	bpl L_175A
	mov x,$86
	dec x
L_1763:
	mov $3C,#$00
L_1766:
	mov y,$3C
	mov a,$0107+y
	bmi L_1781
	mov y,a
	mov a,$02B2+x
	cmp a,$02B2+y
	bcs L_1781
	inc $3C
	cmp $3C,#$14
	bne L_1766
L_177D:
	dec x
	bpl L_1763
L_1780:
	ret

L_1781:
	mov y,$3C
	push x
	setp
L_1785:
	mov a,$0107+y
	mov $07+y,x
	mov x,a
	inc y
	cmp a,#$FF
	bne L_1785
	pop x
	clrp
	bra L_177D

Sub_1794:
	mov a,$0627+x
	bmi L_17B6
	mov y,a
	mov a,x
	or a,#$80
	cmp a,$00D0+y
	bne L_17B6
	mov a,#$01
	or a,$0246+y
	mov $0246+y,a
	mov a,#$01
	if !ORIGINAL
	call NoteOff
	else
	call NoteOffHook	; (this port)
	endif
	mov a,$037A+x
	and a,#$02
	bne L_17B6
L_17B6:
	ret

Sub_17B7:
	mov $02,a
	mov a,x
	mov y,#$05
	mul ya
	clrc
	adc a,$02
	mov y,a
	mov $02,y
	ret

D_17C4:
	db $01,$02,$04,$08,$10,$20,$40,$80

Sub_17CC:
	call TakeCommands
	mov x,$89
	mov a,$02C6+x
	mov $3C,a
	mov a,$02DA+x
	mov $3D,a
	call SongByte
	mov y,a
	and a,#$0F
	push a
	mov a,y
	lsr a
	lsr a
	lsr a
	lsr a
	beq L_1811
	clrc
	adc a,#$F8
L_17EC:
	mov y,#$00
	cmp a,#$00
	bpl L_17F3
	dec y
L_17F3:
	addw ya,$3C
	mov $02C6+x,a
	mov a,y
	mov $02DA+x,a
	mov $8A,#$00
	call Sub_18D2
	mov x,$89
	pop a
	cmp a,#$00
	beq Sub_17CC
	mov $B5+x,a
	call Sub_1BF6
	jmp Sub_16F7

L_1811:
	pop a
	mov a,y
	cmp a,#$00
	bne L_181A
	jmp L_1733

L_181A:
	cmp a,#$01
	bne L_1829
	call SongByte
	mov $B5+x,a
	call Sub_1BF6
	jmp Sub_16F7

L_1829:
	cmp a,#$02
	bne L_1832
	call Sub_1794
	bra Sub_17CC

L_1832:
	mov a,$B5+x
	push a
	call SongByte
	bra L_17EC

Sub_183A:
	mov x,$89
	mov a,$024E+x
	cmp a,#$05
	beq L_1861
	call Sub_17B7
	mov a,$FD68+y
	mov $00,a
	mov a,$FD04+y
	mov $01,a
	mov y,#$02
	mov a,($00)+y
	cbne $8D+x,L_1861
	mov y,#$03
	mov a,($00)+y
	cbne $A1+x,L_1861
	jmp L_1B46

L_1861:
	call TakeCommands
	call SongByte
	mov y,a
	cmp y,#$E0
	bcc L_1882
	mov a,y
	and a,#$1F
	asl a
	mov y,a
	mov a,SongCommands+y
	mov L_187F+1,a
	mov a,SongCommands+1+y
	mov L_187F+2,a
	mov y,$3C
L_187F:
	jmp L_187F	; (the handler's address is written in here)

L_1882:
	cmp y,#$C0
	bcc L_188C
	setc
	sbc a,#$BF
	jmp L_1A8F

L_188C:
	cmp y,#$00
	bpl L_1896
	setc
	sbc a,#$60
	mov y,a
	bra L_18AC

L_1896:
	push a
	lsr a
	lsr a
	lsr a
	setc
	sbc a,#$08
	clrc
	adc a,$0276+x
	mov y,a
	pop a
	and a,#$07
	inc a
	bra L_18AF

Sub_18A8:
	call SongByte
	mov y,a
L_18AC:
	call SongByte
L_18AF:
	push a
	mov a,#$00
	mov $02C6+x,a
	mov $02DA+x,a
	mov a,y
	mov $0276+x,a
	mov $8A,#$01
	bbc $07.7,L_18C4
	dec $8A
L_18C4:
	clr1 $07.7
	pop a
	call Sub_18CD
	jmp Sub_16F7

Sub_18CD:
	mov $B5+x,a
	call Sub_1BF0

Sub_18D2:
	mov a,$037A+x
	and a,#$01
	bne L_193A
	mov a,$8A
	beq L_18E3
	call Sub_1794
	bbc $07.3,L_18F9
L_18E3:
	mov a,$0627+x
	bmi L_18F5
	mov y,a
	mov a,x
	or a,#$80
	cmp a,$00D0+y
	bne L_18F5
	mov a,y
	mov x,a
	bra L_193F

L_18F5:
	inc $8A
	clr1 $07.3
L_18F9:
	mov a,#$FF
	mov $0627+x,a
	mov a,$02B2+x
	mov $52,a
	mov a,$05EB+x
	mov $0B,a
	mov a,$0613+x
	mov $51,a
	mov a,$05FF+x
	mov x,a
	mov a,D_17C4+x
	mov $53,a
	call Sub_0E2E
	bmi L_193A
	mov a,$037A+x
	and a,#$FD
	bbc $0B.5,L_1925
	or a,#$02
L_1925:
	mov $037A+x,a
	bbc $0B.6,L_193D
	mov a,x
	bbc $0B.2,L_1932
	inc a
	bra L_1933

L_1932:
	dec a
L_1933:
	and a,#$07
	mov $05FF+x,a
	bra L_193D

L_193A:
	jmp L_1A08

L_193D:
	mov a,x
	mov y,a
L_193F:
	mov x,$89
	mov $0627+x,a
	mov a,x
	or a,#$80
	mov $00D0+y,a
	mov a,$8A
	beq L_194E
L_194E:
	mov $C9,y
	mov a,#$01
	mov $006D+y,a
	mov a,$02B2+x
	mov $0012+y,a
	mov a,y
	asl a
	mov y,a
	mov a,$02EE+x
	mov $015B+y,a
	mov a,$0302+x
	mov $015C+y,a
	mov a,$0276+x
	mov y,#$14
	mul ya
	setc
	sbc a,#$84
	mov $4E,a
	mov a,y
	sbc a,#$03
	mov $4F,a
	mov a,$02DA+x
	mov y,a
	mov a,$02C6+x
	addw ya,$4E
	movw $4E,ya
	mov a,$064F+x
	mov y,a
	mov a,$063B+x
	addw ya,$4E
	addw ya,$5F
	movw $4E,ya
	mov a,$0677+x
	mov y,a
	mov a,$0663+x
	addw ya,$4E
	mov a,y
	mov y,$8A
	bne L_19B3
	mov $3F,a
	mov $3E,$4E
	mov $00,#$D4
	mov $01,#$FC
	mov a,x
	or a,#$80
	call Sub_1DB5
	bra L_1A08

L_19B3:
	mov a,$05C3+x
	bpl L_19BA
	mov a,#$7F
L_19BA:
	mov $CA,a
	mov a,$C9
	asl a
	mov y,a
	mov a,#$00
	clr1 $07.0
	mov $00D8+y,a
	mov $00D9+y,a
	mov a,$C9
	mov y,a
	mov a,$0246+y
	or a,#$02
	mov $0246+y,a
	mov a,#$FF
	mov $0392+y,a
	mov a,$029E+x
	mov $039A+y,a
	mov a,$0316+x
	mov $0F,a
	mov a,$0262+x
	mov $023D,a
	mov a,$033E+x
	mov $0E,a
	mov a,$0352+x
	mov $11,a
	mov a,$032A+x
	mov $10,a
	mov y,$CA
	mov a,$028A+x
	mul ya
	mov a,$05D7+x
	mov x,$C9
	if !ORIGINAL
	call NoteOn
	else
	call NoteOnHook	; (this port)
	endif

L_1A08:
	inc $8A
	clr1 $07.3
	ret

;
;	>>>   THE TRACK'S NEXT BYTE   <<<
;
SongByte:
	call TakeCommands
	mov x,$89

Sub_1A12:
	mov a,$8D+x
	mov L_1A1C+1,a
	mov a,$A1+x
	mov L_1A1C+2,a
L_1A1C:
	mov a,L_1A1C	; (the track's pointer is written in here)
	inc $8D+x
	bne L_1A25
	inc $A1+x
L_1A25:
	ret

Sub_1A26:
	call SongByte
	mov $0C,a
	bra L_1A36

Sub_1A2D:
	mov a,#$08
	mov $05EB+x,a
	mov a,x
	mov $05FF+x,a
L_1A36:
	jmp Sub_183A

Sub_1A39:
	call SongByte
	mov $05EB+x,a
	call SongByte
	mov $05FF+x,a
	call SongByte
	mov $0613+x,a
	bra L_1A36

Sub_1A4D:
	call Sub_1794
	mov a,#$00
	mov $0366+x,a
	dec $87
	jmp Sub_16F7

Sub_1A5A:
	mov a,$05C3+x
	call Sub_1A65
	mov $05C3+x,a
	bra L_1A36

Sub_1A65:
	push x
	mov y,a
	push y
	call SongByte
	mul ya
	movw $3C,ya
	pop y
	call SongByte
	mul ya
	push y
	asl $3C
	adc a,$3D
	mov x,a
	pop a
	adc a,#$00
	mov y,a
	bne L_1A82
	mov a,x
	bpl L_1A84
L_1A82:
	mov a,#$7F
L_1A84:
	pop x
	ret

Sub_1A86:
	call SongByte
	mov $05C3+x,a
	jmp Sub_183A

L_1A8F:
	push a
	call Sub_1794
	pop a
L_1A94:
	mov $B5+x,a
	call Sub_1BF0
	jmp Sub_16F7

Sub_1A9C:
	mov a,#$40
	bra L_1A94

Sub_1AA0:
	mov a,#$20
	bra L_1A94

Sub_1AA4:
	mov a,#$80
	bra L_1A94

Sub_1AA8:
	mov a,#$00
	bra L_1A94

Sub_1AAC:
	call SongByte
	mov $05D7+x,a
	mov a,$024E+x
	cmp a,#$05
	beq L_1AE4
	call Sub_17B7
	mov a,$FD68+y
	mov $00,a
	mov a,$FD04+y
	mov $01,a
	mov a,$FC04+y
	mov y,#$09
	cmp a,($00)+y
	bcc L_1AD1
	mov a,#$00
L_1AD1:
	inc a
	mov y,$02
	mov $FC04+y,a
	clrc
	adc a,#$09
	mov y,a
	mov a,($00)+y
	cmp a,#$FF
	beq L_1AE4
	mov $05D7+x,a
L_1AE4:
	jmp Sub_183A

Sub_1AE7:
	mov a,$024E+x
	dec a
	mov $024E+x,a
	call Sub_17B7
	mov a,$8D+x
	mov $FD68+y,a
	mov a,$A1+x
	mov $FD04+y,a
	mov a,#$00
	mov $FC68+y,a
	call SongByte
	push a
	call Sub_1A12
	push a
	call Sub_1A12
	call Sub_1A12
	call Sub_1A12
	call Sub_1A12
	mov y,a
	call Sub_1A12
	push a
	mov a,y
	clrc
	adc a,$063B+x
	mov $063B+x,a
	pop a
	adc a,$064F+x
	mov $064F+x,a
	mov a,$05C3+x
	mov y,$02
	mov $FE00+y,a
	call Sub_1A65
	mov $05C3+x,a
	mov y,$02
	mov a,#$00
	mov $FC04+y,a
	pop a
	mov $A1+x,a
	pop a
	mov $8D+x,a
	jmp Sub_183A

L_1B46:
	mov y,$02
	mov a,$FC68+y
	inc a
	mov $FC68+y,a
	mov y,#$04
	mov a,($00)+y
	beq L_1B5C
	mov y,$02
	cmp a,$FC68+y
	beq L_1B6B
L_1B5C:
	mov y,#$00
	mov a,($00)+y
	mov $8D+x,a
	mov y,#$01
	mov a,($00)+y
	mov $A1+x,a
	jmp L_1861

L_1B6B:
	mov a,$063B+x
	setc
	mov y,#$05
	sbc a,($00)+y
	mov $063B+x,a
	mov a,$064F+x
	mov y,#$06
	sbc a,($00)+y
	mov $064F+x,a
	mov y,$02
	mov a,$FE00+y
	mov $05C3+x,a
	mov a,$00
	clrc
	adc a,#$0A
	mov $8D+x,a
	mov a,$01
	adc a,#$00
	mov $A1+x,a
	mov y,#$09
	mov a,($00)+y
	clrc
	adc a,$8D+x
	mov $8D+x,a
	mov a,$A1+x
	adc a,#$00
	mov $A1+x,a
	mov a,$024E+x
	inc a
	mov $024E+x,a
	jmp Sub_183A

Sub_1BAE:
	call Sub_1794
	bra L_1BB6

Sub_1BB3:
	call Sub_1CC4
L_1BB6:
	jmp Sub_183A

Sub_1BB9:
	call SongByte
	mov !Tempo,a
	bra L_1BB6

Sub_1BC0:
	call SongByte
	mov $029E+x,a
	bra L_1BB6

Sub_1BC8:
	call SongByte
	mov $02EE+x,a
	call SongByte
	mov $0302+x,a
	bra L_1BB6

Sub_1BD6:
	call SongByte
	mov $02B2+x,a
	set1 $07.6
	bra L_1BB6

Sub_1BE0:
	call SongByte
	mov $028A+x,a
	bra L_1BB6

Sub_1BE8:
	set1 $07.3
	bra L_1BB6

Sub_1BEC:
	set1 $07.7
	bra L_1BB6

Sub_1BF0:
	mov a,#$02
	mov $0366+x,a
	ret

Sub_1BF6:
	mov a,#$08
	mov $0366+x,a
	ret

Sub_1BFC:
	call SongByte
	mov $0316+x,a
	bra L_1BB6

Sub_1C04:
	call SongByte
	mov $0262+x,a
	bra L_1BB6

Sub_1C0C:
	call SongByte
	mov $0352+x,a
L_1C12:
	bra L_1BB6

Sub_1C14:
	call SongByte
	mov $032A+x,a
	bra L_1C12

Sub_1C1C:
	call SongByte
	mov $033E+x,a
	bra L_1C12

Sub_1C24:
	call Sub_1CE1
	bra L_1C12

Sub_1C29:
	call SongByte
	mov $0663+x,a
	call SongByte
	mov $0677+x,a
	bra L_1C12

;
;	>>>   SONG COMMAND TABLES   <<<
;
;	The song commands $E0-$FF
SongCommands:
	dw Sub_1BC8	; $E0
	dw Sub_1BFC	; $E1
	dw Sub_1C0C	; $E2
	dw Sub_1C1C	; $E3
	dw Sub_1C14	; $E4
	dw Sub_1A39	; $E5
	dw Sub_1A2D	; $E6
	dw Sub_1C24	; $E7
	dw 0	; $E8
	dw Sub_1A26	; $E9
	dw Sub_1BAE	; $EA
	dw Sub_173E	; $EB
	dw Sub_173B	; $EC
	dw Sub_1BE0	; $ED
	dw Sub_1C79	; $EE
	dw Sub_18A8	; $EF
	dw Sub_1A4D	; $F0
	dw Sub_1A5A	; $F1
	dw Sub_1A86	; $F2
	dw Sub_1BD6	; $F3
	dw Sub_1BEC	; $F4
	dw Sub_1AAC	; $F5
	dw Sub_1AE7	; $F6
	dw Sub_1C29	; $F7
	dw Sub_1AA0	; $F8
	dw Sub_1BB3	; $F9
	dw Sub_1BB9	; $FA
	dw Sub_1BC0	; $FB
	dw Sub_1BE8	; $FC
	dw Sub_1A9C	; $FD
	dw Sub_1AA4	; $FE
	dw Sub_1AA8	; $FF

;	The commands after song command $EE: one
SongCommands2:
	dw Sub_1C04

Sub_1C79:
	call SongByte
	mov a,y
	asl a
	mov y,a
	mov a,SongCommands2+y
	mov L_1C8D+1,a
	mov a,SongCommands2+1+y
	mov L_1C8D+2,a
	mov y,$3C
L_1C8D:
	jmp L_1C8D	; (the handler's address is written in here)

Sub_1C90:
	push a
	if !ORIGINAL
	call StopSong
	else
	call SongStart	; (this port)
	endif
	pop a
	clr1 !SongOff
	mov y,#$1A
	call Sub_0FFF
	movw $8B,ya
	mov y,#$00
	mov a,($8B)+y
	mov $86,a
	mov $87,a
	beq L_1CC3
	mov $89,y
L_1CAA:
	call Sub_1CC4
	inc $89
	mov a,#$00
	bbc $08.6,L_1CB6
	mov a,#$01
L_1CB6:
	mov x,$89
	and a,$037A+x
	mov $037A+x,a
	cmp $89,$86
	bne L_1CAA
L_1CC3:
	ret

Sub_1CC4:
	mov a,$89
	mov x,a
	asl a
	inc a
	mov y,a
	mov a,($8B)+y
	mov $8D+x,a
	inc y
	mov a,($8B)+y
	mov $A1+x,a
	mov a,#$FF
	mov !TempoSum,a
	mov a,#$05
	mov $024E+x,a
	mov a,#$04
	mov $0366+x,a

Sub_1CE1:
	clr1 $07.3
	clr1 $07.7
	mov x,$89
	mov a,#$08
	mov $05EB+x,a
	mov a,x
	mov $05FF+x,a
	mov a,#$00
	mov $0276+x,a
	mov $02C6+x,a
	mov $02DA+x,a
	mov $063B+x,a
	mov $064F+x,a
	mov $0663+x,a
	mov $0677+x,a
	mov $02EE+x,a
	mov $0302+x,a
	mov $0316+x,a
	mov $0262+x,a
	mov $0352+x,a
	mov $033E+x,a
	mov $032A+x,a
	mov $029E+x,a
	dec a
	mov $0627+x,a
	mov $028A+x,a
	mov a,#$40
	mov $02B2+x,a
	mov a,#$7F
	mov $05C3+x,a
	set1 $07.6
	mov $00,#$6D
	mov $01,#$00
	mov a,x
	or a,#$80
	mov y,#$00
	jmp L_1D7E

;
;	* * * * * * *       MORE COMMANDS       * * * * * * *
;
Cmd_28:
	mov $5D,a
	ret

Cmd_2E:
	mov $5E,a
	ret

Cmd_2C:
	movw $5F,ya
	ret

Cmd_38:
	movw $30,ya
	ret

Cmd_2A:
	mov !T1TARGET,a
	ret

Cmd_32:
	and a,#$7F
	mov $023E,a
	ret

Cmd_40:
	clr1 $08.0
	mov $0106,a
	cmp a,#$FF
	beq L_1D60
	set1 $08.0
L_1D60:
	ret

Cmd_SET_NEXT_EFFECT_VOL:
	mov $023F,a
	ret

Cmd_3C:
	mov $0240,a
	ret

Cmd_30:
	mov $0241,a
	mov $0242,y
	ret

Cmd_3E:
	mov $00,#$9A
	mov $01,#$03
	bra L_1D7E

Cmd_36:
	mov $00,#$92
	mov $01,#$03
L_1D7E:
	mov $3C,a
	mov a,y
	mov x,a
	mov a,#$07
	mov y,a
L_1D85:
	mov a,$00D0+y
	cbne $3C,L_1D8E
	mov a,x
	mov ($00)+y,a
L_1D8E:
	dec y
	bpl L_1D85
	ret

Cmd_0A:
	and a,#$7F
	mov $3C,a
	mov x,#$07
L_1D98:
	mov a,$D0+x
	cbne $3C,L_1DA5
	mov a,$0246+x
	or a,#$03
	mov $0246+x,a
L_1DA5:
	dec x
	bpl L_1D98
	ret

Cmd_3A:
	mov $00,#$D8
	mov $01,#$00
	mov $3E,$30
	mov $3F,$31

Sub_1DB5:
	mov $3C,a
	mov a,#$0F
	mov y,a
	mov a,#$07
	mov x,a
L_1DBD:
	mov a,$D0+x
	cbne $3C,L_1DCC
	mov a,$3F
	mov ($00)+y,a
	dec y
	mov a,$3E
	mov ($00)+y,a
	inc y
L_1DCC:
	dec y
	dec y
	dec x
	bpl L_1DBD
	ret

Cmd_42:
	mov x,a
	mov a,#$01
	or a,$037A+x
L_1DD8:
	mov $037A+x,a
	ret

Cmd_44:
	mov x,a
	mov a,#$FE
	and a,$037A+x
	bra L_1DD8

Cmd_46:
	cbne $03,L_1DEA
	clr1 $08.6
	ret

L_1DEA:
	set1 $08.6
	ret

Cmd_18:
	mov y,$0A
	mov $0A,a
	mov a,y
	bbc $08.7,L_1DFA
	mov y,#$00
	call Cmd_STOP_SOUND
L_1DFA:
	set1 $08.7
	ret

Cmd_ALLOCATION_MODE:
	set1 $09.0
	cbne $03,L_1E04
	clr1 $09.0
L_1E04:
	ret

;
;	* * * * * * *       JUMP TABLES       * * * * * * *
;
;	A track's step by its state ($0366+x: 0, 2, 4, 6)
TrackSteps:
	dw Sub_16F7	; State 0
	dw Sub_172A	; State 2
	dw Sub_183A	; State 4
	dw Sub_17CC	; State 6

;	The driver commands $00-$4C (command / 2).  0: none (commands $0C and
;	$22 are taken in TakeCommands)
CommandTable:
	dw Cmd_00	; $00
	dw Cmd_RUN	; $02 DCOM_RUN
	dw Cmd_START_EFFECT	; $04 DCOM_START_EFFECT
	dw Cmd_START_SONG	; $06 DCOM_START_SONG
	dw Cmd_08	; $08
	dw Cmd_0A	; $0A
	dw 0	; $0C
	dw Cmd_RELOAD	; $0E DCOM_RELOAD
	dw Cmd_10	; $10
	dw Cmd_FADEIN	; $12 DCOM_FADEIN
	dw Cmd_14	; $14
	dw Cmd_16	; $16
	dw Cmd_18	; $18
	dw StopSong	; $1A DCOM_STOP_SONG
	dw Cmd_STOP_SOUND	; $1C DCOM_STOP_SOUND
	dw Cmd_BLAST_ADDR	; $1E DCOM_BLAST_ADDR
	dw 0	; $20
	dw 0	; $22 DCOM_SLOW_BLAST
	dw Cmd_FADE_AND_STOP	; $24 DCOM_FADE_AND_STOP
	dw Cmd_26	; $26
	dw Cmd_28	; $28
	dw Cmd_2A	; $2A
	dw Cmd_2C	; $2C
	dw Cmd_2E	; $2E
	dw Cmd_30	; $30
	dw Cmd_32	; $32
	dw Cmd_SET_NEXT_EFFECT_VOL	; $34 DCOM_SET_NEXT_EFFECT_VOL
	dw Cmd_36	; $36
	dw Cmd_38	; $38
	dw Cmd_3A	; $3A
	dw Cmd_3C	; $3C
	dw Cmd_3E	; $3E
	dw Cmd_40	; $40
	dw Cmd_42	; $42
	dw Cmd_44	; $44
	dw Cmd_46	; $46
	dw Cmd_48	; $48
	dw Cmd_ALLOCATION_MODE	; $4A DCOM_ALLOCATION_MODE
	dw Cmd_SETWAVEASBLAST	; $4C DCOM_SETWAVEASBLAST

Cmd_BLAST_ADDR:
	movw $1E,ya
	ret

Cmd_SETWAVEASBLAST:
	mov y,#$04
	mul ya
	addw ya,$26
	movw $00,ya
	mov x,#$3C
	mov y,#$00
L_1E69:
	mov a,($00)+y
	mov (x+),a
	inc y
	cmp y,#$04
	bne L_1E69
	movw ya,$3E
	subw ya,$3C
	movw $3E,ya
	mov y,#$00
	mov a,#$03
	addw ya,$1E
	movw $3C,ya
	addw ya,$3E
	movw $3E,ya
	mov x,#$3C
	mov y,#$00
L_1E87:
	mov a,(x+)
	mov ($00)+y,a
	inc y
	cmp y,#$04
	bne L_1E87
	ret

	if !ORIGINAL
;
;	(a leftover piece of the driver's source text, which nothing reads)
;
	db $0A,"            mov tempword,A            ; save ID code",$0D,$0A
	db "            m"
	else
;
;	* * * * * * *       THE SONG'S STEPS (this port)       * * * * * * *
;
;	A step for every timer 1 tick, those of longer passes too.
;
Song:
	mov a,!T1OUT	; Ticks since the last read (read while the song is stopped too)
	bbc !SongOff,.running
	mov !Owed,#$00	; The song is stopped: none owed
	ret
.running:
	bbs !Begun,.count
	mov a,#$01	; The song's first step: now, whatever the count
	bra .owe
.count:
	bbs !Owed.3,.steps	; 8 or more owed: these ticks are dropped
	clrc
	adc a,!Owed	; + those owed
	beq .done
.owe:
	mov !Owed,a
.steps:
	bbs !Note,.done	; A step with notes: the voice update first
	mov a,!Tempo	; The tempo, as in the driver's loop
	beq .step
	clrc
	adc a,!TempoSum
	mov !TempoSum,a
	bcc .next
.step:
	call SongStep
	bbs !Begun,.next
	set1 !Begun	; The song's first step: the ticks that went by
	mov a,!T1OUT	;  during it are dropped
.next:
	dec !Owed
	bne .steps
.done:
	ret

;
;	* * * * * * *       THE QUEUED COMMANDS (this port)       * * * * * * *
;
RunCommands:
	call RunCommand	; One,
	mov a,!Queued	;  and the next while any is left
	bne RunCommands
	ret

;
;	* * * * * * *       A SONG'S START (this port)       * * * * * * *
;
SongStart:
	clr1 !Begun	; Its first step is to come
	jmp StopSong	; (stop the old song)
	endif

;	(nothing in the driver refers to these 12 bytes)
D_1ED4:
	db $00,$00,$40,$80,$00,$00,$00,$00
	db $00,$00,$00,$00

	assert pc() <= $1EE0, "the music driver runs into the modules ($1EE0)"

