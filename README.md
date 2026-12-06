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

Build time (`tools/`), from any level of a WAD:

- `wad.py`, `level.py`: the level's vertexes, segs, subsectors, BSP nodes, sectors; one flat colour per
  floor, ceiling and wall (the texture's average, shaded by the sector's light and the wall's direction),
  reduced to 48 colours a level.
- `pvs.py`, `pvs.c`: what each subsector can see (rays past every vertex from points all over the subsector,
  stopped by one-sided walls), as bit masks over nodes, subsectors and segs.
- `atlas.py`: the 332 edge tiles, and for every four column heights the tile that is that edge.
- `mkdata.py`: all of it as ROM banks, with a blockmap and the lines for walking into walls.

On the Game Boy (`src/`), per frame:

1. `render.asm`: walk the BSP front to back, leaving out what the visibility masks and the view's edges
   rule out. Each wall piece is transformed, clipped to the view, and its edges stepped across its columns,
   Doom's way (`R_StoreWallRange`), except that a column gets *runs of colour* rather than pixels.
   There are 80 columns, each two pixels wide (as Doom's low detail), and 128 rows.
2. `present.asm`, `Finalize`: each column's runs become 16 bands of 8 rows: one colour, or "several".
3. `present.asm`, `Classify`: each 8×8 cell gets one tile, in four colours: white floors and ceilings, two
   greys for walls (by the way they face), black outlines between surfaces.
   - one surface: a fill (with a line at its right or bottom if the next cell is another surface);
   - two surfaces either side of a straight edge: the four columns' heights look up an atlas tile, which
     carries the edge in one bit plane and its outline in the other, so sloped edges come out at full
     resolution although the columns are two pixels wide;
   - an upright boundary: one of 27 tiles;
   - anything else (a junction): one of 146 tiles *learnt for the level at build time* (`tools/junction.py`),
     looked up by what is cheap to know of the cell: the fills at its corners, where neighbouring columns
     differ along its top and bottom, and which columns have a boundary. Nothing is drawn pixel by pixel.
4. Colours: eight fixed palettes (each pair of fills an edge can have either side, and one with all four
   colours). Nothing is changed during the frame, which leaves the sprite palettes free for things in colour.
5. The map is double buffered and swapped in VBlank.

## Checked against a reference

`tools/engine.py` (columns) and `tools/cells.py` (cells) are the renderer in Python, in the same
integer arithmetic as the assembly. `tools/check.py` runs the ROM in an emulator, puts the player at views
all over the level, and compares every column's runs and every pixel of the screen with the reference.

## Where it stands

- E1M1: 40 of 40 test views identical to the reference, pixel for pixel; E1M3: 16 of 16.
- Speed (binjgb, Game Boy Color at double speed): 4 to 20 VBlanks a picture on E1M1, 14 on average over the
  test views (10 on E1M3). The first working version, in 48 colours with per-row palettes and drawn tiles,
  took 40. Of the worst view's 20: BSP walk 2, wall setup 7, columns 5, bands 2, cells 4.
- A junction tile differs from the exact picture in 17 to 20 of its 64 pixels on average.
- Not tried on hardware.

## Next

- Speed: the aim is 30 pictures a second. Next: cells straight from the walls' edge lines instead of from
  columns (the note's own proposal: it replaces the columns, the bands and most of the cells' work); the
  visible walls of each subsector listed in order at build time, instead of the BSP walk; division and
  rotation from tables; perhaps a smaller view.
- Precomputed panoramas (an experiment, in Python only): `tools/pano.py` makes the whole turn seen from a place
  as one picture; `tools/panolab.py WAD LEVEL walk.gif` measures, against true views, showing the nearest stored
  panorama, sliding and stretching it with the scroll registers, and a hybrid: walls nearer than R drawn in
  real time over a panorama of the far things only, stored on a much coarser grid.
- The game: doors and lifts (sector heights are already read from RAM), things as sprites, the status bar,
  the weapon, sound. The GPL Doom source's play code (`p_*.c`) would be ported on top of this renderer.
- Levels bigger than E1M1's order of size need the visibility precomputation made faster.

## Thanks

The emulator in `web/` is [binjgb](https://github.com/binji/binjgb) (see `web/BINJGB-LICENSE`).
`include/hardware.inc` is from gbdev. Doom is id Software's; its source is GPL.
