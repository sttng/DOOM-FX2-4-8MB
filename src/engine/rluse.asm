	arch 65816
;**********************************************************************
;*                                                                    *
;*                   P R O J E C T :   REALITY_ENGINE                 *
;*                                                                    *
;*                         ENGINE LINES MODULE                        *
;*                                                                    *
;**********************************************************************

	incsrc "src/include/rage.inc"
	incsrc "src/include/rle.inc"
	incsrc "src/include/gsumac.inc"
	incsrc "src/include/rlobjects.inc"


	%section(ENGINE_GSUCODE)
	arch superfx


	!rRLLineCount = r2	; RLEngine Line Counter

	!rNumX = r3	; Number of BlockMap X Repetitions
	!rNumY = r4	; Number of BlockMap Y Repetitions
	!rDeltaX = r5	; Coordinates/BlockMap Delta X
	!rDeltaY = r6	; Coordinates/BlockMap Delta Y

	!rObj = r12	; Pointer to Object's Data

	!rTemp = r13	; Temporary Variable
	!rBlockMapPtr = r13	; Pointer to Current BlockMapBlock

	!rUseLinesPtr = r9	; Pointer to UseLines List
	!rLineRLCountsP = r10	; Base of LineRLCounts Table


	%align_pad(2, 16, (_RLUseXY-_RUXY5000)&$0F)	; align 16,(_RLUseXY-_RUXY5000)&$0f
;
;	* * * * * * *       REALITY_ENGINE USE LINES       * * * * * * *
;
;	rObj	=	Pointer to RLObject
;
_RLUseXY:
	iwt r0,#lo16(_RLUseXY2)	; (this port) After the line list: the use check
	sm (ShotNext&$FFFF),r0	;  (a shot's: rluse2.asm _RLShootLines)
	ibt r0,#bank(_RLUseXY2)
	sm (ShotNextB&$FFFF),r0
	sub r0
	sm (ShotQuiet&$FFFF),r0
;
;	>>>   GET CURRENT OBJECT COORDINATES   <<<
;
	from !rObj	; Move to X Coordinate
;	to	r0
	%add_i((rloX+2))
	to r1	; r1 = X Coordinate
	ldw (r0)
;	with	r0				; r2 = Y Coordinate
	%add_i(((rloY+2)-(rloX+2)))
	to r2
	ldw (r0)
;	with	r0				; r0 = Angle
	%add_i((rloAngle-(rloY+2)))
;	to	r0
	ldw (r0)
;
	sms (ULReturnAddress&$FFFF),r11	; Save Return Address
;
;	>>>   GET DIRECTIONAL VECTOR COMPONENTS   <<<
;
	lsr	; Object Angle
	lsr
	lsr
	lsr
	lsr	; >>5
	lsr	; Remove lowest bit
;	from	r0
	to r4
	add r0
;
	sms (ULObjX0&$FFFF),r1
;
	ibt r0,#bank(CosTable)	; Bank of CosTable
	romb
;
	iwt r0,#lo16(CosTable)	; UnitVector X
;	from	r0
	to r14
	add r4
	getb
	inc r14
	to r6
	getbh
;
	sms (ULObjY0&$FFFF),r2
;
	iwt r0,#lo16(SinTable)	; UnitVector Y
;	from	r0
	to r14
	add r4
	ibt !rTemp,#(odrUseXY<<1)	; Use/Operate Intersection Radius
	from !rTemp
;	to	r0
	fmult
;
	from r1	; X Coordinate Integer
	to r3
	add r0
	sms (ULObjX1&$FFFF),r3
	moves r0,r0
	ibt !rDeltaX,#2
	to r6
	getb
	bpl _RUXY2200
	inc r14
	ibt !rDeltaX,#-2
_RUXY2200:
;
;	>>>   INCREMENT RLENGINE_LINE_COUNT   <<<
;
	lms r0,(RLLineCount&$FFFF)	; RLEngineLineCount++
	inc r0
	sbk
;
	with r6
	getbh
	from !rTemp	; Y Coordinate Integer
;	to	r0
	fmult
	from r2
	to r4
	add r0
	sms (ULObjY1&$FFFF),r4
	moves r0,r0
	ibt !rDeltaY,#2
	bpl _RUXY2400
	nop
	ibt !rDeltaY,#-2
_RUXY2400:

;
;	* * * * * * *       DETERMINE ENDPOINT BLOCKMAP LOCATIONS       * * * * * * *
;
;	(this port) Also a shot's (rluse2.asm _RLShootLines): R1/R2 = X0/Y0,
;	R3/R4 = X1/Y1, R5/R6 = +-2 (the direction), RLLineCount counted
;
_RUXY3000:
	lms r0,(EMBLOCKMAPORIGIN&$FFFF)	; Adjust to MapOriginX
	with r1
	sub r0
	bpl _RUXY3240+1
	with r1
	sub r1
_RUXY3240:
	with r1	; X Coordinate / 128
	add r1
	with r1
	hib
;
	with r3
	sub r0
	bpl _RUXY3260+1
	with r3
	sub r3
_RUXY3260:
	with r3	; X Coordinate / 128
	add r3
	with r3
	hib
;
	lms r0,(EMBLOCKMAPORIGIN+2&$FFFF)	; Adjust to MapOriginY
	with r2
	sub r0
	bpl _RUXY3440+1
	with r2
	sub r2
_RUXY3440:
	with r2	; Y Coordinate / 128
	add r2
	with r2
	hib
;
	with r4
	sub r0
	bpl _RUXY3460+1
	with r4
	sub r4
_RUXY3460:
	with r4	; Y Coordinate / 128
	add r4
	with r4
	hib
;
;	>>>   ENSURE WITHIN BLOCKMAP BOUNDARIES   <<<
;
	lms !rTemp,(EMBLOCKMAPDIM&$FFFF)	; Get Dimensions of BlockMap
;
	from !rTemp	; Get Y Dimension
;	to	r0
	hib
	dec r0
;	from	r0				; Ensure within boundary of BlockMap
	cmp r2
	bge _RUXY3620
	move r2,r0
_RUXY3620:
;	from	r0
	cmp r4
	bge _RUXY3640
	move r4,r0
_RUXY3640:
	dec !rTemp
	from !rTemp	; Get X Dimension
;	to	r0
	lob
;	from	r0				; Ensure within boundary of BlockMap
	cmp r1
	bge _RUXY3660
	move r1,r0
_RUXY3660:
;	from	r0
	cmp r3
	bge _RUXY3680
	move r3,r0
_RUXY3680:
;
;	>>>   GET #BYTES PER BLOCKMAP LINE   <<<
;
	inc r0	; RTEMP = #Bytes per BlockMap Line
;	from	r0
	to !rTemp
	add r0
;
;	>>>   CALCULATE NUMBER OF BLOCKMAP ITERATIONS   <<<
;
	from r3	; Get #BlockMap X Iterations
	to !rNumX
	sub r1
	bpl _RUXY4200
	with !rNumX
	not
	inc !rNumX
_RUXY4200:
	inc !rNumX
;
	from r4	; Get #BlockMap Y Iterations
	to !rNumY
	sub r2
	bpl _RUXY4400
	with !rNumY
	not
	inc !rNumY
_RUXY4400:
	inc !rNumY
;
;	>>>   CALCULATE #BYTES BETWEEN BLOCKMAP LINES   <<<
;
	moves !rDeltaY,!rDeltaY	; #Bytes to next BlockMap Line
	with !rTemp
	bpl _RUXY4600
	to !rDeltaY
	with !rDeltaY
	not
	inc !rDeltaY
_RUXY4600:
	from !rNumX	; #Bytes per BlockMap Line USED
;	to	r0
	mult !rDeltaX
	with !rDeltaY	; #Bytes per BlockMap Line UNUSED
	sub r0
;
;	>>>   CALCULATE STARTING ADDRESS WITHIN BLOCKMAP OFFSETS   <<<
;
	iwt r0,#lo16(EMSECTORS+2)	; Bank of EM Data
	ldb (r0)
	romb	; Set ROM Bank
;
	from !rTemp	; Get (WidthOfBlockMap * Y0)
;	to	r0
	umult r2	; (unsigned: MULT is signed 8x8, so a BLOCKMAP more than 63
;				   blocks wide (DOOM II MAP31: 69) pointed before its start)
	lms !rTemp,(EMBLOCKMAP&$FFFF)	; Get Base of BlockMap (level RAM $71)
;	with	r0				; Get (X0 * 2)
	add r1
;	with	r0
	add r1
;	from	r0
	to r11	; R11 = BlockMap pointer
	add !rTemp
;
	iwt !rUseLinesPtr,#lo16(_RLUseLines-2)	; START OF USELINES LIST
	iwt !rLineRLCountsP,#lo16(_RLLineRLCounts)	; Base of RLLineCounts
	lms !rRLLineCount,(RLLineCount&$FFFF)	; Get RLEngineLineCount
	ibt r8,#1	; R8 = 1: "from r8 / ramb" selects GSU RAM $71
;				  ("from rLineRLCountsP / ramb" = $70, it is even)


	%CACHEB(_RLUseLines)
;
;	* * * * * * *       GENERATE USE BLOCKLIST OF LINES       * * * * * * *
;
;	>>>   NEXT BLOCKMAP LINE   <<<
;
_RUXY5000:
	from !rNumX	; #Blocks on this Line
;	to	r0
	swap
	with !rNumX
	add r0
;
;	>>>   NEXT BLOCKMAP BLOCK   <<<
;
_RUXY5200:
	move !rBlockMapPtr,r11	; Save Current BlockMap Pointer
	from r8	; BLOCKMAP is in GSU RAM $71
	ramb
	ldw (r11)	; Get Offset to LineList
	inc r11	; (the offset is relative to the offset's 2nd byte)
	with r11	; Move to LineList
	add r0
;
;	>>>   NEXT LINE   <<<
;
_RUXY5400:
	from r8	; GSU RAM $71
	ramb
	ldw (r11)	; Get LINE#
	inc r11	; Move to next Line
	inc r11
	inc r0	; End of LineList?
	beq _RUXY7200	; Yes!
	dec r0
;
;	>>>   LINE ALREADY ADDED?   <<<
;
	from !rLineRLCountsP	; GSU RAM $70
	ramb
;	from	r0				; R1 = Line#*2
	to r1
	add r0
	with r1
	add !rLineRLCountsP
	to r1	; Get RLLineCount
	ldw (r1)
	with r1	; Already included?
	sub !rRLLineCount	; @CMP@
	beq _RUXY5400	; Yes!
	from !rRLLineCount	; NO!  INCLUDE IT!
	sbk
;
;	>>>   ADD THIS LINE   <<<
;
_RUXY6800:
	iwt r1,#lo16(_RLUseLines+((MaxRLUseLines-1)*2))	; (this port) List full (a shot's)?
	from !rUseLinesPtr
	cmp r1
	bge _RUXY5400	; Yes, left out
	nop
	inc !rUseLinesPtr	; Move to next Line
	inc !rUseLinesPtr
	bra _RUXY5400	; Check Next Line!
;	from	r0				; LINE#
	stw (!rUseLinesPtr)

;
;	>>>   NEXT BLOCKMAP X ITERATION   <<<
;
_RUXY7200:
	dec !rNumX	; NumX--
	from !rNumX
;	to	r0
	lob
	from !rBlockMapPtr	; Move to next BlockMap Block
	to r11
	bne _RUXY5200	; Not Finished this BlockMap Line!
	add !rDeltaX
;
;	>>>   NEXT BLOCKMAP Y ITERATION   <<<
;
_RUXY8200:
	dec !rNumY	; NumY--
	beq _RUXY9000	; Finished BlockMap!
	with r11	; Move to next BlockMap Line
	bra _RUXY5000
	add !rDeltaY

;
;	* * * * * * *       USE BLOCKLIST IS COMPLETED!       * * * * * * *
;
_RUXY9000:
	from !rLineRLCountsP	; GSU RAM $70
	ramb
	inc !rUseLinesPtr	; Move to next Line
	inc !rUseLinesPtr
	ibt r0,#-1	; UseLines List Terminator
;	from	r0
	stw (!rUseLinesPtr)
;
	lm r0,(ShotNext&$FFFF)	; USE/OPERATE XY 2 (this port: or the shot's line check)
	lm r8,(ShotNextB&$FFFF)
	ljmp r8
	nop

	%CACHEE(_RLUseXY)
