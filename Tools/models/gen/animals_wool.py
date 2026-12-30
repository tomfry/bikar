"""Draws the sheep's fleece: Content/Base/textures/wool.png and its normal map wool-n.png (DirectX's, green down), 512 px, seamless.

  nice /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -noaudio --python Tools/models/gen/animals_wool.py [-- FOLDER]

Bikar's own: soft tufts of wool in three sizes, melting into each other, the crimp curling round each. Nothing is read or fetched."""
import bpy, sys, os
import numpy as np
N = 512; r = np.random.default_rng(11); a = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
OUT = a[0] if a else os.path.abspath(os.path.dirname(os.path.abspath(__file__))+'/../../../Content/Base/textures')
v, u = np.meshgrid((np.arange(N)+.5)/N, (np.arange(N)+.5)/N, indexing='ij')
def wave(f, seed, k=10):
    """Seamless wandering noise, -1 to 1."""
    q = np.random.default_rng(seed); s = 0
    for _ in range(k): i, j = q.integers(-f, f+1, 2); s = s+np.cos(2*np.pi*(i*u+j*v)+q.random()*6.283)
    return s/np.sqrt(k/2)/2
U, V = u+.012*wave(5, 1), v+.012*wave(5, 2)
def soft(n, seed, turns):
    """Round tufts that melt into each other (no seams between them), their fibres curling round."""
    q = np.random.default_rng(seed); top = np.zeros((N, N)); w = top.copy(); crimp = top.copy()
    for i in range(n):
        for j in range(n):
            x, y, z = (j+q.random())/n, (i+q.random())/n, .6+.4*q.random(); X = ((U-x+.5) % 1-.5)*n; Y = ((V-y+.5) % 1-.5)*n; d = np.hypot(X, Y); g = z*np.exp(-d*d*1.5)
            k = g**4; w += k; top += k*g; crimp += k*(.5+.5*np.sin(q.choice([-1, 1])*np.arctan2(Y, X)+d*turns*6.283+q.random()*6.283))
    return top/w, crimp/w
def even(x): return (x-x.mean())/x.std()
a1, c1 = soft(9, 3, 2.6); a2, c2 = soft(20, 4, 1.5); a3, c3 = soft(40, 5, 1.)
h = even(.8*even(a1)+.45*even(c1)+.75*even(a2)+.4*even(c2)+.45*even(a3)); h = 1/(1+np.exp(-1.1*h)); shade = .62+.34*h; col = np.stack([shade, shade*.975, shade*.925], -1)
g = 5.; gx = (np.roll(h, -1, 1)-np.roll(h, 1, 1))*g; gy = (np.roll(h, -1, 0)-np.roll(h, 1, 0))*g      # rows run down the picture
n = np.stack([-gx, -gy, np.ones_like(h)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
def save(name, c):
    im = bpy.data.images.new(name, N, N, alpha=False, float_buffer=False); im.colorspace_settings.name = 'Non-Color'
    p = np.ones((N, N, 4), 'f4'); p[..., :3] = np.clip(c, 0, 1)[::-1]; im.pixels.foreach_set(p.ravel()); im.filepath_raw = f'{OUT}/{name}.png'; im.file_format = 'PNG'; im.save(); print('wrote', im.filepath_raw)
save('wool', col); save('wool-n', n*.5+.5)
