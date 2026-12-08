"""Crafting banner: a smith mid-swing at the anvil by a glowing forge, sparks flying; an alchemy table at the side. Original art for the addon.
    python forge_art.py <out.tga> [preview.png]   (writes Media/CraftingBanner.tga: 1024x256 RGBA, uncompressed)
"""
# --- shared banner kit (the same night palette as the Camping banner) ---------------------------------------------
import math, random, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

W, H = 1024, 256
S = 2  # supersample
w, h = W * S, H * S
BG = (17, 18, 22)          # the window background the bottom edge fades into
SIL = (10, 10, 14)         # silhouettes
NIGHT = [(0.0, (12, 16, 30)), (1.0, (26, 32, 48))]


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(len(a)))


def mask():
    m = Image.new("L", (w, h), 0)
    return m, ImageDraw.Draw(m)


class Scene:
    def __init__(self, stops=NIGHT, seed=7):
        random.seed(seed)
        col = Image.new("RGB", (1, h))
        for y in range(h):
            t = y / (h - 1)
            for i in range(len(stops) - 1):
                (t0, c0), (t1, c1) = stops[i], stops[i + 1]
                if t0 <= t <= t1:
                    col.putpixel((0, y), lerp(c0, c1, (t - t0) / max(1e-6, t1 - t0)))
                    break
        self.img = col.resize((w, h)).convert("RGBA")

    # -- painting -----------------------------------------------------------------------------------------------
    def fill(self, m, color):
        self.img.paste(tuple(color[:3]) + (255,), (0, 0), m)

    def draw(self):
        return ImageDraw.Draw(self.img, "RGBA")  # blends: a colour's alpha is how much of it shows

    def stars(self, n=220, maxy=0.55, seed=3, keep=None):
        random.seed(seed)
        d = self.draw()
        for _ in range(n):
            x, y = random.randrange(w), random.randrange(int(h * maxy))
            if keep and not keep(x / w, y / h):
                continue
            a = random.randint(60, 200); s = random.choice([1, 1, 1, 2, 2, 3])
            d.ellipse([x, y, x + s, y + s], fill=(220, 228, 255, a))

    def light(self, cx, cy, color, r, k=1.0, squash=1.0, core=None):
        """Additive light: a soft blurred pool, strongest in the middle, only where it is (no wash over the scene)."""
        L = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(L)
        for i in range(24, 0, -1):
            rr = r * i / 24
            v = int(255 * (1 - i / 24) ** 1.6 * k)
            d.ellipse([cx - rr, cy - rr * squash, cx + rr, cy + rr * squash], fill=min(255, v))
        L = L.filter(ImageFilter.GaussianBlur(r * 0.18))
        self.add(L, color)
        if core:
            self.light(cx, cy, core, r * 0.25, k, squash)

    def add(self, L, color):
        layer = Image.merge("RGB", [L.point(lambda v, c=c: v * c // 255) for c in color[:3]])
        rgb = ImageChops.add(self.img.convert("RGB"), layer)
        self.img = rgb.convert("RGBA")

    def sil(self, m, color=SIL, lights=(), rim=1.1):
        """A silhouette from mask m, edge-lit from each light (x, y, colour, strength, reach); color None: the rim only."""
        if color is not None:
            self.fill(m, color)
        bb = m.getbbox()
        if not bb:
            return
        cx, cy = (bb[0] + bb[2]) / 2, (bb[1] + bb[3]) / 2
        for (lx, ly, col, k, reach) in lights:
            dx, dy = lx - cx, ly - cy
            n = math.hypot(dx, dy) or 1
            ox, oy = int(round(dx / n * rim * S)), int(round(dy / n * rim * S))
            shifted = ImageChops.offset(m, -ox, -oy)
            edge = ImageChops.subtract(m, shifted).filter(ImageFilter.GaussianBlur(0.45 * S))
            fall = falloff(lx, ly, reach)
            edge = ImageChops.multiply(edge, fall).point(lambda v: min(255, int(v * k)))
            self.img.paste(tuple(col[:3]) + (255,), (0, 0), edge)

    def sparks(self, cx, cy, n, spread, rise, color=(255, 190, 90), seed=11, size=(1, 1.5, 2)):
        random.seed(seed)
        d = self.draw()
        for _ in range(n):
            x = cx + random.uniform(-spread, spread) * S; y = cy - random.uniform(rise[0], rise[1]) * S
            r = random.choice(size) * S
            d.ellipse([x - r, y - r, x + r, y + r], fill=tuple(color) + (random.randint(90, 220),))

    def moon(self, cx, cy, r, cut=0.32, color=(232, 228, 210), halo=(60, 64, 80), halo_r=3.0, full=False, angle=-0.45):
        """A crescent cut with a mask (no disc left behind), with a faint halo."""
        self.light(cx, cy, halo, r * halo_r, 0.55)
        m, d = mask()
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
        if not full:
            ox, oy = math.cos(angle) * r * cut * 2, math.sin(angle) * r * cut * 2
            d.ellipse([cx - r + ox, cy - r + oy, cx + r + ox, cy + r + oy], fill=0)
        m = m.filter(ImageFilter.GaussianBlur(0.5 * S))
        self.fill(m, color)
        return m

    def hills(self, base, amp, col, seed, step, freq=3.1, x0=0, x1=None):
        random.seed(seed)
        x1 = w if x1 is None else x1
        m, d = mask()
        pts = [(x0, h)]
        for x in range(int(x0), int(x1) + step, step):
            y = base + amp * math.sin(x / (w / freq) + seed) + random.uniform(-amp * 0.25, amp * 0.25)
            pts.append((x, y))
        pts.append((x1, h))
        d.polygon(pts, fill=255)
        self.fill(m, col)

    def pine(self, d, x, base, ht):
        for i in range(5):
            f = i / 5
            half = ht * 0.18 * (0.5 + f)
            d.polygon([(x, base - ht), (x - half, base - ht * (0.62 - f * 0.12) + f * ht * 0.5),
                       (x + half, base - ht * (0.62 - f * 0.12) + f * ht * 0.5)], fill=255)
        d.rectangle([x - 3 * S, base - ht * 0.12, x + 3 * S, base], fill=255)

    def pines(self, xs, base, hrange, col, seed=3):
        random.seed(seed)
        m, d = mask()
        for x in xs:
            self.pine(d, x + random.randint(-8, 8) * S, base, random.randint(*hrange) * S)
        self.fill(m, col)

    def facets(self, m, col, var=4, cell=26, seed=5):
        """Fills mask m with col as low-poly rock: jittered triangles a few shades apart."""
        random.seed(seed)
        layer = Image.new("RGBA", (w, h), tuple(col) + (255,))
        d = ImageDraw.Draw(layer)
        c = cell * S
        nx, ny = w // c + 2, h // c + 2
        g = [[(i * c + random.uniform(-0.4, 0.4) * c, j * c + random.uniform(-0.4, 0.4) * c) for j in range(ny)] for i in range(nx)]
        for i in range(nx - 1):
            for j in range(ny - 1):
                a, b, cc, dd = g[i][j], g[i + 1][j], g[i + 1][j + 1], g[i][j + 1]
                for tri in ((a, b, cc), (a, cc, dd)):
                    k = random.randint(-var, var)
                    d.polygon(tri, fill=tuple(max(0, min(255, v + k)) for v in col) + (255,))
        self.img.paste(layer, (0, 0), m)

    def finish(self, out_tga, out_png=None):
        img = self.img.resize((W, H), Image.BOX)  # a box filter: no light halos round dark shapes
        img.putalpha(255)
        px = img.load()
        for y in range(H - 40, H):
            t = (y - (H - 40)) / 40
            for x in range(W):
                r, g, b, a = px[x, y]
                px[x, y] = (int(r + (BG[0] - r) * t), int(g + (BG[1] - g) * t), int(b + (BG[2] - b) * t), 255)
        img.save(out_tga)  # Pillow writes uncompressed TGA unless asked to compress
        if out_png:
            img.convert("RGB").save(out_png)


_fall = {}
def falloff(lx, ly, reach):
    """L mask: 255 at (lx, ly), fading to 0 at `reach` px (supersampled units)."""
    g = Image.radial_gradient("L").point(lambda v: max(0, 255 - int(v * 255 / 128)))  # 256x256, 255 centre
    size = int(reach * 2)
    g = g.resize((size, size))
    out = Image.new("L", (w, h), 0)
    out.paste(g, (int(lx - reach), int(ly - reach)))
    return out


def flame(d, x, base, fw, fh, col, lean=0.0):
    pts = []
    for i in range(0, 41):
        t = i / 40
        ang = math.pi * t
        rx = math.cos(ang) * fw
        ry = math.sin(ang) * fh * (0.25 + 0.75 * (1 - abs(0.5 - t) * 2) ** 1.5)
        pts.append((x - rx + lean * ry, base - ry))
    d.polygon(pts, fill=col)


def fire(scene, x, base, size=1.0, glow=(255, 140, 50), reach=180, k=0.9):
    """A torch or brazier flame with its light."""
    scene.light(x, base - 14 * size * S, glow, reach * S * size, k)
    d = scene.draw()
    flame(d, x, base, 9 * S * size, 30 * S * size, (230, 90, 30, 255))
    flame(d, x - 1 * S * size, base, 6 * S * size, 22 * S * size, (255, 150, 40, 255))
    flame(d, x + 1 * S * size, base, 3.5 * S * size, 13 * S * size, (255, 220, 120, 255))


# -- figures ---------------------------------------------------------------------------------------------------------
class Fig:
    """Draws into an L mask in local units: origin at the feet, y up, about 64 units tall standing; s = px per unit."""
    def __init__(self, d, x, base, s, flip=1):
        self.d, self.x, self.base, self.s, self.f = d, x, base, s * S, flip

    def P(self, u, v):
        return (self.x + u * self.s * self.f, self.base - v * self.s)

    def poly(self, pts):
        self.d.polygon([self.P(u, v) for u, v in pts], fill=255)

    def disc(self, u, v, r, ry=None):
        cx, cy = self.P(u, v)
        ry = r if ry is None else ry
        self.d.ellipse([cx - r * self.s, cy - ry * self.s, cx + r * self.s, cy + ry * self.s], fill=255)

    def limb(self, pts, widths):
        for i in range(len(pts) - 1):
            a, b = self.P(*pts[i]), self.P(*pts[i + 1])
            wd = widths[i] * self.s
            self.d.line([a, b], fill=255, width=max(1, int(wd)))
        for i, p in enumerate(pts):
            r = widths[min(i, len(widths) - 1)] * 0.5
            self.disc(p[0], p[1], r)

    def line(self, a, b, wd):
        self.d.line([self.P(*a), self.P(*b)], fill=255, width=max(1, int(wd * self.s)))

    def human(self, pose=None, head=(0, 58), hood=False, helm=False, cloak=None, robe=False, pack=False, pauldrons=False,
              hair=False, lean=0.0):
        p = {"hip": (0, 33), "neck": (0, 52),
             "la": [(-6, 50), (-8, 38), (-8, 27)], "ra": [(6, 50), (8, 38), (8, 27)],
             "ll": [(-3, 33), (-3.5, 17), (-4, 1)], "rl": [(3, 33), (3.5, 17), (4, 1)]}
        if pose:
            p.update(pose)
        hx, hy = p["hip"]; nx, ny = p["neck"]
        # legs and feet
        for k in ("ll", "rl"):
            self.limb(p[k], [6.2, 4.6, 3.6])
            fx, fy = p[k][-1]
            self.poly([(fx - 2, fy - 1), (fx + 5, fy - 1), (fx + 4.5, fy + 2.5), (fx - 2, fy + 3)])
        # torso
        self.poly([(nx - 7.2, ny - 0.5), (nx + 7.2, ny - 0.5), (hx + 5.4, hy - 1), (hx - 5.4, hy - 1)])
        self.disc(hx, hy, 5.4, 3.5)
        self.limb([(nx, ny - 1), (head[0], head[1] - 3)], [4])
        if robe:
            self.poly([(nx - 7, ny - 1), (nx + 7, ny - 1), (hx + 13, 0), (hx - 12, 0)])
        if cloak:
            c = cloak  # how far it swings back (+u is in front)
            self.poly([(nx - 7, ny - 1), (nx + 2, ny), (hx - 2, 10), (-c - 6, 2), (-c - 9, 8), (nx - 9, ny - 8)])
        if pack:
            self.poly([(nx - 6, ny - 1), (nx - 13, ny - 4), (nx - 13, ny - 17), (nx - 6, ny - 19)])
        # arms
        for k in ("la", "ra"):
            self.limb(p[k], [4.6, 3.8, 3.2])
            hx2, hy2 = p[k][-1]
            self.disc(hx2, hy2, 2.4)
        if pauldrons:
            self.disc(nx - 6.5, ny - 1.5, 4.2, 3.2); self.disc(nx + 6.5, ny - 1.5, 4.2, 3.2)
        hx3, hy3 = head
        self.disc(hx3, hy3, 4.4, 5.0)
        if hood:
            self.disc(hx3 - 0.6, hy3 + 0.6, 5.6, 6.2)
            self.poly([(hx3 - 5.8, hy3 + 2), (hx3 - 2, hy3 + 7.2), (hx3 - 8.5, hy3 + 3), (hx3 - 9, hy3 - 6), (hx3 - 4, hy3 - 6)])
        if helm:
            self.poly([(hx3 - 5, hy3 - 1), (hx3 - 4.5, hy3 + 5), (hx3, hy3 + 7), (hx3 + 4.5, hy3 + 5), (hx3 + 5.2, hy3 - 1)])
            self.poly([(hx3 - 1, hy3 + 6), (hx3 + 1, hy3 + 6), (hx3 + 0.5, hy3 + 10), (hx3 - 0.5, hy3 + 10)])
        if hair:
            self.poly([(hx3 - 4.5, hy3 + 2), (hx3 - 7, hy3 - 6), (hx3 - 4, hy3 - 9), (hx3 + 1, hy3 + 4)])
        return p

    def sword(self, hand, ang, length=22, wd=1.6):
        a = math.radians(ang)
        hx, hy = hand
        tip = (hx + math.cos(a) * length, hy + math.sin(a) * length)
        self.line(hand, tip, wd)
        guard = (math.cos(a + math.pi / 2) * 3.5, math.sin(a + math.pi / 2) * 3.5)
        g0 = (hx + math.cos(a) * 2, hy + math.sin(a) * 2)
        self.line((g0[0] - guard[0], g0[1] - guard[1]), (g0[0] + guard[0], g0[1] + guard[1]), 1.6)
        pom = (hx - math.cos(a) * 3, hy - math.sin(a) * 3)
        self.line(hand, pom, 1.6)
        return tip

    def shield(self, hand, r=8.5):
        u, v = hand
        self.poly([(u - r * 0.8, v + r), (u + r * 0.8, v + r), (u + r * 0.85, v - r * 0.1), (u, v - r * 1.2), (u - r * 0.85, v - r * 0.1)])

    def staff(self, hand, top, wd=1.4, knob=2.2):
        u, v = hand
        tu, tv = top
        bu, bv = u + (u - tu) * 0.9, v + (v - tv) * 0.9
        self.line((bu, max(0, bv)), top, wd)
        self.disc(tu, tv, knob)

    def bow(self, hand, ht=26):
        u, v = hand
        pts = [(u + 3.5 * math.sin(math.pi * t), v - ht / 2 + ht * t) for t in [i / 16 for i in range(17)]]
        for i in range(len(pts) - 1):
            self.line(pts[i], pts[i + 1], 1.6)
        self.line(pts[0], pts[-1], 0.5)


def wolf(d, x, base, s, flip=1, sit=False, howl=False):
    """A wolf in profile, facing +x (flip=-1 faces left). About 40 units long, 26 tall at the ears."""
    f = Fig(d, x, base, s, flip)
    if sit:
        f.poly([(-10, 0), (-12, 6), (-9, 14), (-4, 22), (0, 30), (5, 33), (8, 31), (6, 22), (5, 12), (7, 4), (10, 0)])
        f.poly([(3, 30), (6, 36), (8, 40), (10, 38), (12, 37), (17, 34), (18, 32), (13, 31), (10, 28), (6, 25)])
        f.poly([(6, 38), (7, 45), (9, 39)]); f.poly([(9, 39), (11, 45), (12, 38)])
        f.poly([(-11, 2), (-19, 3), (-24, 6), (-20, 1), (-12, -0.5)])
        f.limb([(4, 22), (5, 10), (5.5, 0.5)], [3.2, 2.6, 2.4])
        f.limb([(8, 22), (9, 10), (10, 0.5)], [3.2, 2.6, 2.4])
        return f
    # body: a deep chest, a tucked belly, a ruff at the neck
    f.poly([(-17, 19), (-13, 24), (-3, 24.5), (7, 26), (12, 28), (16, 24), (15, 14), (11, 10.5), (5, 11), (-3, 13.5), (-12, 13.5), (-17, 15)])
    if howl:
        f.poly([(8, 24), (12, 32), (16, 38), (19, 42), (21.5, 41), (20, 34), (18, 27), (16, 18)])
        f.poly([(15, 38), (16, 43), (18, 40)])
    else:
        f.poly([(7, 25), (11, 31), (15, 33), (19, 32.5), (24, 29.5), (27, 27.4), (26.6, 26), (21.5, 25), (18.5, 23), (17, 17), (13, 15)])
        f.poly([(12.8, 31), (13.8, 36), (16.4, 32)]); f.poly([(15.4, 32.4), (17.0, 36.4), (18.6, 31.8)])
    # a bushy tail, hanging
    f.poly([(-15, 22.5), (-20, 21), (-25, 16), (-28, 10), (-27, 7), (-24, 9), (-20, 13.5), (-16, 15.5)])
    # legs
    f.limb([(-12, 16), (-15, 8), (-13.5, 0.8)], [6.0, 3.4, 3.0])
    f.limb([(-9, 16), (-8, 8), (-9.5, 0.8)], [4.8, 3.0, 2.8])
    f.limb([(11, 14), (12, 7), (12.5, 0.8)], [5.2, 3.2, 2.9])
    f.limb([(7, 14), (6.5, 7), (5.5, 0.8)], [4.4, 2.9, 2.7])
    return f


# --- the scene ------------------------------------------------------------------------------------------

sc = Scene(seed=7)
sc.stars(220, 0.55)
sc.moon(w * 0.22, h * 0.26, 18 * S)
sc.hills(h * 0.64, 16 * S, (22, 28, 44), 2, 40 * S)
sc.pines(list(range(0, int(w * 0.34), 32 * S)) + list(range(int(w * 0.90), w + 30 * S, 30 * S)), h * 0.78, (60, 100), (16, 20, 30))

G = h * 0.88
FX = w * 0.52            # the forge
AX = w * 0.615           # the anvil
# the smithy's lean-to roof and posts
m, d = mask()
d.polygon([(FX - 120 * S, h * 0.34), (w * 0.78, h * 0.25), (w * 0.785, h * 0.29), (FX - 118 * S, h * 0.38)], fill=255)
d.rectangle([FX - 112 * S, h * 0.36, FX - 106 * S, G], fill=255)
d.rectangle([w * 0.765, h * 0.28, w * 0.771, G], fill=255)
sc.fill(m, (18, 18, 24))
# the forge: a stone hearth with a chimney
m, d = mask()
d.rectangle([FX - 70 * S, G - 86 * S, FX + 40 * S, G], fill=255)
d.polygon([(FX - 50 * S, G - 86 * S), (FX - 30 * S, h * 0.30), (FX - 4 * S, h * 0.30), (FX + 16 * S, G - 86 * S)], fill=255)
d.rectangle([FX - 30 * S, h * 0.10, FX - 4 * S, h * 0.32], fill=255)
sc.facets(m, (30, 28, 34), 4, 14, seed=9)
# smoke from the chimney
smoke = Image.new("L", (w, h), 0)
sd = ImageDraw.Draw(smoke)
for i in range(9):
    r = (10 + i * 5) * S
    cx_, cy_ = FX - 17 * S + i * i * 2.2 * S, h * 0.08 - i * 9 * S
    sd.ellipse([cx_ - r, cy_ - r, cx_ + r, cy_ + r], fill=max(0, 40 - i * 4))
sc.add(smoke.filter(ImageFilter.GaussianBlur(8 * S)), (120, 120, 140))
# the forge's mouth: a glowing coal bed
MOUTH = (FX - 15 * S, G - 50 * S)
sc.light(MOUTH[0], MOUTH[1], (190, 90, 30), 200 * S, 0.85)
m, d = mask()
d.rectangle([MOUTH[0] - 30 * S, MOUTH[1] - 6 * S, MOUTH[0] + 30 * S, MOUTH[1] + 18 * S], fill=255)
d.ellipse([MOUTH[0] - 30 * S, MOUTH[1] - 24 * S, MOUTH[0] + 30 * S, MOUTH[1] + 12 * S], fill=255)
sc.fill(m, (54, 20, 12))
coal = Image.new("L", (w, h), 0)
ImageDraw.Draw(coal).ellipse([MOUTH[0] - 34 * S, MOUTH[1] + 2 * S, MOUTH[0] + 34 * S, MOUTH[1] + 34 * S], fill=255)
coal = ImageChops.multiply(coal.filter(ImageFilter.GaussianBlur(7 * S)), m)
sc.add(coal, (230, 120, 40))
sc.add(coal.point(lambda v: max(0, v - 120) * 2), (60, 70, 40))
d = sc.draw()
random.seed(2)
for i in range(9):
    x = MOUTH[0] - 26 * S + i * 6.5 * S
    d.ellipse([x, MOUTH[1] + 12 * S + random.uniform(-1, 1) * S, x + 6 * S, MOUTH[1] + 18 * S], fill=(70, 22, 10, 255))

# the anvil on its stump, a glowing bar on it
lights = [(AX, G - 50 * S, (255, 170, 80), 2.0, 240 * S), (MOUTH[0], MOUTH[1], (255, 140, 60), 1.4, 320 * S)]
m, d = mask(); f = Fig(d, AX, G, 1.2)
f.poly([(-9, 0), (9, 0), (7, 22), (-7, 22)])
f.poly([(-16, 22), (14, 22), (10, 26), (12, 32), (18, 33), (20, 36), (-18, 36), (-26, 35), (-30, 33), (-17, 31), (-12, 26)])
sc.sil(m, color=(14, 13, 16), lights=lights[:1])
BAR = (AX - 5 * S, G - 44 * S)
sc.light(BAR[0], BAR[1], (255, 150, 60), 70 * S, 1.0)
d = sc.draw()
d.line([(BAR[0] - 20 * S, BAR[1]), (BAR[0] + 14 * S, BAR[1] - 1 * S)], fill=(255, 200, 110, 255), width=int(3 * S))
d.line([(BAR[0] - 8 * S, BAR[1] - 0.5 * S), (BAR[0] + 10 * S, BAR[1] - 1 * S)], fill=(255, 245, 200, 255), width=int(1.6 * S))

# the smith, hammer raised high, facing the anvil
m, d = mask(); f = Fig(d, AX + 34 * S, G + 2 * S, 1.55, flip=-1)
p = f.human({"neck": (2, 52), "hip": (0, 33),
             "la": [(-5, 51), (-2, 62), (3, 71)], "ra": [(7, 50), (8, 62), (4, 71)],
             "ll": [(-3, 33), (-9, 17), (-13, 1)], "rl": [(3, 33), (8, 17), (11, 1)]}, head=(3, 58))
f.poly([(-5, 50), (7, 50), (9, 22), (-7, 22)])  # the leather apron
f.line((3, 71), (-7, 84), 1.8)                    # the hammer's haft, back over the head
f.poly([(-12, 81), (-4, 89), (0, 85), (-8, 77)])  # and its head
sc.sil(m, lights=lights)

# sparks flying off the bar
random.seed(13)
d = sc.draw()
for _ in range(46):
    a = random.uniform(-math.pi * 0.95, -math.pi * 0.05)
    l = random.uniform(10, 90) * S
    x0, y0 = BAR[0] + random.uniform(-6, 6) * S, BAR[1] - 2 * S
    x1, y1 = x0 + math.cos(a) * l, y0 + math.sin(a) * l * 0.8
    tail = 0.12
    d.line([(x1 - (x1 - x0) * tail, y1 - (y1 - y0) * tail), (x1, y1)], fill=(255, random.randint(170, 230), 90, random.randint(120, 240)), width=S)

# the alchemy table on the right: a bench, bottles, one flask glowing
TX = w * 0.84
m, d = mask()
d.rectangle([TX - 60 * S, G - 36 * S, TX + 60 * S, G - 31 * S], fill=255)
d.rectangle([TX - 54 * S, G - 31 * S, TX - 49 * S, G], fill=255); d.rectangle([TX + 49 * S, G - 31 * S, TX + 54 * S, G], fill=255)
for bx, bh, bw in ((TX - 40 * S, 18, 6), (TX - 28 * S, 26, 5), (TX + 30 * S, 14, 9), (TX + 44 * S, 22, 6)):
    d.rectangle([bx - bw * S / 2, G - 36 * S - bh * S, bx + bw * S / 2, G - 36 * S], fill=255)
    d.ellipse([bx - bw * S, G - 36 * S - bh * 0.55 * S, bx + bw * S, G - 36 * S], fill=255)
d.line([(TX - 4 * S, G - 36 * S), (TX + 16 * S, G - 90 * S)], fill=255, width=2 * S)   # a retort stand
d.line([(TX + 16 * S, G - 90 * S), (TX + 30 * S, G - 82 * S)], fill=255, width=2 * S)
sc.sil(m, color=(14, 14, 18), lights=lights[1:])
FL = (TX + 8 * S, G - 50 * S)
sc.light(FL[0], FL[1], (30, 110, 95), 70 * S, 0.7)
d = sc.draw()
d.ellipse([FL[0] - 11 * S, FL[1] - 9 * S, FL[0] + 11 * S, FL[1] + 13 * S], fill=(70, 200, 165, 255))
d.rectangle([FL[0] - 3 * S, FL[1] - 22 * S, FL[0] + 3 * S, FL[1] - 6 * S], fill=(60, 160, 140, 255))
d.ellipse([FL[0] - 5 * S, FL[1] - 4 * S, FL[0] + 2 * S, FL[1] + 2 * S], fill=(210, 255, 240, 255))

m, d = mask()
d.polygon([(0, G), (w, G - 2 * S), (w, h), (0, h)], fill=255)
sc.fill(m, (15, 15, 20))
sc.light(AX, G, (90, 45, 15), 120 * S, 0.6, squash=0.25)

if __name__ == "__main__":
    sc.finish(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
