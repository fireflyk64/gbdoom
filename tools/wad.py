"""Doom WAD reading: level lumps and average texture/flat colours."""
import struct

LEVEL_LUMPS = ['THINGS', 'LINEDEFS', 'SIDEDEFS', 'VERTEXES', 'SEGS', 'SSECTORS', 'NODES', 'SECTORS', 'REJECT', 'BLOCKMAP']


def _name(b):
    return b.split(b'\0')[0].decode('ascii', 'replace').upper()


class Wad:
    def __init__(self, path):
        self.data = open(path, 'rb').read()
        magic, n, off = struct.unpack_from('<4sii', self.data, 0)
        assert magic in (b'IWAD', b'PWAD'), 'not a WAD'
        self.dir = []
        for i in range(n):
            pos, size, nm = struct.unpack_from('<ii8s', self.data, off + 16 * i)
            self.dir.append((_name(nm), pos, size))
        self._tex = None

    def lump(self, name, start=0):
        for i in range(start, len(self.dir)):
            if self.dir[i][0] == name:
                return self.data[self.dir[i][1]:self.dir[i][1] + self.dir[i][2]]
        return None

    def index(self, name):
        for i, d in enumerate(self.dir):
            if d[0] == name:
                return i
        return -1

    def levels(self):
        out = []
        for i, d in enumerate(self.dir):
            if i + 1 < len(self.dir) and self.dir[i + 1][0] == 'THINGS':
                out.append(d[0])
        return out

    # ---- colours ----
    def palette(self):
        p = self.lump('PLAYPAL')
        return [(p[3 * i], p[3 * i + 1], p[3 * i + 2]) for i in range(256)]

    def flat_color(self, name):
        if not hasattr(self, '_flats'):
            self._flats = {}
        if name in self._flats:
            return self._flats[name]
        pal = self.palette()
        s = self.index('F_START')
        if s < 0:
            s = self.index('FF_START')
        d = self.lump(name, max(s, 0))
        if d is None or len(d) < 4096:
            c = (128, 128, 128)
        else:
            c = _avg([pal[b] for b in d[:4096:7]])
        self._flats[name] = c
        return c

    def _patch_color(self, name):
        pal = self.palette()
        d = self.lump(name)
        if d is None:
            return None
        w, h = struct.unpack_from('<hh', d, 0)
        cols = []
        for x in range(0, w, max(1, w // 16)):
            o = struct.unpack_from('<i', d, 8 + 4 * x)[0]
            while d[o] != 0xFF:
                n = d[o + 1]
                cols += [pal[b] for b in d[o + 3:o + 3 + n:3]]
                o += n + 4
        return (_avg(cols), w * h) if cols else None

    def texture_color(self, name):
        if self._tex is None:
            self._tex = {}
            pn = self.lump('PNAMES')
            names = [_name(pn[4 + 8 * i:12 + 8 * i]) for i in range(struct.unpack_from('<i', pn, 0)[0])]
            pc = {}
            for lumpname in ('TEXTURE1', 'TEXTURE2'):
                t = self.lump(lumpname)
                if not t:
                    continue
                for i in range(struct.unpack_from('<i', t, 0)[0]):
                    o = struct.unpack_from('<i', t, 4 + 4 * i)[0]
                    tn = _name(t[o:o + 8])
                    npatch = struct.unpack_from('<h', t, o + 20)[0]
                    acc = [0, 0, 0]; wsum = 0
                    for k in range(npatch):
                        pi = struct.unpack_from('<h', t, o + 22 + 10 * k + 4)[0]
                        if pi not in pc:
                            pc[pi] = self._patch_color(names[pi])
                        if pc[pi]:
                            c, wgt = pc[pi]
                            for j in range(3):
                                acc[j] += c[j] * wgt
                            wsum += wgt
                    self._tex[tn] = tuple(a // wsum for a in acc) if wsum else (128, 128, 128)
        return self._tex.get(name, (128, 128, 128))

    # ---- level ----
    def level(self, name):
        i = self.index(name)
        assert i >= 0, 'no level ' + name
        L = {}
        for j in range(i + 1, min(i + 12, len(self.dir))):
            if self.dir[j][0] in LEVEL_LUMPS:
                L[self.dir[j][0]] = self.data[self.dir[j][1]:self.dir[j][1] + self.dir[j][2]]
        lv = Level()
        lv.name = name
        lv.things = [struct.unpack_from('<hhhhh', L['THINGS'], k) for k in range(0, len(L['THINGS']), 10)]
        lv.vertexes = [struct.unpack_from('<hh', L['VERTEXES'], k) for k in range(0, len(L['VERTEXES']), 4)]
        lv.linedefs = [struct.unpack_from('<HHhhhHH', L['LINEDEFS'], k) for k in range(0, len(L['LINEDEFS']), 14)]
        lv.sidedefs = []
        for k in range(0, len(L['SIDEDEFS']), 30):
            xo, yo, up, lo, mid, sec = struct.unpack_from('<hh8s8s8sH', L['SIDEDEFS'], k)
            lv.sidedefs.append((xo, yo, _name(up), _name(lo), _name(mid), sec))
        lv.segs = [struct.unpack_from('<HHhHhh', L['SEGS'], k) for k in range(0, len(L['SEGS']), 12)]
        lv.ssectors = [struct.unpack_from('<HH', L['SSECTORS'], k) for k in range(0, len(L['SSECTORS']), 4)]
        lv.nodes = [struct.unpack_from('<hhhh8hHH', L['NODES'], k) for k in range(0, len(L['NODES']), 28)]
        lv.sectors = []
        for k in range(0, len(L['SECTORS']), 26):
            fh, ch, ft, ct, light, special, tag = struct.unpack_from('<hh8s8shhh', L['SECTORS'], k)
            lv.sectors.append((fh, ch, _name(ft), _name(ct), light, special, tag))
        lv.blockmap = L.get('BLOCKMAP', b'')
        return lv


class Level:
    pass


def _avg(cols):
    n = len(cols)
    return tuple(sum(c[j] for c in cols) // n for j in range(3))
