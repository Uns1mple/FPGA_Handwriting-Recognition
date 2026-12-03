import numpy as np

NAMES = ("conv1", "conv2", "fc1", "fc2", "fc3")

def integers(raw, params, trace=None):
    # Input scale 1/127 maps raw grayscale bytes through round(raw*127/255).
    x = ((raw.astype(np.int32) * 127 + 127) // 255)[:, None]
    if trace is not None:
        trace["input"] = x.copy()
    for i, (w, b, mult, shift) in enumerate(params):
        if i < 2:
            if i == 0:
                x = np.pad(x, ((0, 0), (0, 0), (2, 2), (2, 2)))
            windows = np.lib.stride_tricks.sliding_window_view(x, (5, 5), axis=(2, 3))
            # Patch layout: output row, column, input channel, kernel row, column.
            patch = windows.transpose(0, 2, 3, 1, 4, 5)
            acc = patch.reshape(*patch.shape[:3], -1) @ w.reshape(len(w), -1).T
            acc = acc.transpose(0, 3, 1, 2) + b[None, :, None, None]
        else:
            acc = x.reshape(len(x), -1) @ w.T + b
        product = acc.astype(np.int64) * mult
        x = np.clip((product + (1 << (shift - 1))) >> shift,
                    0 if i < 4 else -127, 127).astype(np.int32)
        if trace is not None:
            trace[NAMES[i]] = x.copy()
        if i < 2:
            x = x.reshape(len(x), len(w), x.shape[2] // 2, 2, x.shape[3] // 2, 2).max((3, 5))
            if trace is not None:
                trace[f"pool{i + 1}"] = x.copy()
    return x


