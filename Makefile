# gbdoom: make WAD=/path/to/doom.wad [LEVEL=E1M1]   -> build/gbdoom.gbc
#         make check WAD=...   the ROM against the reference renderer, view by view (needs node and binjgb)
#         make web   WAD=...   web/gbdoom.gbc, to play in a browser (serve web/ over http)
# needs rgbds, python3 with Pillow, and a C compiler (for the visibility precomputation)
WAD   ?= doom1.wad
LEVEL ?= E1M1
# TILES=0: the wall-end columns' cells are worked out as the game runs, not stored: the level is 2.5 MB smaller
TILES ?= 0
PY    ?= python3
SRC = src/main.asm src/math.asm src/render.asm src/collide.asm src/present.asm src/edges.asm src/things.asm src/game.asm
TOOLS = tools/mkdata.py tools/level.py tools/wad.py tools/atlas.py tools/pvs.py tools/pvs.c tools/script.py tools/junction.py tools/cells.py tools/engine.py tools/hybrid.py tools/hydata.py tools/edata.py tools/edgepack.py tools/edgeview.py tools/panoedge.py tools/things.py tools/pano.py tools/pano.c tools/panolab.py

all: build/gbdoom.gbc

# which level the data is of: changing WAD or LEVEL rebuilds it
build/level: FORCE
	@mkdir -p build
	@echo "$(WAD) $(LEVEL) $(TILES)" | cmp -s - $@ || echo "$(WAD) $(LEVEL) $(TILES)" > $@
FORCE:

build/data.inc: $(TOOLS) $(WAD) build/level
	TILES=$(TILES) $(PY) tools/mkdata.py $(WAD) $(LEVEL)

build/main.o: $(SRC) build/data.inc include/hardware.inc
	rgbasm -I . -I include -o $@ src/main.asm

build/gbdoom.gbc: build/main.o
	rgblink -o $@ -n build/gbdoom.sym -m build/gbdoom.map build/main.o
	rgbfix -v -C -m MBC5+RAM+BATTERY -r 3 -p 0xFF -t GBDOOM $@ > /dev/null

check: build/gbdoom.gbc
	$(PY) tools/check.py $(WAD) $(LEVEL) 40

web: build/gbdoom.gbc
	cp build/gbdoom.gbc web/gbdoom.gbc

clean:
	rm -rf build
.PHONY: all check web clean FORCE
