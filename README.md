# DOOM for the SNES: Super FX 2 (GSU-2) - 4MB sd2snes & Ares version

SNES **DOOM** rebuilt from the 1995 [`DOOM-FX`](https://github.com/RandalLinden/DOOM-FX)
source (Randy Linden's "Reality Engine") with [`asar`](https://github.com/RPGHacker/asar).
It adds the content and fixes of *The Ultimate DOOM* cartridge (FX3) but stays
on a **Super FX 2**, and the same engine builds DOOM II, TNT: Evilution,
Plutonia and the shareware DOOM from their WADs.

> **The ROMs use the 8 MB map** of `GSU_4MB_LAYOUT_SPEC.md`: 4 MB the Super
> FX can read (two 2 MB windows). They run on **ares** and the **sd2snes /
> FXPak Pro**; they are not known to run on real Super FX 2 hardware or on
> MiSTer, which wrap at 2 MB.

> **No game data is included.** The build makes it from your own FX3
> *The Ultimate DOOM* cartridge dump and your WADs. The repository only holds
> retouched menu art (`tools/menus/`), the shareware title picture
> (`tools/title/`), reworked skies (`tools/skies/`) and the cartridge's
> music driver as source (`src/spc700/`).

## Building a ROM

You need:

- [`asar` 1.91](https://github.com/RPGHacker/asar)
- Python 3.8+ with Pillow, numpy, scipy and scikit-learn
- [ZokumBSP](https://github.com/zokum-no/zokumbsp) (commit `22af6de`) on the
  PATH, or `ZOKUMBSP=<path>`
- your FX3 cartridge dump `THE ULTIMATE DOOM.sfc`, The Ultimate DOOM's
  `DOOM.WAD` (v1.9), and the WAD of each other game you want

Make the data set once, then one command per game:

```sh
make data FX3="THE ULTIMATE DOOM.sfc" WAD=DOOM.WAD   # once: gamedata-fx3/

make doomfx    WAD=DOOM.WAD        # -> roms/DOOM-FX.sfc
make doom2     WAD=DOOM2.WAD       # -> roms/DOOM2-FX.sfc
make tnt       WAD=TNT.WAD         # -> roms/TNT-FX.sfc
make plutonia  WAD=PLUTONIA.WAD    # -> roms/PLUTONIA-FX.sfc
make shareware WAD=DOOM1.WAD       # -> roms/DOOM1-SHAREWARE-FX.sfc
```

Each game is built in its own copy of the data set (`gamedata-<game>/`,
linked as `data/`), so the games do not interfere; `make` alone rebuilds the
linked one to `build/doom.sfc`. DOOM II, TNT and Plutonia take 10–15 minutes
each, DOOM-FX and the shareware game a few minutes. The steps
behind these targets, and how to convert or restore single parts, are in
[docs/TECHNICAL.md](docs/TECHNICAL.md).

## Compared with the original 1995 SNES DOOM

* **All 36 levels** of The Ultimate DOOM (the original had 22) with Episode 4,
  its intermission and end texts, one sky per episode, and the line and
  sector specials its maps use. The DOOM-FX ROM takes the levels, walls,
  sprites, title and menus from `DOOM.WAD`.
* **The Spectre** as a dark see-through shadow.
* **Grates, bars and windows** (the middle textures of two-sided lines)
  drawn see-through, as on the PC; the cartridge had none.
* **The Ultimate DOOM cartridge's** controls (circle strafing, walking,
  quicker turning), title menu (New Game / Load Game) with its sounds,
  screen melt and rumble (LRG rumble controller), and
  its cheats, entered in the pause menu, and a level select cheat (*Cheats*).
* **Save games:** three slots in battery-backed RAM.
* **As on the PC:** falling (riding lowering floors and lifts, turning in the
  air), lines that open or rise when shot (bullets, fist, chainsaw), shotgun
  pellets (7, the super shotgun 20, each to the closest monster in its way:
  one shot hits several monsters, fewer pellets reach a far one; the pattern
  follows the aimed monster by up to 7 degrees, for the joypad), Nightmare
  (respawning, fast monsters, double ammo), a start screen like the PC's
  start-up log, joypad plus mouse.
* **Gibs** as on the PC: a zombieman, shotgun guy or imp (DOOM II, TNT,
  Plutonia: also a chaingunner or Wolfenstein SS) killed by a hit that takes
  its health below minus its full health bursts, with the PC's frames and
  `DSSLOP`, and the hit pushes it away as on the PC (a kill without gibs and
  a living monster stay put). Rockets, barrels, the BFG and the berserk fist
  do it; bullets, shotgun pellets and the chainsaw do not (on the PC they are
  hits of their own, each too small).
* **Music** converted from each game's WAD.
* **Faster** renderer (*Engine limits and speed*).

### Fixes

Compared with the two cartridges:

* From The Ultimate DOOM cartridge, which fixed these in the original: using
  an already-used line goes on to the next line in reach (the original said
  "oof"); a sector whose floor type changes loses its old type; projectiles
  leave from half the monster's height (the Cyberdemon's rockets came out of
  its knees); a sound effect is no longer lost while the music driver is busy.
* On both cartridges: the player gets less hung up on walls (door frames,
  steps): a blocked move is tried along X only and Y only, as the PC's
  "stairstep" does; a monster that has lost its target by the time it
  attacks is skipped properly (the next queued attack was read one word off
  and ran as code: a hang); a wall whose first corner is exactly level with
  the viewer on the left is drawn at its distance, and a fireball, rocket
  or plasma shot at a target exactly due west rises or falls at the right
  rate (at exactly 180° the secant table was read far past its end); the
  music keeps its tempo while streamed sounds load, and a fight's sounds
  start without waiting for the music driver (it made one song step and
  ran one queued command per pass of its loop, however many timer ticks had
  gone by and commands were waiting); a sound effect the music driver
  answers late no longer piles up with the ones behind it and starts on
  several voices at once (the chainsaw's idle sound came in bursts with
  silences between).
* On the original cartridge: impassable windows and fences block the player
  from both sides; every monster of a level is created (the original had 100
  slots, its own levels need up to 162); a Cyberdemon killed outside E2M8 no
  longer writes a stray value to RAM.
* Changed from The Ultimate DOOM cartridge: E4M6 and E4M8 go on after the boss
  dies, as on the PC (the tagged doors open, the floor lowers). Floors that
  rise by their shortest lower texture rise 72 on E2M2, E3M2 and E4M7, as on
  the PC (the cartridge: 64), and E2M5's floor that is lowered while level
  with its highest neighbour stays (the cartridge raised it by 8).

## Cheats

The three cheats of The Ultimate DOOM cartridge, with its button sequences,
and a level select, entered in the pause menu: they do nothing while playing,
and take effect when the game goes on. Press each button on its own; a wrong
one starts that cheat over.

| Buttons | Cheat |
|---|---|
| R, A, Down ×5, A, L | full ammo, every weapon and key, 200% armor, at least 100% health |
| L, Right, Right, Down ×5, Left, Left, Down ×4 | invulnerability for 60 seconds |
| Right, Right, Down, Down, Left ×4, twice | the whole map and the monsters on it, for this level |
| Up, Up, Down, Down, Left, Right, Left, Right, R, L | level select: the pause menu gets *Which Level?* until the console is reset; Up/Down picks a level (Left/Right: nine at a time), A goes there with the current health, armor, weapons, ammo and skill (not while dead) |

## DOOM II, TNT and Plutonia

* The maps in one sequence: New Game → skill → MAP01, secret levels, level
  names, the three skies and MAP30's ending as on the PC.
* All DOOM II monsters and the super shotgun:

  | Thing | Here | Differs from the PC |
  |---|---|---|
  | Chaingunner | 4-shot burst | does not fire continuously |
  | Wolfenstein SS | as on the PC | |
  | Hell knight | claw or fireball | 600 HP (PC 500), scaled like the SNES Baron |
  | Arachnotron | 4 plasma bolts | does not fire continuously |
  | Mancubus | 3 volleys of 2 fireballs | volley pattern |
  | Revenant | punch or missile | missile does not home, no smoke |
  | Pain elemental | spits lost souls | no souls on death, no 20-soul limit |
  | Arch-vile | flame attack, raises the dead | no blast lift; heals with its attack frames |
  | Commander Keen | hangs from the ceiling | |
  | Boss brain, shooter | monsters appear at random spots; killing it ends the game | no cubes |

* Walls, sprites, weapons, sounds, title, intermission picture and music from
  the WAD; grates, bars and windows drawn see-through. The DOOM II monsters
  have their own sight, pain and death sounds (4 kHz, at most 1.47 s; the
  attacks keep the cartridge's sounds, the boss brain the Cyberdemon's). TNT's
  three skies and Plutonia's SKY2 are reworked pictures (`tools/skies/`).
* Maps left out, because each needs more than the engine allows:

  | Game | Left out | Why |
  |---|---|---|
  | TNT (20 of 32 maps) | MAP09, 16, 18, 19, 22, 31 | over 255 sectors |
  | | MAP20, 21, 27, 29, 31 | level RAM image over 43 KB |
  | | MAP23, 30 | map data over one 64 KB bank |
  | Plutonia (29 of 32 maps) | MAP23 | map data over one 64 KB bank |
  | | MAP28, 29 | level RAM image over 43 KB |

## Shareware DOOM

Episode 1 (E1M1–E1M9) from the shareware `DOOM1.WAD`: maps, walls, sprites,
weapons, sounds, music and the order screen from the WAD; the title is
`tools/title/TITLE.png`. Episodes 2–4 in the menu show the order screen. It
needs only 1.5 MB of the 8 MB file. The shareware licence allows passing on
`DOOM1.WAD` unchanged only: a ROM built from it is for your own use.

## Cartridge and memory map

The ROM file is **8 MB** (map `$20`, type `$15`: Super FX + RAM + battery,
128 KB GSU RAM), laid out as `GSU_4MB_LAYOUT_SPEC.md` describes:

| file offset | CPU | GSU | contents |
|---|---|---|---|
| `$000000-$1FFFFF` | `$00-$3F:8000` | `$00-$3F` | **window A**: code, walls and sprites, colour maps, sector data, music, menus, pictures, weapons, status bar |
| `$200000-$3FFFFF` | – | – | unused (`$FF`) |
| `$400000-$5FFFFF` | – | `$40-$5F` | **window B**: the map data the GSU reads (BSP, areas, vertexes, segs), level RAM images, tables |
| `$600000-$7FFFFF` | – | – | unused (`$FF`) |

ares and the stock sd2snes / FXPak Pro Super FX core map the file this way.
`tools/mesence-doomfx.patch` adds the map to MesenCE; `tools/aresrun` runs a
ROM in ares and can check every ROM read against the map.

## Engine limits and speed

* Per map: 255 sectors, 1664 BSP nodes and areas, 180 fixed and up to 300
  moving objects, map data in one 64 KB bank, a 43 KB level RAM image.
* Per frame: 127 visible sectors; lists that would overflow leave the rest
  out for that frame instead of hanging.

| level | fps (MesenCE, real Super FX clock) |
|---|---|
| E1M1 | 17.4 |
| E3M5 | 17.8 |
| E4M2 | 9.6 |
| E4M8 | 11.3 |

The frame rate is capped at 20 fps.

## Source

```
doom.asm            master file
src/                engine (the original modules and this port's), headers, macros,
                    the music driver (SPC700)
tools/              build, conversion and test tools
docs/TECHNICAL.md   conversions, memory map, save format, song format, tools
```

The first commits are the translation: with the original data it assembles
byte for byte to the original tool chain's ROM. Later engine changes are
marked `this port` in the source.

## Credits / licence

Reality Engine and DOOM-FX source © Randal Linden, GPL v3 (the files in
`tools/doomfx-src/` are unchanged copies from it, with its `LICENSE`); DOOM ©
id Software (`RandomTable.bin` is DOOM's `rndtable`, GPL in the DOOM source
release). The Ultimate DOOM SNES content belongs to its owners and is read
from your cartridge; the music driver (`src/spc700/driver.asm`) is taken
apart from it: Sculptured Software's driver in Randy Linden's build for DOOM
(the 1995 cartridge stamps it `SNDDRVR`, `DOOM`, `RANDYL`). The rumble
protocol is Limited Run Games'
(`snes-rumble`, Randal Linden's *Super NES Rumble Controller Support*); the
effect waves are the FX3 cartridge's. Conversion tools, asar port and
extensions: this project, GPL v3.
