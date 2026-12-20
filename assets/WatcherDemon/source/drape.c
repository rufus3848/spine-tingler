// Cloth for watcher.py: position-based dynamics on a grid, against a body given as a distance field.
// gcc -O3 -march=native -ffast-math -shared -fPIC -o drape.so drape.c -lm
#include <math.h>
#include <stdlib.h>
typedef struct { int a, b; float l, k; } C;
static float sdf(const float *d, const int *n, const float *lo, float h, const float *p) {
  float f[3]; int i[3];
  for (int q = 0; q < 3; q++) { float u = (p[q] - lo[q]) / h; if (u < 0) u = 0; if (u > n[q] - 1.001f) u = n[q] - 1.001f; i[q] = (int)u; f[q] = u - i[q]; }
  float r = 0;
  for (int x = 0; x < 2; x++) for (int y = 0; y < 2; y++) for (int z = 0; z < 2; z++)
    r += (x ? f[0] : 1 - f[0]) * (y ? f[1] : 1 - f[1]) * (z ? f[2] : 1 - f[2]) * d[((i[0] + x) * n[1] + i[1] + y) * n[2] + i[2] + z];
  return r;
}
// P[nr*nc*3] in and out. w = inverse mass (0 = pinned). gu, gv = how much too big round and down. bend 0..1. thick = gap to the body
void drape(float *P, const float *w, int nr, int nc, int closed, float gu, float gv, float bend, const float *d, const int *dn, const float *lo, float h, float thick, float grav, float damp, int steps, int iters) {
  int n = nr * nc, m = 0; C *c = malloc(sizeof(C) * n * 6); float *V = calloc(n * 3, 4), *O = malloc(n * 12);
#define ADD(I, J, G, K) { int a_ = (I), b_ = (J); float dx = P[a_*3]-P[b_*3], dy = P[a_*3+1]-P[b_*3+1], dz = P[a_*3+2]-P[b_*3+2]; c[m++] = (C){a_, b_, sqrtf(dx*dx+dy*dy+dz*dz) * (G), (K)}; }
  for (int i = 0; i < nr; i++) for (int j = 0; j < nc; j++) {
    int j1 = j + 1 < nc ? j + 1 : (closed ? 0 : -1), j2 = j + 2 < nc ? j + 2 : (closed ? j + 2 - nc : -1), q = i * nc + j;
    if (j1 >= 0) ADD(q, i * nc + j1, gu, 1);
    if (i + 1 < nr) ADD(q, q + nc, gv, 1);
    if (i + 1 < nr && j1 >= 0) { ADD(q, (i + 1) * nc + j1, (gu + gv) / 2, 0.35f); ADD(q + nc, i * nc + j1, (gu + gv) / 2, 0.35f); }
    if (j2 >= 0) ADD(q, i * nc + j2, gu, -bend);
    if (i + 2 < nr) ADD(q, q + 2 * nc, gv, -bend);
  }
  for (int i = m - 1; i > 0; i--) { int j = rand() % (i + 1); C t = c[i]; c[i] = c[j]; c[j] = t; }
  float dt = 1 / 60.f;
  for (int s = 0; s < steps; s++) {
    for (int i = 0; i < n; i++) for (int q = 0; q < 3; q++) { O[i*3+q] = P[i*3+q]; if (w[i] > 0) { V[i*3+q] = (V[i*3+q] + (q == 2 ? -grav * dt : 0)) * damp; P[i*3+q] += V[i*3+q] * dt * w[i]; } }
    for (int it = 0; it < iters; it++) {
      for (int k = 0; k < m; k++) {
        int a = c[k].a, b = c[k].b; float wa = w[a], wb = w[b], ws = wa + wb; if (ws <= 0) continue;
        float *p = P + a*3, *q = P + b*3, x = q[0]-p[0], y = q[1]-p[1], z = q[2]-p[2], l = sqrtf(x*x+y*y+z*z) + 1e-9f, kk = c[k].k;
        if (kk < 0) { if (l >= c[k].l) continue; kk = -kk; }  // (bending: it only resists being folded up)
        float g = kk * (l - c[k].l) / l / ws; p[0] += x*g*wa; p[1] += y*g*wa; p[2] += z*g*wa; q[0] -= x*g*wb; q[1] -= y*g*wb; q[2] -= z*g*wb;
      }
      for (int i = 0; i < n; i++) if (w[i] > 0) {
        float *p = P + i*3, r = sdf(d, dn, lo, h, p) - thick; if (r >= 0) continue;
        float e = h * 0.7f, g[3], l = 0;
        for (int q = 0; q < 3; q++) { float a[3] = {p[0],p[1],p[2]}, b[3] = {p[0],p[1],p[2]}; a[q] += e; b[q] -= e; g[q] = sdf(d, dn, lo, h, a) - sdf(d, dn, lo, h, b); l += g[q]*g[q]; }
        l = sqrtf(l) + 1e-9f; for (int q = 0; q < 3; q++) { p[q] -= r * g[q] / l; p[q] += (O[i*3+q] - p[q]) * 0.12f; }  // (and it drags)
      }
    }
    for (int i = 0; i < n * 3; i++) V[i] = (P[i] - O[i]) / dt;
  }
  free(c); free(V); free(O);
}
