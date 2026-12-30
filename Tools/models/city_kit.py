"""Shared helpers for the City of London landmark scripts (Tools/models/city_*.py), for the London map's City Loop.

Plain Python, no Blender: each script builds its building out of boxes, prisms, lofts and round bars and writes the
OBJ (AGENTS.md "Models") straight into Content/Maps/london/models, with its far version beside it. Metres;
+x east, +y up, +z south; each building is modelled square to its own main axes with its front to the north (-z),
its origin on the ground at its centre (the centroid of its OpenStreetMap outline). The landmark book turns it onto
the real footprint by its yaw.

Faces carry sRGB vertex colours under three of the folder's materials: `plain` (lit by the sun in its colours, as the
other London landmarks are), `windows` (the world's window texture through `vt`, about 2.2 m by 3 m a window, lit
from inside at night, tinted by the colour) and `glow` (aircraft lights). Every face is wound anticlockwise seen from
outside: the shapes below work it out from where the face looks, so nothing here depends on getting the order right
by hand.

Run a script with python3 (or through Tools/models/build.sh, where it ignores Blender and its arguments).
"""
import math
import os

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MODELS = os.path.join(REPO, "Content", "Maps", "london", "models")

# The window atlas: 16 by 16 windows (Packages/BikarEngine/Sources/BikarEngine/Ride3D/RetroAtlases.swift), v counting down from a wall's top.
WINDOW_CELLS = 16


def rgb(hex_):
    """0xRRGGBB as sRGB 0-1."""
    return ((hex_ >> 16 & 255) / 255, (hex_ >> 8 & 255) / 255, (hex_ & 255) / 255)


def shade(c, k):
    """A colour `k` times as bright (sRGB, clamped)."""
    c = rgb(c) if isinstance(c, int) else c
    return tuple(min(1.0, max(0.0, x * k)) for x in c)


def mix(a, b, t):
    a = rgb(a) if isinstance(a, int) else a
    b = rgb(b) if isinstance(b, int) else b
    return tuple(x + (y - x) * t for x, y in zip(a, b))


# MARK: Vectors

def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def length(a): return math.sqrt(dot(a, a))


def unit(a):
    n = length(a)
    return (a[0] / n, a[1] / n, a[2] / n) if n > 1e-12 else (0.0, 0.0, 0.0)


def lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def newell(pts):
    """A polygon's normal (not normalised), whichever way round it is."""
    n = [0.0, 0.0, 0.0]
    for i, p in enumerate(pts):
        q = pts[(i + 1) % len(pts)]
        n[0] += (p[1] - q[1]) * (p[2] + q[2])
        n[1] += (p[2] - q[2]) * (p[0] + q[0])
        n[2] += (p[0] - q[0]) * (p[1] + q[1])
    return tuple(n)


def centroid(pts):
    return tuple(sum(p[k] for p in pts) / len(pts) for k in range(len(pts[0])))


# MARK: Plans (x, z points, as seen from above)

def area2(poly):
    """Twice a plan's signed area (x, z): positive when it runs east, then south (clockwise seen from above)."""
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(poly, poly[1:] + poly[:1]))


def offset(poly, d):
    """A plan grown outwards by `d` metres (inwards when negative), its corners mitred."""
    s = 1 if area2(poly) > 0 else -1
    out = []
    n = len(poly)
    for i in range(n):
        p0, p1, p2 = poly[i - 1], poly[i], poly[(i + 1) % n]
        e0 = unit((p1[0] - p0[0], 0, p1[1] - p0[1]))
        e1 = unit((p2[0] - p1[0], 0, p2[1] - p1[1]))
        # Outward normals of the two edges (for a plan that runs clockwise seen from above).
        n0 = (e0[2] * s, -e0[0] * s)
        n1 = (e1[2] * s, -e1[0] * s)
        m = (n0[0] + n1[0], n0[1] + n1[1])
        k = 1 + n0[0] * n1[0] + n0[1] * n1[1]
        if k < 0.2:
            k = 0.2
        out.append((p1[0] + m[0] * d / k, p1[1] + m[1] * d / k))
    return out


def rounded(points, radius, steps):
    """A plan whose corners are rounded off in `steps` straight pieces: `radius` and `steps` one for all, or one
    per corner (a radius of 0 leaves that corner sharp)."""
    out = []
    n = len(points)
    for i in range(n):
        p0, p1, p2 = points[i - 1], points[i], points[(i + 1) % n]
        rad = radius[i] if isinstance(radius, (list, tuple)) else radius
        if rad <= 0:
            out.append(p1)
            continue
        a = unit((p0[0] - p1[0], 0, p0[1] - p1[1]))
        b = unit((p2[0] - p1[0], 0, p2[1] - p1[1]))
        la = math.dist(p0, p1) / 2
        lb = math.dist(p1, p2) / 2
        r = min(rad, la, lb)
        s = (p1[0] + a[0] * r, p1[1] + a[2] * r)
        e = (p1[0] + b[0] * r, p1[1] + b[2] * r)
        st = steps[i] if isinstance(steps, (list, tuple)) else steps
        for k in range(st + 1):
            t = k / st
            # A quadratic curve from s to e, pulled towards the corner.
            q0 = lerp(s, p1, t)
            q1 = lerp(p1, e, t)
            out.append(lerp(q0, q1, t))
    return out


def ring_faces(m, inner, outer, y_in, y_out, col, look):
    """Faces between two plans of the same length (a ledge, a cornice's top, a soffit), each looking `look`."""
    n = len(inner)
    for i in range(n):
        a, b = inner[i], inner[(i + 1) % n]
        c, d = outer[(i + 1) % n], outer[i]
        if math.dist(a, b) < 1e-6 and math.dist(c, d) < 1e-6:
            continue
        m.face([(a[0], y_in, a[1]), (b[0], y_in, b[1]), (c[0], y_out, c[1]), (d[0], y_out, d[1])], col, look=look)


def ellipse(cx, cz, rx, rz, n, start=0.0):
    return [(cx + rx * math.cos(start + 2 * math.pi * k / n), cz + rz * math.sin(start + 2 * math.pi * k / n)) for k in range(n)]


def turn(points, deg, about=(0.0, 0.0)):
    """Plan points turned clockwise (seen from above) by `deg` about `about`."""
    t = math.radians(deg)
    c, s = math.cos(t), math.sin(t)
    return [(about[0] + (x - about[0]) * c - (z - about[1]) * s, about[1] + (x - about[0]) * s + (z - about[1]) * c) for x, z in points]


# MARK: The model

class Model:
    def __init__(self, name):
        self.name = name
        self.groups = {}      # material -> [face], a face a list of (position, colour, uv or None)

    # Faces

    def face(self, pts, col, mat="plain", look=None, uv=None):
        """One flat face. `look` (a direction) turns it to face that way; without one it's taken as given
        (anticlockwise from outside). `col` is one colour or one per corner."""
        pts = [tuple(float(c) for c in p) for p in pts]
        if len(pts) < 3:
            return
        n = newell(pts)
        if length(n) < 1e-9:
            return
        cols = col if (isinstance(col, list)) else [col] * len(pts)
        cols = [rgb(c) if isinstance(c, int) else c for c in cols]
        uvs = uv
        if look is not None and dot(n, look) < 0:
            pts, cols = pts[::-1], cols[::-1]
            uvs = uvs[::-1] if uvs else None
            n = mul(n, -1)
        corners = [(p, c, uvs[i] if uvs else None) for i, (p, c) in enumerate(zip(pts, cols))]
        if len(corners) <= 8 and self._convex(pts, n):
            self.groups.setdefault(mat, []).append(corners)
        else:
            for tri in self._earclip(corners, n):
                self.groups.setdefault(mat, []).append(tri)

    @staticmethod
    def _convex(pts, n):
        m = len(pts)
        for i in range(m):
            a, b, c = pts[i], pts[(i + 1) % m], pts[(i + 2) % m]
            if dot(cross(sub(b, a), sub(c, b)), n) < -1e-9:
                return False
        return True

    @staticmethod
    def _earclip(corners, n):
        # Project onto the plane most square to the normal, then clip ears.
        ax = max(range(3), key=lambda k: abs(n[k]))
        u, v = [(1, 2), (2, 0), (0, 1)][ax]
        sign = 1 if n[ax] > 0 else -1
        P = [(c[0][u], c[0][v]) for c in corners]
        idx = list(range(len(corners)))
        out = []

        def cr(a, b, c):
            return ((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])) * sign

        def inside(p, a, b, c):
            return cr(a, b, p) >= -1e-9 and cr(b, c, p) >= -1e-9 and cr(c, a, p) >= -1e-9

        guard = 0
        while len(idx) > 3 and guard < 10000:
            guard += 1
            clipped = False
            for k in range(len(idx)):
                i0, i1, i2 = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
                a, b, c = P[i0], P[i1], P[i2]
                if cr(a, b, c) <= 1e-9:
                    continue
                if any(inside(P[j], a, b, c) for j in idx if j not in (i0, i1, i2)):
                    continue
                out.append([corners[i0], corners[i1], corners[i2]])
                idx.pop(k)
                clipped = True
                break
            if not clipped:
                break
        if len(idx) == 3 or not out:
            out.append([corners[i] for i in idx[:3]])
        return out

    def quad(self, a, b, c, d, col, look=None, mat="plain", uv=None):
        self.face([a, b, c, d], col, mat=mat, look=look, uv=uv)

    # Solids

    def box(self, x0, x1, y0, y1, z0, z1, col, top=None, bottom=False, sides=None, skip=(), mat="plain"):
        """An upright box. `top` colours its top, `sides` its sides (a colour, or a dict by n/s/e/w), `skip` leaves
        faces off ('top', 'bottom', 'n', 's', 'e', 'w')."""
        x0, x1 = min(x0, x1), max(x0, x1)
        y0, y1 = min(y0, y1), max(y0, y1)
        z0, z1 = min(z0, z1), max(z0, z1)
        side = lambda k: (sides.get(k, col) if isinstance(sides, dict) else (sides if sides is not None else col))
        if "top" not in skip:
            self.face([(x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)], top if top is not None else col, mat, (0, 1, 0))
        if bottom and "bottom" not in skip:
            self.face([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], col, mat, (0, -1, 0))
        if "n" not in skip:
            self.face([(x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)], side("n"), mat, (0, 0, -1))
        if "s" not in skip:
            self.face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], side("s"), mat, (0, 0, 1))
        if "w" not in skip:
            self.face([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], side("w"), mat, (-1, 0, 0))
        if "e" not in skip:
            self.face([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], side("e"), mat, (1, 0, 0))

    def prism(self, poly, y0, y1, col, top=None, bottom=False, wall=None, skip_top=False):
        """A plan (x, z points) stood up from y0 to y1. `wall(i, a, b)` may colour each wall (or return None to leave
        it off)."""
        poly = list(poly)
        s = 1 if area2(poly) > 0 else -1
        n = len(poly)
        for i in range(n):
            a, b = poly[i], poly[(i + 1) % n]
            if math.dist(a, b) < 1e-6:
                continue
            c = wall(i, a, b) if wall else col
            if c is None:
                continue
            e = (b[0] - a[0], b[1] - a[1])
            out = (e[1] * s, 0.0, -e[0] * s)
            self.face([(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], y1, b[1]), (a[0], y1, a[1])], c, "plain", out)
        if not skip_top:
            self.face([(x, y1, z) for x, z in poly], top if top is not None else col, "plain", (0, 1, 0))
        if bottom:
            self.face([(x, y0, z) for x, z in poly], col, "plain", (0, -1, 0))

    def banded(self, poly, y0, y1, storey, low, high, split=0.3, keep=None):
        """Walls round a plan from y0 to y1, storey by storey: `low` for the bottom `split` of each storey (a
        spandrel, a slab edge), `high` above it (glass). `keep(i, a, b)` may leave walls off."""
        poly = list(poly)
        s = 1 if area2(poly) > 0 else -1
        floors = max(1, round((y1 - y0) / storey))
        h = (y1 - y0) / floors
        for i in range(len(poly)):
            a, b = poly[i], poly[(i + 1) % len(poly)]
            if math.dist(a, b) < 1e-6 or (keep and not keep(i, a, b)):
                continue
            e = (b[0] - a[0], b[1] - a[1])
            out = (e[1] * s, 0.0, -e[0] * s)
            for k in range(floors):
                ya, ym, yb = y0 + k * h, y0 + k * h + h * split, y0 + (k + 1) * h
                self.face([(a[0], ya, a[1]), (b[0], ya, b[1]), (b[0], ym, b[1]), (a[0], ym, a[1])], low, "plain", out)
                self.face([(a[0], ym, a[1]), (b[0], ym, b[1]), (b[0], yb, b[1]), (a[0], yb, a[1])], high, "plain", out)

    def loft(self, rings, col, cap_bottom=True, cap_top=True, centre=None, mat="plain"):
        """A skin through rings of 3D points (all the same length), each face looking away from the axis through the
        rings' centres. `col(i, j)` (or one colour) colours the face between rings i, i+1 and points j, j+1."""
        n = len(rings[0])
        cs = [centroid(r) for r in rings]
        for i in range(len(rings) - 1):
            for j in range(n):
                a, b = rings[i][j], rings[i][(j + 1) % n]
                c, d = rings[i + 1][(j + 1) % n], rings[i + 1][j]
                mid = centroid([a, b, c, d])
                axis = lerp(cs[i], cs[i + 1], 0.5)
                look = sub(mid, axis)
                cc = col(i, j) if callable(col) else col
                if cc is None:
                    continue
                if length(sub(a, d)) < 1e-6 and length(sub(b, c)) < 1e-6:
                    continue
                pts = [a, b, c, d]
                # Drop a repeated corner (a ring shrunk to a point).
                clean = []
                for p in pts:
                    if not clean or length(sub(p, clean[-1])) > 1e-6:
                        clean.append(p)
                if len(clean) > 3 and length(sub(clean[0], clean[-1])) < 1e-6:
                    clean.pop()
                if len(clean) >= 3:
                    self.face(clean, cc, mat, look)
        down = sub(cs[0], cs[1])
        if cap_bottom:
            cc = col(0, 0) if callable(col) else col
            self.face(rings[0], cap_bottom if not isinstance(cap_bottom, bool) else cc, mat, down)
        if cap_top:
            cc = col(len(rings) - 2, 0) if callable(col) else col
            self.face(rings[-1], cap_top if not isinstance(cap_top, bool) else cc, mat, mul(down, -1))

    def bar(self, a, b, r, sides, col, r_b=None, caps=True, start=0.0, mat="plain"):
        """A round bar (a column, a pipe) from `a` to `b`, `sides` faces round, tapering to `r_b`."""
        axis = unit(sub(b, a))
        ref = (0, 1, 0) if abs(axis[1]) < 0.9 else (1, 0, 0)
        u = unit(cross(axis, ref))
        v = cross(axis, u)
        rb = r if r_b is None else r_b
        ra = []
        rb_ = []
        for k in range(sides):
            t = start + 2 * math.pi * k / sides
            d = add(mul(u, math.cos(t)), mul(v, math.sin(t)))
            ra.append(add(a, mul(d, r)))
            rb_.append(add(b, mul(d, rb)))
        if rb < 1e-6:
            for k in range(sides):
                p, q = ra[k], ra[(k + 1) % sides]
                self.face([p, q, b], col, mat, sub(centroid([p, q, b]), lerp(a, b, 0.3)))
            if caps:
                self.face(ra, col, mat, mul(axis, -1))
            return
        self.loft([ra, rb_], col, cap_bottom=caps, cap_top=caps, mat=mat)

    def beam(self, a, b, w, h, col, up=(0, 1, 0)):
        """A square-section bar from `a` to `b`, `w` wide and `h` deep (across `up`)."""
        axis = unit(sub(b, a))
        if abs(dot(axis, unit(up))) > 0.99:
            up = (1, 0, 0)
        side = unit(cross(axis, up))
        upn = cross(side, axis)
        ring = lambda p: [add(add(p, mul(side, sx * w / 2)), mul(upn, sy * h / 2)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        self.loft([ring(a), ring(b)], col)

    def gable(self, x0, x1, z0, z1, y0, rise, col, end=None, along="z", hip=0.0):
        """A pitched roof over a rectangle, its ridge running `along` x or z, `rise` above y0. `hip` pulls the ridge's
        ends in (a hipped roof)."""
        x0, x1 = min(x0, x1), max(x0, x1)
        z0, z1 = min(z0, z1), max(z0, z1)
        end = col if end is None else end
        y1 = y0 + rise
        if along == "z":
            xm = (x0 + x1) / 2
            r0, r1 = (xm, y1, z0 + hip), (xm, y1, z1 - hip)
            self.face([(x0, y0, z0), (x0, y0, z1), r1, r0], col, look=(-1, 1, 0))
            self.face([(x1, y0, z0), r0, r1, (x1, y0, z1)], col, look=(1, 1, 0))
            self.face([(x0, y0, z0), r0, (x1, y0, z0)], end, look=(0, 0.3, -1))
            self.face([(x0, y0, z1), (x1, y0, z1), r1], end, look=(0, 0.3, 1))
        else:
            zm = (z0 + z1) / 2
            r0, r1 = (x0 + hip, y1, zm), (x1 - hip, y1, zm)
            self.face([(x0, y0, z0), r0, r1, (x1, y0, z0)], col, look=(0, 1, -1))
            self.face([(x0, y0, z1), (x1, y0, z1), r1, r0], col, look=(0, 1, 1))
            self.face([(x0, y0, z0), (x0, y0, z1), r0], end, look=(-1, 0.3, 0))
            self.face([(x1, y0, z0), r1, (x1, y0, z1)], end, look=(1, 0.3, 0))

    def pyramid(self, cx, cz, hx, hz, y0, h, col):
        apex = (cx, y0 + h, cz)
        c = [(cx - hx, y0, cz - hz), (cx + hx, y0, cz - hz), (cx + hx, y0, cz + hz), (cx - hx, y0, cz + hz)]
        for k in range(4):
            p, q = c[k], c[(k + 1) % 4]
            self.face([p, q, apex], col, look=sub(centroid([p, q]), (cx, y0, cz)))

    def dome(self, cx, y0, cz, r, h, sides, rings, col, top=None):
        """A dome (half an ellipsoid) on a circle."""
        rs = []
        for k in range(rings):
            t = (math.pi / 2) * k / rings
            rs.append([(cx + r * math.cos(t) * math.cos(a), y0 + h * math.sin(t), cz + r * math.cos(t) * math.sin(a))
                       for a in (2 * math.pi * j / sides for j in range(sides))])
        apex = (cx, y0 + h, cz)
        self.loft(rs, col, cap_bottom=False, cap_top=False)
        last = rs[-1]
        for j in range(sides):
            p, q = last[j], last[(j + 1) % sides]
            self.face([p, q, apex], top if top is not None else col, look=sub(centroid([p, q, apex]), (cx, y0, cz)))

    def windows(self, a, b, y0, y1, tint, bay=2.2, storey=3.0, u0=0.0, v0=0.0, out=None):
        """A wall from plan point `a` to `b`, y0 to y1, in the world's window texture: one window `bay` wide and
        `storey` high, the rows hanging from the top. Returns the u it ends at, to carry on round a corner."""
        l = math.dist(a, b)
        du = l / (bay * WINDOW_CELLS)
        dv = (y1 - y0) / (storey * WINDOW_CELLS)
        pts = [(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], y1, b[1]), (a[0], y1, a[1])]
        uv = [(u0, v0 + dv), (u0 + du, v0 + dv), (u0 + du, v0), (u0, v0)]
        if out is None:
            e = (b[0] - a[0], b[1] - a[1])
            out = (e[1], 0.0, -e[0])   # outside, for a plan running clockwise seen from above (east, then south)
        self.face(pts, tint, "windows", out, uv)
        return u0 + du

    # Output

    def triangles(self):
        return sum(len(f) - 2 for fs in self.groups.values() for f in fs)

    def bounds(self):
        ps = [c[0] for fs in self.groups.values() for f in fs for c in f]
        return tuple(min(p[k] for p in ps) for k in range(3)), tuple(max(p[k] for p in ps) for k in range(3))

    def write(self, path, title, note=""):
        def num(x, digits):
            s = f"{x:.{digits}f}".rstrip("0").rstrip(".")
            return "0" if s in ("-0", "") else s
        lines = [f"# {title}: {self.triangles()} triangles.",
                 f"# Written by Tools/models/{note or self.name}.py (city_kit.py): sRGB vertex colours; materials from the folder's materials.json."]
        vindex, tindex = {}, {}
        vlines, tlines = [], []
        body = []
        order = [m for m in ("plain", "windows", "glow") if m in self.groups] + [m for m in self.groups if m not in ("plain", "windows", "glow")]
        for mat in order:
            body.append(f"usemtl {mat}")
            for f in self.groups[mat]:
                ids = []
                for p, c, uv in f:
                    key = (num(p[0], 2), num(p[1], 2), num(p[2], 2), num(c[0], 3), num(c[1], 3), num(c[2], 3))
                    if key not in vindex:
                        vindex[key] = len(vindex) + 1
                        vlines.append("v " + " ".join(key))
                    vi = vindex[key]
                    if uv is not None:
                        tkey = (num(uv[0], 4), num(uv[1], 4))
                        if tkey not in tindex:
                            tindex[tkey] = len(tindex) + 1
                            tlines.append("vt " + " ".join(tkey))
                        ids.append(f"{vi}/{tindex[tkey]}")
                    else:
                        ids.append(str(vi))
                body.append("f " + " ".join(ids))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as fh:
            fh.write("\n".join(lines + vlines + tlines + body) + "\n")
        lo, hi = self.bounds()
        size = os.path.getsize(path)
        print(f"{os.path.basename(path)}: {self.triangles()} triangles, {size / 1024:.0f} KB, "
              f"x {lo[0]:.1f}..{hi[0]:.1f}  y {lo[1]:.1f}..{hi[1]:.1f}  z {lo[2]:.1f}..{hi[2]:.1f}")


def out_path(name, far=False):
    return os.path.join(MODELS, name + (".far" if far else "") + ".obj")
