"""Offline reference for the tracking box and the LeNet crop geometry."""
from collections import deque

import numpy as np


def hand_box(scene):
    rgb = np.asarray(scene, dtype=np.int32)
    if rgb.shape != (240, 320, 3):
        raise ValueError("Expected a QVGA RGB frame")
    r, g, b = rgb.transpose(2, 0, 1)
    r, g, b = (r & 248) + (r >> 5), (g & 252) + (g >> 6), (b & 248) + (b >> 5)
    skin = (r >= 45) & (g >= 24) & (r-g >= 9) & (r-b >= 14) & (b-g <= 12) & (r-g <= 95) & (r-b <= 145)
    active = skin.reshape(30, 8, 40, 8).sum((1, 3)) >= 12
    best = None
    best_count = 0
    for y, x in np.argwhere(active):
        if not active[y, x]:
            continue
        pending = deque([(y, x)])
        active[y, x] = False
        coords = []
        while pending:
            cy, cx = pending.popleft()
            coords.append((cy, cx))
            for ny, nx in ((cy, cx-1), (cy, cx+1), (cy-1, cx), (cy+1, cx)):
                if 0 <= nx < 40 and 0 <= ny < 30 and active[ny, nx]:
                    active[ny, nx] = False
                    pending.append((ny, nx))
        if len(coords) < 8 or len(coords) <= best_count:
            continue
        low_y, low_x = np.min(coords, axis=0)
        high_y, high_x = np.max(coords, axis=0)
        if 2 <= high_x-low_x+1 <= 28 and 3 <= high_y-low_y+1 <= 28:
            best = (int(8*low_x), int(8*high_x+7), int(8*low_y), int(8*high_y+7))
            best_count = len(coords)
    return best


def hand_crop(scene, box):
    x0, x1, y0, y1 = box
    span = max(x1-x0+1, y1-y0+1)
    side = next((s for s in range(84, 225, 28) if s >= span+12), 224)
    x = min(320-side, max(0, (x0+x1+1)//2-side//2))
    y = min(240-side, max(0, (y0+y1+1)//2-side//2))
    return scene[y:y+side, x:x+side]
