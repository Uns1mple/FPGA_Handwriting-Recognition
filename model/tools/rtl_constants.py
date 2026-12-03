"""Generate synthesizable Conv1 ROM functions and HLS tail fixtures from the model export."""
import json
import re
import numpy as np
from train import DATA, NAMES, OUT, declaration, integers


def emit():
    vectors = np.load(OUT / "vectors.npz")
    (OUT / "test_conv1.h").write_text(
        "#pragma once\n#include <stdint.h>\n" + declaration("test_conv1", vectors["conv1"], "int8_t"))
    lines = []
    for name, file, width, addr in [("kernel_weight", "conv1_weights.hex", 8, 8),
                                     ("kernel_bias", "conv1_bias.hex", 32, 3)]:
        values = (OUT / file).read_text().splitlines()
        lines.extend([f"function signed [{width-1}:0] {name};", f"input [{addr-1}:0] index;",
                      "begin", "case (index)"])
        for i, val in enumerate(values):
            lines.append(f"  {addr}'d{i}: {name} = {width}'sh{val};")
        lines.extend([f"  default: {name} = 0;", "endcase", "end", "endfunction"])
    (OUT / "conv1_rom.vh").write_text("\n".join(lines) + "\n", encoding="ascii")
    # Re-read the exact deployed header; check serialization before board comparison.
    header = (OUT/"weights.h").read_text()
    params = []
    shapes = [(6,1,5,5),(16,6,5,5),(120,400),(84,120),(10,84)]
    for name, shape in zip(NAMES, shapes):
        arrays = []
        for suffix in ("w","b"):
            payload = re.search(rf"{name}_{suffix}\[\d+\] = \{{([^}}]+)\}}", header).group(1)
            arrays.append(np.fromstring(payload, sep=",", dtype=np.int32))
        mult, shift = [int(re.search(rf"#define {name}_{k} (\d+)",header).group(1)) for k in ("M","S")]
        params.append((arrays[0].reshape(shape),arrays[1],mult,shift))
    with np.load(DATA) as data:
        scores = np.concatenate([integers(x,params) for x in np.array_split(data["x_test"],100)]).astype(np.int8)
        correct = int((scores.argmax(1)==data["y_test"]).sum())
    metrics = json.loads((OUT/"metrics.json").read_text())
    if correct != metrics["int8_correct"] or not np.array_equal(scores[vectors["ids"]],vectors["fc3"]):
        raise RuntimeError("Reloaded header differs from integer reference")
    np.save(OUT/"test_scores.npy", scores)


if __name__ == "__main__":
    emit()
