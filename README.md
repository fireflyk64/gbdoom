# gbdoom

Doom levels on the Game Boy Color, drawn as a **tilemap of filled-edge tiles** instead of a framebuffer.
The idea is in [doom_filled_edge_atlas.html](doom_filled_edge_atlas.html): a flat-shaded Doom scene is mostly
uniform areas and straight boundaries, and every straight boundary through an 8×8 tile is one of 332 masks
(up to flips and colour reversal). Keep those 332 tiles resident in VRAM, and a frame is a map of tile numbers,
flips and palettes; only the cells where several edges meet are drawn as pixels.

This is a renderer and a walk-around so far, not the game: no doors, things, monsters, weapons or sound yet.

    make WAD=/path/to/doom.wad LEVEL=E1M1     # -> build/gbdoom.gbc   (rgbds, python3 + Pillow, cc)
    make web WAD=...                          # -> web/gbdoom.gbc; serve web/ over http to play in a browser
    make check WAD=...                        # the ROM against the reference, view by view (node + binjgb)

The WAD is yours (the shareware `doom1.wad` works); none is in this repository.
D-pad: turn and walk. The number at the bottom right is how many 60ths of a second the last picture took.

## How a frame is made

The picture is a strip of the cylinder round the player: 640 pixels a turn, 8-pixel cells, 80 cells a turn,
in four colours (white floors and ceilings, two greys for walls, black outlines). `tools/hybrid.py` is the
renderer in Python, in the Game Boy's integer arithmetic; `src/near.asm` is the same, line for line.

- **Far things** are not drawn at all. The build (`tools/pano.py`, `tools/hydata.py`) makes, for a place every
  64 units, a panorama of everything further than about 384 units, already as tile numbers and attributes.
  The ROM unpacks the panorama of the place nearest the player and copies the part in view into the map.
- **Near walls** (within 384 units; listed per subsector and eighth of a turn, front to back, by
  `tools/script.py`) are written over it as cells straight from their edges. A wall at distance `d` along its
  normal is `d / cos(t)` away along a ray at angle `t` from that normal, so the row of a height `h` at a cell
  boundary is `64 - (h - eye) * K * cos(t) / d`: three table lookups (logs) and an add, no multiply or divide.
  Between two cell boundaries an edge is straight, and its two rows pick the atlas tile.
- A cell is open (the far panorama shows), closed, or waiting: an edge with a doorway on one side, or a
  wall's end, takes its other colour from what is drawn behind or beside it later, or from the far cell.
- **Turning** is the scroll register alone, 60 times a second: strip cell `c` is map column `c & 31`.
- The map is double buffered and swapped in VBlank. Nothing is done per scan line but the status bar's split.

The earlier renderer (BSP walk, columns of runs, cells classified from columns) is still in the tree in
Python (`tools/engine.py`, `tools/cells.py`): the build uses it to make the far panoramas' cells and the
junction tiles. Its assembly is gone from the ROM but for the helpers in `src/render.asm`.

## Checked against a reference

`tools/check.py` runs the ROM in an emulator, puts the player at views all over the level, and compares the
map it made, cell for cell, with `tools/hybrid.py`'s. `tools/hybtest.py` and `tools/panolab.py` compare the
reference itself with true pictures; `tools/panowalk.py` makes a video of a walk.

## Where it stands

- E1M1: 40 of 40 test views identical to the reference.
- Speed (binjgb, Game Boy Color at double speed): turning is 60 a second, and only the columns that come
  into the window are drawn for it. The view is the screen's left 128 pixels (a black panel, the window layer,
  covers the rest: a narrower view is less to draw). A whole window after a step takes 3.8 VBlanks on average
  over the test views and 7.3 at worst (the renderer before the hybrid: 12.7 and 19). While the player walks, the window
  is redrawn in halves by turns, a half every 2 to 4 VBlanks in most of E1M1 (15 to 29 a second; the start
  room is the slowest, about 6 VBlanks a half); when nothing changes nothing is drawn. The aim is 30 whole
  pictures a second.
- Things (enemies, pickups, lamps) are hardware sprites (`tools/things.py`, `src/things.asm`): their pictures
  come from the WAD at build time, at seven sizes in three colours; the nearest six a table says the player's
  subsector can see are shown, moved with the scroll while turning.
- A first part of the rules (`src/game.asm`): pickups add to health, armor and ammunition (the bar shows them);
  button A fires a pistol at the nearest enemy in the middle of the view; enemies wake when seen, walk at the
  player and shoot; an enemy shot dead leaves its body; the player's death starts the level again. Button B
  opens a door by the player (it rises, waits and comes down again); the way out's switch starts the level
  again for now. The pistol shows at the bottom of the view, and a sight in the middle bursts when it fires.
  Enemies have two steps, a firing picture and a falling one; the imp throws a fireball (a thing that flies
  at the player until it meets him or a wall) and claws close by. Lines of sight are true ones (the blockmap's
  lines against the ray; a shut door stops it): the rules look for one thing's each time they run, in turn,
  and a thing is drawn, wakes and attacks only with it; the player's shot is checked on its own. Not yet:
  lifts, the other weapons, barrels, the next level, sound.
- The far panoramas of E1M1 are 908 places, about 1 MB; the ROM is 2 MB.
- Not tried on hardware.

## Next

- Speed: `tools/pcprof.cjs` (samples the program counter) shows no hot spot: an average view considers 48
  walls, draws 14, and walks 54 wall cell-columns for a 24-column window, at about 2,900 cycles each all told.
  Tried and not kept: a table giving all of an edge's cells for a cell column in one lookup (it replaced the
  per-cell tile lookups, and cost as much to index as they did). What is left is fewer wall cell-columns
  (a narrower view, a shorter near radius) or coarser ones.
- Look: thin things (two edges in one cell) come out as a line; an edge exactly on a cell boundary loses its
  outline; while walking the two halves of the window are of different moments, which shows as a seam down
  the middle; the far panorama is held still between places (sliding and stretching it with the scroll registers
  would move the near walls too).
- The game: doors and lifts (near ones are already drawn from the sectors' live heights; far ones are in the
  stored panoramas), things as sprites, the status bar, the weapon, sound.

## An experiment: whole panoramas, densely

`tools/panozip.py` and `tools/panoedge.py` ask how small a panorama of everything at every 8 units could be
stored (62,249 places in E1M1; a cartridge holds 8 MB), on a region of 10,387 of them. As tiles, a place
differs from one 8 units away in about a fifth of its cells, and nothing tried gets under 24 MB. As edges (at
each of the 80 cell boundaries, the surfaces down the column and the rows where they change) the rows move
little from place to place: about 157 bytes a place at the finest level, 11 MB for the level every 8 units and
3.7 MB every 16, by entropy estimate, exact, before anything lossy.

`tools/edgepack.py` is a byte format for such a place (each on its own, in blocks of 16 columns, with where
a wall's end falls in a cell column): 422 bytes a place, 6.7 MB for E1M1 every 16 units, 4.2 MB every 20,
2.9 MB every 24. `tools/edgeview.py` turns a place's edges into the view's cells with the tiles the ROM has:
4.5% of pixels unlike the exact four-colour picture of the same place over 150 views (the hybrid: 5.5%).
`tools/panoedgewalk.py` makes a video of a walk from stored places. No ROM draws from these yet.

## Thanks

The emulator in `web/` is [binjgb](https://github.com/binji/binjgb) (see `web/BINJGB-LICENSE`).
`include/hardware.inc` is from gbdev. Doom is id Software's; its source is GPL.
