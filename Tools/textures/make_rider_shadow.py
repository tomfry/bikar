#!/usr/bin/env python3
"""The shadow a rider throws where the sun's own shadows aren't drawn: `rider-shadow.png`, Bikar's own rider and bike
(Content/Base/models/riders/rider.obj) seen from the side, black on clear, softer the higher it is and darkest where the
tyres stand (`rider-shadow-low.png`, for a low sun's long one, has the bike filled in). And `tyre-contact.png`, the dark right under the bike seen from above (0.8 m by 1.6, its front at the top),
which stays under it where the sun's shadows are drawn. The ride lays it on the road leaned over the way the sun throws it (RiderNode.castShadow).

The picture is 2.4 m of the bike's length across (its front at the left) by 2.0 m up, the road 0.2 m from its foot.
Needs numpy and Pillow:  python3 Tools/textures/make_rider_shadow.py Content/Base"""
import math, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIZE, OVER = 256, 6
WIDE, TALL, FOOT = 2.4, 2.0, 0.2
INK, UNDER = (12, 12, 26), (20, 13, 38)
# As RiderNode has them.
WHEEL, FRONT, REAR = 0.34, -0.52, 0.5
CRANK_AT, CRANK = np.array([0, 0.29, 0.06]), 0.17
HIP, THIGH, SHIN = np.array([0.088, 1.10, 0.245]), 0.45, 0.44
ANKLE_UP, ANKLE_BACK, TOES = 0.10, 0.135, math.radians(12)


def parts(path):
    v, out, name = [], {}, None
    for line in open(path):
        w = line.split()
        if not w: continue
        if w[0] == 'v': v.append([float(x) for x in w[1:4]])
        elif w[0] == 'o': name = w[1]; out[name] = []
        elif w[0] == 'f': out[name].append([int(c.split('/')[0]) - 1 for c in w[1:]])
    return np.array(v), out


def bone(a, b, hinge):
    y = (b - a) / np.linalg.norm(b - a)
    z = np.cross(y, hinge); z /= np.linalg.norm(z)
    return np.column_stack([np.cross(y, z), y, z]), a


def poses():
    """Where each part goes: one pedal forward, one back, so both legs show."""
    out = {'body': [(np.eye(3), np.zeros(3))], 'helmet-road': [(np.eye(3), np.zeros(3))], 'bike': [(np.eye(3), np.zeros(3))], 'frame-aero': [(np.eye(3), np.zeros(3))],
           'wheel': [(np.eye(3), np.array([0, WHEEL, z])) for z in (FRONT, REAR)]}
    crank = math.radians(-60)
    c, s = math.cos(crank), math.sin(crank)
    out['crank'] = [(np.array([[1, 0, 0], [0, c, -s], [0, s, c]]), CRANK_AT)]
    for side, name in ((-1, 'left'), (1, 'right')):
        a = crank + (0 if side > 0 else math.pi)
        hip = HIP * [side, 1, 1]
        pedal = CRANK_AT + [0.12 * side, CRANK * math.cos(a), CRANK * math.sin(a)]
        up, back = np.array([0, math.cos(TOES), -math.sin(TOES)]), np.array([0, math.sin(TOES), math.cos(TOES)])
        out['shoe-' + name] = [(np.column_stack([[1, 0, 0], up, back]), pedal)]
        ankle = pedal + up * ANKLE_UP + back * ANKLE_BACK
        way = ankle - hip; reach = np.linalg.norm(way); way = way / reach
        reach = min(max(reach, 0.02), THIGH + SHIN - 0.002)
        along = (THIGH ** 2 - SHIN ** 2 + reach ** 2) / (2 * reach)
        bend = np.array([0, -way[2], way[1]]); bend /= np.linalg.norm(bend)
        knee = hip + way * along + bend * math.sqrt(max(THIGH ** 2 - along ** 2, 0))
        hinge = np.cross(way, bend)
        out['thigh-' + name] = [bone(hip, knee, hinge)]
        out['shin-' + name] = [bone(knee, hip + way * reach, hinge)]
    return out


def main(base, picture, filled=False):
    v, faces = parts(base + '/models/riders/rider.obj')
    n = SIZE * OVER
    im = Image.new('L', (n, n), 0)
    d = ImageDraw.Draw(im)
    for name, places in poses().items():
        for turn, at in places:
            p = v @ turn.T + at
            x, y = (p[:, 2] / WIDE + 0.5) * n, (1 - (p[:, 1] + FOOT) / TALL) * n
            for f in faces[name]: d.polygon([(x[i], y[i]) for i in f], fill=255)
    if filled:   # (the wheels and what's between them one shape, a little lighter than the rider)
        X, Y = (lambda z: (z / WIDE + 0.5) * n), (lambda h: (1 - (h + FOOT) / TALL) * n)
        for c in (FRONT, REAR): d.ellipse([X(c - WHEEL), Y(2 * WHEEL), X(c + WHEEL), Y(0)], fill=200)
        d.polygon([(X(z), Y(h)) for z, h in ((FRONT, WHEEL), (-0.36, 0.95), (0.2, 1.0), (REAR, WHEEL), (0.06, 0.29))], fill=215)
        # (And closed under the frame: drawn out along the road, two wheels would be two bars with nothing over them.)
        d.polygon([(X(z), Y(h)) for z, h in ((FRONT, WHEEL), (REAR, WHEEL), (REAR, 0.0), (FRONT, 0.0))], fill=200)
        for part, places in poses().items():
            if part.split('-')[0] not in ('body', 'helmet', 'thigh', 'shin', 'shoe'): continue
            for turn, at in places:
                p = v @ turn.T + at
                for f in faces[part]: d.polygon([(X(p[i, 2]), Y(p[i, 1])) for i in f], fill=255)
    # Softer with height, as the sun's edge is: a centimetre and a half at the road, six at the head.
    m = n / TALL
    soft = [np.asarray(im.filter(ImageFilter.GaussianBlur(r * m)), float) / 255 for r in ((0.015, 0.04, 0.07, 0.1) if filled else (0.015, 0.03, 0.045, 0.06))]
    high = np.clip((1 - (np.arange(n) + 0.5) / n) * TALL - FOOT, 0, 1.5) / 1.5 * 3
    k = np.minimum(high.astype(int), 2); t = (high - k)[:, None]
    stack = np.stack(soft)
    a = stack[k, np.arange(n)] * (1 - t) + stack[k + 1, np.arange(n)] * t
    a = a * 0.78
    # A low sun's long one pales as it goes, so it's seen to start at the rider: as dark from end to end, it would be a
    # bar over the road.
    if filled: a = a * (1 - 0.72 * np.clip((1 - (np.arange(n)[:, None] + 0.5) / n) * TALL - FOOT, 0, 1.6) / 1.6)
    # Under each tyre, and faintly all along between them.
    yy, xx = np.mgrid[0:n, 0:n]
    z, h = ((xx + 0.5) / n - 0.5) * WIDE, (1 - (yy + 0.5) / n) * TALL - FOOT
    for c in (FRONT, REAR): a = np.maximum(a, 0.92 * np.exp(-((z - c) / 0.13) ** 2 - (h / 0.045) ** 2))
    a = np.maximum(a, 0.42 * np.exp(-(z / 0.62) ** 4 - (h / 0.08) ** 2))
    # Nothing at the picture's edge.
    edge = np.minimum.reduce([xx, yy, n - 1 - xx, n - 1 - yy]) / n
    a = a * np.clip(edge / 0.02, 0, 1)
    alpha = Image.fromarray((np.clip(a, 0, 1) * 255).astype('uint8')).resize((SIZE, SIZE), Image.BOX)
    out = Image.new('RGBA', (SIZE, SIZE), INK + (0,)); out.putalpha(alpha)
    out.save(base + '/textures/' + picture, optimize=True)


def contact(base):
    w, h = 96, 192
    yy, xx = np.mgrid[0:h, 0:w]
    x, z = ((xx + 0.5) / w - 0.5) * 0.8, ((yy + 0.5) / h - 0.5) * 1.6
    a = 0.62 * np.exp(-(x / 0.19) ** 2 - (z / 0.62) ** 4)
    for c in (FRONT, REAR): a = np.maximum(a, 0.95 * np.exp(-(x / 0.045) ** 2 - ((z - c) / 0.11) ** 2))
    edge = np.minimum((0.4 - abs(x)) / 0.1, (0.8 - abs(z)) / 0.1)
    out = Image.new('RGBA', (w, h), UNDER + (0,)); out.putalpha(Image.fromarray((a * np.clip(edge, 0, 1) * 255).astype('uint8')))
    out.save(base + '/textures/tyre-contact.png', optimize=True)


contact(sys.argv[1])
main(sys.argv[1], 'rider-shadow.png')
main(sys.argv[1], 'rider-shadow-low.png', filled=True)
