# scenes_1.py runs this file as part of itself: the coast, the forest, the desert, the peaks, the neon country and Mars.
def arrow(s, a, b, y, h=.17, t=.024, mat='painted-planks-z', col='#eeeeea', tip=None, words=None, ink='#1d1d1d', th=.42, edge=None):
    """A pointed board from a to b (x, z) at height y; `tip`: its point in another colour; words on both sides."""
    d = unit((b[0]-a[0], 0, b[1]-a[1])); L = math.dist(a, b); e = min(h*.75, L*.2); P = [(0, 0), (L-e, 0), (L, h/2), (L-e, h), (0, h)]; q = L-e*1.7
    with s.push((cross((0, 1, 0), d), (0, 1, 0), d, (a[0], y, a[1]))):
        bl = 0 if s.lod < 2 else .004
        for sg in (1, -1):
            x = sg*t/2; f = lambda R: [(x, v, u) for u, v in (reversed(R) if sg > 0 else R)]
            if tip: s.add([f([(0, 0), (q, 0), (q, h), (0, h)])], mat, col, ao=False); s.add([f([(q, 0), (L-e, 0), (L, h/2), (L-e, h), (q, h)])], mat, tip, ao=False)
            else: s.add([f(P)], mat, col, ao=False)
        s.add([[(t/2, P[i][1], P[i][0]), (-t/2, P[i][1], P[i][0]), (-t/2, P[(i+1) % 5][1], P[(i+1) % 5][0]), (t/2, P[(i+1) % 5][1], P[(i+1) % 5][0])][::-1] for i in range(5)], mat, edge or tuple(c*.8 for c in rgb(col)), ao=False)
        if words and s.lod:
            H = h*th; z = q/2+.02; H = min(H, 6*(q-.08)/(len(words)*5.6)); text(s, 'plain', ink, words, -t/2-.0015, (h-H)/2, z, H, w=.17)
            with s.push((0, 0, 2*z), yaw=180): text(s, 'plain', ink, words, -t/2-.0015, (h-H)/2, z, H, w=.17)
def milestone(s, col='#c9c1b0', snow=False, words=None, w=.17, d=.11, h=.50, mat='granite'):
    """A round-topped roadside stone, leaning a little, a number cut in it."""
    n = s.n(3, 7, 12); hh = h-w*.55; P = [(-w, -.18), (w, -.18), (w, hh)] + [(w*cos(pi*i/n), hh+w*.55*sin(pi*i/n)) for i in range(1, n)] + [(-w, hh)]
    with s.push((0, 0, 0), roll=1.5, pitch=-2):
        with s.push((0, 0, 0), yaw=0):
            if s.lod: q = .016; I = [(x*(1-q/w), y-(q if y > 0 else 0)) for x, y in P]; s.add([[(x, y, -d) for x, y in reversed(I)], [(x, y, d) for x, y in I]] + [[(*P[i], g*(d-q)), (*P[(i+1) % len(P)], g*(d-q)), (*I[(i+1) % len(P)], g*d), (*I[i], g*d)][::g] for i in range(len(P)) for g in (1, -1)] + [[(*P[i], -d+q), (*P[(i+1) % len(P)], -d+q), (*P[(i+1) % len(P)], d-q), (*P[i], d-q)] for i in range(len(P))], mat, col, crease=50)
            else: s.prism(mat, col, P, -d, d)
        if words and s.lod:
            with s.push((0, 0, 0), yaw=90): text(s, 'plain', '#4a463f', words, -d-.0015, h*.42, 0, .12, w=.15)
    if snow: snow_cap(s, lambda u, v: (lerp(-w-.01, w+.01, u), hh+.4*w*(1-(2*u-1)**2)+.02, lerp(d+.01, -d-.01, v)), s.n(2, 6, 12), s.n(1, 3, 6), .11, 3, lip=.02)
def fingerpost(s, kind):
    s.whole = True; s.main(); W = .15
    if kind == 'plain': signpost(s, 'painted-post', '#eeeeea', 2.62, W, plinth=('iron', '#26282b', .62, .21), cap='#26282b', capmat='iron', finial='ball')
    elif kind == 'coast': signpost(s, 'painted-post', '#eeeeea', 2.62, W, plinth=('painted-post', '#33607f', .40, .19), cap='#33607f', finial='pyramid')
    elif kind == 'forest':
        s.box('timber-post', '#6f573b', -W/2, W/2, -.25, 2.46, -W/2, W/2, b=.02, skip='du'); h = W/2+.002       # a weathered cap cut to shed rain
        a, b, c, d, t = (-h, 2.46, -h), (h, 2.46, -h), (h, 2.46, h), (-h, 2.46, h), (0, 2.58, 0); s.add([[b, a, t], [c, b, t], [d, c, t], [a, d, t]], 'timber-post', '#8a7253', ao=False)
        s.box('timber-post', '#5f7440', -h, h, 2.36, 2.41, -h, h, skip='du', ao=False) if s.lod else None
    elif kind in ('alpine', 'snow'):
        s.cyl('steel', '#9599a0', (0, -.25, 0), (0, 2.74, 0), .076, n=s.n(5, 14, 24), caps='', crease=50); s.lathe('steel', '#7c8086', [(.082, 2.71), (.086, 2.73), (.086, 2.76), (.06, 2.80), (.001, 2.82)] if s.lod else [(.08, 2.72), (.001, 2.82)], s.n(5, 14, 24), top=False)
        s.lathe('concrete', '#a8a49b', [(.17, -.25), (.17, .02), (.14, .07), (.078, .09)], s.n(6, 12, 20), top=False)
        if kind == 'snow': snow_cap(s, lambda u, v: (lerp(-.09, .09, u), 2.80, lerp(.09, -.09, v)), 4, 4, .15, 2, .01); snow_bank(s, (0, -.03, 0), (.48, .22, .42), 3)
    elif kind == 'desert':
        s.box('steel', '#9a9ca0', -W/2, W/2, -.25, 2.88, -W/2, W/2, b=.012, skip='du'); s.box('steel', '#85888c', -.084, .084, 2.88, 2.92, -.084, .084, b=.01, ao=False); s.lathe('concrete', '#b5a48c', [(.19, -.25), (.19, .03), (.16, .06), (.07, .07)], s.n(6, 12, 20), top=False)
        if s.lod:       # square tube, punched every few inches
            R = [i*.10+.22 for i in range(int(2.0/.10))]; F = []
            for y in R:
                for yaw in (0, 90, 180, 270):
                    c, d = cos(math.radians(yaw)), sin(math.radians(yaw)); k = s.n(4, 6, 8); F.append([(c*-(.0762)-d*-.013*sin(2*pi*i/k)*-1, y+.013*cos(2*pi*i/k), d*-(.0762)+c*-.013*sin(2*pi*i/k)*-1) for i in range(k)])
            F = [f if dot(newell(f), (f[0][0], 0, f[0][2])) > 0 else f[::-1] for f in F]; s.add(F, 'plain', '#26272a', ao=False)
    elif kind == 'mars':        # a cast post bolted down, its cable in a conduit, red dust blown up its lower third
        red = rgb('#b3714c'); dusty = lambda k, top: (lambda q, n, c: mix(c, red, k*clamp(1.15-q[1]/top+.18*noise(q, 5, 4))))
        for a, b in ((-.25, .5), (.5, 1.0), (1.0, 2.62)) if s.lod else ((-.25, .9), (.9, 2.62)): s.box('concrete', '#c7bfb8', -.08, .08, a, b, -.08, .08, b=.028, skip='du', ao=a < 0, tone=dusty(.85, 1.0))
        s.box('steel', '#8d8782', -.20, .20, -.05, .035, -.20, .20, b=.012, skip='d', tone=dusty(.7, .4)); s.box('concrete', '#a99f97', -.25, .25, -.25, -.0, -.25, .25, b=.03, skip='d', tone=dusty(.7, .5))
        s.box('concrete', '#8c8681', -.10, .10, 2.62, 2.70, -.10, .10, b=.012, ao=False); s.box('concrete', '#8c8681', -.05, .05, 2.70, 2.80, -.05, .05, skip='du', ao=False); s.lathe('glow-1.8', '#ff8a3c', [(.085, 2.80), (.10, 2.82), (.10, 2.93), (.085, 2.95)] if s.lod else [(.1, 2.8), (.1, 2.95)], s.n(5, 12, 20), bottom=True, ao=False); s.lathe('concrete', '#77716c', [(.11, 2.95), (.11, 2.965), (.05, 2.99), (.001, 2.995)], s.n(5, 12, 20), top=False, ao=False)
        s.box('enamel', '#d9762c', -.0825, .0825, .98, 1.22, -.0825, .0825, b=.028, skip='du', ao=False, tone=dusty(.35, 1.6))
        if s.lod:
            for yw in (0, 90, 180, 270):
                with s.push((0, 0, 0), yaw=yw):
                    s.prism('steel', '#8d8782', [(-.185, .035), (-.078, .035), (-.078, .30), (-.10, .30), (-.185, .09)], -.009, .009, tone=dusty(.7, .5)); s.cyl('steel', '#6c6764', (-.155, .035, -.155), (-.155, .062, -.155), .022, n=6, caps='u', ao=False); s.cyl('steel', '#a39d98', (-.155, .06, -.155), (-.155, .085, -.155), .010, n=6, caps='u', ao=False)
            for yw in (0, 180):
                with s.push((0, 0, 0), yaw=yw): text(s, 'plain', '#2a2522', 'M7', -.0842, 1.065, 0, .066, w=.19)
            for y in (.95, 1.22): s.box('enamel', '#2a2522', -.0828, .0828, y, y+.03, -.0828, .0828, b=.028, skip='du', ao=False)
            # the conduit up the back, through a junction box, to the lamp
            s.tube('steel', '#7b7672', [(.102, -.1, .03), (.102, 1.36, .03)], .017, s.n(3, 6, 10), caps=False, tone=dusty(.8, 1.0)); s.tube('steel', '#7b7672', [(.102, 1.62, .03), (.102, 2.56, .03), (.085, 2.66, .02), (.045, 2.74, .01)], .017, s.n(3, 6, 10), caps=False, ao=False)
            s.box('steel', '#a9a39d', .078, .165, 1.36, 1.62, -.075, .075, b=.01, skip='l', ao=False); s.box('steel', '#8d8782', .165, .172, 1.375, 1.605, -.062, .062, skip='l', ao=False)
            for y in (1.395, 1.585):
                for z in (-.047, .047): s.box('steel', '#4b4744', .172, .177, y-.007, y+.007, z-.007, z+.007, skip='l', ao=False)
            for y in (.55, 1.9, 2.35): s.box('steel', '#5d5855', .078, .122, y-.012, y+.012, -.004, .064, skip='l', ao=False)
    elif kind == 'neon':        # a dark extrusion, light set into its four notched corners, on a base with a service hatch
        e, k = .09, .032; O = [(-e+k, -e), (e-k, -e), (e-k, -e+k), (e, -e+k), (e, e-k), (e-k, e-k), (e-k, e), (-e+k, e), (-e+k, e-k), (-e, e-k), (-e, -e+k), (-e+k, -e+k)]; up = ((1, 0, 0), (0, 0, 1), (0, -1, 0), (0, 0, 0))
        with s.push(up): s.prism('iron', '#23232f', O, -3.20, -.42 if s.lod else .2)
        i = e-k*.52
        for x in (-1, 1):
            for z in (-1, 1): s.box('glow-1.5', '#6fe9ff', *sorted((x*(e-k), x*i)), .50, 3.12, *sorted((z*(e-k), z*i)), skip='du'+('r' if x < 0 else 'l')+('s' if z < 0 else 'n'), ao=False)
        s.box('iron', '#30303f', -.17, .17, -.2, .06, -.17, .17, b=.015, skip='d')
        s.box('iron', '#2a2a38', -.115, .115, .06, .46, -.115, .115, b=.02, skip='d', ao=False)
        s.box('glow-1.5', '#ffffff', -.115, .115, 3.205, 3.295, -.115, .115, b=.012, ao=False); s.box('iron', '#23232f', -.13, .13, 3.295, 3.33, -.13, .13, b=.01, ao=False)
        if s.lod:
            for x in (-.143, .143):
                for z in (-.143, .143): s.cyl('iron', '#6c6d78', (x, .06, z), (x, .082, z), .016, n=6, caps='u', ao=False)
            for yw in (0, 180):        # the hatch, its latch and its louvres; opposite, the same panel
                with s.push((0, 0, 0), yaw=yw):
                    s.box('iron', '#3d3d50', -.121, -.115, .10, .42, -.082, .082, skip='r', ao=False); s.box('iron', '#0d0d14', -.1225, -.121, .335, .375, .040, .064, skip='r', ao=False); s.box('iron', '#8d8fa0', -.127, -.1225, .348, .362, .044, .060, skip='r', ao=False)
                    for q in range(4): s.box('iron', '#14141d', -.1225, -.121, .135+q*.026, .147+q*.026, -.06, .06, skip='r', ao=False)
                    for y in (1.10, 2.00, 2.90): s.box('iron', '#4a4a5e', -.0925, -.09, y, y+.018, -e+k, e-k, skip='r', ao=False)
                    s.box('iron', '#14141d', -.0925, -.09, .60, 1.02, -.018, .018, skip='r', ao=False)
            for y in (.44,): s.box('iron', '#4a4a5e', -.119, .119, y, y+.02, -.119, .119, ao=False)
        return
    if kind == 'mars': return
    s.part('stand-1', (.3, 0, -.9)); milestone(s, {'desert': '#c4a98a', 'forest': '#a5a28f'}.get(kind, '#c4bcab'), kind == 'snow', {'plain': '12', 'coast': '7', 'alpine': '24', 'snow': '31', 'forest': '9', 'desert': '66'}[kind])
    if s.lod and kind not in ('desert', 'snow'): s.tuft((-.15, -.02, .1), .22, 8, 1, col='#64803a', tip='#9aa857'); s.tuft((.16, -.02, -.08), .18, 6, 2, col='#64803a', tip='#9aa857')
    if kind in ('plain', 'coast'): s.part('stand-2', (.55, 0, 1.1)); bench(s, -1, wood='#8f6c48' if kind == 'plain' else '#9a7d5c')
    if kind in ('alpine', 'forest'): s.part('stand-2', (.5, 0, 1.0)); log_seat(s, 1.40, .21, .27, 5, z=.2)
for nm, kd, mt in (('', 'plain', {}), ('-coast', 'coast', {}), ('-forest', 'forest', {}), ('-alpine', 'alpine', {}), ('-snow', 'snow', {}), ('-desert', 'desert', {'steel': WORN['steel']}), ('-mars', 'mars', {}), ('-neon', 'neon', {})): scene('scene-fingerpost'+nm, mt, seed='fingerpost', kind=kd)(fingerpost)

# ======================================================================= the coast
def lifebuoy(s, h=1.05):
    """A lifebuoy on its board under a little hood, facing the road: the ring's middle at y 1.34."""
    s.box('painted-post', '#e9e9e4', -.05, .05, -.3, 1.72, -.05, .05, b=.01, skip='d'); s.box('painted-planks-z', '#e9e9e4', -.075, -.045, .95, 1.73, -.39, .39, b=.008, ao=False)
    s.box('painted-planks-z', '#c23a33', -.22, .06, 1.735, 1.765, -.43, .43, b=.008, ao=False); 
    n, m = s.n(10, 24, 40), s.n(3, 7, 12); R, r = .275, .062
    was = getattr(s, 'whole', False); s.whole = True
    with s.push(((0, 0, 1), (-1, 0, 0), (0, -1, 0), (-.135, 1.34, 0))):     # the ring's axis (+y) towards the road
        P = lambda i, j: ((R+r*cos(2*pi*j/m))*cos(2*pi*i/n), r*.85*sin(2*pi*j/m), -(R+r*cos(2*pi*j/m))*sin(2*pi*i/n)); band = lambda i: (i*4/n+.12) % 1 < .24
        for w in (0, 1): s.add([[P(i, j), P(i+1, j), P(i+1, j+1), P(i, j+1)] for i in range(n) for j in range(m) if band(i) == bool(w)], 'enamel', '#efede6' if w else '#d9502c', crease=60, ao=False, vary=.02)
        if s.lod: s.tube('rope', '#d8d0bc', [((R+.075+.03*abs(sin(2*a)))*cos(a), .012, -(R+.075+.03*abs(sin(2*a)))*sin(a)) for a in [2*pi*i/s.n(8, 24, 32) for i in range(s.n(8, 24, 32))]], .009, s.n(3, 4, 6), closed=True, ao=False)
    s.whole = was
    if s.lod: s.box('steel', '#8d9296', -.15, -.07, 1.60, 1.63, -.03, .03, ao=False)
@scene('scene-coast-sign', {**WEATHERED})
def coast_sign(s):
    s.whole = True; s.main(); signpost(s, 'painted-post', '#eeeeea', 2.42, .14, cap='#33607f')
    arrow(s, (-.017, -.07), (-.255, -1.13), 2.10, .19, tip='#33607f', words='CLIFF PATH', ink='#26303c'); arrow(s, (-.02, .07), (-.36, 1.12), 1.85, .19, tip='#33607f', words='THE COVE', ink='#26303c')
    c = '#85705a'
    for a, b in ((-1.86, 0), (0, 1.86)):
        for y in (.50, 1.0): rail(s, 'timber', c, (1.2, y, a), (1.2, y+.01, b), .10, .045)
    if s.lod: s.tuft((-.10, -.02, .06), .30, 9, 1, col='#7d8a4a', tip='#c2b77a'); s.tuft((.10, -.02, -.10), .26, 7, 2, col='#7d8a4a', tip='#c2b77a')
    for i, z in ((1, -1.8), (2, 1.8)): s.part(f'stand-{i}', (1.2, 0, z)); round_post(s, 'timber', c, 0, 0, .075, -.25, 1.22); s.tuft((.07, -.02, .05), .30, 9, i+4, col='#7d8a4a', tip='#c2b77a')
    s.part('stand-3', (1.2, 0, 0))      # the stile: a step through the rails and a post to hold
    s.box('timber-x', c, -.65, .65, .40, .455, -.15, .15, b=.010); round_post(s, 'timber', c, 0, -.21, .055, -.25, 1.85)
    for x in (-.42, .42): s.box('timber-post', c, x-.055, x+.055, -.2, .40, -.09, .09, b=.01, skip='du')
    s.part('stand-4', (-.6, 0, 1.5)); milestone(s, '#b8b0a0', w=.22, d=.17, h=.52); s.add([[(-.175, .30, -.10), (-.1746, .30, .10), (-.1746, .36, .10), (-.175, .36, -.10)]], 'plain', '#d9b13c', ao=False) if False else None
    if s.lod: 
        with s.push((0, 0, 0), yaw=90): text(s, 'plain', '#d8b23a', '>', -.1735, .22, 0, .16, w=.2)
        s.tuft((-.2, -.02, .15), .25, 8, 9, col='#7d8a4a', tip='#c2b77a')
@scene('scene-bridgehead', {})
def bridgehead(s):
    s.part('stand-1', (.6, 0, 0)); bench(s, 1, iron='#2b2d31')
    s.part('stand-2', (-.4, 0, -2.2)); lifebuoy(s)
    for i, z in ((3, 1.8), (4, 2.9)):       # mooring posts in cast iron
        s.part(f'stand-{i}', (-.6, 0, z)); n = s.n(7, 18, 30); s.lathe('iron', '#2b2d31', [(.235, -.15), (.235, .03), (.215, .06), (.165, .09), (.15, .16), (.145, .42), (.155, .47), (.20, .52), (.235, .57), (.24, .62), (.215, .67), (.13, .70), (.001, .71)] if s.lod else [(.22, -.1), (.15, .1), (.15, .45), (.235, .6), (.001, .71)], n, crease=45, top=False)
        if s.lod and i == 3: 
            for k in range(3): s.ring('rope', '#b9a57c', .165, .018, s.n(8, 16, 24), 5) if False else s.tube('rope', '#b9a57c', [(.168*cos(a), .17+k*.036, -.168*sin(a)) for a in [2*pi*j/16 for j in range(16)]], .018, s.n(3, 5, 8), closed=True, ao=False)
    s.part('stand-5', (1.5, 0, 1.6)); g = '#366346'       # the angler's box, its tray and strap; a rod on its rest
    s.box('painted-planks-x', g, -.28, .28, .02, .24, -.18, .18, b=.012); s.box('painted-planks-x', '#2c5139', -.29, .29, .245, .31, -.19, .19, b=.014)
    if s.lod:
        for x in (-.15, .15): s.box('steel', '#a9adb0', x-.02, x+.02, .20, .28, -.20, -.18, b=.004)
        s.tube('iron', '#26282b', [(-.10, .31, 0), (-.08, .355, 0), (.08, .355, 0), (.10, .31, 0)], .010, 5)
    a, b = (.28, -.03, .28), (.92, 2.23, 1.62); s.tube('iron', '#2b2c30', [a, mix(a, b, .5), mix(a, b, .8), add(b, (.05, -.05, .10))], [.013, .009, .006, .003], s.n(3, 6, 8), ao=False)
    if s.lod:
        s.tube('timber', '#b0885a', [mix(a, b, .06), mix(a, b, .20)], .018, 8, ao=False); q = mix(a, b, .23); s.cyl('steel', '#9ea3a7', (q[0]-.03, q[1]-.05, q[2]), (q[0]+.03, q[1]-.05, q[2]), .036, n=12); s.tube('steel', '#7b8084', [(q[0]+.03, q[1]-.05, q[2]), (q[0]+.06, q[1]-.05, q[2]), (q[0]+.06, q[1]-.09, q[2])], .006, 5)
        for t in (.45, .62, .78, .9): p = mix(a, b, t); s.tube('steel', '#b9bdc0', [(p[0]+.012*cos(u), p[1]-.018+.012*sin(u), p[2]) for u in [2*pi*i/6 for i in range(6)]], .002, 3, closed=True, ao=False)
        p = mix(a, b, .36); s.tube('steel', '#7b8084', [(p[0], -.1, p[2]), (p[0], p[1]-.05, p[2])], .008, 5); s.tube('steel', '#7b8084', [(p[0], p[1]+.02, p[2]-.05), (p[0], p[1]-.05, p[2]), (p[0], p[1]+.02, p[2]+.05)], .008, 5)
    s.part('stand-6', (1.4, 0, 2.4)); bucket(s, 'enamel', '#5a6d82', .36, .17, '#39444f'); s.cyl('water', '#4e6b73', (0, .20, 0), (0, .24, 0), .142, n=s.n(5, 12, 20), caps='u') if s.lod else None

def parasol(s, cols, seed, r=1.30, tilt=5):
    """A beach umbrella leaning on its pole: eight cloth panels that sag between their ribs, a scalloped valance."""
    top, eave = 2.23, 1.75; N = 8; k, m = s.n(1, 4, 8), s.n(1, 4, 8); al = math.radians(tilt)
    with s.push((0, 0, 0), roll=-tilt):
        s.cyl('painted-planks', '#e9e6dc', (0, -.15, 0), (0, top+.04, 0), .024, n=s.n(4, 8, 14), caps='u'); s.lathe('enamel', '#e9e6dc', [(.03, top+.01), (.03, top+.05), (.012, top+.08), (.001, top+.10)], s.n(4, 8, 12), top=False, ao=False)
        def P(i, u, v):
            a = 2*pi*(i+u)/N; e = 4*u*(1-u); q = v*r*(1-.045*e*v); return (q*cos(a), top-(top-eave)*(v**1.35)-(.035*e*v if s.lod else 0), -q*sin(a))
        for w in (0, 1):
            F = [[P(i, a/k, b/m), P(i, a/k, (b+1)/m), P(i, (a+1)/k, (b+1)/m), P(i, (a+1)/k, b/m)] for i in range(N) if i % 2 == w for a in range(k) for b in range(m)]
            s.add(F, 'cloth', cols[w], crease=25, ao=False, vary=.02, tone=lambda q, n, c: tuple(x*lerp(1.04, .92, clamp((top-q[1])/.5)) for x in c))
            G = [[P(i, a/k, 1), add(P(i, a/k, 1), (0, -.10-.05*sin(pi*a/k), 0)), add(P(i, (a+1)/k, 1), (0, -.10-.05*sin(pi*(a+1)/k), 0)), P(i, (a+1)/k, 1)] for i in range(N) if i % 2 == w for a in range(k)]
            s.add(G, 'cloth', tuple(c*.92 for c in rgb(cols[w])), ao=False, vary=.02) if s.lod else None
        if s.lod:
            s.cyl('enamel', '#d8d4c8', (0, 1.62, 0), (0, 1.70, 0), .034, n=8)
            for i in range(N): p = P(i, 0, .52); s.tube('steel', '#c9ccce', [(0, 1.66, 0), add(p, (0, -.02, 0))], .006, 3, caps=False, ao=False); s.tube('steel', '#c9ccce', [add(P(i, 0, j/3), (0, -.012, 0)) for j in range(1, 4)], .006, 3, caps=False, ao=False)
def towel(s, x, z, w, L, yaw, cols, seed=0):
    nu, nv = s.n(1, 6, 12), s.n(5, 15, 30)
    with s.push((x, 0, z), yaw=yaw):
        f = lambda u, v: (lerp(-w/2, w/2, u)+.02*sin(v*5+seed), .035+(.018*noise((u*2+seed, v*4, 0), 1.6, seed)+.014 if s.lod else .01), lerp(L/2, -L/2, v)+.02*sin(u*4))
        P = [[f(i/nu, j/nv) for j in range(nv+1)] for i in range(nu+1)]
        for c in range(len(set(cols))):
            cc = sorted(set(cols), key=cols.index)[c]; s.add([[P[i][j], P[i+1][j], P[i+1][j+1], P[i][j+1]] for i in range(nu) for j in range(nv) if cols[j*len(cols)//nv] == cc], 'cloth', cc, crease=40, ao=False, vary=.03)
        E = [[P[i][0] for i in range(nu+1)], [P[nu][j] for j in range(nv+1)], [P[i][nv] for i in range(nu, -1, -1)], [P[0][j] for j in range(nv, -1, -1)]]
        s.add([[(a[0], 0, a[2]), (b[0], 0, b[2]), b, a] for e in E for a, b in zip(e, e[1:])], 'cloth', cols[0], ao=False)
def coolbox(s, x, z, yaw, col='#2e7fb8'):
    with s.push((x, 0, z), yaw=yaw):
        s.box('enamel', col, -.26, .26, .0, .27, -.17, .17, b=.03, skip='d', taper=-.012); s.box('enamel', '#eeeeea', -.285, .285, .27, .345, -.195, .195, b=.028, ao=False)
        if s.lod: s.tube('enamel', '#eeeeea', [(-.285, .24, .05), (-.30, .36, .03), (-.27, .40, 0), (.27, .40, 0), (.30, .36, .03), (.285, .24, .05)], .013, s.n(3, 6, 9), ao=False)
def surfboard(s, col, stripe, yaw=0, lean=6):
    """A longboard stood tail-down in the sand, its deck to the road: rocker, soft rails, a stringer, a band, three fins."""
    n, m = s.n(5, 16, 30), s.n(2, 5, 9); H = 2.32
    def out(v): return .255*max(0, sin(pi*clamp(v*.93+.055)))**.62*(1 if v < .55 else lerp(1, .90, (v-.55)/.45))
    with s.push((0, -.20, 0), yaw=yaw, roll=lean):
        for g in (-1, 1):
            def P(i, j): v = i/n; w = out(v) if 0 < i < n else .012; a = -1+2*j/m; e = (1-a*a)**.5; ro = .16*(v-.42)**2*2.0*(1 if v > .42 else .5); return (g*(.036*(sin(pi*clamp(v*.96+.02))**.5)*e)+ro, v*H, w*(sin(a*pi/2) if m > 2 else a))
            for band in (0, 1):
                F = [[P(i, j), P(i, j+1), P(i+1, j+1), P(i+1, j)] for i in range(n) for j in range(m) if (.60 < (i+.5)/n < .78) == bool(band)]; s.add(F if g < 0 else [f[::-1] for f in F], 'enamel', stripe if band else col, crease=50, ao=False, vary=.015)
            if g < 0 and s.lod: s.tube('timber-post', '#8a6a48', [add(P(i, m//2), (.0, 0, 0)) if m % 2 == 0 else mix(P(i, m//2), P(i, m//2+1), .5) for i in range(1, n)], .005, 3, ao=False)
@scene('scene-beach-day', {'painted-planks': look('painted-planks', 1.6, .55)})
def beach_day(s):
    s.main(); Z = [-1.5, -.3, .9, 2.1]; cols = ['#c9463c', '#eeebe2', '#c9463c']      # the windbreak: cloth bellied between its poles
    for i in range(3):
        n = s.n(1, 7, 14); f = lambda u, v: (-7.5+(-.16*4*u*(1-u)*(.4+.6*v) if s.lod else 0), lerp(.06, 1.18, v)+(.03*noise((u*3+i, v*2, 0), 1, 2)-.05*4*u*(1-u)*(1 if v > .5 else -.5) if s.lod else 0), lerp(Z[i], Z[i+1], u)); k = 3
        for j, c in enumerate((cols[i], '#2f6f9f' if i == 1 else '#eeebe2', cols[i])): s.sheet('drape-cloth', c, lambda u, v: f(u, lerp((0, .36, .62)[j], (.36, .62, 1)[j], v)), n, s.n(1, 2, 4), crease=50, ao=False, vary=.02)
    # -- the lifeguard's chair
    s.part('stand-1', (3, 0, 0)); w = '#ebe8de'; K = dict(b=.008, ao=False)
    for x in (-1, 1):
        for z in (-1, 1): s.beam('painted-planks', w, (x*.88, -.12, z*.74), (x*.46, 2.30, z*.47), .085, b=.012)
        s.beam('painted-planks', w, (x*.755, .62, -.66), (x*.755, .62, .66), .05, .08, ao=False); s.beam('painted-planks', w, (x*.60, 1.50, -.56), (x*.60, 1.50, .56), .05, .08, ao=False)
        if s.lod: s.beam('painted-planks', w, (x*.76, .60, -.62), (x*.60, 1.52, .55), .03, .07, ao=False)
    for z in (-1, 1): s.beam('painted-planks', w, (-.70, .92, z*.64), (.70, .92, z*.64), .05, .08, ao=False); s.beam('painted-planks', w, (-.72, .85, z*.655), (.50, 2.05, z*.50), .03, .07, ao=False) if s.lod else None
    for i in range(s.n(1, 6, 6)): q = 1.16/s.n(1, 6, 6); s.box('painted-planks-z', w, -.58+i*q+.006*s.n(0, 1), -.58+(i+1)*q-.006*s.n(0, 1), 2.30, 2.345, -.62, .62, b=-.006, ao=False)
    s.box('painted-planks-z', '#c9463c', -.60, .60, 2.22, 2.30, -.60, .60, skip='u', ao=False, b=.01)
    for x in (-.52, .52):       # posts to the canopy, arm rails
        for z in (-.55, .55): s.box('painted-planks', w, x-.03, x+.03, 2.34, 3.70, z-.03, z+.03, ao=False, skip='du')
    for z in (-.55, .55): s.box('painted-planks-x', w, -.52, .52, 2.78, 2.84, z-.035, z+.035, ao=False)
    for i in range(s.n(1, 5, 5)): s.box('painted-planks-z', w, .46, .50, 2.52+i*.15, 2.52+(i+.85 if s.lod else 5)*.15, -.52, .52, ao=False, b=-.006)      # its back, away from the road
    s.box('painted-planks-z', w, -.02, .46, 2.72, 2.76, -.5, .5, ao=False, b=.008); 
    for z in (-.4, .4): s.box('painted-planks', w, .0, .05, 2.34, 2.72, z-.03, z+.03, skip='du', ao=False)
    def can(u, v): a, b = lerp(-.78, .78, u), lerp(.80, -.80, v); return (a, 3.93-.20*max(abs(a)/.78, abs(b)/.80)**1.3-(.03*sin(pi*u)*sin(pi*v) if s.lod else 0), b)
    m = s.n(2, 8, 16); P = [[can(i/m, j/m) for j in range(m+1)] for i in range(m+1)]
    for c in (0, 1): s.add([[P[i][j], P[i+1][j], P[i+1][j+1], P[i][j+1]] for i in range(m) for j in range(m) if (j*4//m) % 2 == c], 'cloth', ('#d8493a', '#e8b93a')[c], crease=35, ao=False, vary=.02)
    if s.lod: E = [P[i][0] for i in range(m+1)], [P[m][j] for j in range(m+1)], [P[i][m] for i in range(m, -1, -1)], [P[0][j] for j in range(m, -1, -1)]; s.add([[sub(a, (0, .12, 0)), sub(b, (0, .12, 0)), b, a] for e in E for a, b in zip(e, e[1:])], 'cloth', '#d8493a', ao=False)
    for g in (-1, 1): s.beam('painted-planks', w, (-1.36, -.02, g*.32), (-.60, 2.62, g*.32), .05, .07, b=.008, ao=False)
    for i in range(s.n(3, 6, 6)): t = (i+1)/s.n(4, 7, 7); p = mix((-1.36, -.02, 0), (-.60, 2.62, 0), t*.94); s.box('painted-planks-z', w, p[0]-.05, p[0]+.05, p[1]-.018, p[1]+.018, -.31, .31, ao=False, b=-.006)
    with s.push((-.62, 2.52, .52), roll=8): 
        k = s.n(4, 10, 18); s.lathe('enamel', '#e0702a', [(.001, -.30), (.05, -.27), (.075, -.18), (.075, .18), (.05, .27), (.001, .30)], k, top=False, ao=False, crease=50)     # the torpedo buoy hung on the rail
        s.tube('rope', '#e9e6dc', [(0, .28, 0), (.05, .36, .02), (.10, .30, .02)], .008, 4, ao=False) if s.lod else None
    s.cyl('painted-planks', w, (.70, 0, -.90), (.70, 4.60, -.90), .032, .024, n=s.n(4, 8, 14), caps='u'); wv = lambda u, v: .10*sin(u*7+v)*u if s.lod else 0
    for y0, y1, c in ((3.80, 4.15, '#e8b93a'), (4.15, 4.50, '#cc3f33')): s.sheet('cloth', c, lambda u, v: (.70+wv(u, v), lerp(y0, y1, v)-.08*u*u, -.92-.88*u), s.n(1, 8, 18), s.n(1, 2, 4), crease=60, ao=False, vary=.02)
    # -- parasols, towels and cool boxes
    s.part('stand-2', (-3.97, 0, -4.534)); parasol(s, ('#d4524a', '#f0ede4'), 1); towel(s, .68, .5, .92, 1.86, -14, ['#efe9d8', '#d4524a', '#efe9d8', '#efe9d8', '#efe9d8', '#efe9d8', '#d4524a', '#efe9d8'], 1)
    s.part('stand-3', (-2.33, 0, 4.806)); parasol(s, ('#f0ede4', '#d4524a'), 2); towel(s, .70, .5, .90, 1.82, -8, ['#2f86bd', '#f0ede4', '#2f86bd', '#2f86bd', '#f0ede4', '#2f86bd', '#2f86bd', '#f0ede4', '#2f86bd'], 2); coolbox(s, -.80, -.40, 14)
    s.part('stand-4', (-5.434, 0, .87)); parasol(s, ('#e59a35', '#edc35a'), 3); towel(s, .64, .5, .92, 1.84, 20, ['#3f9c78', '#3f9c78', '#d9e2c4', '#3f9c78', '#3f9c78'], 3)
    s.part('stand-5', (1.222, 0, -6.534)); parasol(s, ('#e88ba4', '#f4ece4'), 4); towel(s, .70, .5, .90, 1.82, -8, ['#f0ede4', '#e8b93a', '#f0ede4', '#f0ede4', '#e8b93a', '#f0ede4'], 4); coolbox(s, -.80, -.40, 14, '#c9463c')
    for i, z in enumerate(Z): s.part(f'stand-{i+6}', (-7.5, 0, z)); s.cyl('timber', '#c8a66a', (.012, -.2, 0), (.012, 1.34, 0), .022, .018, n=s.n(4, 7, 12), caps='u')
    s.part('stand-10', (5.5, 0, 4)); surfboard(s, '#ecd277', '#d86a3a', 4, 7)
    s.part('stand-11', (6.2, 0, 4.5)); surfboard(s, '#4aa588', '#f0ede4', -6, 8)
    s.part('stand-12', (-7.5, 0, 5)); lifebuoy(s)
    s.part('stand-13', (1.4, 0, 2.6)); sand = '#cbb488'; k = s.n(6, 14, 26); wob = lambda a, y, r: r*(1+.05*noise((cos(a)*3, y*6, sin(a)*3), 1, 3))     # a sandcastle: four turrets round a keep
    s.lathe('sand', sand, [(.62, -.04), (.50, .03), (.42, .06), (.38, .16), (.36, .20)], k, wob=wob, crease=40)
    def tower(x, z, r, h, y=.10):
        with s.push((x, y, z)):
            s.lathe('sand', sand, [(r*1.12, 0), (r*.92, h)], s.n(5, 10, 18), crease=50, ao=False)
            if s.lod:
                for i in range(6): a = 2*pi*i/6; s.box('sand', sand, *sorted((r*.86*cos(a)-r*.16, r*.86*cos(a)+r*.16)), h-.002, h+r*.32, *sorted((r*.78*sin(a)-r*.16, r*.78*sin(a)+r*.16)), skip='d', ao=False)
    for x in (-.24, .24):
        for z in (-.24, .24): tower(x, z, .10, .22)
    tower(0, 0, .15, .34, .18)
    if s.lod: s.cyl('timber', '#b08a58', (0, .50, 0), (0, .74, 0), .005, n=4); s.sheet('cloth', '#cc3f33', lambda u, v: (.12*u, .67+lerp(-.03, .05, v)*(1-u*.8), .012*sin(u*6)), 4, 1, ao=False)
    with s.push((.62, .0, .20)): 
        s.lathe('enamel', '#cc3f33', [(.085, 0), (.115, .19), (.122, .19), (.122, .205)], s.n(5, 12, 20), top=False); s.lathe('enamel', '#9a2c25', [(.122, .205), (.108, .19), (.08, .03), (.001, .03)], s.n(5, 12, 20), top=False)
        s.tube('enamel', '#f0ede4', [(.115*cos(a), .19-.09*sin(a)*-.4, .12*sin(a)) for a in [pi*i/7 for i in range(8)]], .005, 4, ao=False) if s.lod else None
LOOKS['sand'] = look('ground-sand', 1.5, .8); LOOKS['drape-sand'] = look('ground-sand-pebbly', 2.5)

def dinghy(s, L, W, D, hull, inner='#8a7a62', thwart='#94744e', stripe=None, strakes=4, oars=True, boot='#7a3a30', seed=0):
    """A clinker rowing boat, bow at -z, its keel's lowest point at y 0: lapped strakes, a transom, ribs, thwarts,
    a rubbing strake, rowlocks and oars laid along the thwarts."""
    n = s.n(4, 12, 18); st = s.n(3, strakes, strakes+1)
    def sec(t):         # t 0 bow, 1 stern: half breadth at the sheer, keel height, sheer height
        b = W/2*(sin(pi*clamp(t*.60+.0))**.75 if t < .84 else sin(pi*.504)**.75*lerp(1, .80, (t-.84)/.16)); b = max(b, .012); k = D*(.42*(1-t/.18)**2 if t < .18 else .10*((t-.7)/.3)**2 if t > .7 else 0); return b, k, D*(1+.26*(1-t)**2.2+.10*max(0, t-.6)**1.3)
    def P(i, j, m=0., lap=0.):     # j 0 keel to 1 sheer; m: set in by this much; lap: out
        t = i/n; b, k, h = sec(t); a = j*pi/2; x = b*(sin(a)**.72); y = k+(h-k)*(1-cos(a))**.92; z = (t-.5)*L-(0 if t > .1 else (.1-t)*.9*j*L*.12); x = max(.004, x-m+lap); return (x, y+m*.6, z)
    ln = s.n(1, 3, 3)
    for g in (1, -1):
        R = lambda f: f if g > 0 else [(-x, y, z) for x, y, z in reversed(f)]
        for j in range(st):
            a, b = j/st, (j+1)/st; c = boot if j == 0 and boot else (stripe if stripe and j == st-1 else hull); c = tuple(v*(1-.03*(j % 2)) for v in rgb(c)); lp = .012 if s.lod else 0; q = s.n(1, 1, 2)
            for r in range(q):
                a1, b1 = lerp(a, b, r/q), lerp(a, b, (r+1)/q); s.add([R([P(i, a1, 0, lp*(1-r/q)*(j > 0)), P(i, b1, 0, lp*(1-(r+1)/q)*(j > 0)), P(i+1, b1, 0, lp*(1-(r+1)/q)*(j > 0)), P(i+1, a1, 0, lp*(1-r/q)*(j > 0))]) for i in range(n)], 'painted-planks-z', c, crease=35, ao=False, vary=.02, tone=lambda p, m, k: tuple(v*lerp(.78, 1, clamp(p[1]/(D*.5))) for v in k))
            if j and s.lod: s.add([R([P(i, a), P(i, a, 0, lp), P(i+1, a, 0, lp), P(i+1, a)]) for i in range(n)], 'painted-planks-z', tuple(v*.55 for v in c), ao=False)
        s.add([R([P(i, .06+.94*j/ln, .03), P(i+1, .06+.94*j/ln, .03), P(i+1, .06+.94*(j+1)/ln, .03), P(i, .06+.94*(j+1)/ln, .03)]) for i in range(n) for j in range(ln)], 'timber-z', inner, crease=50, ao=False, tone=lambda p, m, k: tuple(v*lerp(.55, 1, clamp(p[1]/D)) for v in k))
        # gunwale
        G = [R([add(P(i, 1), (.025, .0, 0)), add(P(i, 1), (.025, .035, 0)), add(P(i+1, 1), (.025, .035, 0)), add(P(i+1, 1), (.025, 0, 0))]) for i in range(n)] + [R([add(P(i, 1), (.025, .035, 0)), add(P(i, 1, .05), (0, .005, 0)), add(P(i+1, 1, .05), (0, .005, 0)), add(P(i+1, 1), (.025, .035, 0))]) for i in range(n)] + [R([add(P(i, 1), (.025, 0, 0)), add(P(i+1, 1), (.025, 0, 0)), P(i+1, 1), P(i, 1)]) for i in range(n)]
        s.add(G if s.lod else G[:n*2], 'timber-z', thwart, crease=20, ao=False)
    q = [P(n, j/6) for j in range(7)]; Q = [(-x, y, z) for x, y, z in q]; e = .02; s.add([[*Q[::1], *q[::-1]][::-1]], 'painted-planks-x', hull, ao=False); s.add([[(x*.96, y, z-.03) for x, y, z in [*Q, *q[::-1]]]], 'timber-x', inner, ao=False)     # the transom
    if s.lod: s.box('timber-z', thwart, -.018, .018, -.03, .05, -.40*L, .49*L, ao=False, b=-.006)
    if s.lod or s.cull < 3: s.beam('timber', thwart, (0, sec(.12)[1]-.0, -.38*L), (0, sec(0)[2]+.03, -.5*L-.055*L-.01), .045, .05, side=(1, 0, 0), ao=False)
    for t in (.24, .52, .80):
        b, k, h = sec(t); y = D*.66; x = b*.93; z = (t-.5)*L; s.box('timber-x', thwart, -x, x, y, y+.028, z-.10, z+.10, ao=False, b=-.006, skip='' if s.lod else 'lrds')
        if s.lod: [s.box('timber-post', thwart, g*x*.8-.02, g*x*.8+.02, y-.14, y, z-.05, z+.05, ao=False, skip='u') for g in (-1, 1)]
    s.add([[(-sec(.5)[0]*.55, D*.17, -.24*L), (-sec(.5)[0]*.62, D*.17, .42*L), (sec(.5)[0]*.62, D*.17, .42*L), (sec(.5)[0]*.55, D*.17, -.24*L)]], 'timber-z', '#6f5b44', ao=False)
    if s.lod == 2:
        for i in range(2, n-1):
            for g in (1, -1): p = [P(i, .12+.88*j/5, .034) for j in range(6)]; s.tube('timber-post', thwart, [(g*x, y, z) for x, y, z in p], .012, 4, caps=False, ao=False)
    if s.lod:
        for g in (1, -1): p = P(round(n*.60), 1); s.tube('steel', '#8b9093', [(g*(p[0]-.02), p[1]+.02, p[2]), (g*(p[0]-.02), p[1]+.05, p[2]), (g*(p[0]-.02), p[1]+.07, p[2]-.03), (g*(p[0]-.02), p[1]+.12, p[2]-.035)], .009, 5, ao=False)
    if oars and s.lod:
        for g in (-1, 1):
            a, b = (g*.16, D*.72, .36*L), (g*.10, D*.80, -.30*L); s.cyl('timber', '#b9976a', a, b, .022, .019, n=s.n(3, 7, 12), ao=False); d = unit(sub(b, a)); e = add(b, mul(d, .52)); s.beam('timber', '#b9976a', b, e, .015, .13, side=(0, 1, 0), b=-.005, ao=False)
def crate_box(s, x0, x1, y0, h, z0, z1, col='#9b8058', slats=3, fill=None, seed=0):
    """A slatted fish box, open on top."""
    if s.lod == 0: s.box('planks', col, x0, x1, y0, y0+h, z0, z1, skip='d', cols={'u': fill or '#4a4a3c'}, ao=False); return
    R = random.Random(f'cr{seed}'); g = .012; hh = h/slats; C = lambda: tuple(clamp(v*R.uniform(.86, 1.1)) for v in rgb(col)); k = dict(ao=False, b=-.004)
    for i in range(slats):
        a, b = y0+i*hh+g/2, y0+(i+1)*hh-g/2; s.box('planks-z', C(), x0, x0+.014, a, b, z0, z1, **k); s.box('planks-z', C(), x1-.014, x1, a, b, z0, z1, **k); s.box('planks-x', C(), x0+.014, x1-.014, a, b, z0, z0+.014, **k); s.box('planks-x', C(), x0+.014, x1-.014, a, b, z1-.014, z1, **k)
    for x in (x0+.03, x1-.03):
        for z in (z0+.03, z1-.03): s.box('timber-post', C(), x-.016, x+.016, y0, y0+h-.005, z-.016, z+.016, ao=False, skip='d')
    s.box('planks-x', tuple(v*.6 for v in rgb(col)), x0+.014, x1-.014, y0+.01, y0+.03, z0+.014, z1-.014, skip='dlrns', ao=False)
    if fill: 
        n = s.n(2, 6, 12); s.sheet('net', fill, lambda u, v: (lerp(x0+.016, x1-.016, u), y0+h*.66+.05*noise((u*3+seed, v*3, 0), 1.3, seed)+.09*sin(pi*u)*sin(pi*v), lerp(z1-.016, z0+.016, v)), n, n, crease=40, ao=False, tone=lambda q, n_, c: tuple(v*(1+.3*noise(q, 14, 2)) for v in c))
LOOKS['petal'] = {'doubleSided': True}; LOOKS['net'] = look('knit', .5, 1.2); LOOKS['drape-net'] = {'doubleSided': True}
@scene('scene-fishers-beach', {**WEATHERED, 'steel': WORN['steel']})
def fishers_beach(s):
    # -- the net hung to dry: its rail and its meshes over the ground
    s.main(); A, B = (-6, 5.5), (1, 7.5); at = lambda t, y: (lerp(A[0], B[0], t), y, lerp(A[1], B[1], t)); top = lambda t: 2.12-.05*abs(sin(3*pi*t)); foot = lambda t: .50-.09*abs(sin(6*pi*t))*0
    for i in range(3): rail(s, 'timber', '#85705a', at(i/3-.004, 2.15), at((i+1)/3+.004, 2.15), .075, .075, segs=s.n(1, 2, 2))
    m = s.n(9, 26, 48); F, k = [], s.n(1, 3, 6); wd = (.030, .0065, .004)[s.lod]; H = 1.0*3/m*7.28/3; dn = unit((-(B[1]-A[1]), 0, B[0]-A[0]))
    q = lambda t, v: add(at(clamp(t), lerp(foot(t), top(t)-.03, v)), mul(dn, .05*sin(t*23)*(1-v)+.03*sin(t*51+v*3)*(1-v) if s.lod else 0)); run = 1.5/7.28
    for g in (-1, 1):
        for i in range(-int(run*m)-1, m+int(run*m)+2):
            P = []
            for j in range(k+1): t = i/m+g*run*(j/k-.5); P.append((t, j/k))
            for (t0, v0), (t1, v1) in zip(P, P[1:]):
                if min(t0, t1) < 0 and max(t0, t1) <= 0 or min(t0, t1) >= 1: continue
                if t0 < 0: v0 = lerp(v0, v1, (0-t0)/(t1-t0)); t0 = 0
                if t1 < 0: v1 = lerp(v0, v1, (0-t0)/(t1-t0)); t1 = 0
                if t0 > 1: v0 = lerp(v0, v1, (1-t0)/(t1-t0)); t0 = 1
                if t1 > 1: v1 = lerp(v0, v1, (1-t0)/(t1-t0)); t1 = 1
                a, b = q(t0, v0), q(t1, v1)
                if length(sub(a, b)) > .02: e = mul(unit(cross(sub(b, a), dn)), wd); F.append([sub(a, e), add(a, e), add(b, e), sub(b, e)])
    s.add(F, 'drape-net', '#35767c', ao=False, vary=.08)
    s.tube('drape-rope', '#c9b98f', [q(i/s.n(3, 18, 24), 0) for i in range(s.n(3, 18, 24)+1)], .010, s.n(3, 4, 6), ao=False)
    for g, z in ((1, -2.9), (-1, -2.6)): s.beam('drape-timber', '#a08558', (-5.42 if g > 0 else -4.68, -.02, z), (-4.68 if g > 0 else -5.42, .72, z), .07, ao=False)       # a trestle under the first boat's bow
    # -- the boats, hauled up and heeled on their bilges
    s.part('stand-1', (-4.5, 0, -3.5))
    with s.push((0, .02, 0), yaw=-5, roll=7): dinghy(s, 3.9, 1.48, .62, '#e6e0cf', stripe='#3c7a78', seed=1)
    s.part('stand-2', (-1, 0, 3))
    with s.push((0, .02, 0), yaw=79, roll=-8): dinghy(s, 3.45, 1.35, .58, '#dba93a', stripe='#eee8d8', boot='#38506a', seed=2)
    s.part('stand-3', (4.5, 0, -1))
    with s.push((0, .10, 0), yaw=128, roll=0): dinghy(s, 4.9, 1.85, .78, '#2f67a3', stripe='#eee8d8', boot='#8a3a30', strakes=5, seed=3)
    for a, b in (((.05, 1.42), (.36, .82)), ((1.38, -.20), (.78, -.48))): s.beam('timber', '#8a6a48', (a[0], -.1, a[1]), (b[0], .50, b[1]), .08, b=.01)       # shores either side
    for i, (x, z) in {4: (-6, 5.5), 5: (-3.666, 6.166), 8: (-1.334, 6.834), 11: (1, 7.5)}.items(): s.part(f'stand-{i}', (x, 0, z)); round_post(s, 'timber', '#85705a', 0, 0, .062, -.25, 2.24, lean=(.02, 0))
    for i, (x, z) in {6: (-5.416, 5.666), 7: (-4.25, 6), 9: (-3.084, 6.334), 10: (-1.916, 6.666), 12: (-.75, 7), 13: (.416, 7.334)}.items():      # floats along the foot rope
        s.part(f'stand-{i}', (x, 0, z)); n = s.n(3, 12, 20); s.lathe('enamel', '#dc6f2c', [(.03, .42), (.062, .44), (.078, .49), (.062, .54), (.03, .56)] if s.lod else [(.03, .42), (.085, .49), (.03, .56)], n, bottom=s.lod > 0, top=s.lod > 0, crease=60, ao=False); s.tube('drape-rope' if 0 else 'rope', '#c9b98f', [(0, .555, 0), (0, .59, 0)], .012, 4, ao=False) if s.lod else None
    # -- boxes, nets, buckets, fish boxes, the winch
    for i, (x, z, y) in {14: (-6.5, .38, 0), 15: (-6.5, 1.2, 0), 16: (-6.5, 2.02, 0), 17: (-6.45, .79, .44), 18: (-6.45, 1.61, .44)}.items():
        s.part(f'stand-{i}', (x, 0, z)); r = random.Random(i)
        with s.push((0, 0, 0), yaw=r.uniform(-3, 3)): crate_box(s, -.30, .30, y, .42, -.38, .38, '#a58a60', fill=('#3f6f6a', '#4a5f45', '#87663f')[i % 3], seed=i)
    for i, (x, z, c) in {19: (-5.75, .4, '#c9463c'), 20: (-5.65, .85, '#dcb23a'), 21: (-5.55, 1.3, '#e4e4df')}.items(): s.part(f'stand-{i}', (x, 0, z)); bucket(s, 'enamel', c, .34, .15, tuple(v*.45 for v in rgb(c)))
    s.part('stand-22', (-6.7, 0, 2.7)); s.cyl('rope', '#ac9464', (0, 0, 0), (0, .12, 0), .30, n=6, caps='u') if s.lod == 0 else coil(s, (0, 0, 0), .32, 6, .021, '#ac9464', 3)
    for i, (x, z, y, yaw) in {23: (1.8, -5.5, 0, 5), 24: (2.7, -5, 0, -14), 25: (1.8, -4.5, .40, 9)}.items():
        s.part(f'stand-{i}', (x, 0, z)); y0 = 0 if i != 25 else 0
        for q in ((0, .40) if i == 25 else (0,)):       # (the third is two high)
            with s.push((0, q, 0), yaw=yaw*(1 if q == 0 else -1.6)):
                s.box('enamel', '#3f82b2', -.36, .36, .0, .385, -.45, .45, b=.022, skip='d', taper=-.02, ao=(q == 0)); 
                if s.lod:
                    s.box('enamel', '#4a92c4', -.395, .395, .33, .385, -.485, .485, b=.012, ao=False)
                    for g in (-1, 1): s.box('enamel', '#234a66', -.12, .12, .22, .27, g*.452-.012, g*.452+.012, skip='', ao=False)
                    if q or i != 25: s.sheet('snow', '#dfe9ee', lambda u, v: (lerp(-.34, .34, u), .392+.05*sin(pi*u)*sin(pi*v)*(1+noise((u*5, v*5, i), 1, 1)), lerp(.43, -.43, v)), s.n(1, 7, 14), s.n(1, 7, 14), crease=20, ao=False)       # ice
    s.part('stand-26', (-7.5, 0, -6.5)); c = '#6a563f'; s.cull = 1 if s.lod == 0 else s.cull       # (its drum and cheeks are what it's known by, near or far)
    for z in (-.40, .40):       # the hauling winch: cheeks on a sledge, a drum of wire, a cranked handle and its cog
        s.prism('timber-post', c, [(-.36, .06), (.36, .06), (.14, .84), (-.14, .84)], z-.035, z+.035); s.lod and s.box('timber-x', c, -.48, .48, -.12, .08, z-.06, z+.06, b=.012)
    if s.lod: s.box('timber-z', c, -.40, -.30, .06, .16, -.38, .38); s.box('timber-z', c, .30, .40, .06, .16, -.38, .38)
    with s.push(((1, 0, 0), (0, 0, 1), (0, -1, 0), (0, .62, 0))):
        n = s.n(6, 16, 28); s.lathe('steel', '#6e7275', [(.05, -.36), (.23, -.35), (.23, -.32), (.14, -.31), (.15, -.2), (.145, 0), (.15, .2), (.14, .31), (.23, .32), (.23, .35), (.05, .36)] if s.lod else [(.18, -.35), (.18, .35)], n, bottom=s.lod > 0, top=s.lod > 0, crease=35, ao=False)
        if s.lod: s.cyl('steel', '#54585c', (0, -.46, 0), (0, .56, 0), .024, n=8)
    if s.lod: s.tube('iron', '#33353a', [(0, .62, .52), (.0, .62, .57), (.0, .98, .57), (0, .98, .60), (0, .98, .74)], .014, s.n(3, 6, 9), ao=False); s.cyl('timber-z', '#a88557', (0, .98, .60), (0, .98, .74), .021, n=8, ao=False); s.tube('steel', '#7c8083', [(.0, .47, .05), (.7, .02, .10), (1.5, .012, .30)], .008, 4, ao=False)

@scene('scene-groynes', {**WEATHERED, 'stone-dressed': look('stone-rustic', 3, .8)})
def groynes(s):
    s.main(); c = '#6a5846'; weed = '#4d6238'
    wet = lambda q, n, k: mix(mix(k, rgb('#33291f'), .55*clamp((.75-q[1])/.8)), rgb(weed), .75*clamp((.62-q[1])*1.2+.5*noise(q, 1.9, 4))*clamp((q[0]+9)/9))
    tops = [1.25, 1.08, .91, .74, .57]
    for gi, (z, mark) in enumerate(((-11, '#c9382f'), (0, '#2f8f4d'), (11, '#c9382f'))):
        R = random.Random(f'g{gi}')
        for i in range(5):
            x0, x1, t = -9+4*i, -5+4*i, tops[i]; nb = s.n(1, 5, 7)
            for j in range(nb):     # planks laid edgewise between the piles, some sprung, their joints dark
                a, b = lerp(-1.1, t, j/nb), lerp(-1.1, t, (j+1)/nb); d = R.uniform(-.014, .014); k = R.uniform(.86, 1.12); s.box('timber-x', tuple(v*k for v in rgb(c)), x0-.02, x1+.02, a+.006*s.n(0, 1), b-.006*s.n(0, 1), z-.055+d, z+.055+d, b=-.012, ao=False, tone=wet, skip='lr' if j else 'lrd')
            for g in ((1,) if i % 2 else (1, -1)):
                h = t+R.uniform(.26, .40); w = lambda a, y, r: r*(1+.09*noise((cos(a)+gi*3+i, y*1.2, sin(a)), 1.5, 3)); s.cyl('timber', c, (x0, -1.1, z+g*.20), (x0+R.uniform(-.04, .04), h, z+g*.20), .155, .135, n=s.n(5, 11, 18), caps='u', capcol='#8a7a64', wob=w, rings=s.n(1, 3, 6), ao=False, tone=wet)
                if s.lod: s.cyl('steel', '#6a4a3a', (x0, t-.22, z+g*.33), (x0, t-.22, z+g*.36), .035, n=6, ao=False)
            if s.lod:       # a waling along the back, boulders at the foot
                s.box('timber-x', tuple(v*.9 for v in rgb(c)), x0, x1, t-.34, t-.16, z+.057, z+.13, ao=False, tone=wet, b=-.012, skip='lr')
                for q in range(s.n(0, 1, 1)): s.rock('rock', '#7d7a72', (R.uniform(x0, x1), R.uniform(-.55, -.3)-.12*i*.3, z+R.choice((-1, 1))*R.uniform(.5, .8)), (R.uniform(.28, .5), R.uniform(.25, .42), R.uniform(.28, .45)), gi*50+i*7+q, sub_=(0, 1, 2), cuts=7, moss=(weed, .7))
        s.cyl('timber', c, (11, -1.1, z), (11, 2.32, z), .15, .13, n=s.n(5, 12, 20), caps='u', rings=s.n(1, 4, 6), ao=False, tone=wet); s.box('steel', '#3a3c40', 10.84, 11.16, 2.30, 2.34, z-.16, z+.16, ao=False)
        with s.push((11, 2.34, z)):
            n = s.n(6, 16, 28); s.lathe('enamel', mark, [(.24, 0), (.25, .02), (.25, .40), (.24, .42)] if mark == '#c9382f' else [(.26, 0), (.27, .02), (.02, .46), (.001, .47)], n, ao=False, bottom=True, crease=40)
            if s.lod: s.cyl('steel', '#8b9093', (0, .42, 0), (0, .50, 0), .05, n=10, ao=False); s.lathe('enamel', '#e6e2d4', [(.06, .50), (.06, .58), (.03, .61), (.001, .615)], 10, top=False, ao=False)
            if s.lod: s.tube('steel', '#5c4a40', [(-.16, -2.0, 0), (-.18, -1.98, 0), (-.18, -.05, 0), (-.16, -.03, 0)], .014, 4, ao=False)
    with s.push((-9.45, -.10, 5.5), yaw=78, roll=6): dinghy(s, 3.45, 1.35, .56, '#e2dcc9', stripe='#a5453a', seed=5)
    s.tube('rope', '#b9a57c', [(-9.0, .75, 10.82), (-9.35, .35, 9.4), (-9.9, .02, 7.6), (-10.9, .15, 6.3), (-11.25, .55, 5.95)], .014, s.n(3, 4, 6), ao=False)

# ======================================================================= the forest and the desert
def ribbon(xs, zs):
    def mid(x):         # a smooth middle line through the points (Catmull-Rom)
        i = max(0, min(len(xs)-2, int((x-xs[0])/(xs[1]-xs[0])))); t = (x-xs[i])/(xs[i+1]-xs[i]); a, b, c, d = zs[max(0, i-1)], zs[i], zs[i+1], zs[min(len(zs)-1, i+2)]
        return .5*(2*b+(c-a)*t+(2*a-5*b+4*c-d)*t*t+(3*b-a-3*c+d)*t**3)
    return mid
def toadstools(s, seed, big):
    """A troop of fly agarics: scarlet caps flecked white, on pale ringed stems."""
    R = random.Random(f'mush{seed}')
    for i in range(s.n(1, 4, 7)):
        a = R.uniform(0, 6.3); d = 0 if i == 0 else R.uniform(.10, .26); r = big*(1 if i == 0 else R.uniform(.45, .85)); h = r*R.uniform(1.5, 2.1); n = s.n(5, 7, 10)
        with s.push((d*cos(a), 0, d*sin(a)), roll=R.uniform(-8, 8), pitch=R.uniform(-8, 8)):
            s.lathe('plain', '#e6dfcc', [(r*.30, -.03), (r*.22, h*.25), (r*.17, h*.7), (r*.30, h*.72), (r*.16, h*.78), (r*.15, h)] if s.lod == 2 else [(r*.25, -.03), (r*.16, h)], s.n(3, 5, 10), top=False, ao=False)
            f = R.uniform(.35, .6); s.lathe('plain', '#eee6d2', [(r*.15, h*.99), (r*.96, h*.96)][::-1], n, top=False, ao=False); P = [(r*.96, h*.96), (r, h*1.0), (r*.86, h+r*f*.55), (r*.55, h+r*f*.88), (r*.22, h+r*f), (.001, h+r*f*1.02)]
            s.lathe('enamel', '#b92f24', P if s.lod == 2 else [P[0], P[2], P[3], P[5]] if s.lod else [P[0], P[2], P[5]], n, top=False, crease=70, ao=False, tone=lambda q, m, c: mix(c, rgb('#d8662f'), .5*clamp(1-m[1])))
            if s.lod:
                for j in range(s.n(0, 8, 16)):
                    u = R.uniform(0, 6.3); v = R.uniform(.1, .85); q = v*r*.95; y = h+r*f*(1-v*v)**.62*1.02; w = r*R.uniform(.05, .10); s.add([[(q*cos(u)+w*cos(b), y+w*.35+.003-w*.6*v*cos(b-u), q*sin(u)+w*sin(b)) for b in (4.7, 3.1, 1.6, 0)]], 'plain', '#f3eee0', ao=False)
@scene('scene-footbridge', {**WEATHERED, 'drape-bank': look('ground-soil', 2), 'drape-grass': look('ground-moss', 2)})
def footbridge(s):
    s.main(); X = [-8.6+2.2*i for i in range(9)]; mid = ribbon(X, [.6, -.23, -.85, -.70, .08, .79, .79, .07, -.71]); n = s.n(8, 32, 48)
    xs = [lerp(-8.6, 9, i/n) for i in range(n+1)]; j = lambda x, k: .10*noise((x, k*9, 0), .9, 3)+.04*noise((x, k*9, 0), 3, 5) if s.lod else 0
    # across: turf, an earth bank down to the water, the water, and up again
    def L(x, k): m = mid(x); return {0: (x, -.02, m-1.75+j(x, 1)*2), 1: (x, .16+j(x, 2)*.4, m-1.22+j(x, 1)), 2: (x, .055, m-.80+j(x, 3)), 3: (x, .055, m+.80+j(x, 4)), 4: (x, .16+j(x, 5)*.4, m+1.22+j(x, 6)), 5: (x, -.02, m+1.75+j(x, 6)*2)}[k]
    strip = lambda a, b: [[L(xs[i], b), L(xs[i+1], b), L(xs[i+1], a), L(xs[i], a)] for i in range(n)]
    s.add(strip(0, 1)+strip(4, 5), 'drape-grass', '#6b7f42', crease=60, ao=False, vary=.10); s.add(strip(1, 2)+strip(3, 4), 'drape-bank', '#5d4a36', crease=60, ao=False, vary=.10, tone=lambda q, m, c: tuple(v*lerp(.6, 1, clamp((q[1]-.05)/.12)) for v in c))
    w = s.n(1, 6, 8); W = lambda i, k: (lambda a, b: (a[0], .07+(.010*noise((a[0]*1.2, k*.9, 1), 1.6, 8) if 0 < k < w and s.lod else 0), lerp(a[2], b[2], k/w)))(L(xs[i], 2), L(xs[i], 3))
    def water(q, m, c): v = noise((q[0]*.8, 0, q[2]*3.5), 1, 6); f = clamp((abs(q[2]-mid(q[0]))-.50)/.34); return mix(mix(c, rgb('#7d989c'), clamp(v*.9)*.35), rgb('#4b4a38'), f*.5)
    s.add([[W(i, k), W(i, k+1), W(i+1, k+1), W(i+1, k)] for i in range(n) for k in range(w)], 'drape', '#46606a', crease=60, ao=False, vary=.04, tone=water)
    if s.lod:
        R = random.Random('reeds')
        for i in range(16): x = R.uniform(-7.6, 8.6); g = R.choice((-1, 1)); s.tuft((x, .08, mid(x)+g*R.uniform(1.0, 1.35)), R.uniform(.24, .46), 8, 30+i, col='#55702f', tip='#95a553', mat='drape-blades', w=.010) if abs(x-2) > 1 else None
    S = {1: (-6.834, -1.54), 2: (.766, 1.29), 3: (2.034, 1.906), 4: (7.05, -1.268), 5: (-7.724, -1.018), 6: (5.902, -.952), 7: (4.402, -.592), 8: (-6.94, -1.024), 9: (-3.124, .33)}; Z = {1: (.33, .20, .36), 2: (.38, .28, .42), 3: (.36, .30, .44), 4: (.42, .28, .52), 5: (.36, .24, .40), 6: (.30, .21, .30), 7: (.46, .30, .46), 8: (.30, .18, .34), 9: (.48, .42, .56)}
    for i, (x, z) in S.items():
        s.part(f'stand-{i}', (x, 0, z)); s.rock('rock', '#8d8b85', (0, .0, 0), tuple(v*1.12 for v in Z[i]), 100+i, moss=('#5f7a3c', .9 if i in (1, 2, 7) else .35), sub_=(1, 2, 3) if i in (2, 7) else (0, 1, 2))
        if s.lod == 2: s.rock('rock', '#827f78', (Z[i][0]*1.1, -.02, Z[i][2]*.5), tuple(v*.42 for v in Z[i]), 140+i, sub_=(0, 1, 2), cuts=6)
    # -- the culvert it comes out of: a coursed headwall with an arched mouth
    s.part('stand-10', (-9, 0, .71)); a = s.n(3, 8, 14); r = .52; y = .06; st = '#a09c91'; arch = [(-r, -.5), (-r, y)]+[(-r*cos(pi*i/a), y+r*sin(pi*i/a)) for i in range(1, a)]+[(r, y), (r, -.5)]; w = 1.6; T = .92
    f = lambda P, x: [(x, v, u) for u, v in P]; F = []; m = len(arch)      # the face round the mouth, as a fan to the wall's edge
    edge = [(-w, -.5), (-w, y)]+[(lerp(-w, w, i/a), T) for i in range(1, a)]+[(w, y), (w, -.5)]
    for x, g in ((.25, 1),): F += [[(x, *arch[i][::-1]), (x, *edge[i][::-1]), (x, *edge[i+1][::-1]), (x, *arch[i+1][::-1])] for i in range(m-1)]
    F = [q if newell(q)[0] > 0 else q[::-1] for q in F]; s.add(F, 'stone-dressed', st); s.add([[(.25, T, -w), (.25, T, w), (-.25, T, w), (-.25, T, -w)]][::1], 'stone-dressed', st); s.add([[(-.25, -.5, -w), (-.25, -.5, w), (-.25, T, w), (-.25, T, -w)], [(-.25, -.5, w), (.25, -.5, w), (.25, T, w), (-.25, T, w)], [(.25, -.5, -w), (-.25, -.5, -w), (-.25, T, -w), (.25, T, -w)], [(.25, y, w), (.25, T, w), (.25, T, lerp(-w, w, (a-1)/a))], [(.25, y, -w), (.25, T, lerp(-w, w, 1/a)), (.25, T, -w)]], 'stone-dressed', st)
    q = [[(.25, *arch[i][::-1]), (.25, *arch[i+1][::-1]), (-.20, *arch[i+1][::-1]), (-.20, *arch[i][::-1])] for i in range(m-1)]; q = [k if dot(newell(k), sub((0, y, 0), mul(add(k[0], k[1]), .5))) > 0 else k[::-1] for k in q]; s.add(q, 'stone-dressed', '#6d6a62', ao=False); s.add([[(-.20, v, u) for u, v in arch][::-1] if newell([(-.20, v, u) for u, v in arch])[0] < 0 else [(-.20, v, u) for u, v in arch]], 'plain', '#14171a', ao=False)
    if s.lod:       # voussoirs, and a mossy coping in slabs
        for i in range(9): a0 = pi*(i+.5)/9; s.push((.25, y, 0)); s.m = compose(s.m, ((1, 0, 0), (0, sin(a0), -cos(a0)), (0, cos(a0), sin(a0)), (0, 0, 0))); s.box('granite', '#b0ab9e', -.05, .035, r-.01, r+(.24 if i == 4 else .19), -.085, .085, b=.012, ao=False); s.m = s.stack.pop()
        for i in range(5): u = -w-.06+i*(2*w+.12)/5; s.box('granite', '#a8a498', -.31, .31, T, T+.10, u+.004, u+(2*w+.12)/5-.004, b=.016, ao=False, tone=lambda q, m_, c: mix(c, rgb('#5f7a3c'), clamp(m_[1]*.8*noise(q, 1.8, 2)+.15*m_[1])))
    else: s.box('stone-dressed', st, -.31, .31, T, T+.1, -w-.06, w+.06, skip='d', ao=False)
    # -- the bridge: two trunks, planks across, posts and rails
    s.part('stand-11', (2, 0, .704)); c = '#8a7052'; r = .125
    for x in (-.46, .44): s.cyl('logs-z', '#6f583f', (x, .39, -2.72), (x, .39, 2.72), r, r*.92, n=s.n(6, 12, 20), capmat='timber-x', capcol='#a88b62', ao=False, wob=(lambda a, y, q: q*(1+.06*noise((cos(a), y, sin(a)), 1.3, 2))) if s.lod else None, rings=s.n(1, 3, 8))
    N = s.n(1, 22, 22); R = random.Random('deck')
    for i in range(N): k = R.uniform(.84, 1.12); g = .006*s.n(0, 1); a, b = -2.6+5.2*i/N, -2.6+5.2*(i+1)/N; e = R.uniform(-.02, .02); s.box('timber-x', tuple(clamp(v*k) for v in rgb(c)), -.64+e, .64+e, .505, .555, a+g, b-g, b=-.006, ao=False)
    for z in (-2.45, 2.45): s.box('granite', '#96928a', -.72, .72, -.3, .28, z-.16, z+.16, b=.02, skip='d')
    for x in (-.61, .61):
        for z in (-2.35, 0, 2.35): s.box('timber-post', c, x-.045, x+.045, .30, 1.62, z-.045, z+.045, b=.008, ao=False); s.beam('timber', c, (x*1.0, 1.15, z), (x*1.0, .57, z+(.42 if z <= 0 else -.42)), .035, .06, ends='du', ao=False) if s.lod else None
        s.box('timber-z', c, x-.055, x+.055, 1.62, 1.67, -2.52, 2.52, b=.01, ao=False); s.box('timber-z', c, x-.02, x+.02, 1.10, 1.19, -2.48, 2.48, b=-.008, ao=False)
    for i, (x, z) in {12: (2.04, -2.696), 13: (1.87, -3.696), 14: (2.102, -4.696), 15: (1.81, 4.104), 16: (1.914, 5.104), 17: (2.156, 6.104)}.items(): s.part(f'stand-{i}', (x, 0, z)); s.rock('rock', '#8e8b86', (0, -.02, 0), (.46, .13, .40), 160+i, sub_=(0, 1, 2), flat=.055, moss=('#5f7a3c', .3))
    for i, (x, z, r) in {18: (-4.896, 4.278, .055), 19: (-6.412, 3.688, .10), 20: (-3.44, 3.174, .09), 21: (-4.558, 2.27, .085)}.items(): s.part(f'stand-{i}', (x, 0, z)); toadstools(s, i, r)
LOOKS['drape-blades'] = {'doubleSided': True}; EXTRA['scene-footbridge']['drape'] = {'roughness': .15}

def sagebrush(s, r, h, seed, col='#7f8c66', tip='#aab28c', wood='#6b5a48'):
    """A grey desert bush: crooked stems and sprays of small leaves."""
    R = random.Random(f'sage{seed}'); F, T = [], []
    for i in range(s.n(5, 12, 20)):
        a = R.uniform(0, 6.3); q = R.uniform(.35, .95)*r; y = h*R.uniform(.55, .95)*(1-.35*(q/r)**2); P = [(0, -.05, 0), (q*.35*cos(a+.3), y*.55, q*.35*sin(a+.3)), (q*cos(a), y, q*sin(a))]; T.append(P)
        if s.lod == 0:
            w = r*.36; F += [[(P[2][0]+w*cos(b), P[2][1]-h*.3+h*.45*k, P[2][2]+w*sin(b)) for b, k in ((a, 0), (a+2.1, .9), (a+4.2, .2))]]; continue
        for j in range(s.n(0, 20, 46)):
            b = R.uniform(0, 6.3); e = R.uniform(-.5, 1); d = R.uniform(.02, .26)*r*1.5; c = (cos(b)*math.sqrt(max(0, 1-e*e)), e, sin(b)*math.sqrt(max(0, 1-e*e))); p = add(P[2], mul(c, d)); l = r*R.uniform(.10, .20); u = unit(add(c, (R.uniform(-.5, .5), .5, R.uniform(-.5, .5)))); v = mul(unit(cross(u, (R.uniform(-1, 1), .3, 1))), l*.17); m = add(p, mul(u, l*.55)); F.append([p, add(m, v), add(p, mul(u, l)), sub(m, v)])
    for P in T: s.tube('timber-post', wood, P, [r*.035, r*.022, r*.01], 3, caps=False) if s.lod else None
    c0, c1 = rgb(col), rgb(tip); s.add(F, 'fern', col, ao=False, vary=.09, tone=lambda q, n, c: tuple(clamp(v*k) for v, k in zip(mix(c0, c1, clamp(q[1]/h)), [lerp(.55, 1.08, clamp((q[1]/h*.7+math.hypot(q[0], q[2])/r*.5)))]*3)))
@scene('scene-dry-wash', {**WEATHERED, 'drape-cliff': look('ground-soil-dry', 2.5), 'iron': WORN['iron']})
def dry_wash(s):
    s.main(); X = [-11.6+2.95*i for i in range(9)]; mid = ribbon(X, [-.85, -1.74, -1.51, -.3, 1.1, 1.79, 1.33, .01, -1.31]); n = s.n(8, 40, 80); xs = [lerp(-11.6, 12, i/n) for i in range(n+1)]
    j = lambda x, k, a=1: (.20*noise((x, k*9, 0), .7, 3)+.07*noise((x, k*9, 0), 2.6, 5))*a if s.lod else 0
    m = s.n(2, 14, 28)
    # Both ends narrow to a tongue of sand that sinks into the desert, rather than stopping in a sawn-off edge.
    fade = lambda x: (lambda t: t*t*(3-2*t))(clamp(min(x+11.6, 12-x)/4.2)); half = lambda x: lerp(.35, 2.6, fade(x)**.7); bed = lambda x: lerp(-.06, .05, clamp(fade(x)*4))
    def B(i, k):        # the bed: sand in ripples across the flow, low bars
        x = xs[i]; u = k/m; z = mid(x)+lerp(-half(x)+j(x, 1)*fade(x), half(x)+j(x, 2)*fade(x), u); return (x, bed(x)+(.035*noise((x*.5, 0, z*1.3), 1, 7)+.012*sin(z*11+2.2*noise((x*.8, 0, z*.6), 1, 2))+.02 if s.lod and 0 < k < m else .0), z)
    s.add([[B(i, k), B(i, k+1), B(i+1, k+1), B(i+1, k)] for i in range(n) for k in range(m)], 'drape-sand', '#cfb48c', crease=60, ao=False, vary=.05, tone=lambda q, _, c: tuple(v*(1+.10*noise((q[0]*.5, 0, q[2]*1.6), 1, 4)+(q[1]-.07)*1.6) for v in c))
    E = lambda x: fade(x)
    for g, e in ((-1, 0), (1, m)):      # undercut banks: a crumbling face, a lip, and back down to the desert
        L = [[B(i, e) for i in range(n+1)]]; 
        for o, y, a in ((.26, .22, .5), (.55, .36, .7), (1.0, .34, 1), (1.75, -.03, 1.3)): L.append([(xs[i], y*(1+.25*j(xs[i], 7+y*5)*(y > 0))*(E(xs[i]) if y > 0 else 1)+(0 if y < 0 else j(xs[i], 9+y)*.25*E(xs[i])-.06*(1-clamp(fade(xs[i])*4))), mid(xs[i])+g*(half(xs[i])+o*lerp(.35, 1, fade(xs[i])))+(j(xs[i], 1 if g < 0 else 2)+j(xs[i], 3+o, a*.5))*fade(xs[i])) for i in range(n+1)])
        for r in range(4):
            F = [[L[r][i], L[r][i+1], L[r+1][i+1], L[r+1][i]] for i in range(n)]; F = [f if g < 0 else f[::-1] for f in F]; F = [f if newell(f)[1] > 0 else f[::-1] for f in F]
            s.add(F, 'drape-cliff', '#b18a60' if r < 2 else '#c0a077', crease=35 if r < 2 else 60, ao=False, vary=.08, tone=lambda q, _, c: tuple(v*lerp(.72, 1.05, clamp(q[1]/.34)) for v in c))
    if s.lod:       # stones left by the last flood
        R = random.Random('wash')
        for i in range(s.n(0, 16, 26)): x = R.uniform(-11, 11.5); q = R.uniform(.05, .14); s.rock('drape-stone', R.choice(('#a5896a', '#8f8172', '#b79e80')), (x, .06, mid(x)+R.uniform(-2.3, 2.3)*half(x)/2.6), (q*1.3, q*.8, q), 400+i, sub_=(0, 0, 1), cuts=4)
    s.part('stand-1', (7.118, 0, -.19)); c = '#a8977f'; P = [(.62, .16, 1.22), (.30, .19, .55), (-.05, .20, -.1), (-.28, .24, -.8), (-.46, .30, -1.55)]      # driftwood: a bleached trunk with snapped limbs
    nn = s.n(4, 10, 18); 
    if s.lod == 2: P = [mix(P[i//2], P[min(i//2+1, 4)], i % 2/2) for i in range(9)]
    r = lambda k: lerp(.17, .07, k)*(1+.12*sin(k*17)); s.tube('timber-z', c, P, [r(i/(len(P)-1)) for i in range(len(P))], nn, crease=60)
    for a, b, d, q in (((-.05, .30, -.1), (.30, .55, -.45), (.42, .80, -.52), .045), ((-.28, .30, -.8), (-.62, .42, -.95), (-.85, .40, -1.25), .04), ((.55, .18, 1.1), (.85, .22, 1.35), (1.0, .12, 1.7), .07), ((.6, .14, 1.15), (.35, .10, 1.5), (.28, .02, 1.75), .05)): s.tube('timber-z', c, [a, b, d], [q, q*.7, q*.25], s.n(3, 6, 9), crease=60)
    s.part('stand-2', (-.8, 0, -.554)); s.rock('rock-red', '#b08a66', (0, .10, 0), (.46, .30, .44), 55, sub_=(1, 2, 3)); s.rock('rock-red', '#a37e5c', (.52, .03, .28), (.20, .15, .18), 56, sub_=(0, 1, 2), cuts=6)
    for i, z in ((3, -4.608), (4, 2.992)):      # flood markers, banded red and white
        s.part(f'stand-{i}', (-11.7, 0, z)); H = [-.25, .24, .53, .82, 1.11, 1.38]
        for k in range(5): s.box('painted-post', ('#e6e4dc', '#c23c33')[k % 2], -.07, .07, H[k], H[k+1], -.07, .07, b=.010 if k == 4 else 0, skip='d' if k == 4 else 'du')
        s.box('steel', '#c9ccce', -.078, -.070, 1.14, 1.24, -.045, .045, ao=False) if s.lod else None
    s.part('stand-5', (-8, 0, -1.796))          # the depth gauge, a plank marked by the foot
    s.box('painted-post', '#e9e7df', -.022, .022, -.25, 2.0, -.10, .10, b=.006, skip='d'); s.box('steel', '#7d8285', .024, .064, -.3, 1.85, -.03, .03, skip='d')
    for i in range(s.n(4, 19, 19)):
        y = .15+i*(.1 if s.lod else .45); big = i % 5 == 4 if s.lod else True; w = .10 if big else .055; s.add([[(-.0235, y, .098-w*1.0), (-.0235, y, .098), (-.0235, y+.022, .098), (-.0235, y+.022, .098-w)]], 'iron', '#1d1d21', ao=False)
        if big and s.lod: text(s, 'iron', '#c23c33', str(i//5+1), -.0238, y+.045, -.045, .10, w=.2)
    for i, (x, z, r, h) in {6: (-.554, 5.418, .60, .74), 7: (-7.172, -6.888, .64, .82), 8: (-7.486, -5.598, .60, .78), 9: (-1.774, -4.97, .42, .52)}.items(): s.part(f'stand-{i}', (x, 0, z)); sagebrush(s, r, h, i)
LOOKS['drape-stone'] = look('rock', 1.2)

@scene('scene-cactus-stand', {'render': look('plaster-old', 1, .5), 'gravel-dry': look('ground-gravel', 2)})
def cactus_stand(s):
    def bloom(y, r, seed):      # a cactus flower: two rings of petals round a yellow heart
        F, G = [], []; n = s.n(5, 9, 14)
        for ring, (q, h, w) in enumerate(((1.0, .35, .30), (.72, .75, .26))):
            for i in range(n): a = 2*pi*(i+ring*.5)/n; d = (cos(a), 0, sin(a)); e = (-d[2], 0, d[0]); b = (0, y-.05, 0); m = add(b, (d[0]*r*q*.6, r*h*.75, d[2]*r*q*.6)); t = add(b, (d[0]*r*q, r*h+.02, d[2]*r*q)); F.append([b, sub(m, mul(e, r*w)), t, add(m, mul(e, r*w))])
        c0, c1 = rgb('#b02a66'), rgb('#ee7aa8'); s.add(F, 'petal', '#e2548a', ao=False, tone=lambda q, _, c: mix(c0, c1, clamp((q[1]-y+.05)/(r*.8)))); s.lathe('plain', '#e8c23f', [(r*.22, y-.04), (r*.25, y+r*.30), (.001, y+r*.42)], s.n(4, 8, 12), top=False, ao=False)
    s.part('stand-1', (.464, 0, -.512)); bloom(6.38, .17, 1); s.part('stand-2', (.382, 0, .078)); bloom(3.22, .14, 2)
    s.part('stand-3', (1.844, 0, .156)); s.rock('rock-red', '#b38159', (0, .06, 0), (.31, .27, .39), 61, sub_=(1, 2, 3))
    s.part('stand-4', (-1.064, 0, .596)); s.rock('rock-red', '#b18058', (0, .12, 0), (.74, .62, .82), 62, sub_=(1, 2, 3)); s.rock('rock-red', '#a87850', (-.72, .02, .35), (.20, .15, .18), 66, sub_=(0, 1, 2), cuts=6) if s.lod else None
    s.part('stand-5', (-1.07, 0, -.472)); s.rock('rock-red', '#b28059', (0, .08, 0), (.52, .40, .55), 63, sub_=(1, 2, 3))
    if s.lod:
        for i, (x, z) in enumerate(((-.5, -.5), (.55, .3), (-.2, .62))): s.tuft((x, -.02, z), .30, 10, 60+i, col='#a08a50', tip='#d8c48a', w=.007)
    s.part('stand-6', (-3.6, 0, .976)); b = '#ddd3bf'      # a longhorn's skull, bleached, its nose towards the road
    n, m = s.n(6, 12, 22), s.n(5, 10, 20)
    with s.push((0, .02, 0), yaw=-112, pitch=-9):
        S = [(-.30, .020, .012, .075), (-.285, .052, .034, .07), (-.22, .060, .042, .085), (-.12, .060, .050, .10), (-.03, .080, .062, .12), (.04, .118, .078, .135), (.11, .122, .082, .14), (.18, .100, .070, .135), (.21, .05, .04, .13)]
        P = [[(w*cos(2*pi*i/n)*(1+.0), y+h*sin(2*pi*i/n)*(1 if sin(2*pi*i/n) > 0 else .8), z) for i in range(n)] for z, w, h, y in S]
        def t(q, _, c): return tuple(v*(1+.10*noise(q, 9, 3)) for v in c)
        s.add([[P[j][i], P[j+1][i], P[j+1][(i+1) % n], P[j][(i+1) % n]][::-1] for j in range(len(S)-1) for i in range(n)]+[P[0][::-1], P[-1]], 'render', b, crease=60, ao=False, tone=t)
        for g in (-1, 1):
            s.tube('render', '#cfc0a4', [(g*.09, .19, .15), (g*.22, .20, .16), (g*.38, .24, .13), (g*.50, .33, .06), (g*.55, .45, .0)], [.036, .032, .025, .016, .003], s.n(4, 8, 14), ao=False)
            if s.lod: s.lathe  # eye sockets and nostrils: dark hollows let into the bone, a brow over each
            for c, (rx, rz), k in ((( g*.1005, .155, .045), (.034, .042), 1), ((g*.030, .108, -.262), (.012, .030), 0)):
                w = s.n(4, 9, 14); o = unit((g*.9, .45, -.1)) if k else (0, .97, -.25); u = unit(cross((0, 0, 1), o)); v = cross(o, u); F = [add(add(c, mul(o, .012)), add(mul(u, rx*cos(2*pi*i/w)), mul(v, rz*sin(2*pi*i/w)))) for i in range(w)]; F = F if dot(newell(F), o) > 0 else F[::-1]; s.add([F], 'plain', '#3a2e24', ao=False)
                if k and s.lod: s.tube('render', b, [add(p, mul(o, -.004)) for p in F], .010, 5, closed=True, ao=False)

# ======================================================================= the peaks
@scene('scene-ibex-rocks', {}, seed='ibex')
@scene('scene-ibex-rocks-snow', {}, seed='ibex', snow=True)
def ibex_rocks(s, snow=False):
    """The crags the ibex (and a marmot) stand on: ledges level at the heights the scenes put them."""
    def crag(size, top, seed, col, ledge=None):
        R = random.Random(f'crag{seed}'); big = X0 = size[0] > 2; V, F = ico(s.n(2, 3, 4) if big else s.n(1, 2, 3)); C = []; X, Y, Z = size; L = ledge or .35; A0 = R.uniform(0, 6.3)
        for i in range(13): a = 2*pi*(i*.382+R.uniform(-.06, .06)); u = R.uniform(-.25, .62); h = math.sqrt(1-u*u); C.append(((h*cos(a), u, h*sin(a)), R.uniform(.56, .90)))
        def shape(v):
            v = mul(v, 1+.12*noise(v, 1.4, seed)+.05*noise(v, 3.6, seed+1))
            for c, d in C:
                e = dot(v, c)-d
                if e > 0: v = sub(v, mul(c, e*.95))
            a = math.atan2(v[2], v[0]); w = 1-.17*max(0, 1-abs(noise((cos(a)*1.9, v[1]*.5, sin(a)*1.9), 1, seed+8))*5)      # clefts down the faces
            p = (v[0]*X*w, v[1]*Y, v[2]*Z*w); st = .34      # strata: the face steps in ledges
            k = p[1]+.10*p[0]; w = (k/st) % 1; q = 1+.045*(1-abs(2*w-1))*(1 if s.lod == 2 else .8)+.03*noise(p, 3.1, seed+2); p = (p[0]*q, p[1], p[2]*q)
            q = math.hypot(p[0], p[2]); a = math.atan2(p[2], p[0]); e = max(0, q-L*(1+.25*sin(a*2+A0))); k = e/(X*.36); side = clamp(.5+.75*sin(a-A0)+.35*sin(3*a+A0)); lim = top-top*lerp(.05, .30, side)*(math.floor(k)+clamp((k % 1-.62)/.38))*(1+.8*noise((cos(a)*1.3, k*.3, sin(a)*1.3), 1.1, seed+5))     # shoulders step down from the ledge
            if p[1] > lim: p = (p[0], lim+(p[1]-lim)*(.03 if e == 0 else .14), p[2])
            return p
        P = [shape(v) for v in V]
        if s.lod == 0:      # far off, stretched to the full version's outline, so nothing jumps as one takes over from the other
            U = [p for p in map(shape, ico(3 if big else 2)[0]) if p[1] > -.1]; W = [p for p in P if p[1] > -.3]
            f = lambda x, i: x*(max(p[i] for p in U)/max(p[i] for p in W) if x > 0 else min(p[i] for p in U)/min(p[i] for p in W)); P = [(f(p[0], 0), p[1], f(p[2], 2)) for p in P]
        gr = rgb('#6c8246')
        def tone(q, n, c):
            w = noise(q, 1.7, seed); lich = clamp(noise(q, 3.4, seed+3)*1.6-.35); c = tuple(v*(1+.13*w) for v in c); c = mix(c, rgb('#a7a58c'), lich*.5)
            return c if snow else mix(c, gr, clamp((n[1]-.62)*2.6+w*.7-.15)*.85)
        T = [[P[a], P[b], P[c]] for a, b, c in F]; s.add([t for t in T if s.lod or max(p[1] for p in t) > -.2], 'rock', col, crease=28, tone=tone)
        if snow:        # snow lies thick on every ledge: the faces that look up, raised and closed at their rims
            M = [t for t in T if unit(newell(t))[1] > .60 and max(p[1] for p in t) > .12]; E = {}; g = lambda p: (p[0]*1.005, p[1]+.075+.03*noise(p, 1.6, 7), p[2]*1.005)
            key = lambda p: tuple(round(x, 5) for x in p)
            nb = {}; ed = lambda t: [frozenset((key(t[i]), key(t[(i+1) % 3]))) for i in range(3)]; EDG = [ed(t) for t in T]; I = {i for i, t in enumerate(T) if t in M}       # no lone teeth or notches in its edge
            for i, q in enumerate(EDG):
                for k in q: nb.setdefault(k, []).append(i)
            cnt = lambda i: sum(any(j != i and j in I for j in nb[k]) for k in EDG[i])
            for _ in range(3): I |= {i for i in range(len(T)) if cnt(i) >= 2 and max(p[1] for p in T[i]) > .3}; I = {i for i in I if cnt(i) >= 2}
            seen, keep = set(), []       # nor flecks down the faces
            for i in sorted(I):
                if i in seen: continue
                c, todo = {i}, [i]
                while todo:
                    for k in EDG[todo.pop()]:
                        for j in nb[k]:
                            if j in I and j not in c: c.add(j); todo.append(j)
                seen |= c; keep += [c]
            big_ = max(map(len, keep), default=0); M = [T[i] for c in keep if len(c) >= max(3, big_*.12) for i in sorted(c)]
            for t in M:
                for a, b in ((0, 1), (1, 2), (2, 0)): E[(key(t[a]), key(t[b]))] = (t[a], t[b])
            rim = [(a, b) for (ka, kb), (a, b) in E.items() if (kb, ka) not in E]; edge = {key(p) for r in rim for p in r}; h = lambda p: add(p, (0, .03, 0)) if key(p) in edge else g(p)
            s.add([[h(p) for p in t] for t in M]+[[a, b, h(b), h(a)] for a, b in [(sub(a, (0, .03, 0)), sub(b, (0, .03, 0))) for a, b in rim]] if False else [[h(p) for p in t] for t in M]+[[sub(a, (0, .04, 0)), sub(b, (0, .04, 0)), h(b), h(a)] for a, b in rim], 'snow', SNOW, crease=80, vary=.012, ao=False)
    d, l = '#7a766f', '#8f8b84'; up = .075 if snow else 0      # (under snow, what stands there stands on the snow)
    s.main(); crag((2.28, 3.1, 2.30), (2.4128 if snow else 2.223)-up, 11, l, .8)
    s.part('stand-1', (-2.4, 0, 1.8)); crag((1.42, 1.9, 1.38), 1.42, 12, d)
    s.part('stand-2', (1.6, 0, -2.6)); crag((1.48, 2.1, 1.55), 1.4643-up if snow else 1.52, 13, l, .6)
    s.part('stand-3', (-1.6, 0, -2.2)); crag((.95, 1.3, .92), .9233-up, 14, d, .4)
    s.part('stand-4', (2.6, 0, 2.2)); crag((1.22, 1.7, 1.24), 1.30, 15, l)
    s.main()
    for _ in (0,):
        for i, (x, z, q) in enumerate(((-2.7, -.35, .30), (-1.0, 2.55, .24), (.2, -2.9, .22), (2.9, -.6, .34), (-3.0, -2.9, .20))): s.rock('rock', l, (x, .02, z), (q*1.2, q*.8, q), 200+i, sub_=(0, 1, 2), cuts=6)
        if not snow and s.lod:
            for i, (x, z) in enumerate(((-2.35, .2), (-.6, 2.35), (.9, 2.6), (-2.5, -1.4), (-.3, -2.5), (3.0, .5))): s.tuft((x, -.04, z), .30, 11, 210+i, col='#64803a', tip='#b0b068')

@scene('scene-avalanche-fences', {**WEATHERED, 'drape-steel': WORN['drape-steel']})
def avalanche_fences(s):
    """Snow bridges: raking posts on steel feet, strutted uphill, eight round poles between them, each row unbroken."""
    rows = [(-8, (-7.6, -1.7, 4.2, 10)), (0, (-11.9, -5.95, 0, 5.95, 11.9)), (8, (-7.6, -1.7, 4.2, 10))]; c = '#8a7a66'; s.main(); posts = []; R = random.Random('aval'); n = s.n(3, 6, 10)
    for x, B in rows:
        posts += [(x, z) for z in B]
        for a, b in zip(B, B[1:]):             # each row one unbroken fence, its bays meeting at a post
            for i in range(s.n(5, 8, 8)):
                v = lerp(.12, .975, i/s.n(4, 7, 7)); k = R.uniform(.84, 1.12); p = (x-.70*v-.13, 2.70*v, 0); e = R.uniform(.03, .10); q = R.uniform(-.015, .015); r = R.uniform(.062, .078)*(1 if s.lod else 1.3); s.cyl('drape-timber-z', tuple(clamp(t*k) for t in rgb(c)), (p[0], p[1]+q, a-(.14+e if a == B[0] else -.004)), (p[0], p[1]-q, b+(.14+e if b == B[-1] else -.004)), r, r*.92, n=n, ao=False, caps='du' if s.lod else '', capcol='#a8977c')
        for z in B:
                s.beam('drape-timber', tuple(t*.86 for t in rgb(c)), (2.22+x, -.06, z), (x-.60, 2.46, z), .11, .11, b=-.012, side=(0, 0, 1), ao=False)
                if s.lod: s.box('drape-steel', '#7e8083', x+2.08, x+2.36, -.04, .02, z-.13, z+.13, ao=False, skip='d')
    for i, (x, z) in enumerate(posts):
        s.part(f'stand-{i+1}', (x, 0, z)); s.beam('timber', tuple(t*.9 for t in rgb(c)), (.02, -.12, 0), (-.735, 2.80, 0), .13, .13, b=.014, side=(0, 0, 1))
        if s.lod: s.box('steel', '#7e8083', -.16, .16, -.10, .035, -.14, .14, b=.01, skip='d'); s.beam('steel', '#7e8083', (-.50, 2.36, -.072), (-.68, 2.42, -.072), .10, .012, ao=False); s.beam('steel', '#7e8083', (-.50, 2.36, .072), (-.68, 2.42, .072), .10, .012, ao=False)
        if s.lod and i % 3 == 0: s.tuft((.15, -.05, .12), .28, 9, i, col='#6d8040', tip='#b3a968')

# ======================================================================= the neon country and Mars
def dish(s, r, depth, axis, at, col='#dddbd5', back='#a9a8a5', mat='painted-metal', rim='#8a8b8f', feed=None, ribs=0, boom=.9, glow=None):
    """A parabolic dish: `at` the middle of its back, looking along `axis`; a rolled rim, back ribs, a feed on three struts."""
    n, m = s.n(8, 24, 40), s.n(2, 5, 9)
    with s.push(along(at, add(at, axis))):
        f = lambda q: .05+depth*(q/r)**2; Q = [r*i/m for i in range(m, -1, -1)]; s.lathe(mat, col, [(max(q, .001), f(q)) for q in Q], n, top=False, crease=60, ao=False, tone=lambda q, _, c: tuple(v*(1-.10*clamp(1-math.dist(q, at)/r)) for v in c))
        s.lathe(mat, back, [(max(q, .001), f(q)-.03) for q in Q[::-1]], n, top=False, crease=60, ao=False); s.lathe('steel', rim, [(r, f(r)-.03), (r+.02, f(r)-.02), (r+.02, f(r)+.01), (r, f(r))], n, top=False, crease=60, ao=False)
        if s.lod:
            for i in range(ribs):
                a = 2*pi*i/ribs; W = [lerp(.12, r*.97, k/s.n(1, 3, 6)) for k in range(s.n(1, 3, 6)+1)]; g = lambda q, d, e: (q*cos(a+e/q), f(q)-.031-d*lerp(.13, .04, q/r), q*sin(a+e/q))
                for q0, q1 in zip(W, W[1:]): F = [[g(q0, 0, e), g(q1, 0, e), g(q1, 1, e), g(q0, 1, e)] for e in (-.008, .008)]; s.add([F[0][::-1], F[1], [F[0][3], F[0][2], F[1][2], F[1][3]]], 'steel', rim, ao=False)
            s.lathe('steel', rim, [(.10, -.18), (.13, -.16), (.13, .03)], s.n(4, 10, 16), top=False, bottom=True, ao=False)
        h = depth+boom*r
        for i in range(3): a = 2*pi*i/3+.5; q = r*.72; s.tube('steel', rim, [(q*cos(a), f(q), q*sin(a)), (.05*cos(a), h, .05*sin(a))], .013*(1+r*.4), s.n(3, 5, 8), caps=False, ao=False)
        s.lathe('steel', '#6f7074', [(.05, h+.10), (.075, h+.06), (.075, h-.05), (.045, h-.10)][::-1], s.n(4, 10, 16), bottom=True, ao=False)
def led(s, m, col, x, y, z, w=.06, h=.04): s.box(m, col, x-.02, x, y-h, y+h, z-w, z+w, skip='r', ao=False, b=-.004)
@scene('scene-antenna-mast', {})
def antenna_mast(s):
    s.main(); steel = '#4c4c5c'; H = 22.05; A = [math.atan2(.02, 1.43), math.atan2(.96, -1.26), math.atan2(-1.55, -.22)]; A = [.017, 2.111, 4.206]; rad = lambda y: lerp(1.44, .17, (y+.45)/(H+.45)); L = lambda k, y: (rad(y)*cos(A[k])*1.0, y, rad(y)*sin(A[k]))
    off = .02; A = [.03, 2.485-.03, 4.57]; A = [math.atan2(.63, 1.43), math.atan2(.95, -1.25), math.atan2(-1.54, .0)]; A = [math.radians(23.8), math.radians(143.8), math.radians(263.8)]; n = s.n(3, 8, 14)
    for k in range(3): s.cyl('iron', steel, L(k, -.45), L(k, H), .055, .035, n=n, ao=False); s.box('concrete', '#77757c', L(k, 0)[0]-.28, L(k, 0)[0]+.28, -.45, .10, L(k, 0)[2]-.28, L(k, 0)[2]+.28, b=.02, skip='d')
    B = [3.68*i for i in range(6)]; sub_ = s.n(1, 2, 2)
    for i in range(5*sub_):
        y0, y1 = 3.68*i/sub_, 3.68*(i+1)/sub_
        for k in range(3):
            q = (k+1) % 3; s.tube('iron', steel, [L(k, y1), L(q, y1)], .024, s.n(3, 4, 7), caps=False, ao=False); s.tube('iron', steel, [L(k, y0+.03), L(q, y1-.03)], .018, 3 if s.lod < 2 else 6, caps=False, ao=False)
            if s.lod: s.tube('iron', steel, [L(q, y0+.03), mix(L(q, y0), L(k, y1), .49)], .018, 3 if s.lod < 2 else 6, caps=False, ao=False); s.tube('iron', steel, [mix(L(q, y0), L(k, y1), .51), L(k, y1-.03)], .018, 3 if s.lod < 2 else 6, caps=False, ao=False)
    if s.lod:       # the climbing ladder up one face, and a work deck under the upper dish
        for g in (-.17, .17): s.tube('iron', '#5b5b6a', [add(mix(L(0, .3), L(1, .3), .5), (g*.5, 0, .06)), add(mix(L(0, 21), L(1, 21), .5), (g*.5, 0, .06))], .014, 3, caps=False, ao=False)
        for i in range(s.n(0, 34, 68)): y = .6+20*i/s.n(1, 34, 68); p = add(mix(L(0, y), L(1, y), .5), (0, 0, .06)); s.box('iron', '#5b5b6a', p[0]-.085, p[0]+.085, y-.01, y+.01, p[2]-.01, p[2]+.01, skip='lr', ao=False)
        for y in (12.6,): 
            Q = [mul((cos(a), 0, sin(a)), rad(y)+.38) for a in A]; Q = [(p[0], y, p[2]) for p in Q]; s.add([Q[::-1], [sub(p, (0, .05, 0)) for p in Q]], 'iron', steel, ao=False); s.add([[sub(Q[i], (0, .05, 0)), Q[i], Q[(i+1) % 3], sub(Q[(i+1) % 3], (0, .05, 0))] for i in range(3)], 'iron', steel, ao=False)
    s.cyl('iron', steel, (0, H-.5, 0), (0, 26.57, 0), .038, .03, n=n, ao=False)
    if s.lod:
        for y in (22.6, 23.7, 24.8): s.tube('iron', '#8a8a96', [(-.55, y, 0), (.55, y, 0)], .012, 4, ao=False); [s.tube('iron', '#8a8a96', [(x, y-.28, 0), (x, y+.28, 0)], .012, 4, ao=False) for x in (-.55, .55)]
    for (x, y, z), ax in (((1.15, 13.68, .47), (.42, 0, .32)), ((-.76, 17.21, .60), (-.36, 0, .45))): # two drum dishes in their shrouds
        d = unit(ax); s.beam('iron', steel, (0, y, 0), (x*.72, y, z*.72), .07, ao=False); nn = s.n(7, 22, 36)
        with s.push(along(sub((x, y, z), mul(d, .22)), (x, y, z))): s.lathe('painted-metal', '#d3d3da', [(.14, -.06), (.45, .02), (.62, .14), (.63, .42), (.61, .44)] if s.lod else [(.2, 0), (.62, .14), (.62, .44)], nn, bottom=True, top=False, crease=35, ao=False); s.lathe('painted-metal', '#eeeef2', [(.61, .435), (.45, .47), (.001, .50)] if s.lod else [(.62, .44), (.001, .5)], nn, top=False, crease=60, ao=False)
    for k, (p, q) in enumerate((((.68, 3.94), 1), ((-3.75, -1.38), 1), ((3.07, -2.56), 1))): s.tube('drape-iron', '#5c5c68', [(0, 15.45, 0), (p[0], 0, p[1])], .013, 3 if s.lod < 2 else 5, caps=False, ao=False); s.box('drape-iron', '#6b6b74', p[0]-.13, p[0]+.13, -.1, .16, p[1]-.13, p[1]+.13, ao=False, b=-.02, skip='d') if s.lod else None
    for y in (7.455, 14.815):
        for k in range(3): s.tube('glow-1.6', '#ff2e87', [add(L(k, y), mul(unit((L(k, y)[0], 0, L(k, y)[2])), .07)), add(L((k+1) % 3, y), mul(unit((L((k+1) % 3, y)[0], 0, L((k+1) % 3, y)[2])), .07))], .032, s.n(3, 5, 8), ao=False)
    s.lathe('glow-2.2', '#ff202f', [(.09, 26.57), (.11, 26.60), (.11, 26.70), (.07, 26.77), (.001, 26.79)], s.n(4, 10, 16), top=False, bottom=True, ao=False)
    s.part('stand-1', (-2.2, 0, 1.6)); c = '#2c2c3a'; s.box('concrete', '#6b6970', -.58, .58, -.3, .06, -.84, .84, b=.02, skip='d'); s.box('iron', c, -.45, .45, .06, 1.64, -.70, .70, b=.02, skip='d'); s.box('iron', '#3a3a4a', -.52, .52, 1.64, 1.72, -.77, .77, b=.02, ao=False)
    if s.lod:
        for a, b in ((-.67, -.02), (.02, .67)):
            s.box('iron', '#35354a', -.466, -.448, .14, 1.56, a, b, skip='r', ao=False, b=.006); [s.box('iron', '#15151d', -.474, -.462, .26+i*.045, .28+i*.045, a+.10, b-.10, skip='r', ao=False) for i in range(6)]
        s.box('steel', '#a0a0ab', -.50, -.466, .78, .96, -.07, -.045, ao=False); s.tube('iron', '#2a2a33', [(.45, 1.2, .3), (.8, 1.2, .1), (.95, .5, -.1), (1.1, .05, -.4)], .03, 6, ao=False)
    for z, c in ((-.30, '#ff2e87'), (0, '#3cff99'), (.30, '#ff2e87')): led(s, 'glow-1.8', c, -.466, 1.14, z)
@scene('scene-charge-dock', {'iron': look('painted-metal', 1.5, .6)})
def charge_dock(s):
    s.main()
    for z in (-2.2, 2.2):       # a cable looped to the ground, its plug lying by the bay
        P = [(1.10, .92, z), (.92, .62, z), (.72, .28, z+.05), (.42, .05, z+.12), (.05, .03, z+.05), (-.30, .03, z-.05), (-.52, .04, z)]; s.tube('drape-rope', '#15151b', P if s.lod else P[::2], .020, s.n(3, 6, 10), ao=False); s.tube('drape-rope', '#3a3a48', [(-.50, .045, z), (-.70, .055, z+.02)], .038, s.n(3, 8, 12), ao=False)
    for i, z in ((1, -3), (2, 3)):
        s.part(f'stand-{i}', (1.8, 0, z)); s.box('iron', '#34344a', -.11, .11, -.3, 3.12, -.11, .11, b=.022, skip='du'); s.box('iron', '#29293a', -.22, .22, -.3, .05, -.22, .22, b=.015, skip='d'); s.beam('iron', '#34344a', (-.06, 2.35, 0), (-.95, 3.10, 0), .10, .10, ao=False, b=.012)
        if s.lod: [s.cyl('steel', '#9a9aa8', (x, .05, y), (x, .08, y), .022, n=6, caps='u') for x in (-.16, .16) for y in (-.16, .16)]
    s.part('stand-3', (.6, 0, 0)); c = '#20202e'; s.box('iron', c, -1.68, 1.70, 3.10, 3.26, -3.60, 3.60, b=.03, ao=False)
    s.add([[(-1.5, 3.094, -3.4), (1.5, 3.094, -3.4), (1.5, 3.094, 3.4), (-1.5, 3.094, 3.4)]], 'iron', '#14141d', ao=False)
    N = s.n(1, 3, 3); G = .22*s.n(0, 1)       # the lit ceiling, in panels between ribs
    for i in range(N): a = -3.4+6.8*i/N; s.box('glow', '#bba742', -1.5+G*.5, 1.5-G*.5, 3.045, 3.09, a+G/2, a+6.8/N-G/2, ao=False, skip='u')
    s.box('glow-1.7', '#ffe35d', -1.75, -1.70, 3.13, 3.23, -3.56, 3.56, ao=False, b=.01, skip='r')
    if s.lod:       # solar panels on the roof, framed
        for i in range(4):
            z = -2.62+i*1.75
            with s.push((.1, 3.36, z), roll=-7): s.box('steel', '#8d8d9a', -1.22, 1.22, -.03, .0, -.80, .80, ao=False); s.box('glazing', '#1b2140', -1.18, 1.18, 0, .008, -.76, .76, skip='d', ao=False); [s.box('steel', '#5e6480', x-.006, x+.006, .008, .012, -.76, .76, skip='dns', ao=False) for x in (-.79, -.39, 0, .39, .79)]; [s.box('steel', '#5e6480', -1.18, 1.18, .008, .012, q-.006, q+.006, skip='dlr', ao=False) for q in (-.25, .25)]
    for i, (z, g) in {4: (-2.2, '#ffe35d'), 5: (0, '#ff2e87'), 6: (2.2, '#ffe35d')}.items():
        s.part(f'stand-{i}', (1.3, 0, z)); s.box('iron', '#29293a', -.24, .24, -.2, .05, -.24, .24, b=.015, skip='d'); s.box('iron', c, -.17, .17, .05, 1.26, -.17, .17, b=.03, skip='d'); s.box('glow-1.8', '#ffe35d', -.165, .165, 1.262, 1.325, -.165, .165, b=.012, ao=False); s.box('iron', c, -.18, .18, 1.325, 1.37, -.18, .18, b=.015, ao=False)
        s.box('iron', '#0f0f16', -.185, -.17, .62, 1.10, -.125, .125, ao=False, skip='r', b=.006); s.box('glow-1.5', g, -.20, -.185, .80, 1.02, -.09, .09, ao=False, skip='r')
        if s.lod:
            [s.box('iron', '#4a4a5e', -.196, -.185, .68, .72, q-.022, q+.022, ao=False, skip='r') for q in (-.07, 0, .07)]; s.cyl('iron', '#3a3a4c', (-.17, .92 if i != 5 else .90, .0), (-.24, .90, 0), .04, n=8, ao=False) if False else None; s.tube('rope', '#15151b', [(.0, .95, -.17), (0, .95, -.22), (0, .55, -.23), (0, .40, -.20), (0, .55, -.17)], .018, 6, ao=False); s.box('iron', '#3a3a4c', -.045, .045, .92, 1.08, -.225, -.17, b=.012, ao=False)
@scene('scene-holo-board', {'iron': look('painted-metal', 1.5, .6)}, seed='holo')
@scene('scene-holo-board-right', {'iron': look('painted-metal', 1.5, .6)}, seed='holo', right=True)
def holo_board(s, right=False):
    # As it stands on the left of the road (the ride turns a left-hand scene half round). `right`: the angle mirrored,
    # the picture still the right way round, so on the right it faces the riders coming too.
    yaw = -31.5 if right else 31.5; s.main(); c = '#20202e'
    # everything square to the board: its face towards the road's -x
    with s.push((0, 0, 0), yaw=yaw):
        s.box('iron', c, -.66, .66, -.3, .28, -4.30, 4.30, b=.04, skip='d'); s.box('iron', '#2b2b3c', -.50, .50, .28, .40, -4.10, 4.10, b=.03, skip='d')
        for y in (3.405, 8.195): s.box('glow-1.6', '#ff2e87', -.035, .035, y-.035, y+.035, -3.42, 3.42, ao=False, b=.008)
        s.add([[(-.012, 3.55, -3.30), (-.012, 3.55, 3.30), (-.012, 8.05, 3.30), (-.012, 8.05, -3.30)]], 'glow', '#4a0b2a', ao=False, vary=0)
        s.box('iron', '#14141d', .0, .10, 3.47, 8.13, -3.40, 3.40, ao=False, skip='l'); [s.box('iron', '#2b2b3c', .10, .18, 3.47, 8.13, z-.05, z+.05, ao=False, skip='ldu') for z in (-3.0, -1.5, 0, 1.5, 3.0)] if s.lod else None; [s.box('iron', '#2b2b3c', .10, .20, y-.06, y+.06, -3.4, 3.4, ao=False, skip='l') for y in (3.9, 5.8, 7.7)]
        x = -.03
        if s.lod:
            text(s, 'glow-1.5', '#ff2e87', 'NIGHT', x, 6.98, -1.38, .72, w=.13); text(s, 'glow-1.5', '#8b5cff', 'CIRCUIT', x, 6.02, -1.38, .62, w=.13)
            text(s, 'glow-1.5', '#ff2e87', 'ROUND 7', x, 5.34, -1.98, .32, w=.15); text(s, 'glow-1.5', '#8b5cff', 'RIDE THE GRID', x, 4.74, -1.45, .30, w=.15)
        else: [s.add([[(x, y, a), (x, y, b), (x, y+h, b), (x, y+h, a)]], 'glow-1.5', k, ao=False) for y, h, a, b, k in ((6.98, .5, -2.6, -.1, '#ff2e87'), (6.05, .45, -2.8, 0, '#8b5cff'), (5.34, .25, -2.9, -1.0, '#ff2e87'), (4.74, .22, -2.9, 0, '#8b5cff'))]
        for i in range(s.n(3, 11, 11)):     # a level meter
            u = -2.95+i*s.n(1.1, .27, .27); h = .10+.42*abs(sin(i*1.7+.6)); s.add([[(x, 3.78, u), (x, 3.78, u+.19), (x, 3.78+h, u+.19), (x, 3.78+h, u)]], 'glow-1.5', ('#8b5cff', '#ff2e87')[i % 2], ao=False)
        R, yc, zc, n = 1.12, 5.95, 1.85, s.n(10, 36, 60)        # the ring: a wheel, spoked, with a bolt through it
        for r, w in ((R, .045), (R*.80, .018)): s.tube('glow-1.8', '#8b5cff', [(x-.02, yc+r*sin(2*pi*i/n), zc+r*cos(2*pi*i/n)) for i in range(n)], w, s.n(3, 5, 8), closed=True, ao=False)
        if s.lod: [s.tube('glow-1.8', '#8b5cff', [(x-.02, yc+q*sin(a), zc+q*cos(a)) for q in (R*.45, R*.80)], .010, 3, ao=False) for a in [2*pi*i/16 for i in range(16)]]
        B = [(-.05, .62), (-.38, -.08), (-.06, -.08), (-.16, -.62), (.38, .16), (.05, .16), (.26, .62)]; P = [(x-.045, yc+b*.82, zc+a*.82) for a, b in B]; T = [[P[0], P[1], P[5], P[6]], [P[1], P[2], P[4], P[5]], [P[2], P[3], P[4]]]; T = [t if newell(t)[0] < 0 else t[::-1] for t in T]; s.add(T, 'glow-1.8', '#ff2e87', ao=False)
        for i in range(s.n(1, 5, 5)): s.add([[(x, 4.05-.0+i*.10, 1.0), (x, 4.05+i*.10, 2.9-.24*i), (x, 4.09+i*.10, 2.9-.24*i), (x, 4.09+i*.10, 1.0)]], 'glow-1.5', '#ff2e87', ao=False)
    for i, (px, pz) in ((1, (1.934, 3.154 if right else -3.154)), (2, (-1.934, -3.154 if right else 3.154))):
        s.part(f'stand-{i}', (px, 0, pz))
        with s.push((0, 0, 0), yaw=yaw):
            s.box('iron', c, -.25, .25, -.3, 8.86, -.25, .25, b=.035, skip='d'); s.box('iron', '#2b2b3c', -.30, .30, 8.86, 9.0, -.30, .30, b=.03, ao=False); [s.box('iron', '#2b2b3c', -.285, .285, y-.05, y+.05, -.285, .285, b=.012, ao=False) for y in (.55, 3.0, 8.55)] if s.lod else None
            s.box('glow-1.4', '#ff2e87', -.285, -.25, .72, 2.88, -.045, .045, ao=False, b=.008, skip='r'); s.box('glow-1.4', '#ff2e87', -.285, -.25, 3.12, 8.42, -.045, .045, ao=False, b=.008, skip='r')
            if s.lod: s.tube('rope', '#15151b', [(.27, 3.8, .1), (.29, 2.2, .1), (.29, .5, .1)], .025, 5, ao=False)

RED = ('#b0714e', .55)
def container(s, x0, x1, z0, z1, y0, col, ribs=True, doors=True, band=None, num='B-07', top=False):
    """A cargo container, its doors to the road (-x): a steel frame with cast corners, ribbed sides, locking bars."""
    if y0 < 1: [s.box('concrete', '#8f857c', x-.17, x+.17, -1.5, y0+.03, z0+.05, z1-.05, skip='d') for x in (x0+.35, x1-.35)]
    H = 2.50; y1 = y0+H; fr = tuple(v*.82 for v in rgb(col)); w = .10; m = 'painted-metal'
    if s.lod == 0: s.box(m, col, x0, x1, y0, y1, z0, z1, skip='d'); return
    F = []; top_ = y1-.12; lo = y0+.16
    def ribbed(a, b, f, pitch=.28, d=.035):       # f(u, d): a point `u` along and `d` in; two verticals to a rib
        n = max(1, round((b-a)/pitch)); p = (b-a)/n; L = []
        for i in range(n): q = a+i*p; L += [(q, 0), (q+p*.32, 0), (q+p*.5, d), (q+p*.82, d)]
        L.append((b, 0)); return [[(*f(u0, d0), 0), (*f(u1, d1), 0), (*f(u1, d1), 1), (*f(u0, d0), 1)] for (u0, d0), (u1, d1) in zip(L, L[1:])]
    pt = lambda q: [(x, top_ if v else lo, z) for x, z, v in q]
    pit = .28 if s.lod == 2 else .56
    A = ribbed(x0+w, x1-w, lambda u, d: (u, z1-.015-d), pit) + [q[::-1] for q in ribbed(x0+w, x1-w, lambda u, d: (u, z0+.015+d), pit)] + [q[::-1] for q in ribbed(z0+w, z1-w, lambda u, d: (x1-.015-d, u), pit)]
    s.add([pt(q) for q in A], m, col, ao=(y0 < 1)); s.box(m, col, x0+.02, x1-.02, y1-.09, y1-.05, z0+.02, z1-.02, skip='dlrns')
    k = dict(b=-.012, ao=(y0 < 1))
    for x in (x0, x1-w):
        for z in (z0, z1-w): s.box(m, fr, x, x+w, y0, y1, z, z+w, skip='', **k)
    for z in (z0, z1-w): s.box(m, fr, x0+w, x1-w, y1-.12, y1, z, z+w, skip='lr', **k); s.box(m, fr, x0+w, x1-w, y0, y0+.16, z, z+w, skip='lr', **k)
    for x in (x0, x1-w): s.box(m, fr, x, x+w, y1-.12, y1, z0+w, z1-w, skip='ns', **k); s.box(m, fr, x, x+w, y0, y0+.16, z0+w, z1-w, skip='ns', **k)
    for x in (x0-.012, x1-.16):
        for z in (z0-.012, z1-.16):
            for y in (y0, y1-.11): s.box('steel', '#6d6864', x, x+.172, y, y+.115, z, z+.172, ao=False)
    zc = (z0+z1)/2
    for a, b in ((z0+w, zc-.01), (zc+.01, z1-w)):
        s.box(m, col, x0+.03, x0+.09, lo, top_, a, b, skip='rdu', ao=False); [s.box(m, tuple(v*.93 for v in rgb(col)), x0+.008, x0+.03, y, y+.30, a+.08, b-.08, skip='r', ao=False, b=-.006) for y in (lo+.12, lo+.86, lo+1.60)]
        for z in (lerp(a, b, .3), lerp(a, b, .72)):
            s.tube('steel', '#b4aeaa', [(x0-.02, lo-.05, z), (x0-.02, top_+.05, z)], .018, s.n(3, 4, 9), ao=False); s.box('steel', '#6d6864', x0-.045, x0-.02, lo+.92, lo+.96, z-.02, z+.24, ao=False)
    if num: text(s, 'plain', '#efe9df' if sum(rgb(col)) < 1.9 else '#4a4440', num, x0+.0065, y0+2.03, zc+.52, .17, w=.17)
    if num:
        with s.push(((x0+x1)/2, 0, (z0+z1)/2), yaw=90): text(s, 'plain', '#efe9df' if sum(rgb(col)) < 1.9 else '#4a4440', num, -(z1-z0)/2+.012, y0+1.55, .9, .34, w=.17)
def cargo_crate(s, h, w, col, yaw=0):
    """A composite freight case: ribbed sides, metal corners, two latches."""
    with s.push((0, 0, 0), yaw=yaw):
        s.box('painted-metal', col, -w, w, -.05, h, -w, w, b=.03, skip='d')
        if s.lod == 0: return
        for x in (-1, 1):
            for z in (-1, 1): s.box('steel', '#6d6864', *sorted((x*(w-.09), x*(w+.012))), -.05, h+.01, *sorted((z*(w-.09), z*(w+.012))), b=.01, skip='d')
        s.box('painted-metal', tuple(v*.75 for v in rgb(col)), -w-.008, w+.008, h*.70, h*.74, -w-.008, w+.008, skip='du', ao=False)
        for z in (-.18, .18): s.box('steel', '#b4aeaa', -w-.03, -w, h*.64, h*.80, z-.03, z+.03, skip='r', ao=False)
        s.tube('iron', '#33302f', [(-w-.0, h*.36, -.12), (-w-.05, h*.36, -.12), (-w-.05, h*.36, .12), (-w, h*.36, .12)], .012, 5, ao=False)
@scene('scene-cargo-yard', {**WORN, 'plain': None, 'painted-metal': look('painted-metal-worn', 2.5, .4)})
def cargo_yard(s):
    s.dust = RED; s.main(); s.tube('drape-iron', '#8d8882', [(-2.2, 2.0, 4.2), (-2.2, 2.0, 8.0)], .07, s.n(4, 10, 16), ao=False)
    s.part('stand-1', (2.5, 0, -4.5)); container(s, -2.8, 2.8, -1.2, 1.2, -.12, '#dedad3', num='A-12'); s.dust = RED
    with s.push((0, 0, 0), yaw=1.6): container(s, -2.8, 2.8, -1.2, 1.2, 2.39, '#96918b', num='C-31')
    s.part('stand-2', (2.5, 0, -1.7)); container(s, -2.8, 2.8, -1.2, 1.2, -.12, '#d9923a', num='B-07')
    s.part('stand-3', (2.5, 0, 1.5)); s.part('stand-4', (2.5, 0, 2.2)); container(s, -2.7, 2.9, -1.2, 1.2, -.12, '#dedad3', num='A-15')
    s.part('stand-3'); container(s, .10+2.85, 5.70+.35, -1.2, 1.2, -.12, '#5d83a3', num='D-02', doors=False)       # (it stands behind the white one, its near half within it before)
    for i, z, g in ((5, 4.2, '#4ab8ff'), (6, 6.1, '#ff8a3c'), (7, 8.0, '#4ab8ff')):        # pressure tanks: domed, banded, on skirts
        s.part(f'stand-{i}', (-2.2, 0, z)); n = s.n(7, 20, 34); r = .76; P = [(r*.80, -.2), (r*.80, .28), (r, .42), (r, .98), (r+.015, 1.0), (r+.015, 1.06), (r, 1.08), (r, 2.18), (r+.015, 2.20), (r+.015, 2.26), (r, 2.28), (r, 2.72), (r*.93, 2.96), (r*.72, 3.14), (r*.42, 3.25), (.24, 3.28), (.24, 3.36), (.10, 3.38)]
        s.lathe('painted-metal', '#d6cfc6', P if s.lod == 2 else [P[j] for j in (0, 1, 2, 7, 10, 11, 12, 13, 14, 15, 17)] if s.lod else [P[0], P[2], P[11], P[13], P[17]], n, crease=30, tone=lambda q, _, c: mix(c, rgb('#b0714e'), .30*clamp(1-q[1]/1.0))); s.box('glow-1.4', g, -r-.055, -r-.01, .62, 1.98, -.045, .045, ao=False, skip='r', b=.01)
        if s.lod: s.box('iron', '#3a3533', -r-.035, -r+.05, .56, 2.04, -.085, .085, ao=False, skip='r', b=.01); s.tube('steel', '#8d8882', [(0, 3.36, 0), (0, 3.52, 0), (.35, 3.52, 0), (.62, 3.30, 0), (.86, 2.9, 0), (.86, .1, 0)], .028, s.n(3, 6, 10), ao=False); s.lathe('steel', '#c23c33', [(.07, 3.50), (.07, 3.56), (.02, 3.58)], 8, ao=False)
    # -- the loader: a cab on four fat wheels, its mast and forks holding a crate
    s.part('stand-8', (-3.8, 0, -3.0)); yaw = 292.5; y = '#d8912f'
    with s.push((0, 0, 0), yaw=yaw):      # its nose (-z) towards the crate at (-1.9, -.65)
        for g in (-1, 1):
            for z in (-.86, .86): wheel(s, (g*.62, .43, z), .43, .30, col='#a29d97', tyre='#2b2725')
        s.box('painted-metal', y, -.46, .46, .38, .95, -1.28, 1.36, b=.05, ao=False); s.box('iron', '#38332f', -.40, .40, .24, .38, -1.1, 1.2, ao=False, skip='u'); s.box('painted-metal', tuple(v*.9 for v in rgb(y)), -.46, .46, .95, 1.24, .62, 1.36, b=.06, ao=False)
        if s.lod: [s.box('iron', '#262220', -.34, .34, 1.02+i*.05, 1.045+i*.05, 1.36, 1.37, ao=False, skip='n') for i in range(4)]; [s.sheet('iron', '#38332f', lambda u, v: (g*lerp(.47, .80, u if g > 0 else 1-u), .43+.50*sin(lerp(.35, pi-.35, v)), z+.52*cos(lerp(.35, pi-.35, v))), 1, 6, thick=.02, ao=False, crease=40) for g in (-1, 1) for z in (-.86, .86)]
        for x in (-.43, .43):
            for z in (-.52, .52): s.box('iron', '#38332f', x-.03, x+.03, .95, 2.12, z-.03, z+.03, ao=False, skip='du')
        s.box('painted-metal', '#e0dbd3', -.52, .52, 2.10, 2.20, -.64, .64, b=.035, ao=False)
        s.box('glow', '#7fb2d2', -.38, .38, 1.42, 2.02, -.545, -.525, ao=False, skip='s'); s.box('iron', '#38332f', -.42, .42, .95, 1.42, -.54, -.50, ao=False); [s.box('glazing', '#46606e', x-.008, x+.008, 1.0, 2.06, -.48, .48, ao=False, skip='dudns') for x in (-.43, .43)] if s.lod else None
        for x in (-.32, .32): s.box('iron', '#38332f', x-.05, x+.05, .22, 2.25, -1.46, -1.34, ao=False, b=.01); s.box('steel', '#6d6864', x-.07, x+.07, .30, .36, -2.52, -1.46, ao=False, b=.01)
        for h in (.55, 1.25, 2.16): s.box('iron', '#38332f', -.34, .34, h-.05, h+.05, -1.45, -1.37, ao=False)
        with s.push((0, .42, -2.02)):
            s.box('painted-metal', '#b9b3ab', -.48, .48, -.05, .86, -.48, .48, b=.03, ao=False)
            if s.lod: [s.box('steel', '#6d6864', *sorted((a*.42, a*.495)), -.055, .87, *sorted((c*.42, c*.495)), ao=False, b=.008) for a in (-1, 1) for c in (-1, 1)]
    s.part('stand-9', (-6.5, 0, 2)); s.box('concrete', '#a99b90', -.26, .26, -.3, .10, -.26, .26, b=.03, skip='d'); s.cyl('steel', '#b9aea5', (0, .10, 0), (0, 7.0, 0), .10, .055, n=s.n(5, 12, 20), ao=False)
    s.box('steel', '#8d8882', -.05, .10, 6.86, 6.94, -.82, .82, ao=False, b=.01)
    for z in (-.5, .5): s.box('iron', '#38332f', .0, .40, 6.92, 7.10, z-.29, z+.29, ao=False, b=.02); s.box('glow-1.5', '#fff1d8', -.02, .37, 6.86, 6.925, z-.25, z+.25, ao=False, skip='u')
    s.box('steel', '#8d8882', -.16, -.08, 1.0, 1.5, -.09, .09, ao=False, b=.01) if s.lod else None
    for i, z in ((10, -6), (11, -2), (12, 2), (13, 6)):
        s.part(f'stand-{i}', (-7.8, 0, z)); n = s.n(6, 14, 22); r = .10; K = dict(crease=50, top=False)
        s.lathe('painted-metal', '#d9923a', [(r, -.15), (r, .22)], n, **K); s.lathe('painted-metal', '#363132', [(r+.001, .22), (r+.001, .48)], n, **K); s.lathe('painted-metal', '#d9923a', [(r, .48), (r, .74), (r*.8, .79), (.001, .80)], n, **K)
        if s.lod: s.lathe('steel', '#6d6864', [(.17, -.05), (.17, .03), (.10, .035)], n, **K)
    s.part('stand-14', (-5.902, 0, -4.276)); cargo_crate(s, .65, .45, '#d9923a', 20); s.part('stand-15', (-4.664, 0, -6.008)); cargo_crate(s, .65, .45, '#d9923a', -28); s.part('stand-16', (-1.672, 0, -4.402)); cargo_crate(s, .65, .43, '#dedad3', 14)
del EXTRA['scene-cargo-yard']['plain']
@scene('scene-dish-cluster', {**{k: look('painted-metal-worn', 1.5, .4) for k in ('steel', 'iron', 'drape-iron')}, 'painted-metal': look('painted-metal-worn', 2.5, .4)})
def dish_cluster(s):
    s.main(); s.dust = ('#b0714e', .35); C = (-3.4, -.5)
    for x, z in ((0, -3.2), (1.2, .8), (-1.5, 3.6)):
        k = s.n(1, 7, 12); s.tube('drape-iron', '#35312f', [(lerp(C[0], x, i/k)+(.12*sin(i*1.9+x)*(0 < i < k)), .045, lerp(C[1], z, i/k)+(.12*sin(i*2.3+z)*(0 < i < k))) for i in range(k+1)], .042, s.n(3, 6, 10), ao=False, tone=lambda q, n, c: mix(c, rgb('#b0714e'), .5*clamp(n[1])))
    for i, (x, z, h, r, dy) in {1: (0, -3.2, 1.66, 1.28, .43), 2: (1.2, .8, 2.2, 1.84, .43), 3: (-1.5, 3.6, 1.48, 1.07, .43)}.items():
        s.part(f'stand-{i}', (x, 0, z)); q = r*.62; ax = unit((-.62, .94, .43)); n = s.n(3, 8, 14)
        for a in (0, 2.094, 4.189):         # a tripod on round pads, cross-braced
            p = (q*cos(a), 0, q*sin(a)); s.tube('steel', '#929398', [(p[0], -.05, p[2]), (0, h-.18, 0)], .036, n, ao=False); s.lathe  
            with s.push(p): s.lathe('steel', '#7b7c81', [(.17, -.08), (.17, .035), (.05, .06)], s.n(5, 12, 18))
            if s.lod: b = a+2.094; s.tube('steel', '#7b7c81', [(q*.62*cos(a), h*.31, q*.62*sin(a)), (q*.62*cos(b), h*.31, q*.62*sin(b))], .017, 5, caps=False, ao=False)
        s.cyl('steel', '#7b7c81', (0, h-.34, 0), (0, h-.02, 0), .10, n=s.n(5, 14, 22), ao=False); s.lathe('iron', '#55555a', [(.14, h-.10), (.14, h-.02), (.09, h+.03)], s.n(5, 14, 22), bottom=True, ao=False)
        if s.lod: s.tube('steel', '#b4b5ba', [(q*.10, h-.45, 0), mul(ax, .0) and (0, h, 0) or (.22, h+.02, -.10)], .02, 6, ao=False)
        dish(s, r, r*.26, ax, add((0, h, 0), mul(ax, .16)), ribs=s.n(0, 10, 16), boom=.62)
    s.part('stand-4', (-3.4, 0, -.5)); s.box('concrete', '#a5988d', -.5, .5, -.25, .04, -.7, .7, b=.02, skip='d'); s.box('painted-metal', '#d8d4cd', -.38, .38, .04, 1.08, -.58, .58, b=.025, skip='d'); s.dust = ('#b0714e', .7); s.box('painted-metal', '#d8d4cd', -.43, .43, 1.08, 1.16, -.63, .63, b=.02, ao=True)
    if s.lod:
        for a, b in ((-.55, -.02), (.02, .55)): s.box('painted-metal', '#cbc6be', -.396, -.38, .12, 1.0, a, b, ao=False, skip='r', b=.006); [s.box('iron', '#3a3735', -.402, -.394, .22+j*.05, .245+j*.05, a+.08, b-.08, ao=False, skip='r') for j in range(5)]
    for z, c in ((-.15, '#3cff99'), (.15, '#4ab8ff')): led(s, 'glow-1.8', c, -.40, .84, z, .05, .04)
    s.part('stand-5', (3.8, 0, -2.0)); s.cyl('steel', '#8b8c91', (0, -.25, 0), (0, 1.16, 0), .06, n=s.n(5, 12, 18)); s.dust = ('#b0714e', .30)
    with s.push((0, 1.2, 0), roll=29.7):         # a solar panel, tilted: cells in a frame, purlins behind
        s.box('steel', '#a9aaaf', -.81, .81, -.045, 0, -1.2, 1.2, ao=False, b=-.006); s.box('glazing', '#2a2f4d', -.77, .77, 0, .006, -1.16, 1.16, skip='d', ao=False, tone=lambda q, n, c: mix(c, rgb('#b0714e'), .22+.2*noise(q, 1.4, 2)))
        if s.lod: [s.box('steel', '#8d93ab', x-.005, x+.005, .006, .010, -1.16, 1.16, skip='dns', ao=False) for x in (-.39, 0, .39)]; [s.box('steel', '#8d93ab', -.77, .77, .006, .010, z-.005, z+.005, skip='dlr', ao=False) for z in (-.77, -.39, 0, .39, .77)]; [s.box('steel', '#7b7c81', x-.03, x+.03, -.10, -.045, -1.1, 1.1, ao=False) for x in (-.45, .45)]
@scene('scene-greenhouse', {'painted-metal': look('painted-metal-worn', 2.5, .4), 'steel': WORN['steel'], 'film': look('canvas', 1.2, .35, roughness=.3)})
def greenhouse(s):
    s.main(); s.dust = ('#b0714e', .5); s.tube('drape-steel', '#a29d97', [(-4, 1.60, -1.2), (-4, 1.60, 1.2)], .055, s.n(4, 10, 16), ao=False)
    def film(q, n, c):      # rows of plants seen through the film, dust thick along the crown and drifted at the foot
        g = clamp((1.25+.55*noise((q[0]*1.6, 0, q[2]), 1, 5)-q[1])*1.3)*clamp((q[1]-.12)*4); c = mix(c, mix(rgb('#5f8a4a'), rgb('#3f6b3a'), .5+.5*noise(q, 3.2, 2)), .72*g); d = clamp((n[1]-.55)*1.7+.4*noise(q, .9, 3))+clamp((.35-q[1])*1.6); return mix(c, rgb('#b98463'), clamp(d)*.62)
    for i, z0 in ((1, -3.4), (2, 3.4)):
        s.part(f'stand-{i}', (0, 0, z0)); m = s.n(8, 16, 28); r = 2.70; H = 2.60; nu = s.n(6, 25, 50)
        A = lambda a, k=1: (r*k*cos(a), H*k*max(0, sin(a))**.92-.0) ; T = [pi*j/m for j in range(m+1)]
        s.sheet('film', '#d6dfd0', lambda u, v: (lerp(-7, 7, u), A(pi*v)[1], A(pi*v)[0]*1.0), nu, m, crease=40, ao=False, tone=film)
        s.box('concrete', '#a8988c', -7.05, 7.05, -.35, .10, -2.78, 2.78, skip='d', b=.02) if False else [s.box('concrete', '#a8988c', -7.05, 7.05, -2.4, .14, *sorted((g*2.62, g*2.80)), skip='d', b=.02) for g in (-1, 1)]
        for x, g in ((-7, -1), (7, 1)):         # end walls: a metal bulkhead, seamed, in a ring frame
            P = [(x, A(t)[1], A(t)[0]) for t in T]+[(x, 0, -r), (x, 0, r)]; s.box('concrete', '#a8988c', *sorted((x-g*.2, x+g*.04)), -2.4, .13, -2.70, 2.70, skip='d', b=.02); P = P if newell(P)[0]*g > 0 else P[::-1]; s.add([P], 'painted-metal', '#d3cec6', tone=lambda q, n, c: mix(c, rgb('#b98463'), .4*clamp(1-q[1]/.7)))
            if s.lod: s.tube('steel', '#8f8a85', [(x, A(t)[1], A(t)[0]) for t in T], .06, s.n(3, 6, 9), ao=False)
            if s.lod: [s.box('painted-metal', '#b8b2aa', *sorted((x, x+g*.03)), 0, H*math.sqrt(max(0, 1-(z/r)**2))**.92-.05, z-.025, z+.025, ao=False, skip='d') for z in (-1.9, -1.15, 1.15, 1.9)]; [s.box('painted-metal', '#b8b2aa', *sorted((x, x+g*.03)), 1.42, 1.48, *q, ao=False) for q in ((-2.35, -1.15), (1.15, 2.35))]
        for x in (-5.6, -2.8, 0, 2.8, 5.6): P = [(x, A(t, 1.012)[1], A(t, 1.012)[0]) for t in T]; s.tube('glow', '#6fe78b', P, .034, s.n(3, 4, 8), caps=False, ao=False) if s.lod else s.add([[(x-.035, *P[j][1:]), (x-.035, *P[j+1][1:]), (x+.035, *P[j+1][1:]), (x+.035, *P[j][1:])] for j in range(m)], 'glow', '#6fe78b', ao=False)       # the grow lights' hoops
        if s.lod: [s.tube('steel', '#9a9590', [(x, A(t, 1.006)[1], A(t, 1.006)[0]) for t in T], .022, 4, caps=False, ao=False) for x in (-4.2, -1.4, 1.4, 4.2)]; [s.tube('steel', '#9a9590', [(-7, A(t, 1.012)[1], A(t, 1.012)[0]), (7, A(t, 1.012)[1], A(t, 1.012)[0])], .018, 4, caps=False, ao=False) for t in (pi*.25, pi*.5, pi*.75)]
        # the airlock: a chamfered box, its hatch lit, a rail and a control panel
        s.box('concrete', '#a8988c', -9.02, -7.0, -2.4, -.02, -.96, .96, skip='dr'); [s.box('concrete', '#a8988c', -9.5-.3*(i+1), -9.5-.3*i, -.18*(i+1)-(.3 if i < 6 else 1), .03-.18*(i+1), -.70, .70, b=-.012, skip='rd') for i in range(s.n(0, 7, 7))]; s.box('painted-metal', '#d8d4cd', -8.95, -6.98, -.04, 2.10, -.90, .90, b=.10, skip='d'); s.box('steel', '#8f8a85', -9.03, -8.93, -.05, 1.90, -.62, .62, b=.03, ao=False); s.box('glow', '#7ccb98', -9.045, -9.03, .16, 1.68, -.40, .40, ao=False, skip='r')
        if s.lod == 0: s.prism('concrete', '#a8988c', [(-11.6, -2.26), (-8.93, -2.4), (-8.93, .03), (-9.5, .03), (-11.6, -1.23)], -.70, .70, ao=False)      # the landing and its flight, as one ramp
        if s.lod:
            s.box('steel', '#6d6864', -9.06, -9.044, .84, .92, -.40, .40, ao=False, skip='r'); s.tube('steel', '#5a5552', [(-9.05, 1.2+.11*sin(a), .0+.11*cos(a)) for a in [2*pi*j/12 for j in range(12)]], .014, 5, closed=True, ao=False); [s.box('painted-metal', '#c4beb6', x-.03, x+.03, -.2, 2.115, -.915, .915, ao=False, skip='d') for x in (-8.3, -7.5)]
            s.box('concrete', '#a8988c', -9.5, -8.93, -2.4, .03, -.70, .70, b=.02, skip='d'); s.box('iron', '#3a3533', -8.99, -8.94, 1.05, 1.35, .68, .84, ao=False, skip='r')
    s.part('stand-3', (-4, 0, 0)); n = s.n(8, 22, 36); s.lathe('painted-metal', '#bdb8b1', [(.74, -.25), (.74, .06), (.69, .08), (.69, 1.0), (.705, 1.02), (.705, 1.08), (.69, 1.10), (.69, 1.86), (.60, 1.98), (.38, 2.05), (.14, 2.06), (.14, 2.14), (.10, 2.16)] if s.lod else [(.7, -.2), (.7, 1.86), (.4, 2.05)], n, crease=30)
    if s.lod: [s.tube('steel', '#8f8a85', [(-.72, .1, g), (-.72, 1.95, g)], .014, 4, ao=False) for g in (-.16, .16)]; [s.tube('steel', '#8f8a85', [(-.72, .25+.27*i, -.16), (-.72, .25+.27*i, .16)], .011, 4, caps=False, ao=False) for i in range(7)]
    for i, z, w in ((4, -1, .42), (5, 0, .39), (6, 1, .43)): s.part(f'stand-{i}', (-8.6, 0, z)); cargo_crate(s, .55, w, '#d9923a', (6, -5, 9)[i-4])

@scene('scene-fuel-stop', {**WEATHERED, 'steel': WORN['steel'], 'iron': WORN['iron'], 'painted-metal': look('painted-metal-worn', 4, .25), 'drape-metal': look('painted-metal-worn', 4, .25), 'render': look('render-rough', 1.5, .9)})
def fuel_stop(s):
    cream, red, teal, grey = '#e6d8b8', '#b8432f', '#3f8583', '#8d9194'; s.main()
    for z in (-3.4, 3.4): s.box('drape-metal', cream, -9.72, -9.48, -.25, 4.32, z-.12, z+.12, b=.025, skip='du', ao=False, tone=lambda q, n, c: tuple(v*lerp(.7, 1, clamp(q[1]/.5)) for v in c))
    if s.lod: [s.box('drape-metal', red, -9.73, -9.47, .02, .75, z-.13, z+.13, skip='du', ao=False) for z in (-3.4, 3.4)]
    # -- the canopy and its island
    s.part('stand-1', (-7, 0, 0)); s.box('painted-metal', cream, -3.60, 3.60, 4.30, 4.78, -4.60, 4.60, b=.05, ao=False); s.box('painted-metal', red, -3.63, 3.63, 4.42, 4.62, -4.63, 4.63, skip='du', ao=False); s.box('painted-metal', teal, -3.62, 3.62, 4.345, 4.385, -4.62, 4.62, skip='du', ao=False) if s.lod else None
    if s.lod:
        text(s, 'plain', '#f1ead6', 'RED MESA FUEL', -3.6345, 4.455, 0, .13, w=.2); [s.box('painted-metal', '#d8ccb0', x-.02, x+.02, 4.292, 4.302, -4.5, 4.5, ao=False, skip='uns') for x in (-2.4, -1.2, 0, 1.2, 2.4)]
        for x in (-1.6, 1.6):
            for z in (-2, 2): s.box('iron', '#d8d4c8', x-.45, x+.45, 4.24, 4.30, z-.12, z+.12, ao=False, skip='u', b=.012)
    s.box('concrete', '#b5b0a6', -.58, .58, -.8, .15, -2.72, 2.72, b=.03, skip='d'); 
    for z in (-2.45, 2.45) if s.lod else (): s.tube('painted-metal', '#d9b13c', [(-.30, .1, z), (-.30, .72, z), (-.22, .80, z), (.22, .80, z), (.30, .72, z), (.30, .1, z)], .035, s.n(3, 8, 12), ao=False)
    for z, c in ((-1.6, red), (1.6, teal)):       # two old pumps with round-shouldered cabinets
        with s.push((0, .15, z)):
            s.box('painted-metal', '#d8d2c2', -.29, .29, 0, .10, -.21, .21, ao=False); s.box('painted-metal', c, -.28, .28, .10, 1.42, -.20, .20, b=.035, ao=False); s.box('painted-metal', cream, -.29, .29, 1.42, 1.62, -.21, .21, b=.05, ao=False)
            s.box('iron', '#22242a', -.300, -.28, .86, 1.28, -.155, .155, ao=False, skip='r', b=.008); s.box('glow', '#e2c78c', -.31, -.30, 1.11, 1.21, -.12, .12, ao=False, skip='r')
            if s.lod:
                [s.box('plain', '#e6e2d4', -.306, -.30, .93+j*.075, .975+j*.075, -.12, .12, ao=False, skip='r') for j in range(2)]; s.lathe  
                with s.push((-.02, 1.62, 0)): s.cyl('steel', '#b9bdc0', (0, 0, 0), (0, .06, 0), .05, n=10, ao=False); s.push(((1, 0, 0), (0, 0, 1), (0, -1, 0), (0, .20, 0))); s.lathe('enamel', '#efe9da', [(.10, -.05), (.155, -.03), (.155, .03), (.10, .05)], s.n(6, 18, 28), bottom=True, ao=False); s.m = s.stack.pop()
                s.box('steel', '#8d9194', -.08, .08, .98, 1.12, .20, .245, ao=False, b=.008); s.tube('rope', '#1d1e21', [(.0, .80, .20), (.0, .74, .32), (-.02, .42, .40), (-.02, .24, .34), (0, .36, .25), (0, .86, .25)], .016, s.n(3, 6, 9), ao=False); s.tube('steel', '#b9bdc0', [(.0, .86, .25), (0, 1.08, .26), (-.04, 1.16, .26), (-.12, 1.16, .26)], .014, 6, ao=False)
    s.part('footing-2', (-7, 0, 0))
    for z in (-3.4, 3.4): s.box('painted-metal', cream, 2.48, 2.72, -.25, 4.32, z-.12, z+.12, b=.025, skip='du', tone=lambda q, n, c: tuple(v*lerp(.7, 1, clamp(q[1]/.5)) for v in c)); s.box('painted-metal', red, 2.47, 2.73, .02, .75, z-.13, z+.13, skip='du') if s.lod else None
    # -- the store
    s.part('footing-3', (1, 0, 0)); s.box('render', cream, 0, 6, -.3, 3.32, -5.5, 5.5, skip='ud', tone=lambda q, n, c: tuple(v*lerp(.80, 1, clamp((q[1])/.7)) for v in c)); footing(s, 'concrete', '#9a948a', 0, 6, -5.5, 5.5, .16, -2.4, .06)
    with s.push((3, 0, 0), yaw=180): cellar_door(s, -3.07, 2.4, w=1.5, h=1.7, col='#6b7072', mat='painted-planks', stone=('concrete', '#8a857c')); [cellar_window(s, -3.07, z, stone=('concrete', '#8a857c')) for z in (-3.6, -.8)]
    s.add([[(0, 3.30, 5.5), (6, 3.30, 5.5), (6, 3.30, -5.5), (0, 3.30, -5.5)]], 'gravel', '#8f8a80', ao=False)
    for a in ((-.15, .10, -5.65, 5.65), (5.9, 6.15, -5.65, 5.65), (.10, 5.9, -5.65, -5.40), (.10, 5.9, 5.40, 5.65)): s.box('painted-metal', red, a[0], a[1], 3.24, 3.66, a[2], a[3], b=-.02, ao=False)
    s.box('painted-metal', cream, -.17, .12, 3.66, 3.72, -5.67, 5.67, ao=False)
    lit = '#3a4c56'
    for z0, z1 in ((-4.30, -1.70), (1.70, 4.30)):       # plate-glass windows, posters, a shelf or two within
        casement(s, 0, .75, 2.12, z0, z1, glass=lit, frame_='#c9c9c2', mat='painted-planks', bars=(2, 0), sill=('concrete', '#b5b0a6'), w=.06)
        if s.lod:
            R = random.Random(z0); [s.add([[(-.0072, .86, u), (-.0072, .86, u+.12), (-.0072, .86+h, u+.12), (-.0072, .86+h, u)]], 'plain', R.choice(('#8a5a3a', '#7a7f52', '#a08a4a', '#5f7480', '#94493c')), ao=False, vary=.12) for u, h in [(z0+.14+k*.155, R.uniform(.12, .34)) for k in range(15)] if u+.12 < z1-.1]
            q = z0+.30 if z0 < 0 else z1-.86; s.add([[(-.0085, 1.40, q), (-.0085, 1.40, q+.56), (-.0085, 1.94, q+.56), (-.0085, 1.94, q)]], 'plain', '#d9b13c' if z0 < 0 else '#efe9da', ao=False); text(s, 'plain', '#a5382a', 'ICE' if z0 < 0 else 'OPEN', -.0095, 1.58, q+.28, .17, w=.18)
    s.box('painted-planks', '#7a3f2c', -.05, 0, .16, 2.12, -.50, .50, ao=False, skip='r', b=.01); s.box('glazing', lit, -.056, -.05, .95, 1.98, -.36, .36, ao=False, skip='r'); s.box('painted-planks-z', '#c9c9c2', -.08, 0, 2.12, 2.22, -.60, .60, ao=False, skip='r'); [s.box('painted-planks', '#c9c9c2', -.08, 0, .1, 2.12, *q, ao=False, skip='r') for q in ((-.60, -.50), (.50, .60))]
    if s.lod: s.tube('steel', '#b9bdc0', [(-.055, 1.0, .40), (-.10, 1.0, .40), (-.10, 1.3, .40), (-.055, 1.3, .40)], .011, 5, ao=False)
    s.box('concrete', '#aaa498', -1.5, 0, -2.4, .06, -5.5, 5.5, b=.02, skip='dr'); [s.box('concrete', '#b1ab9f', -1.5-.30*(i+1), -1.5-.30*i, -.17*(i+1)-(.3 if i < 6 else 1), .06-.17*(i+1), -1.3, 1.3, b=-.012, skip='rd') for i in range(s.n(0, 3, 3))]
    # the awning: striped canvas on a frame
    k = s.n(4, 14, 28); Z = [lerp(-4.2, 4.2, i/k) for i in range(k+1)]
    if s.lod == 0: s.add([[(-1.40, 2.42, -4.2), (-1.40, 2.42, 4.2), (0, 2.82, 4.2), (0, 2.82, -4.2)], [(-1.40, 2.24, -4.2), (-1.40, 2.24, 4.2), (-1.40, 2.42, 4.2), (-1.40, 2.42, -4.2)]], 'cloth', mix(rgb(teal), rgb('#e8e0cc'), .5), ao=False)
    for c in (0, 1) if s.lod else (): s.add([[(-1.40, 2.42, Z[i]), (-1.40, 2.42, Z[i+1]), (0, 2.82, Z[i+1]), (0, 2.82, Z[i])] for i in range(k) if i*14//k % 2 == c]+[[(-1.40, 2.24, Z[i]), (-1.40, 2.24, Z[i+1]), (-1.40, 2.42, Z[i+1]), (-1.40, 2.42, Z[i])] for i in range(k) if i*14//k % 2 == c], 'cloth', (teal, '#e8e0cc')[c], ao=False, vary=.03)
    if s.lod: [s.tube('steel', grey, [(-.02, 2.40, z), (-1.38, 2.40, z), (-.02, 2.80, z)], .014, 4, ao=False) for z in (-4.18, 0, 4.18)]
    # the roof sign and what else is up there
    for z in (-2.2, 2.2): s.box('steel', grey, 1.44, 1.56, 3.30, 4.45, z-.06, z+.06, ao=False, skip='d'); s.beam('steel', grey, (1.56, 4.6, z), (2.5, 3.32, z), .05, ao=False)
    s.box('painted-metal', red, 1.40, 1.60, 4.40, 5.68, -2.8, 2.8, b=.04, ao=False); s.box('painted-metal', cream, 1.375, 1.40, 4.50, 5.58, -2.68, 2.68, ao=False, skip='r')
    if s.lod: text(s, 'plain', '#a5382a', 'RED MESA', 1.373, 4.98, 0, .46, w=.2); text(s, 'plain', '#2f6f6d', 'STORE - COLD DRINKS', 1.373, 4.65, 0, .19, w=.17); s.box('steel', '#a9adb0', 3.6, 4.8, 3.30, 4.05, 1.2, 2.4, b=.03, ao=False, skip='d'); [s.box('iron', '#3a3c40', 3.585, 3.60, 3.42+j*.07, 3.455+j*.07, 1.32, 2.28, ao=False, skip='r') for j in range(8)]; s.cyl('steel', '#8d9194', (4.6, 3.3, -3), (4.6, 4.2, -3), .09, n=10, ao=False)
    for yw, cx in ((90, -3), (-90, 3)):
        with s.push((3, 0, 0), yaw=yw): casement(s, -5.5, 1.35, 2.15, -.7, .7, glass=lit, frame_='#c9c9c2', bars=(1, 0), sill=('concrete', '#b5b0a6'))
    with s.push((3, 0, 0), yaw=180): plank_door(s, -3, .1, 2.1, -2.6, -1.7, '#6b7072', mat='painted-planks', step=None); casement(s, -3, 1.5, 2.1, .4, 1.5, glass=lit, frame_='#c9c9c2', bars=(1, 0))
    # ice chest, drinks machine, bench under the awning
    s.box('enamel', '#e6e8e6', -.90, -.10, .08, .98, -2.35, -.85, b=.05, ao=False); s.box('enamel', '#33607f', -.92, -.08, .98, 1.06, -2.37, -.83, b=.03, ao=False); s.box('enamel', '#33607f', -.905, -.90, .30, .78, -2.2, -1.0, ao=False, skip='r'); text(s, 'plain', '#f1f1ed', 'ICE', -.907, .40, -1.6, .28, w=.22) if s.lod else None
    s.box('enamel', '#a93a2e', -.75, -.05, .10, 1.80, 4.30, 5.10, b=.05, ao=False); s.box('iron', '#22242a', -.76, -.75, .82, 1.66, 4.38, 4.86, ao=False, skip='r')
    if s.lod: [s.box('plain', ('#d9b13c', '#cfd4d6', '#4f8fc0', '#e6e2d4')[(i+j) % 4], -.766, -.76, .90+j*.19, 1.03+j*.19, 4.42+i*.11, 4.49+i*.11, ao=False, skip='r') for i in range(4) for j in range(4)]; s.box('steel', '#c9ccce', -.765, -.75, 1.0, 1.5, 4.90, 5.04, ao=False, skip='r'); s.box('iron', '#15161a', -.765, -.75, .28, .50, 4.42, 4.86, ao=False, skip='r')
    with s.push((-.50, .06, 1.9)): bench(s, -1, wood='#8f6c48')
    # -- the tall sign
    s.part('stand-4', (-11.5, 0, 9.5)); [s.cyl('steel', grey, (x, -.3, 0), (x, 9.0, 0), .085, .07, n=s.n(5, 12, 20)) for x in (-.55, .55)]; s.box('concrete', '#b5b0a6', -.85, .85, -.3, .12, -.30, .30, b=.03, skip='d')
    s.box('painted-metal', red, -1.40, 1.40, 7.20, 8.80, -.15, .15, b=.05, ao=False); s.box('painted-metal', cream, -.90, .90, 5.60, 6.50, -.10, .10, b=.03, ao=False); s.box('glow', '#f3c66a', -1.30, 1.30, 6.91, 7.01, -.15, .15, ao=False, b=.02); s.box('painted-metal', '#8a3324', -1.34, 1.34, 7.01, 7.20, -.12, .12, ao=False, skip='du')
    for yw in (90, -90):
        with s.push((0, 0, 0), yaw=yw): s.box('painted-metal', cream, -.165, -.15, 7.36, 8.62, -1.24, 1.24, ao=False, skip='r'); s.lod and (text(s, 'plain', '#a5382a', 'RED', -.167, 8.08, 0, .40, w=.21), text(s, 'plain', '#a5382a', 'MESA', -.167, 7.50, 0, .40, w=.21), text(s, 'plain', '#2f6f6d', 'FUEL', -.102, 6.10, 0, .24, w=.2), text(s, 'plain', '#33353a', '1.59', -.102, 5.72, 0, .26, w=.18))
    for i, x, z, m, c in ((5, 1.6, 7.2, 'painted-metal', '#33658f'), (6, 2.3, 7.2, 'painted-metal', '#a93a2e'), (7, 1.6, 7.9, 'steel', '#7e8285'), (8, 2.3, 7.9, 'painted-metal', '#c4902f')): s.part(f'stand-{i}', (x, 0, z)); drum(s, m, c)
    s.part('stand-9', (-1.5, 0, -8)); R = random.Random('tyres')       # four worn tyres
    if s.lod == 0: s.cyl('tyre-rubber', '#343436', (0, 0, 0), (0, .92, 0), .41, n=9, caps='u')
    for i in range(4 if s.lod else 0):
        with s.push((R.uniform(-.03, .03), .11+.232*i, R.uniform(-.03, .03))):
            r, t = .42, .11; n = s.n(7, 13, 36); s.lathe('tyre-rubber', '#38383a', [(r*.64, t*.75), (r*.60, t*.4), (r*.60, -t*.4), (r*.64, -t*.75)][::1], n, top=False, ao=False, crease=60); s.lathe('tyre-rubber', '#333335', [(r*.64, -t*.75), (r*.74, -t), (r*.93, -t*.94), (r, -t*.62), (r, -t*.15), (r*.975, -t*.12), (r*.975, t*.12), (r, t*.15), (r, t*.62), (r*.93, t*.94), (r*.74, t), (r*.64, t*.75)] if s.lod == 2 else [(r*.64, -t*.75), (r*.80, -t), (r, -t*.62), (r, t*.62), (r*.80, t), (r*.64, t*.75)] if s.lod else [(r*.64, -t), (r, -t*.6), (r, t*.6), (r*.64, t)], n, top=False, ao=False, crease=40)
    s.part('stand-10', (7.5, 0, -8)); n, m = s.n(7, 20, 34), s.n(2, 4, 7); r = .70       # the gas tank on its saddles
    with s.push(((1, 0, 0), (0, 0, 1), (0, -1, 0), (0, .95, 0))):
        P = [(max(.001, r*sin(pi/2*j/m)), -1.42-.46*cos(pi/2*j/m)) for j in range(m+1)]; s.lathe('painted-metal', '#e2e2dd', P+[(q, -y) for q, y in P[::-1]], n, top=False, crease=60, ao=False)
        if s.lod: [s.lathe('painted-metal', '#c9c9c3', [(r+.006, y-.03), (r+.006, y+.03)], n, top=False, crease=60, ao=False) for y in (-1.42, 1.42)]
    if s.lod: s.lathe('painted-metal', '#d5d5cf', [(.20, 1.62), (.20, 1.82), (.17, 1.88), (.001, 1.90)], 16, top=False, ao=False); s.tube('steel', '#b08a3a', [(.1, 1.75, 0), (.45, 1.75, .0), (.78, 1.2, 0), (.78, .0, 0)], .014, 5, ao=False); text(s, 'plain', '#a5382a', 'GAS', -r-.004, .84, 0, .30, w=.2)
    for i, z in ((11, -9), (12, -7)): s.part(f'stand-{i}', (7.5, 0, z)); s.box('concrete', '#a29c90', -.62, .62, -.2, .12, -.16, .16, b=.02, skip='d'); s.prism('steel', '#8a8e91', [(-.55, .12), (.55, .12), (.55, .52)]+[(.71*cos(a), .95+.71*sin(a)) for a in [lerp(-.62, -pi+.62, j/6) for j in range(7)]]+[(-.55, .52)], -.08, .08)
