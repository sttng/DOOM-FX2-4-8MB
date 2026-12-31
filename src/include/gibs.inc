includeonce
;
;	* * * * * * *       GIBS (THIS PORT)       * * * * * * *
;
;	!RLGIBS = 1 when the data set has the gib frames (tools/wad2gfx.py convert
;	writes RLDATA/IMAGES/GIBS.INC; a cartridge-only set has none).  A monster
;	killed by a hit that takes its health below minus its full health (the
;	PC's P_KillMobj) plays the PC's xdeath frames and DSSLOP: zombieman,
;	shotgun guy, imp, and with the DOOM II monsters the chaingunner and the
;	Wolfenstein SS.
;
	!RLGIBS = 0
	if getfilestatus("data/RLDATA/IMAGES/GIBS.INC") == 0
	incsrc "data/RLDATA/IMAGES/GIBS.INC"
	endif
