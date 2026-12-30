#!/usr/bin/env python3
"""What some of the crowd hold: an umbrella in the rain (crowd-umbrella.obj and its .far), a phone, filming (crowd-phone.obj), a
hand-painted sign on a stick (crowd-sign.obj: a bicycle, no words) and a big cassette player up on the shoulder (crowd-stereo.obj and its .far). Plain Python, nothing to install:

    python3 -I Tools/models/gen/people_held.py [Content/Base/models/people]

Each is modelled where the hand grips it, at the origin, as it's held: upright, facing the road (-z). CrowdRig hangs it from
the holder's forearm. An umbrella's cloth is the `paint` tint, its underside the same in the shade; the sign's paint is too."""
import math
import os
import sys


class Obj:
    def __init__(self):
        self.v, self.n, self.f = [], [], {}

    def tri(self, mat, points, normals, tone):
        row = []
        for p, n in zip(points, normals):
            self.v.append((p, tone))
            l = math.sqrt(sum(x * x for x in n)) or 1
            self.n.append([x / l for x in n])
            row.append(len(self.v))
        self.f.setdefault(mat, []).append(row)

    def quad(self, mat, p, n, tone):
        self.tri(mat, [p[0], p[1], p[2]], [n[0], n[1], n[2]], tone)
        self.tri(mat, [p[0], p[2], p[3]], [n[0], n[2], n[3]], tone)

    def write(self, path, what):
        def num(x):
            s = f"{x:.4f}".rstrip("0").rstrip(".")
            return "0" if s in ("-0", "") else s
        count = sum(len(r) for r in self.f.values())
        out = [f"# {what}: {count} triangles. Written by Tools/models/gen/people_held.py."]
        out += ["v " + " ".join(map(num, p)) + " " + " ".join(map(num, t)) for p, t in self.v]
        out += ["vn " + " ".join(map(num, n)) for n in self.n]
        for mat, rows in self.f.items():
            out.append("usemtl " + mat)
            out += ["f " + " ".join(f"{i}//{i}" for i in r) for r in rows]
        open(path, "w").write("\n".join(out) + "\n")
        print(f"{path}: {count} triangles")


def umbrella(sides, far):
    o = Obj()
    rim, ring, top = (.50, .60), (.30, .735), .80

    def at(k, r, y):
        a = 2 * math.pi * (k + .5) / sides
        return (r * math.cos(a), y, r * math.sin(a))

    def up(p, lean):
        return (p[0] * lean, 1, p[2] * lean)

    cloth, under = (.95, .95, .95), (.42, .42, .42)
    for k in range(sides):
        # (Anticlockwise from above going down the angle: x east, z south.)
        a, b = at(k + 1, *rim), at(k, *rim)
        if far:
            o.tri("paint", [a, b, (0, top, 0)], [up(a, 1.1), up(b, 1.1), (0, 1, 0)], cloth)
        else:
            c, d = at(k, *ring), at(k + 1, *ring)
            tone = (.95, .95, .95) if k % 2 else (.82, .82, .82)
            o.quad("paint", [a, b, c, d], [up(a, 1.5), up(b, 1.5), up(c, .8), up(d, .8)], tone)
            o.tri("paint", [d, c, (0, top, 0)], [up(d, .8), up(c, .8), (0, 1, 0)], tone)
        o.tri("paint", [b, a, (0, top - .06, 0)], [(0, -1, 0)] * 3, under)
    if not far:
        r = .009
        ring3 = [(r * math.cos(2 * math.pi * k / 3), r * math.sin(2 * math.pi * k / 3)) for k in range(3)]
        for k in range(3):
            (x0, z0), (x1, z1) = ring3[(k + 1) % 3], ring3[k]
            n0, n1 = (x0, 0, z0), (x1, 0, z1)
            o.quad("plain", [(x0, -.10, z0), (x1, -.10, z1), (x1, top - .05, z1), (x0, top - .05, z0)], [n0, n1, n1, n0], (.16, .16, .17))
    return o


def phone():
    o = Obj()
    x, y0, y1, z = .037, -.030, .120, .0055
    p = [(-x, y0, -z), (x, y0, -z), (x, y1, -z), (-x, y1, -z), (-x, y0, z), (x, y0, z), (x, y1, z), (-x, y1, z)]
    dark, screen = (.05, .05, .06), (.45, .55, .68)
    for idx, n, tone in (((1, 0, 3, 2), (0, 0, -1), dark), ((4, 5, 6, 7), (0, 0, 1), screen), ((0, 4, 7, 3), (-1, 0, 0), dark), ((5, 1, 2, 6), (1, 0, 0), dark),
                         ((3, 7, 6, 2), (0, 1, 0), dark)):
        o.quad("plain", [p[i] for i in idx], [n] * 4, tone)
    return o


def block(o, lo, hi, tone, mat="plain", back=None):
    """A box, corner to corner; `back`, its tone at the back."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    p = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
    for idx, n in (((1, 0, 3, 2), (0, 0, -1)), ((4, 5, 6, 7), (0, 0, 1)), ((0, 4, 7, 3), (-1, 0, 0)), ((5, 1, 2, 6), (1, 0, 0)), ((3, 7, 6, 2), (0, 1, 0)), ((0, 1, 5, 4), (0, -1, 0))):
        o.quad(mat, [p[i] for i in idx], [n] * 4, back if back and n[2] == 1 else tone)


def stroke(o, a, b, wide, z, mat="paint", tone=(.95, .95, .95)):
    """A brush stroke on the sign's front (facing -z), from `a` to `b`."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    l = math.hypot(dx, dy)
    nx, ny = -dy / l * wide / 2, dx / l * wide / 2
    p = [(a[0] + nx, a[1] + ny, z), (b[0] + nx, b[1] + ny, z), (b[0] - nx, b[1] - ny, z), (a[0] - nx, a[1] - ny, z)]
    o.quad(mat, p, [(0, 0, -1)] * 4, tone)


def sign():
    """A square of card on a stick, tilted a little by hand, with a bicycle daubed on it and the sun over it."""
    o = Obj()
    block(o, (-.012, -.12, .004), (.012, .62, .020), (.62, .47, .30))
    w, y0, y1 = .30, .36, .82
    card = [(-w, y0 + .012, -.004), (w, y0 - .010, -.004), (w - .008, y1 + .006, -.004), (-w + .010, y1 - .012, -.004)]
    o.quad("plain", [card[i] for i in (1, 0, 3, 2)], [(0, 0, -1)] * 4, (.95, .93, .87))
    o.quad("plain", [(x, y, .004) for x, y, _ in card], [(0, 0, 1)] * 4, (.66, .55, .40))
    z = -.0075
    for cx in (-.135, .135):
        n, r = 7, .078
        q = [(cx + r * math.cos(2 * math.pi * k / n + .3), y0 + .115 + r * math.sin(2 * math.pi * k / n + .3)) for k in range(n)]
        for k in range(n):
            stroke(o, q[k], q[(k + 1) % n], .024, z)
    hub, seat, bars, foot = (-.135, y0 + .115), (-.055, y0 + .235), (.085, y0 + .245), (-.005, y0 + .110)
    for a, b in ((hub, seat), (seat, bars), (bars, foot), (foot, seat), (hub, foot), (bars, (.135, y0 + .115)), (bars, (.125, y0 + .285))):
        stroke(o, a, b, .020, z - .001)
    for a in range(5):
        t = math.pi * (a + .5) / 5
        stroke(o, (.0 + .055 * math.cos(t), y0 + .335 + .050 * math.sin(t)), (.0 + .115 * math.cos(t), y0 + .335 + .100 * math.sin(t)), .020, z)
    return o


def stereo(far):
    """A big two-speaker cassette player carried on the shoulder: the hand under its front, its speakers turned out to the side."""
    o = Obj()
    x0, x1, y0, y1, z0, z1 = -.055, .055, .035, .265, -.02, .44
    silver, dark, chrome = (.60, .62, .66), (.07, .07, .08), (.86, .87, .90)
    block(o, (x0, y0, z0), (x1, y1, z1), silver)
    for x, side in ((x1 + .002, 1), (x0 - .002, -1)):
        def flat(points, tone, lift=0.0, mat="plain"):
            q = [(x + side * lift, y, z) for z, y in points]
            for i in range(1, len(q) - 1):
                o.tri(mat, [q[0], q[i + 1], q[i]] if side > 0 else [q[0], q[i], q[i + 1]], [(side, 0, 0)] * 3, tone)
        for cz in (z0 + .105, z1 - .105):
            for r, tone, lift in ((.080, dark, 0),) if far else ((.088, chrome, 0), (.076, dark, .001), (.028, (.45, .46, .50), .002)):
                flat([(cz + r * math.cos(2 * math.pi * k / (5 if far else 8)), .135 + r * math.sin(2 * math.pi * k / (5 if far else 8))) for k in range(5 if far else 8)], tone, lift)
        if far:
            continue
        flat([(.165, .070), (.255, .070), (.255, .150), (.165, .150)], dark)
        flat([(.00, .232), (.42, .232), (.42, .252), (.00, .252)], (.95, .95, .95), 0, "paint")
    if far:
        return o
    # The handle.
    for lo, hi in (((-.010, y1, z0 + .05), (.010, y1 + .05, z0 + .07)), ((-.010, y1, z1 - .07), (.010, y1 + .05, z1 - .05)), ((-.012, y1 + .045, z0 + .04), (.012, y1 + .065, z1 - .04))):
        block(o, lo, hi, dark)
    return o


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "..", "..", "Content", "Base", "models", "people")
    umbrella(8, False).write(os.path.join(folder, "crowd-umbrella.obj"), "Spectator's umbrella (base:crowd-umbrella)")
    umbrella(6, True).write(os.path.join(folder, "crowd-umbrella.far.obj"), "Spectator's umbrella, far off")
    phone().write(os.path.join(folder, "crowd-phone.obj"), "Spectator's phone (base:crowd-phone)")
    sign().write(os.path.join(folder, "crowd-sign.obj"), "Spectator's hand-painted sign (base:crowd-sign)")
    stereo(False).write(os.path.join(folder, "crowd-stereo.obj"), "Spectator's cassette player, on the shoulder (base:crowd-stereo)")
    stereo(True).write(os.path.join(folder, "crowd-stereo.far.obj"), "Spectator's cassette player, far off")
