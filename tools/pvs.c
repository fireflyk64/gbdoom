/* Which wall pieces (segs) can be seen from a point: rays just either side of every vertex, stopped by
   one-sided walls.  Each seg is tried only against the rays inside the angle it spans.
   Built and called by tools/pvs.py. */
#include <math.h>
#include <stdlib.h>

typedef struct { double a, dx, dy, tb; } Ray;
static int cmp(const void *p, const void *q) { double d = ((const Ray *)p)->a - ((const Ray *)q)->a; return d < 0 ? -1 : d > 0; }
static int lower(const Ray *r, int n, double a) { int lo = 0, hi = n; while (lo < hi) { int m = (lo + hi) / 2; if (r[m].a < a) lo = m + 1; else hi = m; } return lo; }

void pvs_point(double px, double py, int nv, const double *vx, const double *vy,
               int ns, const double *ax, const double *ay, const double *bx, const double *by,
               const unsigned char *solid, unsigned char *vis)
{
    const double PI = 3.14159265358979323846, M = 2e-3;
    int nr = 0;
    Ray *rays = malloc(sizeof(Ray) * nv * 2);
    for (int k = 0; k < nv; k++) {
        double base = atan2(vy[k] - py, vx[k] - px);
        for (int j = -1; j <= 1; j += 2) {
            double a = base + j * 2e-4;
            if (a > PI) a -= 2 * PI;
            if (a < -PI) a += 2 * PI;
            rays[nr].a = a; rays[nr].dx = cos(a); rays[nr].dy = sin(a); rays[nr].tb = 1e30; nr++;
        }
    }
    qsort(rays, nr, sizeof(Ray), cmp);
    for (int pass = 0; pass < 2; pass++) {
        for (int i = 0; i < ns; i++) {
            if (pass == 0 && !solid[i]) continue;
            if (pass == 1 && vis[i]) continue;
            double rx = ax[i] - px, ry = ay[i] - py, sx = bx[i] - px, sy = by[i] - py;
            double ex = sx - rx, ey = sy - ry;
            double a1 = atan2(ry, rx), a2 = atan2(sy, sx), lo = a1 < a2 ? a1 : a2, hi = a1 < a2 ? a2 : a1;
            int r0[2], r1[2], nrange = 1;
            if (hi - lo > PI) {                       /* the span crosses the +-pi cut */
                r0[0] = lower(rays, nr, hi - M); r1[0] = nr; r0[1] = 0; r1[1] = lower(rays, nr, lo + M); nrange = 2;
            } else {
                r0[0] = lower(rays, nr, lo - M); r1[0] = lower(rays, nr, hi + M);
                if (lo - M < -PI) { r0[1] = lower(rays, nr, lo - M + 2 * PI); r1[1] = nr; nrange = 2; }
                else if (hi + M > PI) { r0[1] = 0; r1[1] = lower(rays, nr, hi + M - 2 * PI); nrange = 2; }
            }
            for (int g = 0; g < nrange && !(pass == 1 && vis[i]); g++)
                for (int r = r0[g]; r < r1[g]; r++) {
                    double den = rays[r].dx * ey - rays[r].dy * ex;
                    if (fabs(den) < 1e-12) continue;
                    double t = (rx * ey - ry * ex) / den, u = (rx * rays[r].dy - ry * rays[r].dx) / den;
                    if (t > 1e-7 && u >= -1e-6 && u <= 1 + 1e-6) {
                        if (pass == 0) { if (t < rays[r].tb) rays[r].tb = t; }
                        else if (t <= rays[r].tb * (1 + 1e-6) + 0.05) { vis[i] = 1; break; }
                    }
                }
        }
    }
    free(rays);
}
