"""Integer reference for the RGB565 region presented to the FPGA."""
import numpy as np
from PIL import Image, ImageDraw


def roi_input(rgb):
    r, g, b = np.asarray(rgb, dtype=np.int32).transpose(2, 0, 1)
    side = r.shape[0]
    if r.shape != (side, side) or side < 28 or side % 28:
        raise ValueError("Expected a square RGB region with side divisible by 28")
    step = side // 28
    y = ((r & 248) + (r >> 5) + 2 * ((g & 252) + (g >> 6)) + (b & 248) + (b >> 5)) // 4
    cells = y.reshape(28, step, 28, step).sum((1, 3)) // (step * step)
    lo, hi = int(cells.min()), int(cells.max())
    span = hi - lo
    foreground = hi - cells if cells[::27, ::27].sum() >= 2 * (lo + hi) else cells - lo
    level = 4 * foreground
    q = (np.select([level <= span, level < 2 * span, level < 3 * span], [0, 42, 85], default=127)
         if span >= 32 else np.zeros_like(cells))
    raw = ((q * 255 + 63) // 127).astype(np.uint8)
    return raw, q.astype(np.uint8), span


def synthetic_hand(label):
    """Draw a reproducible hand-shaped test vector without private source photos."""
    image = Image.new("RGB", (112, 112), (228, 228, 228))
    draw = ImageDraw.Draw(image)
    hand = (86, 62, 47)
    draw.rounded_rectangle((44, 72, 66, 111), radius=6, fill=hand)
    draw.rounded_rectangle((33, 48, 78, 90), radius=16, fill=hand)
    if label == 0:
        draw.ellipse((39, 25, 72, 68), outline=hand, width=12)
        return image
    fingers = [(41, 55, 36, 20), (51, 51, 49, 13), (61, 51, 64, 18), (71, 57, 81, 25)]
    for x, y, tip_x, tip_y in fingers[:min(label, 4)]:
        draw.line((x, y, tip_x, tip_y), fill=hand, width=8)
        draw.ellipse((tip_x-4, tip_y-4, tip_x+4, tip_y+4), fill=hand)
    if label == 5:
        draw.line((38, 74, 20, 52), fill=hand, width=11)
        draw.ellipse((15, 47, 25, 57), fill=hand)
    return image
