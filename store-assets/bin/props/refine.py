import sys, numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage as ndi
Image.MAX_IMAGE_PIXELS = None
SRC = sys.argv[1]; OUT = sys.argv[2]
# key: unmix from white everywhere inside the (dilated) Vision mask; white objects keep Vision alpha
KEYED = {'basil','carrots','chili','rosemary','tomatoes','ginger','squash'}
names = sys.argv[3:]
PALE = {'squash'}
HOLE = {'tomatoes': 30, 'carrots': 0, 'rosemary': 0, 'basil': 0, 'squash': 0}
CHROMA = {'tomatoes': (0.10, 0.12), 'squash': (0.10, 0.12), 'carrots': (0.10, 0.12), 'chili': (0.10, 0.12), 'basil': (0.08, 0.10)}
for n in names:
    im = np.asarray(Image.open(f'{SRC}/{n}.jpg').convert('RGB')).astype(np.float32) / 255
    m = np.asarray(Image.open(f'masks/{n}.png').convert('L')).astype(np.float32) / 255
    H, W = m.shape
    px = max(H, W) / 1400  # threshold unit, tuned at 1400px output
    if n in KEYED:
        dist = 1 - im.min(axis=2)               # distance from white (0 = white)
        key = np.clip((dist - 0.06) / 0.16, 0, 1)
        # grey cast shadows from the studio shot and white gaps go out by chroma
        lo, span = CHROMA.get(n, (0.04, 0.06))
        chroma = im.max(axis=2) - im.min(axis=2)
        key = np.minimum(key, np.clip((chroma - lo) / span, 0, 1))
        if n in PALE:  # pale tinted cast shadows (light pink/orange) on strongly coloured objects
            key = np.minimum(key, np.clip((0.68 - im.min(axis=2)) / 0.12, 0, 1))
        # small enclosed white blobs inside the object are highlights, keep them opaque
        holes = (key < 0.5) & (m > 0.5)
        lab, k = ndi.label(holes)
        if k:
            sizes = ndi.sum(holes, lab, range(1, k + 1))
            border = ndi.binary_dilation(m <= 0.5, iterations=int(2 * px))
            touch = np.zeros(k + 1, bool); touch[np.unique(lab[border])] = True
            small = np.zeros(k + 1, bool); small[1:] = sizes < (HOLE.get(n, 14) * px) ** 2
            keep = small & ~touch; keep[0] = False
            key = np.where(keep[lab], 1.0, key)
        reach = ndi.binary_dilation(m > 0.5, iterations=int(3 * px)).astype(np.float32)
        a = key * reach
    else:
        a = ndi.grey_erosion(m, size=int(2 * px) | 1)
    a = np.clip(a, 0, 1)
    # decontaminate: remove white mixed into semi-transparent pixels
    safe = np.maximum(a, 1e-3)[..., None]
    fg = np.clip((im - (1 - a[..., None])) / safe, 0, 1)
    fg = np.where(a[..., None] > 0.02, fg, 0)
    ys, xs = np.where(a > 0.03)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    rgba = np.dstack([fg, a])[y0:y1, x0:x1]
    img = Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), 'RGBA')
    s = min(1, 3200 / max(img.size))
    img = img.resize((round(img.width * s), round(img.height * s)), Image.LANCZOS)
    r_, g_, b_, al = img.split(); img = Image.merge('RGBA', (r_, g_, b_, al.filter(ImageFilter.MinFilter(3))))  # 1px choke against fringe
    img.save(f'{OUT}/{n}.png', optimize=True)
    print(n, img.size)
