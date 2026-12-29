includeonce
;
;	(this port) THE LEVEL SELECT CHEAT'S LEVEL SELECT (rlmenus.asm)
;
;	The levels the set has (Episode 1 of the shareware set, every slot of the
;	others) that are in the ROM (!use<level>: a TNT or Plutonia map left out, a
;	DOOM II set's slots 32-35): RLDMLEVELS of them, in order, in RLDMLevelTable
;	(rlmenus.asm).  The level select's item is an entry of the table.
;
	if defined("RLEPISODES")
	!__dmn #= !RLEPISODES*9
	else
	!__dmn #= !NUMLEVELS
	endif
	!__dmi #= 0
	!__dmc #= 0
	while !__dmi < !__dmn
	if !{use!{lvl!__dmi}} != 0
	!__dmc #= !__dmc+1
	endif
	!__dmi #= !__dmi+1
	endwhile
	RLDMLEVELS = !__dmc
	assert RLDMLEVELS > 0 && RLDMLEVELS < 128, "RLDMLEVELS: 1-127"

macro dmlevel_table()
	!__dmi #= 0
	while !__dmi < !__dmn
	if !{use!{lvl!__dmi}} != 0
	db !__dmi
	endif
	!__dmi #= !__dmi+1
	endwhile
endmacro
