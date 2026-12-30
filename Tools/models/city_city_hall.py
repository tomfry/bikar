"""City Hall (the former Greater London Authority building), More London, by Tower Bridge, for the London map's City
Loop.

What makes it recognisable: Foster's leaning glass egg, about 45 m tall and ten storeys, its round plan swelling from
a narrower foot to its widest part about a third of the way up, then closing in to a small sloping top; the whole
shape leaning back to the south, away from the river. Round the south, east and west each floor steps out over the
one below (and higher up steps back from it) in bands of glass and pale cladding, while the north face to the river
is one smooth sloping sheet of glazing in triangular panes.

Plain Python (city_kit.py): writes city-hall.obj and city-hall.far.obj into the London models. Modelled with the river
face to the north, so its yaw is about 0.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))
from london_1_kit import *
from london_1_kit import B

NAME, TITLE = "city-hall", "City Hall (More London)"
FR, PANEL, SOF, GL, NG, CON = 0xC9CED1, 0xA9B2B8, 0x7E868B, 0xA9C0CC, 0xBBD0DA, 0xA6A49D
HEIGHT, FLOORS = 45.0, 10
# The egg: half-axes across (x) and along (z), centred at height YC, leaning south by LEAN metres per metre up.
AX, AZ, AY, YC, LEAN, ZS = 24.6, 27.0, 30.0, 17.0, 0.24, 0.6


def egg(y, a, out=0.0):
    """The smooth egg at height y, `a` radians round from due north, clockwise from above."""
    f = math.sqrt(max(0.0, 1.0 - ((y - YC) / AY) ** 2)); return ((AX * f + out) * math.sin(a), y, ZS + LEAN * (y - YC) - (AZ * f + out) * math.cos(a))


def build(b):
    b.foot = 0; n = (24, 48, 72)[b.lod]; F = FLOORS; H = HEIGHT / F; half = round(n * 60 / 360)
    A = lambda k: 2 * PI * k / n; north = lambda k: min(k % n, n - k % n) < half or (k % n) == n - half
    def ringf(p0, p1, col, mat, k0=0, k1=None, up=0):
        """A strip round the building between two rings of (height, metres out from the floor's own line, that line's height)."""
        for k in range(k0, n if k1 is None else k1):
            if k1 is None and north(k): continue
            q = [pt(p0, k), pt(p0, k + 1), pt(p1, k + 1), pt(p1, k)]; c = egg(p0[0], 0); m = cen(q); o = (m[0], 0, m[2] - ZS - LEAN * (m[1] - YC))
            b.f(q, col, mat, (o[0], 0, o[2]) if not up else (0, up, 0))
    def pt(p, k): y, out, line = p; x, _, z = egg(line, A(k), out); return (x, y, z)
    # The river front: one leaning net of steel with a pane in every triangle, from the ground to the roof.
    fn, fh = (n, half) if b.lod else (2 * n, 2 * half); A = lambda k: 2 * PI * k / fn      # as fine far off as in full
    for i in range(F):
        y0, y1 = H * i, H * (i + 1)
        for k in range(-fh, fh):
            a0, a1, c1, c0 = egg(y0, A(k)), egg(y0, A(k + 1)), egg(y1, A(k + 1)), egg(y1, A(k))
            for T in (((a0, a1, c1), (a0, c1, c0)) if (i + k) % 2 else ((a0, a1, c0), (a1, c1, c0))): b.pane(list(T), mix(NG, GL, b.rng.random()))
            if not b.lod:                                            # far off, the same net in flat strips
                dn = lambda p: unit((p[0] / AX ** 2, (p[1] - YC) / AY ** 2, (p[2] - ZS - LEAN * (p[1] - YC)) / AZ ** 2)); O = 0.12
                for p, q, w in ((a0, a1, 0.24), (a0, c0, 0.24), (*((a0, c1) if (i + k) % 2 else (a1, c0)), 0.2), *([(a1, c1, 0.24)] if k == fh - 1 else [])):
                    m = dn(lerp(p, q, 0.5)); d = unit(tuple(v - u for u, v in zip(p, q))); s = mul(unit((d[1] * m[2] - d[2] * m[1], d[2] * m[0] - d[0] * m[2], d[0] * m[1] - d[1] * m[0])), w / 2); P, Q = add(p, mul(m, O)), add(q, mul(m, O)); b.f([add(P, s), add(Q, s), add(Q, mul(s, -1)), add(P, mul(s, -1))], FR, "steelwork", m)
            if b.lod:
                w = 0.2; up = lambda p: (p[0], (p[1] - YC) * 0.5, p[2] - ZS)
                b.beam(a0, a1, w, w, FR, "steelwork", up=up(a0), caps=False, skip=(3,)); b.beam(a0, c0, w, w, FR, "steelwork", up=up(a0), caps=False, skip=(3,)); b.beam(*((a0, c1) if (i + k) % 2 else (a1, c0)), w * 0.8, w * 0.8, FR, "steelwork", up=up(a0), caps=False, skip=(3,))
    # Everywhere else each floor is a ring of its own, set out from or back from the one below: a deep opaque sill
    # band, glass set back over it between fins, a slab edge on top, and a ledge or a soffit to the next.
    A = lambda k: 2 * PI * k / n
    for i in range(F):
        y0, y1 = H * i, H * (i + 1); L = (y0 + y1) / 2; e = 0.5 * (2 if not b.lod else 1)
        if b.lod:
            ringf((y0, 0.12, L), (y0 + 1.15, 0.12, L), PANEL, "steelwork"); ringf((y0 + 1.15, 0.12, L), (y0 + 1.15, -0.25, L), FR, "steelwork", up=1); ringf((y1 - 0.55, -0.25, L), (y1 - 0.55, 0.25, L), SOF, "steelwork", up=-1); ringf((y1 - 0.55, 0.25, L), (y1, 0.25, L), FR, "steelwork")
            if b.lod > 1: ringf((y0 + 0.55, 0.15, L), (y0 + 0.62, 0.15, L), SOF, "steelwork")
        else: ringf((y0, 0.12, L), (y0 + 1.15, 0.12, L), PANEL, "steelwork"); ringf((y1 - 0.55, 0.12, L), (y1, 0.12, L), FR, "steelwork")
        for k in range(n):
            if north(k): continue
            t0, t1 = y0 + 1.15, y1 - 0.55; o = -0.25 if b.lod else 0.12
            b.pane([pt((t0, o, L), k), pt((t0, o, L), k + 1), pt((t1, o, L), k + 1), pt((t1, o, L), k)], GL)
            if b.lod:
                p, q = pt((t0, 0.0, L), k), pt((t1, 0.0, L), k); d = (p[0], 0, p[2] - ZS - LEAN * (L - YC)); b.beam(p, q, 0.12, 0.42, FR, "steelwork", up=unit(d), caps=False, skip=(3,))
                if b.lod > 1: p, q = (lerp(pt((t, -0.12, L), k), pt((t, -0.12, L), k + 1), 0.5) for t in (t0, t1)); b.beam(p, q, 0.07, 0.2, FR, "steelwork", up=unit(d), caps=False, skip=(3,))
        if not b.lod:                                                # its fins far off: flat strips, as many as in full
            for k in range(2 * n):
                if north(k // 2): continue
                p, q = (lerp(pt((t, 0.2, L), k // 2), pt((t, 0.2, L), k // 2 + 1), (k % 2) / 2) for t in (y0 + 1.15, y1 - 0.55)); d = unit((p[0], 0, p[2] - ZS - LEAN * (L - YC))); s = (-d[2] * 0.12, 0, d[0] * 0.12)
                b.f([add(p, s), add(p, mul(s, -1)), add(q, mul(s, -1)), add(q, s)], FR, "steelwork", d)
        # The ledge between this floor and the next.
        if i + 1 < F:
            N2 = (y1 + y1 + H) / 2; r0, r1 = (egg(l, PI)[2] - ZS - LEAN * (y1 - YC) for l in (L, N2))
            for k in range(n):
                if north(k): continue
                q = [pt((y1, 0.25 if b.lod else 0.1, L), k), pt((y1, 0.25 if b.lod else 0.1, L), k + 1), pt((y1, 0.12, N2), k + 1), pt((y1, 0.12, N2), k)]; m = [math.hypot(p[0], p[2] - ZS - LEAN * (y1 - YC)) for p in q]
                b.f(q, CON if m[0] > m[3] else SOF, "concrete", (0, 1 if m[0] > m[3] else -1, 0))
    for sg in (-1, 1):                                               # the cheeks where the stepped floors meet the net
        for i in range(F):
            y0, y1 = H * i, H * (i + 1); L = (y0 + y1) / 2; k = sg * half; q = [egg(y0, A(k)), egg(y1, A(k)), pt((y1, 0.25, L), k), pt((y0, 0.12, L), k)]
            if area3(q) > 0.02: b.f(q, SOF, "steelwork", (-sg * 0.3, 0, -1)); b.f(q, SOF, "steelwork", (sg * 0.3, 0, 1))
    # Its top slice, tilted to the river: the terrace, its glass rail, and the drum of the lift and plant under a lens roof.
    top = [egg(HEIGHT, A(k)) if north(k) or k == n - half or k == half else pt((HEIGHT, 0.25, HEIGHT - H / 2), k) for k in range(n)]; b.f(top, CON, "concrete", (0, 1, 0))
    for k, j in ((half, half + 1), (n - half, n - half - 1)): b.f([egg(HEIGHT, A(k)), pt((HEIGHT, 0.25, HEIGHT - H / 2), k), pt((HEIGHT, 0.25, HEIGHT - H / 2), j)], CON, "concrete", (0, 1, 0))      # its corners beside the net
    c = (0, HEIGHT, ZS + LEAN * (HEIGHT - YC)); I = [lerp(p, c, 0.32) for p in top]; hh = lambda p: HEIGHT + 1.45 + 0.14 * (p[2] - c[2])
    for k in range(n):
        p, q = I[k], I[(k + 1) % n]; b.pane([p, q, (q[0], hh(q) - 0.3, q[2]), (p[0], hh(p) - 0.3, p[2])], GL); out = unit((p[0], 0, p[2] - c[2]))
        P, Q = (add(v, mul(unit((v[0], 0, v[2] - c[2])), 0.5)) for v in (p, q)); b.f([(P[0], hh(p) - 0.3, P[2]), (Q[0], hh(q) - 0.3, Q[2]), (Q[0], hh(q), Q[2]), (P[0], hh(p), P[2])], FR, "steelwork", out); b.f([(P[0], hh(p), P[2]), (Q[0], hh(q), Q[2]), (c[0], hh(c) + 0.55, c[2])], PANEL, "steelwork", (0, 1, 0))
        if b.lod:
            b.f([(P[0], hh(p) - 0.3, P[2]), (Q[0], hh(q) - 0.3, Q[2]), (q[0], hh(q) - 0.3, q[2]), (p[0], hh(p) - 0.3, p[2])], SOF, "steelwork", (0, -1, 0))
            E0, E1 = (lerp(v, c, 0.03) for v in (top[k], top[(k + 1) % n])); b.beam((E0[0], HEIGHT, E0[2]), (E0[0], HEIGHT + 1.15, E0[2]), 0.07, 0.07, FR, "steelwork", caps=False)
            for y in (0.6, 1.15): b.beam((E0[0], HEIGHT + y, E0[2]), (E1[0], HEIGHT + y, E1[2]), 0.06, 0.06, FR, "steelwork", caps=False)
    # The way in on the south side, under a glass canopy.
    if b.lod:
        z = egg(2.2, PI)[2]
        b.box(-4.6, 4.6, 0, 3.3, z - 1.0, z + 0.55, FR, "steelwork", skip="nb")
        for k in range(6): b.pane([(4.3 - 1.43 * (k + 1), 0.1, z + 0.58), (4.3 - 1.43 * k, 0.1, z + 0.58), (4.3 - 1.43 * k, 3.0, z + 0.58), (4.3 - 1.43 * (k + 1), 3.0, z + 0.58)], 0xC8D6DC)


def area3(q): n = newell(q); return math.sqrt(dot(n, n)) / 2

if __name__ == "__main__":
    for l in (0, 1):
        b = B(NAME, l); build(b); b.write(TITLE + (", far" if l == 0 else ""), note="city_city_hall.py, with gen/london_1_kit.py")
