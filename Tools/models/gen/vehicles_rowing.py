"""Bikar's rowing boats: clinker-built, inside and out (rowing-boat, dinghy, beach-boat, and one turned over on the shore).
Bow to the north, keel's foot at y 0. vehicles_boats.py straps one to its trailer."""
import os
from vehicles_lib import *
BOATS = os.path.join(BASE, 'boats')
OAK, GREY, IRON = '#8d7049', '#a09280', '#4a4640'


class Lines:
    """The boat's shape: S(t, u, d) is the planking's face at t (0 the stem, 1 the transom) and u (0 the keel, 1 the sheer), d metres out."""
    def __init__(s, L, B, H): s.L, s.B, s.H = L, B / 2 - .028, H; s.z0 = -L / 2 + .035
    def half(s, t): return s.B * curve([(0, .018), (.10, .34), (.22, .66), (.40, .94), (.56, 1.0), (.78, .93), (1, .74)], t)
    def keel(s, t): return s.H * curve([(0, .20), (.08, .105), (.2, .072), (.5, .062), (.8, .085), (1, .15)], t)
    def sheer(s, t): return s.H * curve([(0, .955), (.2, .82), (.5, .715), (.75, .725), (1, .80)], t)
    def at(s, t, u):
        a = u * math.pi / 2; q = smooth(t / .45); r = smooth((t - .6) / .4); k, h = s.keel(t), s.sheer(t)
        x = .012 + s.half(t) * math.sin(a) ** lerp(1.35, .80 + .12 * r, q); y = k + (h - k) * (1 - math.cos(a)) ** lerp(.80, .92, q)
        return V(x, y, s.z0 + t * (s.L - .11) + .50 * (1 - u) ** 1.7 * (1 - t) ** 5 + .07 * u * t ** 8)
    def out(s, t, u):
        e = .01; a = s.at(min(t + e, 1), u) - s.at(max(t - e, 0), u); b = s.at(t, min(u + e, 1)) - s.at(t, max(u - e, 0)); n = unit(np.cross(a, b)); return n if n[0] > 0 or (abs(n[0]) < .2 and n[1] < 0) else -n
    def S(s, t, u, d=0): return s.at(t, u) + (s.out(t, u) * d if d else 0)
    def T(s, z): return min(1, max(0, (z - s.z0) / (s.L - .11)))
    def width(s, z, y):
        """Half the inside width at height y over the station at z."""
        t = s.T(z); us = np.linspace(0, 1, 40); p = [s.at(t, u) for u in us]; return float(np.interp(y, [q[1] for q in p], [q[0] for q in p])) - .014


def skiff(m, L=4.2, B=1.64, H=.90, up=False, bare=False, oars=True, wood=OAK, inner='#d9d6cc', load=None):
    h = Lines(L, B, H); far = m.far; A = 'paint'; W = 'timber'
    ts = m.n([0, .08, .2, .38, .6, .82, 1], [0, .035, .09, .17, .27, .39, .52, .66, .80, .91, 1]); n = 7
    us = [0, .20, .35, .485, .61, .735, .865, 1]; lap = .016
    if far: us = [0, .45, .8, 1]; n = 3
    grime = lambda c, y: tuple(np.asarray(hexc(c)) * V(1, .985, .96) ** (1 + 2 * max(0, .45 - y)))
    with m.at((0, 0, 0)):
        for sd in m.sides():
            rows, col = [], []
            for k in range(n):    # each strake's lower edge stands proud of the one below
                if not far: rows.append([h.S(t, us[k], lap * smooth(t / .06) + .001) for t in ts]); rows.append([h.S(t, us[k + 1] , .001) for t in ts])
            if far: rows = [[h.S(t, u) for t in ts] for u in us]
            def pc(i, j):
                if far: return ['#e4e2dc', '#f1efea', '#f6f4ef'][i]
                k = i // 2; base = ('#c9c4b6', '#e6e3da', '#efece4', '#f3f1ea', '#f5f3ed', '#f6f4ee', '#f8f6f1')[k]; w = .982 + .018 * math.sin(k * 7.3)
                return tuple(np.asarray(hexc(base if i % 2 == 0 else '#a39c8c')) * w)
            m.grid(rows, A, pc, crease=26, flip=True)
            inn = [[h.S(t, u, -.014) for t in ts] for u in (us if far else [0, .20, .42, .62, .82, 1])]
            if not far: m.grid(inn, A, inner, crease=60, flip=False)
        # The transom, its two faces and the notch for a sculling oar.
        us2 = np.linspace(0, 1, m.n(4, 9)); e = [h.S(1, u) for u in us2]; ed = e[::-1] + [p * V(-1, 1, 1) for p in e]; nt = 0 if far or up else .055
        top = h.sheer(1); mid = [V(-nt - .02, top + .03, e[-1][2]), V(-nt, top - .035, e[-1][2]), V(nt, top - .035, e[-1][2]), V(nt + .02, top + .03, e[-1][2])] if nt else [V(0, top + .035, e[-1][2])]
        pl = ed + mid; tw = .035; b = [p + V(0, 0, .012) for p in pl]; f = [p - V(0, 0, tw) for p in pl]; q = len(pl)
        for P, fl in ((b, False), (f, True)):
            tri = tessellate_polygon([[Vector((p[0], p[1], 0)) for p in P]]); fs = [list(t_) if (P[t_[1]] - P[t_[0]])[0] * (P[t_[2]] - P[t_[0]])[1] - (P[t_[1]] - P[t_[0]])[1] * (P[t_[2]] - P[t_[0]])[0] > 0 else list(t_)[::-1] for t_ in tri]
            m.piece(P, fs, A, '#eeebe2' if not fl else inner, flip=fl)
        m.piece(b + f, [[i, (i + 1) % q, q + (i + 1) % q, q + i] for i in range(q)], W, wood, crease=30)
        # Keel, stem and skeg: one timber round the outside, square-edged.
        kt = m.n([0, .1, .35, 1], [0, .02, .05, .09, .15, .25, .4, .6, .8, 1]); stem = [V(0, h.at(0, u)[1], h.at(0, u)[2]) for u in m.n([1, .5], [1, .8, .6, .42, .26, .12])]
        ln = [stem[0] + V(0, H - .005 - stem[0][1], -.012)] + stem + [V(0, h.keel(t), h.at(t, 0)[2]) for t in kt]; G = []
        for i, p in enumerate(ln):
            d = unit(ln[min(i + 1, len(ln) - 1)] - ln[max(i - 1, 0)]); o = V(0, d[2], -d[1]); o = -o if o[1] > .05 or (o[2] > 0 and abs(o[1]) < .3) else o; w = .022
            foot = p + o * .034
            if i > len(stem) + 2: foot = V(0, max(0., p[1] - (.05 if p[2] < .9 else p[1])), p[2])
            if i >= len(ln) - 1: foot = V(0, .0, p[2] + .01)
            in_ = p - o * .02; G.append([in_ + V(w, 0, 0), foot + V(w * .8, 0, 0), foot - V(w * .8, 0, 0), in_ - V(w, 0, 0)])
        m.grid(G, W, lambda i, j: wood if j != 1 else '#77736a', closed_v=True, cap=(True, True), crease=30)
        # Gunwale: rubbing strake outside, inwale inside, the ribs' heads between.
        tg = m.n([0, .08, .2, .38, .6, .82, 1], [0, .06, .14, .25, .39, .54, .69, .84, .94, 1])
        for _ in m.sides():
            G = []
            for t in tg:
                p = h.at(t, 1); o = h.out(t, 1) * V(1, 0, 1); o = unit(o); a = p + o * .030; b_ = p - o * .040; y = p[1]
                G.append([V(a[0], y - .035, a[2]), V(a[0], y + .008, a[2]), V(max(b_[0], .0), y + .010, b_[2]), V(max(b_[0], 0.), y - .030, b_[2])] if not far else [V(a[0], y - .035, a[2]), V(a[0], y + .008, a[2]), V(max(b_[0], 0), y + .010, b_[2])])
            m.grid(G, W, wood, closed_v=not far, cap=(not far, not far), crease=30, flip=True)
        if far:
            if not up:
                m.box((0, H * .17, .02 * L), (.42, .02, L * .48), W, '#8a7a5c')
                for z in (-.16 * L, .06 * L, .29 * L): w = h.width(z, H * .50) * .90; m.box((0, H * .50, z), (2 * w, .03, .24), W, wood)
                w = h.width(L * .43, H * .47) * .88; m.box((0, H * .47, L * .42), (2 * w, .03, .36), W, wood)
            return shade_(m, up)
        for t in np.linspace(.13, .93, 11 if not up else 9):    # steamed ribs, keel to gunwale
            for _ in m.sides():
                G = []
                for u in (0, .2, .42, .62, .82, .98):
                    p = h.S(t, u, -.013); q_ = h.S(t, u, -.036); G.append([p - V(0, 0, .016), q_ - V(0, 0, .016), q_ + V(0, 0, .016), p + V(0, 0, .016)])
                m.grid(G, W if not up else A, wood if not up else inner, crease=30, flip=True, cast=False)
        ty = H * .50; seats = [(-.17 * L, .20), (.055 * L, .23), (.27 * L, .20)]
        m.tube([(0, h.keel(t) + .03, h.at(t, 0)[2]) for t in (.12, .22, .4, .6, .8, .95)], .035, 4, W, wood)                                         # the keelson
        for z, d in seats:    # thwarts on their risers, a knee at each end
            w = min(h.width(z - d / 2, ty), h.width(z + d / 2, ty)); m.box((0, ty, z), (2 * w, .032, d), W, wood, bevel=.006)
            for s in (-1, 1): m.prism([(0, 0), (.13, 0), (.03, .10), (0, H * .20)], -.014, .014, W, wood, at=(s * (w + .005), ty + .016, z), axis=Z if s < 0 else -Z)
        for _ in m.sides(): m.grid([[h.S(h.T(z), u, d_) for u, d_ in ((uu - .02, -.014), (uu - .02, -.045), (uu + .02, -.045), (uu + .02, -.014))] for z, uu in ((z, float(np.interp(ty - .035, [h.at(h.T(z), u)[1] for u in np.linspace(0, 1, 30)], np.linspace(0, 1, 30)))) for z in np.linspace(-.30 * L, .44 * L, 6))], W, wood, crease=30, flip=True, cast=False)
        if not up:
            # Stern sheets, bottom boards, breasthook, rowlocks, the painter, the oars.
            for i in range(3): z = L * (.392 + .036 * i); w = h.width(z, ty - .02) - .01; m.box((0, ty - .02, z), (2 * w, .024, L * .033), W, wood, bevel=.004)
            for i in range(-2, 3):    # each board stops where the planking closes in under it
                y = h.keel(.5) + .075 + .018 * abs(i) + .004 * (i % 2); l = L * (.56 - .05 * abs(i)) / 2; z0, z1 = .02 * L - l, .02 * L + l
                while h.width(z0, y - .012) < abs(i) * .125 + .06: z0 += .02
                while h.width(z1, y - .012) < abs(i) * .125 + .06: z1 -= .02
                m.box((i * .125, y, (z0 + z1) / 2), (.105, .018, z1 - z0), W, '#a99877' if i % 2 else '#9d8c6c')
            z = h.z0 + .30; y = h.sheer(h.T(z)); m.prism([(-h.width(z, y) + .02, z), (h.width(z, y) - .02, z), (.02, h.z0 + .05), (-.02, h.z0 + .05)], -.03, .0, W, wood, at=(0, y + .012, 0), axis=Y, up=Z)
            for _ in m.sides():
                z = -.06 * L; t = h.T(z); p = h.at(t, 1); m.box((p[0] - .004, p[1] + .022, z), (.055, .028, .20), W, wood, bevel=.006)
                q = V(p[0] - .004, p[1] + .036, z); m.tube([q, q + V(0, .035, 0)], .010, 6, W, IRON); m.tube([q + V(0, .11, -.045), q + V(0, .062, -.042), q + V(0, .036, 0), q + V(0, .062, .042), q + V(0, .11, .045)], .008, 5, W, IRON)
            if oars:
                for s, a in ((-1, .6), (1, -1.0)):
                    y = ty + .042; z0, z1 = -.25 * L, .38 * L; x = lambda z: s * .26 + math.tan(math.radians(a)) * z
                    m.tube([(x(z0), y, z0), (x(z0 + .16), y, z0 + .16), (x(z0 + .17), y, z0 + .17), (x(z1 - .55), y, z1 - .55)], [.016, .017, .024, .020], 7, W, '#c2a36e')
                    m.plate([[V(x(z) + w * k, y - .004 * abs(k), z) for k in (-1, 0, 1)] for z, w in ((z1 - .56, .020), (z1 - .42, .055), (z1 - .1, .072), (z1, .062))], .014, W, '#c2a36e')
            c = V(.09, h.keel(.2) + .115, -.285 * L)    # the coil lies clear of the planking
            while any(h.width(c[2] + .13 * math.sin(a), c[1] - .012) < c[0] + .13 * max(0, math.cos(a)) + .03 for a in np.linspace(-1.5, 1.5, 9)): c[1] += .01
            m.tube([c + V((.13 - .012 * k) * math.cos(a), .012 + .010 * k, (.13 - .012 * k) * math.sin(a)) for k, a in ((i / 9, 2 * math.pi * i / 9) for i in range(19))], .011, 4, W, '#b9a987')
            m.lathe([(-.05, .010), (.012, .010), (.014, .024), (.018, 0)], 6, W, IRON, at=(0, H * .68, h.z0 + .022), axis=-Z)
    return shade_(m, up)


def shade_(m, up): return dict(reach=.7, strength=.62, ground=0, dirt=(.0, .22, '#7d7463', .35, ('paint', 'timber')))


def over(m, **k):
    """Turned over, stem and transom's corners on the ground."""
    H = .79; h = Lines(4.2, 1.64, H); a, b = V(0, H - .005, h.z0), V(0, h.sheer(1) + .03, h.at(1, 1)[2]); g = math.degrees(math.atan2(a[1] - b[1], b[2] - a[2]))
    R = np.diag([-1., -1., 1.]); R = rot(X, -g) @ R; y = -(R @ a)[1]
    with m.at((0, y, 0), R): r = skiff(m, H=H, up=True, **k)
    return r


HEAD = 'A clinker {}: lapped strakes, ribs, thwarts and gunwales. Bow to the north (-z), its keel\'s foot at y 0.'
MODELS = {
    'rowing-boat': (BOATS, skiff, [HEAD.format('rowing boat')], {}),
    'dinghy': (BOATS, skiff, [HEAD.format('dinghy')], dict(L=4.6, B=1.80, H=.98, wood='#9a7a4e')),
    'beach-boat': (BOATS, skiff, [HEAD.format('boat drawn up on a beach')], dict(B=1.64, H=.95, wood='#8c7c66', inner='#cfcabd')),
    'rowing-boat-upturned': (BOATS, over, ["A clinker rowing boat turned over on the shore, its gunwales on the ground at y 0. Bow to the north (-z)."], dict(inner='#c9c5ba')),
}
