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
flat surfaces in the level's colours with black outlines. The view is the screen's left 128 pixels.

- **The build** (`tools/pano.py`, `tools/panoedge.py`, `tools/edgepack.py`, `tools/edata.py`) makes, for a
  place every 22 units of the level, the whole turn seen from it, and keeps it as edges: at each of the 80
  cell boundaries, the surfaces down the column and the rows where they change, with where a wall's end falls
  between two boundaries. Packed in bytes, each place on its own: about 425 bytes, 3.5 MB for E1M1. A place that sees a door
  has a patch for it: the columns that are otherwise when the door is open (2,159 places, 0.24 MB). The places' banks may be past 255 (the ninth bank bit).
- **The ROM** (`src/edges.asm`, which is `tools/edgeview.py` line for line) unpacks the place nearest the
  player when he comes to it, and makes each cell column of the view from the two boundaries either side:
  an edge between surfaces both have runs straight from one row to the other and its cells come from the edge
  table; where the boundaries differ, the band between is drawn flat in two parts with an upright line.
  There are no walls, sight lines or draw order at run time.
- **Between places** there is one picture in between: near a place the view is that place's own; further off,
  the two places half and half (the columns of one, with the rows of those the other has the same surfaces in
  moved half way). Finer steps were tried and cost more pictures than there is time to draw.
- **Colours** (`tools/colours.py`, `tools/edata.py`): a palette is three colours and black. The build chooses
  sixteen of the level's colours and eight palettes for the whole level, so a surface's colour never changes
  as the player walks, with tables from a cell's surfaces to its palette and tile. About 73% of cells get
  exactly their own colours; the rest (mostly edges between two colours no palette has together) the nearest.
  (A set of palettes for each block of places serves 92%, but colours then change from block to block.)
- **Turning** is the scroll register alone, 60 times a second: strip cell `c` is map column `c & 31`; only
  the columns that come into the window are made.
- The map is double buffered and swapped in VBlank. Nothing is done per scan line but the bar's split.

Earlier renderers are in the history and partly in the tree: the first (BSP walk, columns of runs:
`tools/engine.py`, `tools/cells.py`), and a hybrid of stored far panoramas with near walls drawn in real time
(`tools/hybrid.py`, `tools/hydata.py`, `src/near.asm`, no longer built).

## Checked against a reference

`tools/check.py` runs the ROM in an emulator, puts the player at views all over the level, and compares the
map it made, cell for cell, with `tools/edgeview.py`'s from the same stored place. `tools/edgeview.py` itself
compares what a stored place gives with the exact picture; `tools/panoedgewalk.py` makes a video of a walk.

## Where it stands

- E1M1: 40 of 40 test views identical to the reference.
- Speed (binjgb, Game Boy Color at double speed): turning is 60 a second. A whole window (18 cell columns)
  takes 1.45 VBlanks on average over 300 views and 3.26 at worst (1.75 and 4.09 before the long column path
  was tightened; `tools/worst.txt` has the twelve slowest views, `node tools/pcprof.cjs -l $(cat
  tools/worst.txt)` profiles them: 3.40 VBlanks before, 2.67 now).
  What a wall-end column shares with its left neighbour (surfaces from the top, from the bottom:
  `edgepack.pq`) is stored with it, a byte, so the column code need not compare the two: 0.5 MB more
  (the level is 7.4 MB, 454 banks), 2% off the slowest views. The map as drawn is copied for VBlank to
  send, so the next picture is begun at once. Walking through E1M1 shows 13 to 23 pictures a second.
- Busy places (`HEAVY` in `tools/edata.py`, off at 0 as it is now): at 26, the places with a wall's end in 26
  or more of their 80 cell columns (3,596 of E1M1's 8,110) show no picture in between them and their
  neighbours, the slow one: a whole window then takes 1.2 VBlanks on average and 2.3 at worst, but the view
  moves a whole place at a time there. Backed out after play: the level stopped reading as one place.
- `tools/playcheck.py` plays at random (walking, turning, stopping) and compares the map the ROM has drawn at
  each stop with the reference's for where the player stands: 60 of 60 stops the same.
- Places every 11 units, made from key places (`tools/edata.py`, `edgepack.pack_child`; `tools/dense.py` was
  the experiment). The jumps from picture to picture near walls were the 22-unit grid's, the same in every
  build. Now the places of the old grid are key places, packed on their own as before (8,111, 3.4 MB), and
  between each two along the grid's lines is a place made from them (16,133, 1.9 MB, 117 bytes each): a
  column is a key place's, or the mean of the two, or one of those with its rows moved, or its own; rows within
  one of the true ones count as right. There are no pictures mixed from two places any more, and no places off
  the key places' lines both ways. The ROM keeps two key places unpacked and makes the place between them in a
  third buffer, a block of 16 columns at a time. While a door a place's key places see is open, the first of
  them is shown instead. Pixels unlike the true view over a walk in the Python renderer: 12.0% before, 7.1%.
  The level is 6.9 MB (422 banks). 40 of 40 views and 120 of 120 stops of random play are the reference's.
- Ready-made cells for every place were measured and do not fit: 24.5 wall-end columns a place, 399 bytes
  as runs, 9.7 MB in all with 1.5 MB free; 370,698 of the 594,000 columns are distinct, so a dictionary does not
  help, and only 19% of a between-place's are a key place's cell for cell. Nor is leaving unchanged columns
  undrawn worth much: 28% of a between-place's cell columns are just a key place's, but 8% of its wall-end ones.
  (`LOCALS=1 node tools/playprof.cjs ...` profiles play by local label.)
- Ready-made cells (`make TILES=1`; not built now: they are of key places only and do not fit beside the rest): the cell columns where a wall's end falls are the slow ones
  to work out, so each place stores their finished cells (tile and attributes, in runs: about 400 bytes a
  place) and its own picture copies them. `make TILES=0` leaves them out: the level is 3.7 MB, not 7.4, and
  a whole window takes 1.8 VBlanks on average.
- A place is stored in five blocks of 16 columns, each with its ready-made cells, and a block is unpacked
  only when the view first needs it: two or three of the five for a view, the rest as the player turns.
- Each place's stream begins with which of the level's things it sees: a thing that has not moved is shown,
  and wakes, by that, with no looking for a line of sight (enemies awake, and all things while a door is open,
  are looked for as before).
- `tools/stucktest.cjs` walks the player about at random and looks for places he cannot leave: none in 47
  tries round the level's stairs.
- A door that is not shut shows open, by its patch over each place that sees it; it does not rise in the
  picture, it is shut or open.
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
