"""The Elizabeth Tower, the BT Tower, the mosque in Regent's Park and the London Eye."""
from london_1_kit import *
from london_1_arches import clock


def big_ben(b):
    """The Elizabeth Tower as it was restored: panelled honey stone, blue and gold dials, an iron roof with gilt edges."""
    S, D, W = 0xC9B083, 0xB59C70, 0xD8C49A; IR, GO, BL, DK = 0x353C42, 0xD3A63A, 0x24407A, 0x24282C; H = 6.0; b.foot = 0
    fl = [(-1, 3.2), (4.0, 16.0), (19.0, 33.0), (36.0, 50.0)]
    for k in range(4):
        with b.at(yaw=90 * k):
            # Each stage: tall traceried lights between ribs, over a band of blind quatrefoils.
            for j, (a, c) in enumerate(fl):
                y0, y1 = (a, 4.0) if j == 0 else (a, c + 3.0 if j < 3 else 54.5)
                if j == 0: b.wall(-H, H, -1, 4.0, [O(0, 0.0, 1.6, 2.9, "gothic", d=0.4, fill=0x3A2C20)] if k == 2 else [], S, z=-H); continue
                ops = []
                for x in (-3.3, 0, 3.3):
                    top = c - 1.4; n = (1, 2, 3)[b.lod]
                    ops.append(O(x, a + 0.6, 1.35, top - a - 0.6, "gothic", d=0.45, cells=(1, 1), bars=(1, 5) if b.lod > 1 else (1, 3), frame=D, tint=0xC8D0D4))
                b.wall(-H, H, y0, y1, ops, S, z=-H)
            if b.lod:
                rib = [-5.0, -4.15, -2.45, -1.65, -0.85, 0.85, 1.65, 2.45, 4.15, 5.0]
                for x in rib:
                    w = 0.13 if abs(x) not in (1.65,) else 0.2
                    b.box(x - w, x + w, 4.0, 54.5, -H - (0.2 if w > 0.15 else 0.13), -H, W, "moulded", skip="stb")
                for y in (3.6, 16.2, 18.4, 33.2, 35.4, 50.2, 52.2):
                    b.run([(-H, -H), (H, -H)], [(0, y), (0.3, y + 0.12), (0.34, y + 0.34), (0, y + 0.5)], W, caps=False)
                for y in (17.3, 34.3, 51.2):                   # the quatrefoil band
                    m = 9
                    for i in range(m): x = -4.6 + 9.2 * i / (m - 1); b.f([(x + 0.38 * math.cos(PI / 4 * q), y + 0.38 * math.sin(PI / 4 * q), -H - 0.03) for q in range(8)], dim(D, 0.62), "moulded", (0, 0, -1))
            # The clock stage, corbelled out: gilt stone round a blue and gold dial of opal glass.
            C = 6.8; b.wall(-C, C, 56.2, 65.3, [], S, z=-C)
            b.run([(-H, -H), (H, -H)], [(0, 54.5), (0.35, 54.9), (0.35, 55.3), (0.8, 55.9), (0.8, 56.2)], W, caps=False)
            for u, v, p, q in ((-4.75, 4.75, 55.85, 56.35), (-4.75, 4.75, 64.85, 65.35), (-4.75, -4.35, 56.35, 64.85), (4.35, 4.75, 56.35, 64.85)): b.box(u, v, p, q, -C - 0.24, -C, GO, "gilt", skip="s")
            b.f([(-4.35, 56.35, -C - 0.08), (4.35, 56.35, -C - 0.08), (4.35, 64.85, -C - 0.08), (-4.35, 64.85, -C - 0.08)], dim(BL, 0.95), "iron", (0, 0, -1))
            if b.lod:
                for sx in (-1, 1):
                    for sy in (-1, 1):                         # gilt tracery in the corners, a shield in each
                        cx, cy = sx * 3.55, 60.6 + sy * 3.45; b.f([(cx + 0.55 * math.cos(PI / 4 * q), cy + 0.55 * math.sin(PI / 4 * q), -C - 0.14) for q in range(8)], GO, "gilt", (0, 0, -1)); b.f([(cx - 0.24, cy + 0.27, -C - 0.17), (cx + 0.24, cy + 0.27, -C - 0.17), (cx + 0.24, cy - 0.05, -C - 0.17), (cx, cy - 0.32, -C - 0.17), (cx - 0.24, cy - 0.05, -C - 0.17)], 0xE6E2D6, "iron", (0, 0, -1)); b.box(cx - 0.05, cx + 0.05, cy - 0.3, cy + 0.27, -C - 0.19, -C - 0.17, 0xA82A2A, "iron", skip="s")
                for x in [-6.1, -5.4, 5.4, 6.1]: b.box(x - 0.14, x + 0.14, 56.4, 65.0, -C - 0.16, -C, W, "moulded", skip="stb")
            clock(b, 0, 60.6, 3.6, -C - 0.08, face=0xF9EED1, ink=0x1E2E55, mat="glow", gold=GO, hands=(10, 9))
            if b.lod: b.f([(0.32 * math.cos(PI / 6 * q), 60.6 + 0.32 * math.sin(PI / 6 * q), -C - 0.3) for q in range(12)], GO, "gilt", (0, 0, -1))
            # The arcaded parapet and gablets over the dials, then the open belfry.
            b.run([(-C, -C), (C, -C)], [(0, 65.2), (0.35, 65.5), (0.35, 65.9), (0, 66.1)], W, caps=False)
            m = 9 if b.lod else 1
            for i in range(m):
                x = (i - (m - 1) / 2) * 1.3; w = 0.6 if b.lod else 5.4
                b.prism_z([(x - w, 66.0), (x + w, 66.0), (x + w, 66.8), (x, 67.7 if b.lod else 68.4), (x - w, 66.8)], -C - 0.12, -C + 0.35, W, back=True)
                if b.lod: b.f([(x - 0.3, 66.15, -C - 0.15), (x + 0.3, 66.15, -C - 0.15), (x + 0.3, 66.8, -C - 0.15), (x, 67.2, -C - 0.15), (x - 0.3, 66.8, -C - 0.15)], GO if i % 2 else dim(D, 0.6), "gilt" if i % 2 else "moulded", (0, 0, -1))
            E = 5.8; b.wall(-E, E, 66.0, 75.3, [O(x, 68.4, 1.15, 6.3, "gothic", d=1.1, fill=0x15171A) for x in (-4.4, -2.93, -1.47, 0, 1.47, 2.93, 4.4)] if b.lod else [O(x, 68.4, 2.3, 6.2, d=0.3, fill=0x15171A) for x in (-3.5, 0, 3.5)], S, z=-E)
            if b.lod:
                for x in (-3.67, -2.2, -0.73, 0.73, 2.2, 3.67): b.lathe([(0.17, 67.4), (0.13, 74.6)], W, "moulded", x, -E - 0.12, 6 if b.lod == 1 else 9)
            b.run([(-E, -E), (E, -E)], [(0, 74.9), (0.45, 75.3), (0.45, 75.8), (0, 76.0)], GO if False else W, caps=False); b.run([(-E, -E), (E, -E)], [(0.46, 75.82), (0.46, 76.05), (0.2, 76.1)], GO, "gilt", caps=False)
    b.flat(rect(-7.1, 7.1, -7.1, 7.1), 66.0, D, "moulded"); C6 = 6.45
    # Octagonal buttresses up the corners, ending in pinnacles round the belfry.
    k8 = dict(sides=8 if b.lod else 4, a0=PI / 8 if b.lod else PI / 4, flat=True); k8["a1"] = k8["a0"] + 2 * PI
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * 5.9, sz * 5.9; b.lathe([(1.05, -1), (1.05, 3.6), (0.95, 3.9), (0.95, 54.6), (1.1, 55.0)], D, "portland", x, z, **k8)
            b.lathe([(1.15, 55.2), (1.15, 66.2), (1.35, 66.5), (1.35, 66.9), (0.85, 67.1), (0.8, 70.4), (1.0, 70.6), (0.7, 71.0), (0.1, 74.2), (0.18, 74.4), (0.0, 75.0)], S, "portland", sx * C6, sz * C6, **k8)
            if b.lod:
                for y in (16.4, 33.4, 50.4): b.lathe([(0.96, y - 0.2), (1.15, y), (1.15, y + 0.3), (0.96, y + 0.5)], W, "moulded", x, z, **k8)
                b.lathe([(0.06, 74.7), (0.16, 75.0), (0.0, 75.6)], GO, "gilt", sx * C6, sz * C6, 6)
    # The iron spire: a steep skirt with two tiers of gabled lucarnes, the lantern, and the upper spire.
    for k in range(4):
        with b.at(yaw=90 * k):
            q0, q1, q2 = (6.2, 76.0), (5.2, 78.4), (2.35, 85.2)
            for (r0, y0), (r1, y1) in ((q0, q1), (q1, q2)): b.f([(-r0, y0, -r0), (r0, y0, -r0), (r1, y1, -r1), (-r1, y1, -r1)], IR, "iron", (0, 1, -2))
            r0, y0, r1, y1 = 2.5, 88.5, 0.18, 95.5; b.f([(-r0, y0, -r0), (r0, y0, -r0), (r1, y1, -r1), (-r1, y1, -r1)], IR, "iron", (0, 1, -2))
            if b.lod:
                for (r0, y0), (r1, y1) in ((q0, q1), (q1, q2), ((2.5, 88.5), (0.18, 95.5))): b.tube([(-r0, y0, -r0), (-r1, y1, -r1)], 0.13, GO, "gilt", 4, caps=False)
                m = 9
                for i in range(1, m):                          # the standing ribs of the iron tiles
                    t = i / m * 2 - 1; b.beam((t * 5.2, 78.4, -5.2), (t * 2.35, 85.2, -2.35), 0.07, 0.09, dim(IR, 1.2), "iron", caps=False, skip=(0,))
                for y in (79.8, 81.2, 82.6, 84.0): r = 5.2 + (2.35 - 5.2) * (y - 78.4) / 6.8; b.box(-r, r, y, y + 0.08, -r - 0.04, -r + 0.1, dim(IR, 1.25), "iron", skip="sbew")
                for y, m, w in ((77.0, 3, 0.75), (81.0, 2, 0.55)):
                    r = 6.2 + (5.2 - 6.2) * (y - 76) / 2.4 if y < 78 else 5.2 + (2.35 - 5.2) * (y - 78.4) / 6.8
                    for i in range(m):
                        x = (i - (m - 1) / 2) * 2.9 * (1 if m == 3 else 0.75); b.box(x - w, x + w, y, y + 1.3, -r - 0.12, -r + 1.6, dim(IR, 1.1), "iron", skip="sb"); b.f([(x - w * 0.6, y + 0.15, -r - 0.14), (x + w * 0.6, y + 0.15, -r - 0.14), (x + w * 0.6, y + 1.0, -r - 0.14), (x, y + 1.35, -r - 0.14), (x - w * 0.6, y + 1.0, -r - 0.14)], 0x101214, "iron", (0, 0, -1))
                        b.prism_z([(x - w * 1.2, y + 1.25), (x + w * 1.2, y + 1.25), (x, y + 2.5)], -r - 0.2, -r + 1.9, dim(IR, 1.1), "iron"); b.f([(x - w * 1.0, y + 1.32, -r - 0.23), (x + w * 1.0, y + 1.32, -r - 0.23), (x, y + 2.3, -r - 0.23)], GO, "gilt", (0, 0, -1)); b.tube([(x, y + 2.4, -r), (x, y + 3.1, -r)], [0.07, 0.02], GO, "gilt", 4)
            # The lantern (the Ayrton Light): lit glass behind gilt arches.
            b.f([(-1.8, 85.5, -1.8), (1.8, 85.5, -1.8), (1.8, 88.4, -1.8), (-1.8, 88.4, -1.8)], 0xEDD79C, "glow", (0, 0, -1))
            for i in range(7 if b.lod else 3): m = 7 if b.lod else 3; x = -2.1 + 4.2 * i / (m - 1); b.box(x - 0.13, x + 0.13, 85.3, 88.3, -2.25, -2.0, GO, "gilt", skip="tb")
            b.run([(-2.35, -2.35), (2.35, -2.35)], [(0, 85.1), (0.3, 85.25), (0.3, 85.5), (0, 85.55)], IR, "iron", caps=False); b.run([(-2.2, -2.2), (2.2, -2.2)], [(0, 88.1), (0.45, 88.3), (0.45, 88.6), (0, 88.75)], GO, "gilt", caps=False)
    b.flat(rect(-2.4, 2.4, -2.4, 2.4), 85.5, IR, "iron"); b.halo((0, 87, 0), 3.2, 0xFFE0A0, "halo-1.4")
    b.lathe([(0.2, 95.3), (0.42, 95.6), (0.42, 95.9), (0.12, 96.1), (0.08, 96.5), (0.24, 96.7), (0.08, 96.9), (0.0, 97.0)], GO, "gilt", sides=(4, 8, 12)[b.lod])


def bt_tower(b):
    CO, GR, AL, GL = 0xB9B8B1, 0x9A9D9E, 0xAEB4B8, 0xB8C7D3; b.foot = -0.5; n = (16, 32, 48)[b.lod]
    def ring(r, y0, y1, col, mat="concrete", m=n): b.lathe([(r, y0), (r, y1)], col, mat, sides=m)
    def slab(r, y0, y1, col, inner=0.0, m=n): b.lathe([(inner, y0), (r, y0), (r + 0.08, y0 + 0.12), (r + 0.08, y1 - 0.12), (r, y1), (inner, y1)] if b.lod else [(inner, y0), (r, y0), (r, y1), (inner, y1)], col, "concrete", sides=m)
    def panes(r, y0, y1, m, tint, w=0.86):
        """A ring of glass, a pane a bay, each a window of its own."""
        for k in range(m):
            a0, a1 = 2 * PI * (k + 0.5 - w / 2) / m, 2 * PI * (k + 0.5 + w / 2) / m; i, j = b.rng.randrange(16), b.rng.randrange(16); P = [(r * math.cos(a), y, r * math.sin(a)) for a, y in ((a0, y0), (a1, y0), (a1, y1), (a0, y1))]; am = (a0 + a1) / 2
            u0, u1, v0, v1 = (i + 5.6 / 32) / 16, (i + 15.2 / 32) / 16, (j + 17.6 / 32) / 16, (j + 26 / 32) / 16; b.f(P, tint, "windows", (math.cos(am), 0, math.sin(am)), uv=[(u0, v1), (u1, v1), (u1, v0), (u0, v0)])
    # The entrance drum: glass between piers under a broad concrete rim.
    slab(12.9, 3.2, 4.0, CO); ring(12.2, -0.5, 0.5, GR); m = (12, 24, 32)[b.lod]; ring(12.1, 0.5, 3.2, 0x40474D, "plain", m); panes(12.16, 0.6, 3.1, m, GL)
    if b.lod:
        for k in range(m): a = 360 * k / m; b.at(yaw=a).__enter__(); b.box(-0.16, 0.16, -0.5, 3.2, -12.75, -12.1, CO, "concrete", skip="stb"); b.stack.pop()
    # The shaft: sixteen floors of glass bays between concrete floor edges and fins.
    r = 8.0; f = 16 if b.lod else 8; h = 68.0 / f; m = (12, 24, 32)[b.lod]
    for i in range(f):
        y = 4 + h * i; slab(8.12, y, y + (1.25 if b.lod else 2.4), CO, inner=7.6)
        b.lathe([(r - 0.08, y + 1.2), (r - 0.08, y + h)], 0x363E45, "plain", sides=m); panes(r - 0.03, y + (1.35 if b.lod else 2.4), y + h - 0.1, m, GL, 0.84)
    if b.lod:
        for k in range(0, m, 2):
            with b.at(yaw=360 * k / m): b.box(-0.13, 0.13, 4.0, 72.0, -8.36, -7.9, AL, "steelwork", skip="stb")
    slab(8.4, 71.6, 72.4, CO)
    # The aerial galleries: open floors round the core, with some of their horns and dishes.
    b.lathe([(4.5, 72.2), (4.5, 105.0)], GR, "concrete", sides=(10, 20, 32)[b.lod])
    for i, y in enumerate((79.5, 87.9, 96.3, 104.7)): slab(9.5, y, y + 0.9, CO, inner=4.4)
    for i, y in enumerate((72.4, 80.4, 88.8, 97.2)):
        t = (79.5, 87.9, 96.3, 104.7)[i]
        for k in range(10 if b.lod else 6):
            a = 2 * PI * k / (10 if b.lod else 6); b.beam((9.0 * math.cos(a), y, 9.0 * math.sin(a)), (9.0 * math.cos(a), t, 9.0 * math.sin(a)), 0.32, 0.32, AL, "steelwork", caps=False, up=(math.cos(a), 0, math.sin(a)))
        if not b.lod: continue
        for hh in (0.55, 1.1): b.lathe([(9.3, y + hh), (9.36, y + hh + 0.04), (9.3, y + hh + 0.08)], AL, "steelwork", sides=n)
        for k in range(5):
            a = 2 * PI * (k + 0.5 + i * 0.37) / 5
            if (k + i) % 5 == 4: continue
            R = 1.7 if (k + i) % 2 else 1.2; q = 12 if b.lod == 1 else 20
            with b.at(7.2 * math.cos(a), y + 2.4, 7.2 * math.sin(a), math.degrees(a) + 90):
                P = [[(rr * math.cos(2 * PI * j / q), rr * math.sin(2 * PI * j / q), zz) for j in range(q)] for rr, zz in ((R, -0.9), (R * 0.75, -0.55), (R * 0.4, -0.33), (0.0, -0.25))]
                for A, B2 in zip(P, P[1:]):
                    for j in range(q): b.f([A[j], A[(j + 1) % q], B2[(j + 1) % q], B2[j]], 0xD9DBDA, "steelwork", (0, 0, -1)); 
                for j in range(q): b.f([P[0][j], P[0][(j + 1) % q], P[2][(j + 1) % q], P[2][j]][::-1], 0xB4B8B9, "steelwork", (P[0][j][0], P[0][j][1], 1.5))
                b.tube([(0, 0, -0.3), (0, 0, -1.25)], 0.05, GR, "steelwork", 5); b.beam((0, 0, -0.2), (0, 0, 1.6), 0.3, 0.3, GR, "steelwork"); b.beam((0, -2.3, 1.4), (0, 1.0, 1.4), 0.25, 0.25, GR, "steelwork")
    # The head: six floors of raking glass, the aluminium bands between, then the plant drum.
    m = (16, 32, 48)[b.lod]; b.lathe([(4.5, 105.5), (9.4, 105.6)], GR, "concrete", sides=m)
    for i in range(6):
        y = 105.6 + 3.9 * i; b.lathe([(9.3, y), (9.3, y + 3.2)], 0x38424B, "plain", sides=m); panes(9.36, y + 0.12, y + 3.1, m, 0xA9C0D2, 0.92); b.lathe([(9.3, y + 3.2), (9.75, y + 3.25), (9.8, y + 3.4), (9.8, y + 3.75), (9.75, y + 3.9), (9.3, y + 3.9)], AL if i != 3 else 0xC9CDD0, "steelwork", sides=m)
        if b.lod:
            for k in range(0, m, 1 if b.lod > 1 else 2):
                with b.at(yaw=360 * k / m): b.box(-0.05, 0.05, y, y + 3.2, -9.5, -9.3, AL, "steelwork", skip="stb")
    b.lathe([(9.4, 129.0), (6.5, 129.05)], GR, "concrete", sides=m)
    b.lathe([(6.5, 129.0), (6.5, 134.6), (6.7, 134.7), (6.7, 135.0), (0, 135.0)], CO, "concrete", sides=m)
    if b.lod:
        for y in (130.2, 131.6, 133.0): b.lathe([(6.52, y), (6.62, y + 0.05), (6.62, y + 0.35), (6.52, y + 0.4)], GR, "concrete", sides=m)
        b.lathe([(9.2, 130.05), (9.26, 130.1), (9.2, 130.15)], AL, "steelwork", sides=m)
        for k in range(16): a = 2 * PI * k / 16; b.beam((9.2 * math.cos(a), 129, 9.2 * math.sin(a)), (9.2 * math.cos(a), 130.1, 9.2 * math.sin(a)), 0.06, 0.06, AL, "steelwork", caps=False)
    # The lattice mast.
    if b.lod:
        T = [(2.3, 135), (1.55, 150), (1.0, 166), (0.6, 178)]
        for (r0, y0), (r1, y1) in zip(T, T[1:]):
            s = 4 if b.lod == 1 else 6
            for k in range(3):
                a, a2 = 2 * PI * k / 3, 2 * PI * (k + 1) / 3; b.tube([(r0 * math.cos(a), y0, r0 * math.sin(a)), (r1 * math.cos(a), y1, r1 * math.sin(a))], [0.17, 0.15], AL, "steelwork", 5, caps=False)
                for j in range(s):
                    ra, rb, ya, yb = r0 + (r1 - r0) * j / s, r0 + (r1 - r0) * (j + 1) / s, y0 + (y1 - y0) * j / s, y0 + (y1 - y0) * (j + 1) / s; e, g = (a, a2) if j % 2 else (a2, a)
                    b.beam((ra * math.cos(e), ya, ra * math.sin(e)), (rb * math.cos(g), yb, rb * math.sin(g)), 0.09, 0.09, AL, "steelwork", caps=False); b.beam((rb * math.cos(a), yb, rb * math.sin(a)), (rb * math.cos(a2), yb, rb * math.sin(a2)), 0.08, 0.08, AL, "steelwork", caps=False)
    else: b.lathe([(2.0, 135), (0.6, 178)], AL, "steelwork", sides=3)
    b.lathe([(0.62, 177.8), (0.62, 178.2), (0.3, 178.3), (0.24, 188.6)], AL, "steelwork", sides=(4, 8, 12)[b.lod]); b.ball((0, 188.95, 0), 0.37, 0xFF3020, "glow", (4, 8, 12)[b.lod], (2, 6, 8)[b.lod]); b.halo((0, 189, 0), 3.0, 0xFF3020, "halo")


def mosque(b):
    WH, TR, CU, GO = 0xDDD9CE, 0xC9C3B4, 0xB07F2E, 0xD9A93E; b.foot = 0; n = (16, 32, 48)[b.lod]; R = 10.5
    # The drum: sixteen bays, each a tall pointed recess, with the ring of lights that floods the dome.
    for k in range(16):
        a0, a1 = 2 * PI * k / 16, 2 * PI * (k + 1) / 16; p, q = (R * math.sin(-a1), R * math.cos(-a1)), (R * math.sin(-a0), R * math.cos(-a0))
        p, q = (R * math.cos(a0), R * math.sin(a0)), (R * math.cos(a1), R * math.sin(a1))
        with b.seg(p, q) as L:
            ops = [O(L / 2, 1.0, 2.6, 9.2, "gothic", d=0.35, fill=TR, fmat="render", trim=0.16 if b.lod else 0)] if b.lod else []
            ops += [O(L / 2 + s, 12.3, 0.9, 2.2, "gothic", d=0.3, tint=0x9FB0B8) for s in (-1, 1)]
            b.wall(0, L, 0, 15.2, ops, WH, "render"); b.box(-0.22, 0.22, 0, 15.2, -0.28, 0.1, WH, "render", skip="tb") if b.lod else None
            if b.lod: b.box(L / 2 - 0.09, L / 2 + 0.09, 1.0, 7.8, 0.12, 0.36, WH, "render", skip="stb"); [b.box(L / 2 - 1.3, L / 2 + 1.3, y, y + 0.16, 0.16, 0.36, WH, "render", skip="sew") for y in (3.2, 5.4, 7.6)]
    b.lathe([(R + 0.02, 11.4), (R + 0.2, 11.5), (R + 0.2, 11.8), (R + 0.02, 11.9)], TR, "render", sides=n) if b.lod else None
    b.lathe([(R - 0.1, 15.0), (R + 0.35, 15.2), (R + 0.35, 15.75), (R - 0.1, 15.85)], TR, "render", sides=n)
    # The dome: copper sheets in standing seams, swelling a little past the drum before it closes to its point.
    pr = [(10.35, 15.8), (10.6, 17.0), (10.55, 18.4), (10.05, 20.1), (9.1, 21.8), (7.7, 23.3), (5.9, 24.6), (3.9, 25.6), (2.0, 26.2), (0.75, 26.5), (0.45, 26.6)]
    b.lathe(pr, CU, "dome", sides=n)
    if b.lod:
        m = 32 if b.lod == 1 else 48
        for k in range(m):
            a = 2 * PI * k / m; c, s = math.cos(a), math.sin(a); L = pr[:-2] if k % 2 == 0 else pr[:-4]
            for (r0, y0), (r1, y1) in zip(L, L[1:]):
                w = 0.045
                P = lambda r, y, e, g: ((r + g) * c - e * s, y + g * 0.5, (r + g) * s + e * c)
                for sg in (-1, 1): b.f([P(r0, y0, sg * w, 0), P(r1, y1, sg * w, 0), P(r1, y1, 0, 0.09), P(r0, y0, 0, 0.09)], dim(CU, 1.12 if sg > 0 else 0.86), "dome", (-sg * s + c, 0.3, sg * c + s))
    b.lathe([(0.5, 26.5), (0.42, 26.9), (0.2, 27.1), (0.42, 27.5), (0.2, 27.9), (0.28, 28.2), (0.06, 28.4)], GO, "gilt", sides=(5, 10, 16)[b.lod]); crescent(b, 0, 29.3, 0, 0.75, GO)
    # The minaret: a square base, a slender round shaft in fluted bands, the balcony on its brackets, lantern and gilt cone.
    x, z = -8.9, -13.7; m = (8, 16, 24)[b.lod]
    for k in range(4):
        with b.at(x, 0, z, 90 * k): b.wall(-2.1, 2.1, 0, 9.0, [O(0, 1.0, 1.8, 6.6, "gothic", d=0.3, fill=TR, fmat="render", trim=0.14)] if b.lod else [], WH, "render", z=-2.1)
    b.cornice(rect(x - 2.1, x + 2.1, z - 2.1, z + 2.1), 8.6, 0.6, 0.25, TR, True, mat="render"); b.flat(rect(x - 2.1, x + 2.1, z - 2.1, z + 2.1), 9.2, WH, "render")
    b.lathe([(1.9, 9.2), (1.62, 9.8), (1.45, 10.4), (1.4, 35.2), (1.55, 35.5), (2.0, 36.0), (2.5, 36.35), (2.55, 36.55), (0, 36.6)], WH, "render", x, z, m)
    if b.lod:
        for k in range(8): a = 2 * PI * k / 8; b.tube([(x + 1.43 * math.cos(a), 10.6, z + 1.43 * math.sin(a)), (x + 1.42 * math.cos(a), 35.2, z + 1.42 * math.sin(a))], 0.1, WH, "render", 5, caps=False)
    for y in (16.0, 24.0, 31.0): b.lathe([(1.42, y - 0.15), (1.7, y), (1.7, y + 0.25), (1.42, y + 0.4)], TR, "render", x, z, m)
    if b.lod:
        for k in range(16):
            a = 2 * PI * k / 16; p, q = 2.42 * math.cos(a), 2.42 * math.sin(a); b.beam((x + p, 36.55, z + q), (x + p, 37.55, z + q), 0.09, 0.09, WH, "render", caps=False)
            a = 2 * PI * (k + 0.5) / 16; b.beam((x + 1.42 * math.cos(a), 34.9, z + 1.42 * math.sin(a)), (x + 2.35 * math.cos(a), 36.2, z + 2.35 * math.sin(a)), 0.13, 0.2, TR, "render", caps=False)
        b.lathe([(2.34, 37.5), (2.52, 37.5), (2.52, 37.65), (2.34, 37.65), (2.34, 37.5)], TR, "render", x, z, m)
    else: b.lathe([(2.5, 36.5), (2.5, 37.6)], TR, "render", x, z, m)
    for k in range(8):
        a0, a1 = 2 * PI * k / 8, 2 * PI * (k + 1) / 8; r = 1.28
        with b.seg((x + r * math.cos(a0), z + r * math.sin(a0)), (x + r * math.cos(a1), z + r * math.sin(a1))) as L: b.wall(0, L, 36.5, 40.4, [O(L / 2, 37.0, 0.52, 2.3, "gothic", d=0.14, tint=0x6A767C)], WH, "render")
    b.lathe([(1.25, 40.2), (1.55, 40.4), (1.6, 40.7), (1.35, 40.85)], TR, "render", x, z, m); b.lathe([(1.35, 40.8), (1.3, 41.1), (0.75, 42.0), (0.25, 42.8), (0.1, 43.0), (0.2, 43.2), (0.05, 43.45)], GO, "gilt", x, z, m); crescent(b, x, 43.95, z, 0.52, GO)


def crescent(b, x, y, z, r, col):
    n = 6 if b.lod == 0 else 10 if b.lod == 1 else 16; P = [(x + r * 0.8 * math.sin(t), y - r * 0.8 * math.cos(t), z) for t in [-2.5 + 5.0 * k / n for k in range(n + 1)]]
    b.tube(P, [r * (0.03 + 0.17 * math.cos((k / n - 0.5) * PI)) for k in range(n + 1)], col, "gilt", (3, 6, 9)[b.lod], up=(0, 0, 1))


def london_eye(b):
    """The Eye's turning `rotor` about its spindle (the origin of the part), and the legs, stays and pier that hold it."""
    W, C, H, GL = 0xE9ECEE, 0xC8CED4, 0x9AA2AA, 0x89A8BD; m = "steelwork"; n = (5, 8, 12)[b.lod]
    # A leg is spindle-shaped: thin at the foot, stout in the middle, thin at the hub.
    for sx in (-1, 1):
        a, c = (sx * 24.0, 0.2, 40.2), (sx * 0.9, 72.0, 11.6); K = (0, 0.12, 0.3, 0.55, 0.8, 1.0) if b.lod else (0, 0.4, 1.0); R = (0.85, 1.3, 1.75, 1.8, 1.45, 0.95) if b.lod else (0.85, 1.8, 0.95)
        b.tube([lerp(a, c, t) for t in K], list(R), W, m, (6, 14, 22)[b.lod])
        b.cbox(sx * 24, 40, 6.0, 6.0, -1.0, 0.6, 0xAFADA6, "concrete"); b.cbox(sx * 24, 40.1, 3.0, 3.0, 0.6, 1.15, H, m)
        if b.lod:
            for u in (-1.1, 1.1):
                for v in (-1.1, 1.1): b.lathe([(0.14, 1.1), (0.14, 1.4), (0, 1.42)], C, m, sx * 24 + u, 40.1 + v, 6)
        for d in (-1, 1): b.tube([(sx * 0.6, 72.2, 12.6), (sx * (12 + d * 0.45), 0.45, 96.1)], 0.16, 0xB4BBC1, m, n - 2, caps=False)
        b.cbox(sx * 12, 96, 3.2, 3.0, -0.6, 0.6, 0xAFADA6, "concrete")
    b.tube([(-15.6, 28.0, 32.6), (15.6, 28.0, 32.6)], 0.42, W, m, n)
    # The spindle, in its bearings: a long cast tube overhanging the river.
    b.tube([(0, 72, 4.0), (0, 72, 5.5), (0, 72, 10.5), (0, 72, 12.6), (0, 72, 13.2)], [1.45, 1.65, 1.9, 1.9, 1.2], C, m, (8, 18, 28)[b.lod])
    if b.lod: b.tube([(0, 72, 9.9), (0, 72, 10.6)], [2.15, 2.15], H, m, (8, 18, 28)[b.lod]); b.tube([(0, 72, 11.6), (0, 72, 12.2)], [2.1, 2.1], H, m, (8, 18, 28)[b.lod])
    # The pier: a boarding deck on piles, its rail, ramps, and the two restraint towers with their drive wheels.
    b.box(-37, 37, -0.4, 0.4, -6, 4, 0x8E949A, m); b.box(-37, 37, 0.4, 0.45, -5.7, 3.7, 0x7C7468, "hatch-boards", skip="b")
    for k in range(9 if b.lod else 4):
        q = 9 if b.lod else 4; x = -34.5 + 69 * k / (q - 1)
        for z in (-4.6, 2.6): b.tube([(x, -5.0, z), (x, -0.3, z)], 0.5, 0x6E767C, m, n)
        if b.lod: b.box(x - 0.3, x + 0.3, -1.1, -0.4, -5.6, 3.6, 0x7E868C, m, skip="t")
    if b.lod:
        for z in (-5.85, 3.85):
            gap = lambda x: z > 0 and abs(abs(x) - 24) < 4
            for k in range(36):
                x0, x1 = -37 + 74 * k / 36, -37 + 74 * (k + 1) / 36; xm = (x0 + x1) / 2
                if gap(xm): continue
                b.beam((x0, 0.4, z), (x0, 1.5, z), 0.06, 0.06, C, m, caps=False)
                for y in ((0.95, 1.5) if b.lod == 1 else (0.7, 0.97, 1.24, 1.5)): b.beam((x0, y, z), (x1, y, z), 0.05, 0.05, C, m, caps=False, skip=(0,) if b.lod == 1 else ())
        for sx in (-1, 1):
            x = sx * 13.5; b.box(x - 1.3, x + 1.3, 0.4, 5.2, -4.6, -2.9, W, m); b.box(x - 1.3, x + 1.3, 0.4, 5.2, 2.6, 3.7, W, m)
            for z in (-2.6, 2.4): b.tube([(x - sx * 1.6, 5.0, z - 0.35), (x - sx * 1.6, 5.0, z + 0.35)], [1.0, 1.0], 0x2A2D30, "plain", 14); b.tube([(x - sx * 1.6, 5.0, z - 0.4), (x - sx * 1.6, 5.0, z + 0.4)], [0.55, 0.55], H, m, 10)
            b.box(sx * 22 - 5, sx * 22 + 5, 3.2, 3.4, -4.8, 2.8, 0xC5D3DA, m)
            for u in (-4.6, 4.6):
                for z in (-4.4, 2.4): b.beam((sx * 22 + u, 0.4, z), (sx * 22 + u, 3.2, z), 0.14, 0.14, W, m, caps=False)
    b.halo((0, 72, -7), 3.0, 0xFF6FD8, "halo-1.4")
    # ---- the wheel (drawn in the frame of its hub)
    b.part("rotor", (0, 72, 0))
    with b.at(0, 72, 0):
        P = lambda r, a, z: (r * math.cos(a), r * math.sin(a), z); N = (32, 64, 64)[b.lod]; hub = (8, 20, 32)[b.lod]
        b.tube([(0, 0, -6.0), (0, 0, -5.2), (0, 0, -4.9), (0, 0, 3.0), (0, 0, 3.4), (0, 0, 3.9)], [1.6, 2.1, 2.1, 2.1, 2.1, 1.7], H, m, hub)
        for z in (-3.0, 3.0): b.tube([(0, 0, z - 0.55), (0, 0, z - 0.45), (0, 0, z + 0.45), (0, 0, z + 0.55)], [3.1, 3.3, 3.3, 3.1], 0xB6BDC4, m, hub)
        A = lambda k: 2 * PI * k / N; ts = (3, 5, 8)[b.lod]
        for k in range(N):
            a, c = A(k), A(k + 1); mid = (a + c) / 2
            for z in (-2.2, 2.2): b.tube([P(60.55, a, z), P(60.55, c, z)], 0.36, W, m, ts, caps=False)
            b.tube([P(56.2, a, 0), P(56.2, c, 0)], 0.3, W, m, ts, caps=False)
            if b.lod:
                for z in (-2.2, 2.2): b.beam(P(56.2, a, 0), P(60.55, mid if k % 2 else a, z), 0.2, 0.2, W, m, caps=False, up=(0, 0, 1)); b.beam(P(60.55, mid if k % 2 else a, z), P(56.2, c, 0), 0.17, 0.17, W, m, caps=False, up=(0, 0, 1))
                b.beam(P(60.55, a, -2.2), P(60.55, a, 2.2), 0.22, 0.22, W, m, caps=False); b.beam(P(60.55, a, -2.2), P(60.55, c, 2.2), 0.12, 0.12, W, m, caps=False)
            elif k % 2 == 0:
                for z in (-2.2, 2.2): b.beam(P(56.2, a, 0), P(60.55, a, z), 0.25, 0.25, W, m, caps=False, up=(0, 0, 1))
            for z, col in ((-2.64, 0xF35AC8), (2.64, 0x5ACEF3)):          # the lights round the rim
                b.f([P(60.35, a, z), P(60.35, c, z), P(60.8, c, z), P(60.8, a, z)], col, "glow", (0, 0, z)); b.f([P(60.8, a, z), P(60.8, c, z), P(60.8, c, z * 0.88), P(60.8, a, z * 0.88)], col, "glow", P(1, mid, 0))
            # Spokes: cables from alternate flanges of the hub, and the rotation cables that cross them.
            z = 3.0 if k % 2 else -3.0; b.beam(P(3.2, a, z), P(56.0, a, 0), 0.11, 0.11, C, m, caps=False, up=(0, 0, 1), skip=() if b.lod else (0, 3))
            if b.lod and k % 4 == 0:
                for e in (-1, 1): b.beam(P(3.2, a + e * 1.35, -3.0 * e), P(56.0, a, 0), 0.09, 0.09, C, m, caps=False, up=(0, 0, 1))
        # The thirty-two capsules: egg-shaped glass on two mounting rings, clear of the rim, a bench inside.
        cs, cr = (6, 10, 16)[b.lod], (4, 6, 10)[b.lod]; zs = [(-3.65, 0.0), (-3.4, 0.95), (-2.6, 1.6), (-1.2, 1.95), (0, 2.0), (1.2, 1.95), (2.6, 1.6), (3.4, 0.95), (3.65, 0.0)] if b.lod else [(-3.6, 0.0), (-2.6, 1.7), (0, 2.0), (2.6, 1.7), (3.6, 0.0)]
        for k in range(32):
            a = 2 * PI * k / 32
            with b.at(*P(64.3, a, 0)):
                for (z0, r0), (z1, r1) in zip(zs, zs[1:]):
                    for j in range(cs):
                        t0, t1 = 2 * PI * j / cs, 2 * PI * (j + 1) / cs; q = [(r0 * math.cos(t0), r0 * math.sin(t0), z0), (r0 * math.cos(t1), r0 * math.sin(t1), z0), (r1 * math.cos(t1), r1 * math.sin(t1), z1), (r1 * math.cos(t0), r1 * math.sin(t0), z1)]
                        nr = [(p[0] / 4, p[1] / 4, p[2] / 13.3) for p in q]; q2, n2 = (q[1:], nr[1:]) if r0 == 0 else (q[:3], nr[:3]) if r1 == 0 else (q, nr)
                        hi = [mix(GL, 0xD6E6EE, max(0, p[1] / 2.0) * 0.7) if p[1] > -1.0 else mix(0x5A6B78, GL, 0.25) for p in q2]; b.f(q2, hi, "glow", cen(q2), nrm=n2)
                for z in (-2.05, 2.05) if b.lod else ():
                    rr = 1.82; b.lathe_z(rr, z, 0.24, 0.17, W, m, 12 if b.lod == 1 else 20)
                if b.lod:
                    for t in ((0.35, 1.2, 1.95, 2.8) if b.lod == 1 else (0.2, 0.75, 1.3, 1.85, 2.4, 2.95)): L = zs[1:-1:2] if b.lod == 1 else zs[1:-1]; b.tube([((r + 0.03) * math.cos(t), (r + 0.03) * math.sin(t), z) for z, r in L], 0.035, W, m, 3, caps=False)
                    b.box(-0.75, 0.75, -1.75, -1.55, -2.7, 2.7, 0x6E777E, m) if False else None
            for z in (-2.05, 2.05): b.beam(P(60.6, a, z), P(62.5, a, z), 0.42, 0.34, W, m, caps=False, up=(0, 0, 1))
    b.body()
