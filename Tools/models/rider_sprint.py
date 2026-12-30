"""Where each corner of the rider's body goes in a sprint: out of the saddle, the back low and flat, the elbows bent and the
hands round the drops. rider.py's `write` calls `stand`, which leaves the body as it's built (on the hoods) and writes the
sprint's place and way beside each corner, in three more sets of texture coordinates (`SETS`); the app blends one into the
other (RiderPose.swift). The same corners, triangles and paint, so it holds for whatever body and hands rider.py makes.

Worked out by the bones: the trunk about the hips and the waist, the neck, each arm's two bones, the wrist, and each digit's
three, closed round the bar's hook (`DROPS`: a grip in the same shape as HOODS). Everything's in the app's coordinates.
"""
import math

import numpy as np
from mathutils import Quaternion, Vector

import rider as R

SETS = ("st_to_a", "st_to_b", "st_to_c")            # (x, y), (z, the way's first number), (its second, which arm: -1 left … 1 right)

# How far the hips come up and forward (RiderPose.sprintHips), and how far the pelvis and the chest turn down (radians).
HIPS, PELVIS, CHEST = Vector((0, 0.030, -0.150)), math.radians(-5), math.radians(-17)
WAIST, NECK = 0.33, Vector((0, 1.41, -0.37))         # down the spine from the shoulders; where the head turns (RiderPose.neck)
CHIN = Vector((0, -0.018, 0.032))                      # the head drawn back in between the shoulders
FACE = math.radians(5)                               # how much further up than on the hoods they look
SHOULDERS = Vector((0.012, -0.004, -0.012))          # how far each shoulder comes round forward (x out)
ELBOWS = Vector((0.42, -0.25, 0.60))                 # the way the elbows point (x out)

# The bar round its hook, from where it turns forward (rider.py's `bike`), and where the hand holds it: how far along.
HOOK = [(0, 0, -0.030), (0, -0.010, -0.075), (0, -0.055, -0.097), (0, -0.105, -0.075), (0, -0.128, -0.020), (0, -0.132, 0.030)]
BAR = 0.0125
HOLDS = Vector((0, -0.090, -0.0855))
# The palm on the bar: turned in from straight ahead (radians), and where in the hand the bar lies: ahead of the wrist, out of the palm.
TURN, CROOK, DEEP, ROLL = math.radians(24), 0.074, 0.0235, math.radians(8)


def _step(a, b, x):
    t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)


def _turn(axis, angle):
    return Quaternion(axis, angle)


def _between(a0, b0, a1, b1):
    """The turn that takes the way `a0` to `a1` and, as near as may be, `b0` to `b1`."""
    def frame(a, b):
        a = a.normalized()
        b = (b - a * b.dot(a)).normalized()
        c = a.cross(b)
        return np.array([a, b, c]).T
    from mathutils import Matrix
    return Matrix((frame(a1, b1) @ frame(a0, b0).T).tolist()).to_quaternion()


class Joint:
    """A point two bones share, where it was and where it goes, and the turn of the bone past it."""
    def __init__(self, at, to, turn):
        self.at, self.to, self.turn = at, to, turn

    def place(self, p, before=None, k=1.0):
        """`p` turned about it, `k` of the way from the bone `before` it to its own."""
        q = self.turn if before is None or k >= 1 else before.turn.slerp(self.turn, k) if before.turn.dot(self.turn) >= 0 else before.turn.slerp(-self.turn, k)
        return self.to + q @ (p - self.at), q


def hook():
    """The bar's hook as the hand's hold: (from, to, half across and deep at each end), as HOLD."""
    path = R.curve([Vector(p) for p in HOOK], 4)
    return [(tuple(a), tuple(b), (BAR, BAR), (BAR, BAR)) for a, b in zip(path, path[1:])]


class Hand:
    """The right hand in metres from the bar's end (as rider.py's hands are): how it turns onto the drops, and its digits there."""

    def __init__(self, grip=None):
        _, self.fingers, self.thumb = grip or R.HOODS
        self.hold = hook()
        # (Whatever finger comes to the brake lever lies over it, ready to pull.)
        self.reach = self.hold + [(a[:3], b[:3], a[3:], b[3:]) for a, b in zip(R.LEVER, R.LEVER[1:])]
        path = [Vector(a) for a, _, _, _ in self.hold] + [Vector(self.hold[-1][1])]
        near = min(range(1, len(path) - 1), key=lambda i: (path[i] - HOLDS).length)
        bar = (path[near - 1] - path[near + 1]).normalized()        # up it, towards the lever
        wrist, knuckles = Vector(R.WRIST), [Vector(j[0]) for j, _ in self.fingers]
        ahead = (knuckles[1] - wrist).normalized()
        up = knuckles[0] - knuckles[3]
        up = (up - ahead * up.dot(ahead)).normalized()
        # Palm behind and outside the bar, the knuckles ahead of it and a little out, so the forearm runs straight on back.
        level = Vector((1, 0, 0))
        fore = bar.cross(level).normalized()
        fore = -fore if fore.z > 0 else fore
        to_ahead = fore * math.cos(TURN) + level * math.sin(TURN)
        to_up = _turn(to_ahead, ROLL) @ bar
        self.up0, self.up1 = up, (to_up - to_ahead * to_up.dot(to_ahead)).normalized()
        turn = _between(ahead, up, to_ahead, self.up1)
        under = up.cross(ahead)                                      # out of the palm
        crook = wrist + ahead * CROOK + under * DEEP + up * (0.5 * (knuckles[0] + knuckles[3]) - wrist).dot(up)
        self.wrist = Joint(wrist, HOLDS - turn @ (crook - wrist), turn)
        self.axis, self.centre = bar, HOLDS
        self.digits = [self._finger(j, r) for j, r in self.fingers] + [self._thumb(*self.thumb)]
        self.DROPS = (self.hold, [([tuple(d.to) for d in ds] + [tuple(end)], r) for (ds, end), (_, r) in zip(self.digits, self.fingers)],
                      ([tuple(d.to) for d in self.digits[4][0]] + [tuple(self.digits[4][1])], self.thumb[1]))

    def _off(self, p, hold=None):
        """How far `p` is outside the bar (or the bar and the lever, `reach`)."""
        return float(R.held(np.array([tuple(p)]), (hold or self.hold,))[0])

    def _finger(self, joints, thick):
        """A finger closed round the bar from its knuckle: each bone turned in about the bar's own line until it lies on it."""
        joints = [Vector(j) for j in joints]
        at, hinge = self.wrist.place(joints[0])[0], self.up1
        # (Straight out of the hand first, then in.)
        way = (self.wrist.turn @ (Vector(joints[0]) - self.wrist.at)).normalized()
        way = (way - hinge * way.dot(hinge)).normalized()
        out = []
        for a, b, ra, rb, most in zip(joints, joints[1:], thick, thick[1:], (95, 112, 78)):
            long = (b - a).length
            best = 0
            for k in range(0, most):
                d = _turn(hinge, math.radians(k)) @ way
                if min(self._off(at + d * long * t, self.reach) - (ra + (rb - ra) * t) + 0.0012 for t in (0.35, 0.5, 0.65, 0.8, 1)) < 0:
                    break
                best = k
            d = _turn(hinge, math.radians(best)) @ way
            out.append(Joint(a, at, _between((b - a), self.up0, d, self.up1)))
            at, way = at + d * long, d
        return out, at

    def _thumb(self, joints, thick):
        """The thumb round the other side of the bar, its root in the palm and its tip over the first finger."""
        joints = [Vector(j) for j in joints]
        out, at = [], self.wrist.place(joints[0])[0]
        rise = [0.030, 0.034, 0.026]
        round_ = [math.radians(d) for d in (62, 118, 168)]
        ahead = (self.wrist.turn @ (Vector(self.fingers[1][0][0]) - self.wrist.at)).normalized()
        back = -(ahead - self.axis * ahead.dot(self.axis)).normalized()
        side = self.wrist.turn @ Vector(self.up0).cross((Vector(self.fingers[1][0][0]) - self.wrist.at).normalized())
        side = (side - self.axis * side.dot(self.axis)).normalized()
        for a, b, rb, up, turn in zip(joints, joints[1:], thick[1:], rise, round_):
            long = (b - a).length
            want = self.centre + self.axis * up + (back * math.cos(turn) + side * math.sin(turn)) * (BAR + rb - 0.001)
            d = (want - at).normalized()
            for _ in range(40):                                     # out of the bar, at its own length
                q = at + d * long
                deep = self._off(q) - rb + 0.001
                if deep >= 0:
                    break
                away = q - self.centre
                away = (away - self.axis * away.dot(self.axis)).normalized()
                d = (q + away * (-deep + 0.0005) - at).normalized()
            out.append(Joint(a, at, _between((b - a), self.up0, d, self.up1)))
            at = at + d * long
        return out, at

    def place(self, p):
        """Where a point of the hand goes, and its turn there."""
        own, q = self.wrist.place(p)
        parts = []
        for (joints, r), (bones, _) in zip(list(self.fingers) + [self.thumb], self.digits):
            joints = [Vector(j) for j in joints]
            best = None
            for k in range(3):
                a, b = joints[k], joints[k + 1]
                t = (p - a).dot(b - a) / (b - a).length_squared
                c = min(max(t, 0), 1)
                off = (p - a.lerp(b, c)).length - (r[k] + (r[k + 1] - r[k]) * c)
                if best is None or off < best[0]:
                    best = (off, k, t, (b - a).length)
            off, k, t, long = best
            # Blended with the bone before (the palm, before the first) round the joint, and with the one after at its far end.
            before = bones[k - 1] if k else self.wrist
            soft = 0.010 if k == 0 else 0.007
            s = t * long
            if s < soft or k == 0:
                place, turn = bones[k].place(p, before, _step(-soft, soft, s))
            else:
                place, turn = bones[k].place(p)
            if k < 2 and (1 - t) * long < 0.007:
                place, turn = bones[k + 1].place(p, bones[k], _step(-0.007, 0.007, -(1 - t) * long))
            parts.append((off, place, turn))
        # The palm's own flesh stays the palm's; between two fingers, some of each.
        least = min(o for o, _, _ in parts)
        if least > 0.012:
            return own, q
        weights = [math.exp(-max(o - least, 0) / 0.0018) for o, _, _ in parts]
        total = sum(weights)
        out = sum((place * (w / total) for (_, place, _), w in zip(parts, weights)), Vector())
        k = _step(0.012, 0.005, least) if least > 0.005 else 1.0
        return own.lerp(out, k), min(parts, key=lambda x: x[0])[2]

    def pressed(self, p, give):
        """`p` moved out of the bar to where the flesh gives to."""
        return R.pressed([p], (self.hold, None, None))[0] if self._off(p) < give else p


def slerp(a, b, k):
    return a.slerp(b if a.dot(b) >= 0 else -b, k)


class Body:
    """The rider's bones on the hoods and in a sprint."""

    def __init__(self):
        self.hand = Hand()
        X = Vector((1, 0, 0))
        hip = Vector((0, R.HIP.y, R.HIP.z))
        # (A turn down over the bars, the shoulders forward and down, is negative about x.)
        self.pelvis = Joint(hip, hip + HIPS, _turn(X, PELVIS))
        waist = R.SHOULDER + R.SPINE * WAIST
        self.chest = Joint(waist, self.pelvis.place(waist)[0], _turn(X, CHEST))
        self.neck = Joint(NECK, self.chest.place(NECK)[0] + CHIN, _turn(X, FACE))
        self.arms = {}
        for side in (-1, 1):
            shoulder, elbow, wrist, hinge, _, _ = R.arm_joints(side, R.SHOULDER, R.STEM_END)
            top = self.chest.place(shoulder)[0] + Vector((SHOULDERS.x * side, SHOULDERS.y, SHOULDERS.z))
            to = self.bar(self.hand.wrist.to, side)
            pole = Vector((ELBOWS.x * side, ELBOWS.y, ELBOWS.z))
            elbow1, wrist1, hinge1 = R.two_bone(top, to, R.UPPER_ARM, R.FOREARM, lambda d: pole)
            assert (wrist1 - to).length < 0.001, "the drops are out of reach"
            upper = _between(elbow - shoulder, hinge, elbow1 - top, hinge1)
            fore = _between(wrist - elbow, hinge, wrist1 - elbow1, hinge1)
            t = self.hand.wrist.turn
            hand = t if side > 0 else Quaternion((t.w, t.x, -t.y, -t.z))
            # The forearm rolls with the hand: how far, about its own length.
            rest = fore.inverted() @ hand
            axis = (wrist - elbow).normalized()
            roll = 2 * math.atan2(Vector((rest.x, rest.y, rest.z)).dot(axis), rest.w)
            roll = (roll + math.pi) % (2 * math.pi) - math.pi
            self.arms[side] = (Joint(shoulder, top, upper), Joint(elbow, elbow1, fore), Joint(wrist, wrist1, hand), axis, roll)

    @staticmethod
    def bar(p, side):
        """A point of the right hand's (metres from the bar's end) on the rider, on either side."""
        return R.STEM_END + Vector(((R.BAR_X + p.x) * side, p.y, p.z))

    @staticmethod
    def own(p, side):
        q = p - R.STEM_END
        return Vector((q.x * side - R.BAR_X, q.y, q.z))

    def trunk(self, p):
        t = (p - R.SHOULDER).dot(R.SPINE)
        k = _step(WAIST + 0.17, WAIST - 0.17, t)
        return self.chest.place(p, self.pelvis, k)

    def head(self, p):
        """As the shader has the head (RiderPose.collar and .above)."""
        k = _step(-0.01, 0.075, (p.y - 1.37) * 0.67 + (p.z + 0.32) * -0.742)
        return self.neck.place(p, self.chest, k)

    def arm(self, p, side):
        """On an arm: its place and turn, and how far down it (0 at the shoulder … 1)."""
        shoulder, elbow, wrist, axis, roll = self.arms[side]
        upper, fore = (elbow.at - shoulder.at).normalized(), axis
        s, f = (p - shoulder.at).dot(upper), (p - elbow.at).dot(fore)
        past = (p - wrist.at).dot(fore)
        if past > -0.030:
            q = self.own(p, side)
            place, turn = self.hand.place(q)
            place, turn = self.bar(self.hand.pressed(place, -R.SINK), side), turn if side > 0 else Quaternion((turn.w, turn.x, -turn.y, -turn.z))
            if past > 0.012:
                return place, turn, 1.0
            k = _step(-0.030, 0.012, past)
            along = fore_turn(elbow.turn, axis, roll, 1.0)
            at = elbow.to + along @ (p - elbow.at)
            return (wrist.to + slerp(along, wrist.turn, k) @ (p - wrist.at)).lerp(place, k * k) if k > 0 else at, slerp(along, turn, k), 1.0
        # Round the elbow, by the plane halfway between the two bones.
        bend = (p - elbow.at).dot((upper + fore).normalized())
        lower = fore_turn(elbow.turn, axis, roll, _step(0.02, R.FOREARM - 0.03, f))
        if bend > -0.05:
            k = _step(-0.05, 0.05, bend)
            q = slerp(shoulder.turn, lower, k)
            return elbow.to + q @ (p - elbow.at), q, 1.0
        k = _step(-0.03, 0.11, s)
        q = slerp(self.chest.turn, shoulder.turn, k)
        # (The shoulder comes forward on its own, over the top of the arm.)
        rest = self.chest.place(shoulder.at)[0]
        return rest.lerp(shoulder.to, _step(-0.07, 0.05, s)) + q @ (p - shoulder.at), q, _step(0.0, 0.24, s)

    def corner(self, p, sleeve):
        """A corner of the body in a sprint: place, turn, and which arm it's on (-1 the left … 1 the right). `sleeve`: whether
        it's on an arm's own skin, or the trunk's, which goes with the arm only where the two run together."""
        side = 1 if p.x > 0 else -1
        if sleeve:
            place, turn, down = self.arm(p, side)
            return place, turn, down * side
        head = (p.y - 1.37) * 0.67 + (p.z + 0.32) * -0.742
        if head > -0.01:
            place, turn = self.head(p)
        else:
            place, turn = self.trunk(p)
        shoulder, elbow = self.arms[side][:2]
        ab = elbow.at - shoulder.at
        t = min(max((p - shoulder.at).dot(ab) / ab.length_squared, 0), 0.6)
        near = (p - shoulder.at - ab * t).length
        k = _step(0.115, 0.062, near) * _step(0.03, -0.02, head)
        if k > 0:
            place1, turn1, down = self.arm(p, side)
            return place.lerp(place1, k), slerp(turn, turn1, k), down * side * k
        return place, turn, 0.0


def fore_turn(turn, axis, roll, k):
    return turn @ Quaternion(axis, roll * k)


def octahedron(n):
    """A way as two numbers, -1 to 1."""
    s = abs(n.x) + abs(n.y) + abs(n.z)
    x, y = n.x / s, n.y / s
    if n.z < 0:
        x, y = (1 - abs(y)) * (1 if x >= 0 else -1), (1 - abs(x)) * (1 if y >= 0 else -1)
    return x, y


def islands(mesh):
    """Each corner's own skin: a number for each lot of corners joined by edges."""
    root = list(range(len(mesh.vertices)))

    def find(i):
        while root[i] != i:
            root[i] = root[root[i]]
            i = root[i]
        return i
    for e in mesh.edges:
        a, b = (find(i) for i in e.vertices)
        if a != b:
            root[a] = b
    return [find(i) for i in range(len(root))]


def places(m):
    """By part (the body, and each helmet): every corner's place in a sprint, its turn, and which arm it's on."""
    body, out = Body(), {}
    for name, obj in m.parts.items():
        if name != "body" and not name.startswith("helmet_"):
            continue
        mesh = obj.data
        own = [R.TO_APP @ v.co for v in mesh.vertices]
        if name != "body":
            out[name] = [(*body.neck.place(p), 0.0) for p in own]
            continue
        skins, arms = islands(mesh), {}
        for i, p in zip(skins, own):                                # an arm's: all of it well out from the middle, some of it low
            least, low, high = arms.get(i, (9, 9, -9))
            arms[i] = min(least, abs(p.x)), min(low, p.y), max(high, p.y)
        sleeves = {i for i, (least, low, high) in arms.items() if least > 0.07 and low < 1.12 and high < 1.45}
        out[name] = [body.corner(p, i in sleeves) for i, p in zip(skins, own)]
    return out


def stand(m):
    """Writes the sprint beside each corner of the body and the helmets (`SETS`)."""
    for name, corners in places(m).items():
        mesh = m.parts[name].data
        maps = [mesh.uv_layers.new(name=s) for s in SETS]
        turned = R.TO_APP.to_3x3()
        for loop in mesh.loops:
            place, turn, arm = corners[loop.vertex_index]
            x, y = octahedron((turn @ (turned @ mesh.corner_normals[loop.index].vector)).normalized())
            for layer, uv in zip(maps, ((place.x, place.y), (place.z, x), (y, arm))):
                layer.data[loop.index].uv = uv
        mesh.uv_layers.active = mesh.uv_layers["st"]


def swift():
    """The bones as the app has them (RiderBones.swift), for what follows them there: the armour, the lean and big riders' builds."""
    b = Body()
    shoulder, elbow, wrist, axis, roll = b.arms[1]
    rolled = Joint(elbow.at, elbow.to, fore_turn(elbow.turn, axis, roll, 1.0))
    for name, j in (("pelvis", b.pelvis), ("chest", b.chest), ("neck", b.neck), ("upperArm", shoulder), ("forearm", elbow), ("cuff", rolled), ("hand", wrist)):
        at, to = (", ".join(f"{c:.4f}" for c in p) for p in (j.at, j.to))
        q = ", ".join(f"{c:.4f}" for c in (j.turn.x, j.turn.y, j.turn.z, j.turn.w))
        print(f"    static let {name} = RiderBones(at: SIMD3({at}), to: SIMD3({to}), turn: simd_quatf(vector: SIMD4({q})))")


if __name__ == "__main__":
    swift()
