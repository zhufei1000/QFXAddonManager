"""Bake all manager button FlipBooks from procedural curves (NumPy, Pillow 12)."""
import io
import math
import struct
from pathlib import Path

import numpy as np
from PIL import Image

MEDIA = Path(__file__).resolve().parents[1] / "QFXAddonManager" / "Media"
NAMES = ("reload", "settings", "prism", "eclipse", "amethyst", "tide")
SHAPES = ("wide", "compact", "square", "circle")
TAU = math.tau


def smooth(x):
    x = np.clip(x, 0, 1)
    return x*x*(3-2*x)


def bell(x, width):
    return np.exp(-np.square(x / width))


def tint(a, b, mix):
    return np.float32(a) + (np.float32(b) - np.float32(a)) * mix[..., None]


def glint(x, y):
    # A compact white point, two tapered rays and a much softer coloured skirt.
    return (1.84*bell(x, 1.28)*bell(y, 1.22) + .49*bell(x, 4.6)*bell(y, 2.95)
            + .98*bell(x, 6.4)*bell(y, .45) + 1.08*bell(x, .55)*bell(y, 4.6))


class Contour:
    """Arc length clockwise from twelve o'clock, and signed normal distance."""

    def __init__(self, name, shape):
        if shape == "wide":
            w, h = {"reload": (45, 12), "settings": (55, 10),
                    "eclipse": (55, 10)}.get(name, (54, 12))
        else:
            w, h = (34, 16) if shape == "compact" else (24, 24)
        self.size = (64 if w == 24 else 128, 64)
        sx, sy = self.size
        y, x = np.mgrid[:2*sy, :2*sx].astype("float32")
        x = ((x+.5)/sx-1)*(w+8)
        y = ((y+.5)/sy-1)*(h+(7 if shape == "wide" else 8))
        radius = 24 if shape == "circle" else 2.3
        a, b = w-radius, h-radius
        u, v = abs(x)-a, abs(y)-b
        # Project onto the straight edges or their connecting quarter circle.
        self.d = np.hypot(u.clip(0), v.clip(0)) + np.minimum(np.maximum(u, v), 0) - radius
        self.q = a + b + radius*math.pi/2
        arc = a + radius*np.arctan2(u.clip(0), v.clip(0))
        self.s = np.where(u < v, abs(x), self.q-abs(y))
        self.s = np.where((u > 0) & (v > 0), arc, self.s)
        self.arc = np.where(y < 0, self.s, 2*self.q-self.s) * np.sign(x)
        self.angle = self.arc * (TAU/(4*self.q))
        self.x = x
        self.mask = smooth((self.d+min(h-3, 7))/3) * smooth((6.5-self.d)/2)
        self.core, self.soft = bell(self.d, .90), bell(self.d, 2.90)
        # Bias the bloom away from text. The outer edge can catch light even
        # when the narrow centre line lands between two physical pixels.
        self.bloom = bell(self.d-1.24, 3.12)
        self.rim = bell(self.d-.12, .54)

    def orbit(self, t):
        # Opposite heads are interchangeable, so 64 frames cover half a turn.
        span = 2*self.q
        lag = ((t+.17)*span - self.arc + span/2) % span - span/2
        trail = np.exp(-lag.clip(0)/(span*.197)) * smooth((lag+3)/5)
        trail *= smooth((.5-lag/span)*6)
        return lag, trail

    def reload(self, t):
        lag, trail = self.orbit(t)
        phase = t*TAU
        flicker = .5 + .5*np.cos(2*self.angle-phase*2)
        strand = self.d - 1.45*np.sin(.20*lag+phase)*smooth(lag/12)
        z = (.49+.11*flicker+.60*trail)*self.core + (.115+.25*trail)*self.soft
        z += .74*trail*bell(strand, .56) + glint(lag, self.d)
        filigree = 2.45*np.sin(lag*.12)*smooth(lag/6)
        z += .58*trail*bell(self.d-filigree, .57)
        z += .20*trail*self.bloom
        end = abs(self.s-self.q)
        z += .55*bell(end+abs(self.d)*1.42-3.35, .64)
        z += (.18+.24*flicker)*glint(end, self.d)
        for k in range(3):
            age = (t*2 + k/3) % 1
            lift = (2.1+k*.76)*math.sin(age*math.pi/2)
            z += 1.6*(1-age)**1.6 * smooth(age*9) * bell(lag-31*age, .95)*bell(self.d-lift, .73)
        return z, tint((1,.34,.025), (1,.86,.32), .39+.43*trail+.18*flicker)

    def converge(self, t, dual):
        # Stagger upper and lower crests. After contact only a widening
        # afterglow travels outward. No abrupt reversal or reset flash.
        q, s, d = self.q, self.s, self.d
        p = (t + .07 + .036*np.cos(self.angle)) % 1
        travel = np.minimum(1, p/.67)
        front = q*(1-.24*travel-.76*smooth(travel))
        lag = s-front
        gate = smooth(p/.17)*smooth((.78-p)/.15)
        tail = bell(lag.clip(0), .32*q) * bell(lag.clip(max=0), 4) * gate
        wave = d - (1.25 if dual else .85)*np.sin(s*.27-TAU*2*p) * smooth(abs(lag)/9)
        hit = bell(p-.675, .080)
        echo = smooth((p-.62)/.10)*smooth((.98-p)/.23)*bell(s-54*(p-.65), 6)
        z = (.38+.10*np.cos(2*self.angle-TAU*t))*self.core + .092*self.soft
        z += tail*(.39*self.core+.29*self.soft+.71*bell(wave, .54)+.14*self.bloom)
        z += .78*gate*glint(lag, d) + hit*(.60*glint(s, d)+.28*bell(s, 11)*self.soft)
        z += .68*echo*bell(d-1.4, .72)
        # A thin arc separates from the front and folds back into its wake.
        split = np.sin(math.pi*np.clip(lag/(.42*q), 0, 1))
        z += .57*gate*split*bell(d-2.25*split, .57)
        charge = .5+.5*np.cos(TAU*(t-.08))
        edge = q-s
        if dual:
            color = tint((1,.44,.078), (.045,.63,1), .5+.5*np.tanh(self.x/(2+4*hit)))
            z += (.23+.22*charge)*glint(edge, d)
            z += (.34+.28*charge)*bell(edge+1.35*abs(d)-3.7, .68)
            for k in range(2):
                age = (p*3 + k*.5) % 1
                z += 1.02*gate*np.sin(math.pi*age)**2*bell(lag-18*age, .92)*bell(d-4.6*age, .69)
        else:
            color = tint((.09,.48,1), (.39,.94,1), .4+.5*tail)
            z += (.23+.19*charge)*glint(edge, d)
            z += (.28+.22*charge)*bell(edge-4+.95*d, .63)*bell(d, 2.7)
        return z, color

    def prism(self, t):
        lag, trail = self.orbit(t)
        phase = self.angle - TAU*t
        color = .55 + .45*np.cos(phase[..., None]+np.float32([0, -TAU/3, TAU/3]))
        z = (.53+.36*trail)*self.core + (.14+.19*trail)*self.soft
        z += .46*bell(self.d-1.84*np.sin(4*phase), .55)*(.32+trail)
        z += .50*trail*bell(self.d+1.65*np.sin(4*phase), .55)
        z += .46*glint(lag-12, self.d-1.8)*(.68+.32*np.cos(2*phase))
        return z + .76*glint(lag, self.d), color

    def amethyst(self, t):
        # Four fixed facets, opposite pairs slowly exchange light.
        a = 2*self.angle - t*TAU
        glow = .5+.5*np.sin(a)
        facet = self.s - self.q*.72
        cut = abs(facet)*.81 + abs(self.d)
        z = (.29+.37*glow)*self.core + (.11+.17*glow)*self.soft
        z += (.35+.55*glow)*bell(cut-2.35, .62) + glint(facet, self.d)*(.19+.66*glow**4)
        z += (.28+.45*glow)*bell(abs(abs(facet)-6.4)+abs(self.d)-1.47, .53)
        z += .32*glow**3*glint(abs(facet)-6.4, self.d)
        z += .64*glow**9*bell(self.d+.65, .56)
        return z, tint((.40,.17,1), (1,.39,.79), glow)

    def tide(self, t):
        a = TAU*t
        phase = 2*self.angle-a
        crest = (.5+.5*np.cos(phase))**3
        ripple = np.sin(phase*2)*1.35 + .39*np.sin(8*self.angle-3*a)
        z = .29*self.core + (.11+.17*crest)*self.soft
        z += .58*bell(self.d-ripple, .69) + .34*bell(self.d+ripple, .54)
        color = tint((.035,.50,.94), (.05,1,.65), .5+.5*np.sin(phase))
        lag, trail = self.orbit(t-.17)
        foam = .61*crest*bell(self.d-1.86+ripple, .60) + .69*glint(lag, self.d)
        foam += .72*trail*bell(lag-11, 1.08)*bell(self.d-2.6, .82)
        z += .39*crest*bell(self.d+1.74+ripple, .58)
        return z+foam, tint(color, (1,.86,.44), foam/(z+foam+1e-6))

    def render(self, name, t):
        if name in ("settings", "eclipse"):
            light, color = self.converge(t, name == "eclipse")
        else:
            light, color = getattr(self, name)(t)
        # Store luminosity in alpha only. Keeping hue at low coverage avoids
        # dark fringes after BC3 compression, mip filtering and additive blend.
        # Lift the midtones while reserving near-white for passing highlights.
        light += .24*self.rim + .083*self.bloom
        white = smooth((light-.82)/1.16)
        rgb = tint(color, (1, .99, .94), white)
        alpha = (1-np.exp(-1.74*light))*self.mask
        rgba = (np.dstack((rgb, alpha))*255+.5).astype("uint8")
        return Image.fromarray(rgba).resize(self.size, Image.Resampling.LANCZOS)


def encode_blocks(image):
    # Pillow can flatten a ramp into a visible 4x4 tile. Fit each BC3 alpha
    # palette to its actual range, then pack sixteen nearest 3-bit indices.
    dds = io.BytesIO()
    image.save(dds, format="DDS", pixel_format="DXT5")
    raw = dds.getvalue()
    w, h = image.size
    assert raw[84:88] == b"DXT5" and len(raw)-128 == w*h
    blocks = np.frombuffer(raw, np.uint8, offset=128).reshape(-1, 16).copy()
    alpha = np.asarray(image.getchannel("A"), dtype=np.int32)
    a = alpha.reshape(h//4, 4, w//4, 4).transpose(0, 2, 1, 3).reshape(-1, 16)
    hi, lo = a.max(axis=1), a.min(axis=1)
    blocks[:, 0], blocks[:, 1] = hi, lo
    span = np.maximum(hi-lo, 1)[:, None]
    steps = ((hi[:, None]-a)*7 + span//2)//span
    indices = np.where(steps == 7, 1, np.where(steps == 0, 0, steps+1))
    packed = (indices << (3*np.arange(16, dtype=np.int64))).sum(axis=1)
    blocks[:, 2:8] = packed[:, None] >> (8*np.arange(6))
    return blocks.tobytes()


def save_blp(path, sheet):
    """Pack BC3 blocks and a complete mip chain, with a BLP2 header."""
    source = sheet
    data = bytearray(1172)
    struct.pack_into("<4sIBBBBII", data, 0, b"BLP2", 1, 2, 8, 7, 1, *sheet.size)
    level = 0
    while True:
        w, h = sheet.size
        padded = sheet if min(w, h) >= 4 else Image.fromarray(
            np.pad(np.asarray(sheet), ((0, max(4-h, 0)), (0, max(4-w, 0)), (0, 0)), "edge"))
        payload = encode_blocks(padded)
        struct.pack_into("<I", data, 20+4*level, len(data))
        struct.pack_into("<I", data, 84+4*level, len(payload))
        data.extend(payload)
        if w == h == 1:
            break
        sheet = sheet.resize((max(1, w//2), max(1, h//2)), Image.Resampling.BOX)
        level += 1
    decoded = np.asarray(Image.open(io.BytesIO(data)).convert("RGBA"))
    alpha = decoded[:, :, 3].astype(np.int16)
    assert abs(alpha - np.asarray(source.getchannel("A"))).max() <= 20, path
    # Neighbouring cells must not bleed into each other or cover the label.
    cells = alpha.reshape(8, 64, 8, source.width//8).transpose(0, 2, 1, 3)
    assert not cells[:, :, [0, -1], :].any() and not cells[:, :, :, [0, -1]].any(), path
    assert not cells[:, :, 26:38, 22:-22].any(), path
    # A wrap should not produce a larger jump than a normal transition.
    light = decoded[:, :, :3].astype(np.float32)*alpha[:, :, None]
    frames = light.reshape(8, 64, 8, -1).transpose(0, 2, 1, 3).reshape(64, -1)
    steps = abs(frames - np.roll(frames, 1, axis=0)).mean(axis=1)
    assert 0 < steps[0] <= 1.25*np.median(steps), path
    path.write_bytes(data)


def build(name, shape="wide"):
    geometry = Contour(name, shape)
    w, h = geometry.size
    sheet = Image.new("RGBA", (8*w, 8*h))
    for i in range(64):
        sheet.paste(geometry.render(name, i/64), (w*(i%8), h*(i//8)))
    suffix = "" if shape == "wide" else "-"+shape
    path = MEDIA / f"motion-{name}{suffix}.blp"
    save_blp(path, sheet)
    print(path.name, flush=True)


if __name__ == "__main__":
    for shape in SHAPES:
        for name in NAMES:
            build(name, shape)
