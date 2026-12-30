#!/usr/bin/env python3
"""Draws the sky's cumulus, Content/Base/textures/sky-cumulus.png: a band of fair-weather clouds half way round the
horizon (the other half is it mirrored, so nothing crosses its ends) and from the horizon to 45 degrees up. Bikar's own, made here from numbers alone.

Each cloud is a volume: heaps of round lobes on a flat base, cut into billows by cell noise, with the light followed down
through it, its base thinning into vapour. Far ones are small and low, near ones tall. The picture holds numbers, not colours, for the sky's shader
(WorldShaders.sky), which gives them the time of day's:
  red    how much of a high sun's light reaches what's seen: bright heads, shaded undersides
  green  how much of a light from the right: a low sun's, on clouds to its left (and what's left of 1, from the left)
  blue   how much of the sky the cloud covers

  python3 Tools/textures/make_clouds.py [out.png] [width]      (needs numpy and Pillow; about five minutes)
"""
import sys, os
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, '../../Content/Base/textures/sky-cumulus.png')
W = int(sys.argv[2]) if len(sys.argv) > 2 else 3072
H = W // 4
PX = W / 180                      # pixels a degree
F = np.float32


def cells(n, k, seed):
    """Cell noise on an n cube that repeats: 1 at the middle of each of k^3 cells' points, falling to 0 between them."""
    r = np.random.default_rng(seed)
    p = r.random((k, k, k, 3)).astype(F)
    g = (np.arange(n, dtype=F) + .5) / n * k
    i = np.floor(g).astype(int)
    f = g - i
    best = np.full((n, n, n), 9, F)
    for a in (-1, 0, 1):
        for b in (-1, 0, 1):
            for c in (-1, 0, 1):
                q = p[np.ix_((i + a) % k, (i + b) % k, (i + c) % k)]
                d = (q[..., 0] + a - f[:, None, None]) ** 2 + (q[..., 1] + b - f[None, :, None]) ** 2 + (q[..., 2] + c - f[None, None, :]) ** 2
                np.minimum(best, d, out=best)
    return np.clip(1 - np.sqrt(best), 0, 1)


N = 128
BILLOW = [cells(N, k, 40 + k) for k in (4, 8, 16, 32)]


def noise(t, x, y, z):
    """The tile `t` at points given along each axis (in tiles), smoothly between its samples."""
    def ax(v):
        v = (v % 1) * N
        i = np.floor(v).astype(int)
        return i % N, (i + 1) % N, (v - i).astype(F)
    (x0, x1, fx), (y0, y1, fy), (z0, z1, fz) = ax(x), ax(y), ax(z)
    fx, fy, fz = fx[:, None, None], fy[None, :, None], fz[None, None, :]
    c = lambda i, j, k: t[np.ix_(i, j, k)]
    def plane(i):
        a = c(i, y0, z0) * (1 - fz) + c(i, y0, z1) * fz
        b = c(i, y1, z0) * (1 - fz) + c(i, y1, z1) * fz
        return a * (1 - fy) + b * fy
    return plane(x0) * (1 - fx) + plane(x1) * fx


def cloud(wide, tall, seed, up=0):
    """A cloud `wide` by `tall` pixels, seen from `up` degrees under it, so its belly shows below its front edge: its
    (light from above, light from the right, cover), rows of wide."""
    r = np.random.default_rng(seed)
    nx, ny, nz = int(wide), int(tall), int(max(tall * 1.35, wide * .45))
    s = F(tall)                    # everything else is in cloud heights
    x = (np.arange(nx, dtype=F) - nx / 2) / s
    y = (np.arange(ny, dtype=F) + .5) / s
    z = (np.arange(nz, dtype=F) - nz / 2) / s
    X, Y, Z = x[:, None, None], y[None, :, None], z[None, None, :]
    half = nx / 2 / s
    # Heaps: a few towers, tallest near the middle, on a run of low ones.
    shape = np.full((nx, ny, nz), -9, F)
    n = int(5 + half * 7)
    lean = r.uniform(-.35, .35)
    for k in range(n):
        u = (k + r.random()) / n * 2 - 1
        peak = (1 - abs(u - lean) ** 1.5 * .75) * r.uniform(.45, 1)
        rad = np.clip(peak * r.uniform(.30, .44), .10, .42)
        cx, cz = u * (half - rad * 1.15 - .34), r.uniform(-.22, .22) * (1 - abs(u))
        # A tower is a stack of lobes, narrower as it goes up.
        top = max(peak * .86 - rad, .04)
        for j in range(4):
            h = top * j / 3
            q = rad * (1.12 - .13 * j) * r.uniform(.85, 1.1)
            ox, oz = r.uniform(-.09, .09, 2) * j
            d = 1 - np.sqrt((X - cx - ox) ** 2 + ((Y - h) * 1.05) ** 2 + (Z - cz - oz) ** 2) / q
            np.maximum(shape, d * q, out=shape)
    o = r.random(3) * 7
    f = F(.52)
    b = [noise(t, x * f + o[0], y * f + o[1], z * f + o[2]) for t in BILLOW]
    fine = noise(BILLOW[2], x * f * 2.7 + o[1], y * f * 2.7 + o[2], z * f * 2.7 + o[0]) if tall > 90 else 0
    bumps = (b[0] - .45) * .34 + (b[1] - .45) * .26 + (b[2] - .45) * .13 + (b[3] - .45) * .06 + (fine * .03 if tall > 90 else 0)
    del b
    body = shape + bumps
    # A flat base, hanging in soft swells. (Cell noise's cones, cut across, look like a row of blue mountains.)
    swell = np.sin(X * 5.1 + o[0]) * np.sin(Z * 6.3 + o[1]) * .5 + np.sin(X * 11.7 + Z * 4.1 + o[2]) * .3 + np.sin(Z * 13.9 - X * 5.7 + o[1]) * .2
    body = np.minimum(body, (Y - .06 - swell * .022) * 1.1 + bumps * .10)
    # Rounded off well inside the volume, so nothing is cut square at its sides or its top.
    body = np.minimum(body, np.minimum(np.minimum((half - np.abs(X)) - .06, (nz / 2 / s - np.abs(Z)) - .06), (1 - Y) - .03) * .8 + bumps * .8)
    edge = F(.030)
    rho = np.clip(body / edge, 0, 1)
    del body, shape, bumps
    step = 1 / s
    def through(a, axis, back):
        """How much cloud the light has come through to each point, going along `axis` (from its far end, if `back`)."""
        if back: return np.flip(np.cumsum(np.flip(a, axis), axis, dtype=F), axis) - a * .5
        return np.cumsum(a, axis, dtype=F) - a * .5
    def light(tau):
        # Light scatters many times in a cloud: far less is lost than along one straight ray.
        return .62 * np.exp(-tau * 9) + .38 * np.exp(-tau * 1.6)
    # From above and a little to the front: each row down is moved on a little before it's summed.
    slant = np.empty_like(rho)
    acc = np.zeros((nx, nz), F)
    for j in range(ny - 1, -1, -1):
        moved = np.roll(acc, 1, 1); moved[:, 0] = 0
        acc = (acc + moved) / 2       # half a step each row (a whole one every other row ruled it in lines)
        slant[:, j] = acc + rho[:, j] * .5
        acc = acc + rho[:, j]
    high = light(slant * step)
    # What comes back off the ground and round the sides keeps a base from going black.
    high = high * (.80 + .20 * np.clip(Y * 1.6, 0, 1)) + .10 * np.exp(-np.minimum(Y, .5) * 4)
    # From the right, and a little from the front.
    acc = np.zeros((ny, nz), F)
    for i in range(nx - 1, -1, -1):
        moved = np.roll(acc, 1, 1); moved[:, 0] = 0
        acc = (acc + moved) / 2
        slant[i] = acc + rho[i] * .5
        acc = acc + rho[i]
    side = light(slant * step)
    del slant
    # Seen from under it, what's further off is seen lower down.
    drop = np.tan(np.radians(up)) * np.arange(nz)
    more = int(drop[-1]) + 1
    if up:
        def tilt(v):
            out = np.zeros((nx, ny + more, nz), F)
            for k in range(nz):
                i, f_ = int(drop[k]), F(drop[k] % 1)
                out[:, more - i:more - i + ny, k] += v[:, :, k] * (1 - f_)
                out[:, more - i - 1:more - i - 1 + ny, k] += v[:, :, k] * f_
            return out
        high, side = tilt(high * rho), tilt(side * rho)
        rho = tilt(rho); ny += more
        high, side = high / np.maximum(rho, 1e-4), side / np.maximum(rho, 1e-4)
    # What's seen from the front (the smallest z), gathered through it.
    a = 1 - np.exp(-rho * step * 42)
    clear = np.cumprod(1 - a, 2, dtype=F)
    w = a * np.concatenate([np.ones((nx, ny, 1), F), clear[:, :, :-1]], 2)
    cover = 1 - clear[:, :, -1]
    safe = np.maximum(w.sum(2), 1e-4)
    return np.stack([(high * w).sum(2) / safe, (side * w).sum(2) / safe, cover], -1).transpose(1, 0, 2)[::-1]


def body(solid):
    """The cloud itself and the bigger heaps by it, without the crumbs: small loose pieces read as litter in the sky."""
    h, w = solid.shape
    part, sizes = np.zeros((h, w), int), [0]
    for y, x in zip(*np.nonzero(solid)):
        if part[y, x]: continue
        n, todo, size = len(sizes), [(y, x)], 0
        part[y, x] = n
        while todo:
            v, u = todo.pop()
            size += 1
            for q, p in ((v - 1, u), (v + 1, u), (v, u - 1), (v, u + 1)):
                if 0 <= q < h and 0 <= p < w and solid[q, p] and not part[q, p]:
                    part[q, p] = n
                    todo.append((q, p))
        sizes.append(size)
    return np.isin(part, [i for i, n in enumerate(sizes) if i and n > CRUMB * max(sizes)])


def soften(a, r):
    """`a` averaged over about `r` pixels, down and across."""
    for ax, k in enumerate(r):
        if k < 1: continue
        g = np.exp(-.5 * (np.arange(-3 * k, 3 * k + 1) / k) ** 2)
        pad = [(0, 0)] * a.ndim; pad[ax] = (3 * k, 3 * k)
        a = np.apply_along_axis(lambda v: np.convolve(v, g / g.sum(), 'valid'), ax, np.pad(a, pad, mode='edge'))
    return a


CRUMB = .07                       # pieces under this share of their cloud are left out
VAPOUR = .12                      # how far up a cloud its base is still thin, in its heights


def finish(c, tall, seed):
    """A cloud without its crumbs, its base thinning into vapour: cut off sharp, it reads as hills upside down."""
    r = np.random.default_rng(seed + 7000)
    cover = c[..., 2]
    h, w = cover.shape
    own = body(cover > .3)
    keep = own
    for _ in range(3):            # (and the soft edge round what's kept)
        keep = keep | np.roll(keep, 1, 0) | np.roll(keep, -1, 0) | np.roll(keep, 1, 1) | np.roll(keep, -1, 1)
    cover = cover * keep
    # The lowest of it in each column, evened out along it.
    low = np.where(own.any(0), h - 1 - np.argmax(own[::-1], 0), -1).astype(float)
    at = np.nonzero(low >= 0)[0]
    low = soften(np.interp(np.arange(w), at, low[at])[None], (0, max(int(tall * .02), 1)))[0]
    # Drawn out sideways in wisps, thicker here and thinner there.
    wisps = soften(r.normal(size=(h, w)), (max(int(tall * .018), 1), max(int(tall * .11), 1)))
    broad = soften(r.normal(size=(1, w)), (0, max(int(tall * .16), 1)))
    wisps, broad = wisps / wisps.std(), broad / broad.std()
    deep = tall * VAPOUR * np.clip(1 + broad * .35, .5, 1.8)
    up = np.clip((low - np.arange(h)[:, None]) / deep + wisps * .13, 0, 1)
    seen = up * up * (3 - 2 * up)
    # The sky's shader draws nothing under .22 and all of it over .78 (`WorldShaders.sky`): what it should show, before that.
    q = .5 - np.sin(np.arcsin(1 - 2 * np.clip(seen, 0, 1)) / 3)
    c = c.copy()
    c[..., 2] = np.where(seen < .999, np.minimum(cover, (.22 + .56 * q) * (seen > 0)), cover)
    return c


def lay(sky, c, at, base):
    """Puts a cloud on the band: its middle `at` degrees along, its base `base` degrees up; round the end if need be."""
    c = np.concatenate([c, np.zeros((int(2 * PX), c.shape[1], 3), c.dtype)])
    h, w, _ = c.shape
    y1 = H - int((base - 2) * PX)
    x0 = int(at * PX - w / 2)
    xs = np.arange(x0, x0 + w) % W
    # A flat base seen from under it falls away to either side.
    sag = np.radians(base) * (1 - np.cos((np.arange(w) - w / 2) / PX * np.pi / 180 * 1.6)) * 180 / np.pi * PX
    # (By parts of a pixel, or its soft base shows a comb of steps.)
    c = np.concatenate([c[..., :2] * c[..., 2:], c[..., 2:]], 2)
    for i in range(w):
        k = int(sag[i])
        down = np.concatenate([np.zeros((k + 1, 3), c.dtype), c[:h - k, i]])
        c[:, i] = down[1:] * (1 - (sag[i] - k)) + down[:-1] * (sag[i] - k)
    c = np.concatenate([c[..., :2] / np.maximum(c[..., 2:], 1e-4), c[..., 2:]], 2)
    rows = slice(max(y1 - h, 0), y1)
    c = c[max(h - y1, 0):]
    if y1 > H: c, rows = c[:H - y1], slice(max(y1 - h, 0), H)
    a = c[..., 2:]
    under = sky[rows][:, xs]
    out = under.copy()
    both = a + under[..., 2:] * (1 - a)
    out[..., :2] = (c[..., :2] * a + under[..., :2] * under[..., 2:] * (1 - a)) / np.maximum(both, 1e-4)
    out[..., 2:] = both
    k = sky[rows]
    k[:, xs] = out
    sky[rows] = k


def main():
    sky = np.zeros((H, W, 3), F)
    sky[..., :2] = .7
    r = np.random.default_rng(1986)
    # (at, base, width, height in degrees), the furthest first. Kept off the two ends, where the picture turns back.
    far = [(12 + k * 156 / 12 + r.uniform(-3, 3), r.uniform(1.4, 3.4), r.uniform(9, 19), r.uniform(1.8, 4.6)) for k in range(13)]
    mid = [(20, 6.2, 26, 8.0), (52, 5.0, 38, 13.5), (88, 7.6, 17, 5.0), (118, 5.6, 30, 10.0), (156, 6.6, 34, 11.5)]
    near = [(34, 17, 30, 11.0), (103, 14.5, 44, 18.0), (74, 25, 19, 6.5), (146, 25, 24, 8.0)]
    shapes = {17: 309, 19: 311}       # chosen by eye for the two that show most; the rest as they come
    for i, (at, base, w, h) in enumerate(far + mid + near):
        # (A far one is seen from the side; the nearer, the more from under it.)
        c = cloud(w * PX, h * PX, shapes.get(i, 100 + i), max(base - 5, 0) * 1.1)
        c = finish(c, h * PX, i)
        lay(sky, c, at, base - (c.shape[0] - int(h * PX)) / PX * .5)
        print(i, flush=True)
    # Under and round the clouds, the light of the nearest of them, so an edge drawn smaller or softer has no dark rim.
    a = sky[..., 2:]
    blur, weight = sky[..., :2] * a, a.copy()
    fill, have = blur.copy(), weight.copy()
    for _ in range(6):
        for ax in (0, 1):
            fill = fill + np.roll(fill, 1, ax) + np.roll(fill, -1, ax)
            have = have + np.roll(have, 1, ax) + np.roll(have, -1, ax)
        m = have.max(); fill /= m; have /= m
    near_ = np.where(have > 1e-6, fill / np.maximum(have, 1e-6), .7)
    sky[..., :2] = np.where(a > .02, sky[..., :2], near_)
    Image.fromarray((np.clip(sky, 0, 1) * 255 + .5).astype(np.uint8)).save(OUT, optimize=True)


if __name__ == '__main__': main()
