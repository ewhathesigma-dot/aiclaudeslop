#!/usr/bin/env python3
"""Download public-domain USGS data around PDX and convert it to the game's frame.

Elevation: USGS 3D Elevation Program. Imagery: USDA/USGS, The National Map orthoimagery.
Game frame: x runs along runway 10R -> 28L, z to its right, 1 unit = 4.5 m.
Usage: fetch_pdx.py OUTPUT_DIR
"""
import io, math, struct, sys, time, urllib.parse, urllib.request
import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
OUT = sys.argv[1]
UNIT = 4.5                      # metres per game unit
SIZE, CELLS = 24000.0, 320      # terrain square and grid (75 m cells)
INNER = 6000.0                  # sharp imagery square (80 cells)
RUNWAYS = [                     # (lat, lon) of both ends
    ((45.595149, -122.621473), (45.580515, -122.583902)),   # 10R/28L
    ((45.596515, -122.600016), (45.583438, -122.566462)),   # 10L/28R
    ((45.582425, -122.616811), (45.594057, -122.600235)),   # 03/21
]
FIELD = 22.7 * 0.3048           # runway 10R/28L elevation, metres


def utm10(lat, lon):
    a, f, k0 = 6378137.0, 1 / 298.257222101, 0.9996
    e2 = f * (2 - f); ep = e2 / (1 - e2)
    p, l = math.radians(lat), math.radians(lon - (-123.0))
    N = a / math.sqrt(1 - e2 * math.sin(p) ** 2)
    T, C, A = math.tan(p) ** 2, ep * math.cos(p) ** 2, math.cos(p) * l
    M = a * ((1 - e2/4 - 3*e2**2/64 - 5*e2**3/256) * p - (3*e2/8 + 3*e2**2/32 + 45*e2**3/1024) * math.sin(2*p)
             + (15*e2**2/256 + 45*e2**3/1024) * math.sin(4*p) - (35*e2**3/3072) * math.sin(6*p))
    E = k0 * N * (A + (1-T+C) * A**3/6 + (5-18*T+T*T+72*C-58*ep) * A**5/120) + 500000
    Nn = k0 * (M + N * math.tan(p) * (A*A/2 + (5-T+9*C+4*C*C) * A**4/24 + (61-58*T+T*T+600*C-330*ep) * A**6/720))
    return np.array([E, Nn])


ends = [(utm10(*a), utm10(*b)) for a, b in RUNWAYS]
ORIGIN = (ends[0][0] + ends[0][1]) / 2
U = ends[0][1] - ends[0][0]; LENGTH = np.linalg.norm(U); U /= LENGTH
R = np.array([U[1], -U[0]])     # right of the direction of travel


def world(x, z):                # game metres -> UTM
    return ORIGIN[0] + x * U[0] + z * R[0], ORIGIN[1] + x * U[1] + z * R[1]


def get(url, params):
    full = url + "?" + urllib.parse.urlencode(params)
    for attempt in range(5):
        try:
            with urllib.request.urlopen(full, timeout=180) as r:
                data = r.read()
            im = Image.open(io.BytesIO(data)); im.load()
            return im
        except Exception as e:
            print("retry", attempt + 1, e, flush=True)
            time.sleep(10 * (attempt + 1))
    raise SystemExit("could not download " + full)


def bbox(cx, cy, half):
    return f"{cx-half},{cy-half},{cx+half},{cy+half}"


# ---- elevation
half = SIZE * 0.72
dem = np.array(get("https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage",
                   dict(bbox=bbox(*ORIGIN, half), bboxSR=26910, imageSR=26910, size="1024,1024", format="tiff",
                        pixelType="F32", interpolation="RSP_BilinearInterpolation", f="image")), np.float32)
bad = ~np.isfinite(dem) | (dem < -100) | (dem > 5000)
print("elevation m: min %.1f max %.1f, missing %.2f%%" % (dem[~bad].min(), dem[~bad].max(), 100 * bad.mean()))
assert bad.mean() < 0.05 and dem[~bad].max() > 100, "elevation data looks wrong"
dem[bad] = FIELD
g = np.linspace(-SIZE/2, SIZE/2, CELLS + 1)
X, Z = np.meshgrid(g, g)        # row = z, column = x
E, N = world(X, Z)
mpp = 2 * half / 1024
col = np.clip((E - (ORIGIN[0]-half)) / mpp - 0.5, 0, 1022.999); row = np.clip(((ORIGIN[1]+half) - N) / mpp - 0.5, 0, 1022.999)
i, j = col.astype(int), row.astype(int); u, v = col - i, row - j
h = (dem[j, i]*(1-u)*(1-v) + dem[j, i+1]*u*(1-v) + dem[j+1, i]*(1-u)*v + dem[j+1, i+1]*u*v)
h = (h - FIELD) / UNIT + 0.10
# keep every runway perfectly flat
P = np.stack([E, N], -1)
for a, b in ends:
    d = b - a
    t = np.clip(((P - a) @ d) / (d @ d), 0, 1)
    dist = np.linalg.norm(P - a - t[..., None] * d, axis=-1)
    w = np.clip((dist - 120) / 150, 0, 1)
    h = 0.10 + (h - 0.10) * w
open(f"{OUT}/pdx_height.bin", "wb").write(struct.pack("<I", CELLS + 1) + h.astype("<f4").tobytes())


# ---- imagery
def imagery(src_half, tiles):
    """North-up mosaic of tiles x tiles requests, 4096 px each."""
    mosaic = Image.new("RGB", (4096 * tiles, 4096 * tiles))
    step = 2 * src_half / tiles
    for r in range(tiles):
        for c in range(tiles):
            cx = ORIGIN[0] - src_half + (c + 0.5) * step
            cy = ORIGIN[1] + src_half - (r + 0.5) * step
            im = get("https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer/export",
                     dict(bbox=bbox(cx, cy, step/2), bboxSR=26910, imageSR=26910, size="4096,4096", format="jpg", f="image"))
            assert np.array(im.convert("L").resize((64, 64))).std() > 8, "blank imagery tile"
            mosaic.paste(im.convert("RGB"), (c * 4096, r * 4096))
    return mosaic


def rotate(mosaic, src_half, size):
    px, mpp = size / 4096, 2 * src_half / mosaic.width
    x0 = z0 = -size / 2
    # output pixel (X, Y) -> game (x, z) -> UTM -> source pixel
    a, b = px * U[0] / mpp, px * R[0] / mpp
    c = (x0 * U[0] + z0 * R[0] + src_half) / mpp
    d, e = -px * U[1] / mpp, -px * R[1] / mpp
    f = (src_half - x0 * U[1] - z0 * R[1]) / mpp
    return mosaic.transform((4096, 4096), Image.AFFINE, (a, b, c, d, e, f), Image.BICUBIC)


inner = rotate(imagery(INNER * 0.72, 2), INNER * 0.72, INNER)
inner.save(f"{OUT}/pdx_inner.jpg", quality=84)
outer = rotate(imagery(SIZE * 0.72, 1), SIZE * 0.72, SIZE)
outer.save(f"{OUT}/pdx_outer.jpg", quality=82)

# ---- sanity check: runway 10R/28L should be grey pavement along its centre line
hsv = np.array(inner.convert("HSV"), float)
def saturation(z):
    xs = np.linspace(-LENGTH/2 + 100, LENGTH/2 - 100, 400)
    return np.mean([hsv[int((z + INNER/2) / INNER * 4096), int((x + INNER/2) / INNER * 4096), 1] for x in xs])
print("runway length m %.0f; colour saturation on centre line %.0f, 120 m to each side %.0f / %.0f"
      % (LENGTH, saturation(0), saturation(-120), saturation(120)))
inner.resize((1600, 1600)).save("pdx_preview.jpg", quality=85)
