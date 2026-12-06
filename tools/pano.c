/* Rays cast through a level's segs, front to back, Doom's way down each ray: the kernel of tools/pano.py. */
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef struct { double t; int i; } Hit;
static int cmp(const void *a, const void *b) {
    double d = ((const Hit *)a)->t - ((const Hit *)b)->t;
    return d < 0 ? -1 : d > 0;
}
static int row(double h, double viewz, double sc, int H) {
    double r = floor(H / 2 - (h - viewz) * sc + 0.5);
    return r < 0 ? 0 : r > H ? H : (int)r;
}
static int clampi(int v, int lo, int hi) { return v < lo ? lo : v > hi ? hi : v; }

/* tmin: nothing nearer is there at all; tmax: stop there, leaving 255 where the ray is still open
   seg: ax ay ex ey; segi: front back ucol lcol mcol; sect: floor ceil sky fcol ccol
   out: nray columns of H bytes; depth: per ray, how far the wall that closes it is */
void cast(int nseg, const double *seg, const int *segi, const int *sect,
          double px, double py, double viewz, int nray, const double *dir, const double *vs,
          int H, unsigned char *out, float *depth, double tmin, double tmax) {
    Hit *hits = malloc(sizeof(Hit) * nseg);
    for (int k = 0; k < nray; k++) {
        double dx = dir[2 * k], dy = dir[2 * k + 1];
        int n = 0;
        for (int i = 0; i < nseg; i++) {
            const double *s = seg + 4 * i;
            double den = dx * s[3] - dy * s[2];
            if (den >= 0) continue;                       /* only from its front */
            double rx = s[0] - px, ry = s[1] - py;
            double t = (rx * s[3] - ry * s[2]) / den;
            double u = (rx * dy - ry * dx) / den;
            if (t > tmin && u >= 0 && u < 1) { hits[n].t = t; hits[n].i = i; n++; }
        }
        qsort(hits, n, sizeof(Hit), cmp);
        unsigned char *col = out + (size_t)k * H;
        memset(col, tmax > 0 ? 255 : 0, H);
        int ct = 0, cb = H;
        depth[k] = 1e9f;
        for (int j = 0; j < n && ct < cb; j++) {
            if (tmax > 0 && hits[j].t > tmax) break;
            const int *sg = segi + 5 * hits[j].i;
            const int *fs = sect + 5 * sg[0];
            const int *bs = sg[1] >= 0 ? sect + 5 * sg[1] : 0;
            double sc = vs[k] / hits[j].t;
            int fc = fs[1], ff = fs[0];
            if (bs && fs[2] && bs[2]) fc = bs[1];         /* sky above both: no wall between them */
            int yl = clampi(row(fc, viewz, sc, H), ct, cb), yh = clampi(row(ff, viewz, sc, H), yl, cb);
            if (fc > viewz || fs[2]) memset(col + ct, fs[4], yl - ct);
            if (ff < viewz) memset(col + yh, fs[3], cb - yh);
            if (!bs || bs[1] <= ff || bs[0] >= fc || bs[1] <= bs[0]) {
                if (!bs) memset(col + yl, sg[4], yh - yl);
                else {
                    int m = clampi(row(bs[1], viewz, sc, H), yl, yh); memset(col + yl, sg[2], m - yl);
                    int m2 = clampi(row(bs[0], viewz, sc, H), m, yh); memset(col + m2, sg[3], yh - m2);
                    if (m2 > m) memset(col + m, sg[4], m2 - m);
                }
                depth[k] = (float)hits[j].t;
                ct = cb;
                break;
            }
            ct = yl; cb = yh;
            if (bs[1] < fc) { int m = clampi(row(bs[1], viewz, sc, H), yl, yh); memset(col + yl, sg[2], m - yl); ct = m; }
            if (bs[0] > ff) { int m = clampi(row(bs[0], viewz, sc, H), ct, yh); memset(col + m, sg[3], yh - m); cb = m; }
        }
    }
    free(hits);
}
