"""London's railway track, drawn from above: concrete sleepers in ballast. Writes Maps/london/textures/track.png and its normal map.

    /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 Tools/models/gen/london_3_textures.py      (any python3 with numpy)

One copy is 2.6 m a side: four sleepers 0.25 m wide, 0.65 m apart, running up the picture from edge to edge (the bridges' ribbon is as wide
as a sleeper is long). Seamless, and all its own: nothing is taken from a photograph.
"""
import os, struct, zlib
import numpy as np
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), *['..'] * 3, 'Content', 'Maps', 'london', 'textures')
N, SIZE = 512, 2.6
rng = np.random.default_rng(11)


def png(path, a):
    a = np.clip(np.round(a), 0, 255).astype(np.uint8); raw = b''.join(b'\0' + r.tobytes() for r in a)
    c = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + c(b'IHDR', struct.pack('>IIBBBBB', a.shape[1], a.shape[0], 8, 2, 0, 0, 0)) + c(b'IDAT', zlib.compress(raw, 9)) + c(b'IEND', b''))


def cloud(f):          # smooth noise that repeats, about -1..1
    k = np.fft.fftfreq(N) * N; r = np.hypot(*np.meshgrid(k, k)); s = np.fft.fft2(rng.standard_normal((N, N))) * np.exp(-(r / f) ** 2); q = np.fft.ifft2(s).real; return q / (np.abs(q).max() + 1e-9)


def stones(m):          # m by m stones, one to a cell of a grid that wraps: which stone each pixel is, and how high it stands
    jx, jy = rng.random((2, m, m)) * .8 + .1; y, x = (np.mgrid[:N, :N] + .5) * m / N; best = np.full((N, N), 9.); second = best.copy(); who = np.zeros((N, N), int)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cy, cx = np.floor(y).astype(int) + dy, np.floor(x).astype(int) + dx; i, j = cy % m, cx % m; d = np.hypot(cx + jx[i, j] - x, cy + jy[i, j] - y)
            near = d < best; second = np.where(near, best, np.minimum(second, d)); who = np.where(near, i * m + j, who); best = np.where(near, d, best)
    return who, np.clip((second - best) * 2.2, 0, 1) ** .6


who, h = stones(52); tone = rng.normal(1, .17, 52 * 52)[who]; warm = rng.random(52 * 52)[who][..., None]
rock = np.array([118, 109, 98]) * (1 - warm) + np.array([124, 121, 118]) * warm
img = rock * (tone * (.62 + .72 * h))[..., None]; high = h * .5 * tone
u = (np.arange(N) + .5) / N * SIZE; edge = cloud(40) * .012
for k in range(4):
    d = .125 - np.abs(u[None, :] - (k + .5) * SIZE / 4 + 0) + edge          # how far inside the sleeper
    t = np.clip(d / .008, 0, 1); over = (h > .75) & (d < .03) & (rng.random(52 * 52)[who] < .45)          # a stone lying on its edge here and there
    t = np.where(over, 0, t); shade = (1 + .10 * cloud(14) + .07 * cloud(120)) * (.93 + .09 * rng.random()) * (.72 + .28 * np.clip(d / .03, 0, 1))
    img = img * (1 - t[..., None]) + (np.array([172, 168, 158]) * shade[..., None]) * t[..., None]; high = high * (1 - t) + (1.15 + .05 * cloud(120)) * t
    dark = np.clip(1 + d / .035, 0, 1) * (d < 0); img *= (1 - .45 * dark)[..., None]          # its shadow on the stones
gx = (np.roll(high, -1, 1) - np.roll(high, 1, 1)) * 1.5; gy = (np.roll(high, -1, 0) - np.roll(high, 1, 0)) * 1.5; n = np.dstack([-gx, -gy, np.ones_like(gx)]); n /= np.linalg.norm(n, axis=2, keepdims=True)
png(os.path.join(OUT, 'track.png'), np.round(img / 6) * 6); png(os.path.join(OUT, 'track-n.png'), np.round((n * 127.5 + 127.5) / 8) * 8)          # DirectX's: green down
print('average', np.round(img.mean((0, 1)) / 255, 3))
