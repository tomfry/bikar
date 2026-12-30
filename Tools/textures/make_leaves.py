"""Draws Content/Base/textures/leaves.png: the four sprays of leaves every tree, bush and hedge drawn in cards shows
(material `leaves`: AGENTS.md, "Materials the game draws its own way").

    blender -b --factory-startup -noaudio --python Tools/textures/make_leaves.py -- Content/Base/textures/leaves.png

Everything is modelled here, nothing downloaded: leaves with a midrib and veins, folded and curled, growing along twigs;
needles along a bough's shoots. The broadleaf quarters are masses of short sprigs, not stars (a card with arms reads as one
giant leaf), in five to eight lumps lit on top and dark beneath, so a tree far off isn't one flat green. Each spray is lit and seen from straight above, then written grey, since the app takes
only a lightness (red) and the cut-out (alpha) and colours each card itself. The quarters, in the picture's own order (v
runs down it):

    0 top left      dense broadleaf          1 top right      light and open: small leaves, twigs showing
    2 bottom left   bush: small, thick-set   3 bottom right   a conifer's bough, its tip at the top

Each quarter keeps 4 px clear all round, and is brought to a set mean lightness (TONE; the bough to a set spread too, the others by `shape`), so that a new picture
doesn't shift the trees' colours. The leaves' own grey runs on under the clear parts, so no edge picks up a fringe.
"""
import bpy, math, os, random, struct, sys, zlib
import numpy as np

args = sys.argv[sys.argv.index('--') + 1:]
OUT = os.path.abspath(args[0])
SIZE, HALF, SUPER, U = 1024, 512, 4, 10.0          # the picture, a quarter, samples a pixel each way, a quarter's width in units
TONE = [(.62, .24), (.62, .24), (.62, .24), (.629, .20)]        # each quarter's mean lightness and its spread
R = random.Random(20261222)
G = 2.39996


# --- A leaf's own picture: midrib, veins, blades between them, a darker rim ------------------------------------------

def leaf_picture():
    n = 256; v, u = np.mgrid[0:n, 0:n] / (n - 1); s = np.abs(u * 2 - 1)              # v from stalk to tip, s from midrib to edge
    k = (v * 9 - s * 2.2) % 1; vein = np.exp(-((np.minimum(k, 1 - k)) / .09) ** 2) * (1 - s ** 3)
    rib = np.exp(-(s / .055) ** 2); puff = np.sin(np.pi * k) * (1 - s) ** .5
    t = .84 + .07 * puff + .13 * vein + .30 * rib - .10 * s ** 4 + .05 * v
    im = bpy.data.images.new('leaf-face', n, n, float_buffer=True); im.colorspace_settings.name = 'Non-Color'
    im.pixels.foreach_set(np.dstack([t, t, t, np.ones_like(t)]).astype('f').ravel()); im.update(); return im


# --- Meshes, gathered as arrays ---------------------------------------------------------------------------------------

class Mesh:
    def __init__(self): self.v, self.f, self.uv, self.tone, self.n = [], [], [], [], 0

    def add(self, v, f, uv, tone):
        self.v.append(v); self.f.append(np.asarray(f) + self.n); self.uv.append(uv); self.tone.append(np.full(len(v), tone) if np.isscalar(tone) else tone); self.n += len(v)

    def object(self, name, material):
        v = np.concatenate(self.v); f = np.concatenate(self.f); uv = np.concatenate(self.uv); t = np.concatenate(self.tone)
        me = bpy.data.meshes.new(name); me.from_pydata(v.tolist(), [], f.tolist())
        me.uv_layers.new(name='uv').data.foreach_set('uv', uv[f.ravel()].astype('f').ravel())
        c = me.color_attributes.new('tone', 'FLOAT_COLOR', 'POINT'); c.data.foreach_set('color', np.stack([t, t, t, np.ones_like(t)], 1).astype('f').ravel())
        me.polygons.foreach_set('use_smooth', [True] * len(f)); me.materials.append(material); o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o); return o


ROWS, COLS = 8, 5
LF = [(r * COLS + c, r * COLS + c + 1, (r + 1) * COLS + c + 1, (r + 1) * COLS + c) for r in range(ROWS - 1) for c in range(COLS - 1)]


def leaf(m, p, head, ln, wide, tone, pitch=0.0, roll=0.0, curl=.25, fold=.35, blunt=.85, teeth=0.0):
    """A leaf from its stalk's foot `p`, growing towards `head` (radians), `pitch` up or down, rolled, curled and folded."""
    t = np.linspace(0, 1, ROWS)[:, None]; s = np.linspace(-1, 1, COLS)[None, :]
    w = np.clip(np.sin(np.pi * t ** blunt), 0, 1) ** .85 * wide * ln / 2; w = w * (1 + teeth * ((np.arange(ROWS) % 2) - .5))[:, None]
    x = t * ln * np.ones_like(s); y = w * s; z = np.abs(s) * w * fold - curl * ln * t ** 2 + .04 * ln * np.sin(t * 9 + tone * 30) * np.abs(s)
    cr, sr = math.cos(roll), math.sin(roll); y, z = y * cr - z * sr, y * sr + z * cr
    cp, sp = math.cos(pitch), math.sin(pitch); x, z = x * cp - z * sp, x * sp + z * cp
    ch, sh = math.cos(head), math.sin(head)
    v = np.stack([p[0] + x * ch - y * sh, p[1] + x * sh + y * ch, p[2] + z], -1).reshape(-1, 3)
    uv = np.stack([np.broadcast_to(s * .5 + .5, x.shape), np.broadcast_to(t, x.shape)], -1).reshape(-1, 2); m.add(v, LF, uv, tone)


def twig(m, path, r0, r1, tone):
    """A twig: a five-sided tube along `path`."""
    p = np.asarray(path); n = len(p); k = 5; vs = []
    for i in range(n):
        d = p[min(i + 1, n - 1)] - p[max(i - 1, 0)]; d = d / (np.linalg.norm(d) + 1e-9); a = np.cross(d, (0, 0, 1)); a /= np.linalg.norm(a) + 1e-9; b = np.cross(d, a); r = r0 + (r1 - r0) * i / (n - 1)
        vs += [p[i] + (a * math.cos(q) + b * math.sin(q)) * r for q in np.arange(k) * 2 * math.pi / k]
    f = [(i * k + j, i * k + (j + 1) % k, (i + 1) * k + (j + 1) % k, (i + 1) * k + j) for i in range(n - 1) for j in range(k)]
    m.add(np.array(vs), f, np.full((len(vs), 2), .3), tone)


# --- The sprays -------------------------------------------------------------------------------------------------------

def mass(s):
    """A clump of foliage, not a star: short leafy sprigs set all over an uneven round, in layers from dark ones behind to
    lit ones in front, leaves of many sizes, small holes right through it, and single leaves for its edge."""
    leaves, wood = Mesh(), Mesh(); c = np.array([.5, -.5]) * U; p = [R.uniform(0, 6.283) for _ in range(4)]
    edge = lambda a: U * s['reach'] * (1 + .085 * math.cos(2 * a + p[0]) + .075 * math.cos(3 * a + p[1]) + .05 * math.cos(5 * a + p[2]) + .035 * math.cos(8 * a + p[3]))
    def within(a, k): r = edge(a) * k; return c + np.array([math.cos(a), math.sin(a)]) * r
    holes = [(within(R.uniform(0, 6.283), math.sqrt(R.random()) * .97), R.uniform(*s['hole'])) for _ in range(s['holes'])]
    holes += [(within((i + R.uniform(-.45, .45)) * 2 * math.pi / s['bays'], R.uniform(.86, 1.16)), R.uniform(*s['bay'])) for i in range(s['bays'])]        # bites out of its rim
    # Its shape: five to eight lumps, each lit on its upper left and dark beneath, dark again in the gaps between them,
    # so that a card seen small, its leaves all run together, is still lumps of foliage and not one flat green.
    for _ in range(26): R.uniform(0, 1); R.random(); R.uniform(0, 1); R.choice((0, 1, 2, 3))
    R2 = random.Random(s['lumps'] * 101); spots = []; pool = [(a, k) for a, k in ((R2.uniform(0, 6.283), math.sqrt(R2.random()) * .80) for _ in range(400))]
    while len(spots) < s['lumps']:
        spots.append(max((within(*p) for p in pool), key=lambda q: min([math.hypot(*(q - o)) for o in spots] or [-math.hypot(*(q - c))])))
    big = [U * s['reach'] * 1.18 / math.sqrt(s['lumps']) * R2.uniform(.88, 1.2) for _ in spots]
    def patch(q):
        e, i = min((math.hypot(q[0] - o[0], q[1] - o[1]) / b, i) for i, (o, b) in enumerate(zip(spots, big))); o, b = spots[i], big[i]
        lit = (.90 * (q[1] - o[1]) - .42 * (q[0] - o[0])) / b
        return max(.22, .78 + .46 * lit - .50 * max(0, e - .55) ** 1.2)
    def clear(q, slack=1.0): return all(math.hypot(q[0] - h[0], q[1] - h[1]) > r * slack for h, r in holes)
    L = s['layers']
    for j in range(L):
        t = j / (L - 1); n = int(s['sprigs'] * (1.15 - .45 * t))
        for i in range(n):
            a = R.uniform(0, 6.283); k = ((i + R.random()) / n) ** .66 * (.97 - .08 * t); q = np.array([*within(a, k), 2.4 * t + R.uniform(0, .5)]); h = a + R.gauss(0, .75 + 1.6 * (1 - k)); light = (.46 + .62 * t) * R.uniform(.80, 1.18)
            ln = R.uniform(.7, 1.35) * s['sprig']; m = max(3, int(ln / s['gap'])); path = [q.copy()]; bend = R.uniform(-.7, .7); size = s['leaf'] * R.uniform(.78, 1.2); far = 1.02 + .34 * R.random() ** 2.2
            for e in range(m + 1):
                h += bend / m; q = q + np.array([math.cos(h), math.sin(h), -.12]) * ln / m; path.append(q.copy()); aa = math.atan2(q[1] - c[1], q[0] - c[0])
                if math.hypot(q[0] - c[0], q[1] - c[1]) > min(edge(aa) * far, U * .468 - .62 * s['leaf']) or not clear(q): break
                sd = 1 if e % 2 else -1
                for z in ((sd, -sd) if s['pairs'] else (sd,)):
                    leaf(leaves, q, h + z * R.uniform(.45, 1.15) * (0 if e == m else 1), size * R.choice((.62, .8, .95, 1.05, 1.25)) * R.uniform(.9, 1.1), s['wide'] * R.uniform(.85, 1.15), light * (.94 + .12 * (R.uniform(.80, 1.18) - 1)) * patch(q), R.uniform(-.6, .4), z * R.uniform(-.3, .65),
                         R.uniform(.05, .45), R.uniform(.1, .5), s['blunt'], s.get('teeth', 0))
            if len(path) > 2: twig(wood, path[:-1], s['twig'], s['twig'] * .5, .5)
    return leaves, wood


def bough():
    """A conifer's bough from above, tip at the top: shoots in pairs off a stem, layered in steps, thick with needles."""
    needles, wood = Mesh(), Mesh(); foot, tip = .972, .035
    def shootlet(p, h, ln, z, light, dens=1.0):
        n = max(3, int(ln / .30)); q = np.array([p[0], p[1], z]); path = [q.copy()]; bend = R.uniform(-.10, .10)
        for i in range(n): h += bend / n; q = q + np.array([math.cos(h), math.sin(h), -.10]) * ln / n; path.append(q.copy())
        path = np.array(path); twig(wood, path, .030, .012, .42); m = int(ln * 58 * dens); t = np.sort(np.array([R.random() for _ in range(m)])) * .995
        i = np.minimum((t * n).astype(int), n - 1); k = (t * n - i)[:, None]; b = path[i] * (1 - k) + path[i + 1] * k; ax = path[i + 1] - path[i]; ax /= np.linalg.norm(ax, axis=1, keepdims=True)
        sd = np.where(np.arange(m) % 2, 1, -1)[:, None]; side = np.stack([-ax[:, 1], ax[:, 0], 0 * ax[:, 0]], 1); r = lambda a, b: np.array([R.uniform(a, b) for _ in range(m)])[:, None]
        up = r(-.35, .95); d = ax * r(.55, 1.0) + side * sd * r(.35, 1.0) + np.array([[0, 0, 1.]]) * up * .7; d /= np.linalg.norm(d, axis=1, keepdims=True)
        nl = .30 * r(.72, 1.15) * (1 - .35 * t[:, None] ** 3); w = np.cross(d, (0, 0, 1.)); w /= np.linalg.norm(w, axis=1, keepdims=True) + 1e-9; w *= .021 * r(.85, 1.2)
        v = np.stack([b - w * .5, b + w * .5, b + d * nl * .55 + w, b + d * nl, b + d * nl * .55 - w], 1).reshape(-1, 3)
        tone = np.repeat((light * r(.74, 1.16) * (.80 + .20 * (up + .35) / 1.3 + .16 * t[:, None] ** 2))[:, 0], 5)
        f = (np.arange(m)[:, None] * 5 + np.array([[0, 1, 2, 3, 4]])); needles.add(v, f, np.full((m * 5, 2), .3), tone); return path
    stem = [np.array([(.5 + .008 * math.sin(y * 9)) * U, -y * U, 1.0]) for y in np.linspace(foot, tip + .02, 14)]; twig(wood, stem, .085, .02, .40)
    shootlet((stem[-4][0], stem[-4][1]), math.pi / 2, U * .105, 1.25, 1.0, 1.2)
    y, side, j = foot - .012, 1, 0
    while y > tip + .035:
        v = y; step = (v * 5.3 + .1) % 1; width = .485 * min(1, v * 1.06) ** .88 * (.62 + .38 * step) * R.uniform(.90, 1.03); side = -side; j += 1
        h = math.pi / 2 - side * (1.20 + R.uniform(-.09, .09) - .30 * (1 - v)); ln = max(.35, width * U / abs(math.cos(h)) - .22); light = (.70 + .38 * step) * R.uniform(.92, 1.08); z = 1.0 - .5 * step + R.uniform(-.1, .35)
        # An outward shoot that would run off the foot of the picture bends up instead.
        path = shootlet((.5 * U, -y * U), h, ln, z, light)
        g = .62
        while g < ln - .35:           # its own side shoots, shorter to its tip
            i = int(g / ln * (len(path) - 1)); p = path[i]
            for sd in (-1, 1):
                hh = h + sd * R.uniform(.62, .85); l2 = min(.80, (ln - g) * .42) * R.uniform(.7, 1.05)
                if l2 > .28 and -(p[1] + math.sin(hh) * (l2 + .25)) < (foot + .008) * U: shootlet((p[0], p[1]), hh, l2, p[2] + R.uniform(-.12, .1), light * (.90 + .20 * g / ln))
            g += R.uniform(.46, .62)
        y -= .0185 + .0075 * v
    return needles, wood


SPRAYS = [
    dict(leaf=.38, wide=.56, blunt=.78, gap=.18, twig=.016, sprig=1.0, sprigs=150, layers=4, pairs=False, reach=.385, holes=46, lumps=7, hole=(.10, .28), bays=15, bay=(.25, .80)),
    dict(leaf=.36, wide=.62, blunt=.68, gap=.22, twig=.018, sprig=1.15, sprigs=100, layers=3, pairs=False, reach=.375, holes=40, lumps=6, hole=(.12, .38), bays=12, bay=(.3, .8), teeth=.12),
    dict(leaf=.27, wide=.48, blunt=.90, gap=.14, twig=.014, sprig=.80, sprigs=205, layers=4, pairs=False, reach=.395, holes=48, lumps=8, hole=(.10, .28), bays=17, bay=(.25, .75)),
]


# --- Lighting and drawing ---------------------------------------------------------------------------------------------

def material(name, face):
    m = bpy.data.materials.new(name); m.use_nodes = True; t = m.node_tree; b = next(x for x in t.nodes if x.type == 'BSDF_PRINCIPLED')
    b.inputs['Roughness'].default_value = .5; b.inputs['Specular IOR Level'].default_value = .25
    c = t.nodes.new('ShaderNodeVertexColor'); c.layer_name = 'tone'; col = c.outputs[0]
    if face:
        x = t.nodes.new('ShaderNodeTexImage'); x.image = face; k = t.nodes.new('ShaderNodeMix'); k.data_type = 'RGBA'; k.blend_type = 'MULTIPLY'; k.inputs[0].default_value = 1
        t.links.new(col, k.inputs[6]); t.links.new(x.outputs[0], k.inputs[7]); col = k.outputs[2]
    d = t.nodes.new('ShaderNodeMix'); d.data_type = 'RGBA'; d.blend_type = 'MULTIPLY'; d.inputs[0].default_value = 1; t.links.new(col, d.inputs[6]); d.inputs[7].default_value = (.55, .55, .55, 1)
    t.links.new(d.outputs[2], b.inputs['Base Color'])
    # Light through the leaf: a share of its tone whatever way it faces.
    t.links.new(col, b.inputs['Emission Color']); b.inputs['Emission Strength'].default_value = .06
    return m


def draw(quarter, face):
    S = bpy.context.scene
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)      # (and the new file's own cube and lamp)
    a, wood = bough() if quarter == 3 else mass(SPRAYS[quarter]); a.object('leaves', material('leaf', face if quarter < 3 else None)); wood.object('wood', material('wood', None))
    for name, energy, spin, soft in (('key', 2.3, (.42, 0, .55), .10), ('fill', .35, (.9, 0, 3.7), .5)):
        l = bpy.data.lights.new(name, 'SUN'); l.energy = energy; l.angle = soft; o = bpy.data.objects.new(name, l); o.rotation_euler = spin; S.collection.objects.link(o)
    c = bpy.data.cameras.new('above'); c.type = 'ORTHO'; c.ortho_scale = U; c.clip_end = 100; o = bpy.data.objects.new('above', c); o.location = (U / 2, -U / 2, 30); S.collection.objects.link(o); S.camera = o
    tmp = OUT + f'.{os.getpid()}.png'; S.render.filepath = tmp; bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(tmp); im.colorspace_settings.name = 'Non-Color'; im.alpha_mode = 'STRAIGHT'; n = HALF * SUPER; p = np.empty(n * n * 4, 'f'); im.pixels.foreach_get(p); bpy.data.images.remove(im); os.remove(tmp)
    p = p.reshape(n, n, 4)[::-1]; al = p[..., 3]; box = lambda x: x.reshape(HALF, SUPER, HALF, SUPER).mean((1, 3))
    cover = box(al); grey = box(p[..., :3].mean(-1) * al) / np.maximum(cover, 1e-4); return grey, cover


def level(grey, on, share, width=56):
    """Takes out `share` of the broad light and shade across a spray (its middle nearer the lamp, its rim lower), keeping
    leaf against leaf: a card bright in the middle reads as a ball, and a crown of them as pompoms."""
    def blur(x):
        for ax in (0, 1):
            for _ in range(2):
                c = np.cumsum(np.pad(x, [(width + 1, width) if a == ax else (0, 0) for a in (0, 1)]), axis=ax); n = x.shape[ax]
                x = np.take(c, np.arange(n) + 2 * width + 1, ax) - np.take(c, np.arange(n), ax)
        return x
    m = on.astype(float); mean = blur(grey * m) / np.maximum(blur(m), 1e-6); return grey * (grey[on].mean() / np.maximum(mean, .05)) ** share


def shape(grey, on, mean, dark=.40, light=.84, width=6):
    """Sets the broad light and shade (what's left at 64 px a quarter) so its darkest tenth is near `dark` and its lightest
    near `light`, about the same mean, with the leaves' own differences laid over it."""
    m = on.astype(float); n = grey.shape[0]; f = 8; dn = lambda x: x.reshape(n // f, f, n // f, f).sum((1, 3)); w = dn(m); b = np.where(w > 0, dn(grey * m) / np.maximum(w, 1e-6), 0)
    y = np.clip((np.arange(n) + .5) / f - .5, 0, n // f - 1); i = y.astype(int); j = np.minimum(i + 1, n // f - 1); k = y - i          # back up to size, smoothly
    ww = np.maximum(w, 1e-6) / (f * f); bw = b * ww
    def up(x): x = x[i] * (1 - k)[:, None] + x[j] * k[:, None]; return x[:, i] * (1 - k) + x[:, j] * k
    broad = up(bw) / up(ww); fine = grey - broad; q = np.sort(broad[on]); t = np.clip((np.searchsorted(q, broad) + .5) / len(q), 0, 1); lo, hi = .2, 6.0
    for _ in range(30):
        g = (lo + hi) / 2; s = dark - .02 + (light + .02 - dark) * t ** g; out = np.clip(s + fine * 2.2, .08, 1)
        if out[on].mean() > mean: lo = g
        else: hi = g
    return out


def bleed(grey, alpha):
    """The leaves' grey carried out under the clear parts: averaged down in halves, and each gap filled from the level above."""
    w = np.where(alpha > .35, 1.0, 0); g = grey * w
    if grey.shape[0] == 1: return g / np.maximum(w, 1e-6)
    h = grey.shape[0] // 2; dn = lambda x: x.reshape(h, 2, h, 2).sum((1, 3)); gw, gg = dn(w), dn(g)
    up = bleed(gg / np.maximum(gw, 1e-6), np.where(gw > 0, 1.0, 0)); return np.where(w > 0, grey, np.repeat(np.repeat(up, 2, 0), 2, 1))


def png(path, px):
    h, w, _ = px.shape; raw = b''.join(b'\0' + px[y].tobytes() for y in range(h)); ch = lambda k, d: struct.pack('>I', len(d)) + k + d + struct.pack('>I', zlib.crc32(k + d))
    open(path + '.tmp', 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw, 9)) + ch(b'IEND', b'')); os.replace(path + '.tmp', path)


def main():
    S = bpy.context.scene; r = S.render; keep = (r.film_transparent, r.image_settings.color_mode, r.resolution_x, r.resolution_y, r.resolution_percentage, S.world, r.filepath)
    try:
        r.engine = 'BLENDER_EEVEE'; S.eevee.taa_render_samples = 16; r.film_transparent = True; r.image_settings.file_format = 'PNG'; r.image_settings.color_mode = 'RGBA'
        r.resolution_x = r.resolution_y = HALF * SUPER; r.resolution_percentage = 100; S.view_settings.view_transform = 'Standard'
        w = bpy.data.worlds.new('leaves'); S.world = w; w.use_nodes = True; b = next(x for x in w.node_tree.nodes if x.type == 'BACKGROUND'); b.inputs[0].default_value = (1, 1, 1, 1); b.inputs[1].default_value = .28
        face = leaf_picture(); out = np.zeros((SIZE, SIZE, 4), 'f')
        for q in range(4):
            grey, a = draw(q, face); a = np.clip((a - .5) * 1.5 + .5, 0, 1); edge = np.ones_like(a); edge[4:-4, 4:-4] = 0; lost = (a * edge > .5).sum(); a = a * (1 - edge)
            on = a > .5; mean, sd = TONE[q]
            if q < 3: grey = shape(grey, on, mean)
            else: grey = level(grey, on, .5)
            for _ in range(4 if q == 3 else 0): grey = np.clip((grey - grey[on].mean()) * sd / grey[on].std() + mean, .16, 1)
            y, x = (q // 2) * HALF, (q % 2) * HALF; g = bleed(grey, a); out[y:y + HALF, x:x + HALF, :3] = g[..., None]; out[y:y + HALF, x:x + HALF, 3] = a
            print(f'quarter {q}: covers {on.mean():.3f}, lightness {grey[on].mean():.3f} +- {grey[on].std():.3f}, {lost} px cut at the margin')
        png(OUT, (out * 255 + .5).astype(np.uint8)); print('wrote', OUT)
    finally:
        r.film_transparent, r.image_settings.color_mode, r.resolution_x, r.resolution_y, r.resolution_percentage, _, r.filepath = keep
        S.world = keep[5] if keep[5] else None


main()
