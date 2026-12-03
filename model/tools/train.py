"""Train the 28x28 LeNet variant and export a bit-exact INT8 deployment fixture."""
import argparse
import hashlib
import json
import math
import os
import urllib.request
from pathlib import Path

import numpy as np
import torch
from torch import nn

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "generated"
DATA = ROOT / "data" / "mnist.npz"
URL = "https://storage.googleapis.com/tensorflow/tf-keras-datasets/mnist.npz"

MD5 = "8a61469f7ea1b51cbae51d4f78837e45"
from int_reference import NAMES, integers


class LeNet(nn.Module):
    def __init__(self):
        super().__init__()
        self.layers = nn.ModuleList([
            nn.Conv2d(1, 6, 5, padding=2), nn.Conv2d(6, 16, 5),
            nn.Linear(400, 120), nn.Linear(120, 84), nn.Linear(84, 10)
        ])

    def forward(self, x, maxima=None):
        for i, layer in enumerate(self.layers):
            if i == 2:
                x = x.flatten(1)
            x = layer(x)
            if i < 4:
                x = x.relu()
            if maxima is not None:
                maxima[i] = max(maxima[i], x.abs().max().item())
            if i < 2:
                x = nn.functional.max_pool2d(x, 2)
        return x



def declaration(name, values, dtype):
    flat = np.asarray(values).ravel()
    rows = [", ".join(map(str, flat[j:j+32])) for j in range(0, len(flat), 32)]
    return f"static const {dtype} {name}[{len(flat)}] = {{\n" + ",\n".join(rows) + "\n};\n"


def run(epochs, device):
    os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")
    print(f"Initializing {device} training", flush=True)
    torch.manual_seed(7020)
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    OUT.mkdir(exist_ok=True)
    DATA.parent.mkdir(exist_ok=True)
    if not DATA.exists():
        temp = DATA.with_suffix(".part")
        urllib.request.urlretrieve(URL, temp)
        if hashlib.md5(temp.read_bytes()).hexdigest() != MD5:
            raise ValueError("MNIST archive checksum mismatch")
        temp.replace(DATA)
    if hashlib.md5(DATA.read_bytes()).hexdigest() != MD5:
        raise ValueError("MNIST archive checksum mismatch")
    data = np.load(DATA)
    train = torch.from_numpy(data["x_train"]).float().unsqueeze(1) / 255
    labels = torch.from_numpy(data["y_train"].astype(np.int64))
    test_raw, test_labels = data["x_test"], data["y_test"]
    assert train.shape == (60000, 1, 28, 28) and test_raw.shape == (10000, 28, 28)
    model = LeNet().to(device)
    train, labels = train.to(device), labels.to(device)
    print("Loaded 60000 train and 10000 test images", flush=True)
    opt = torch.optim.Adam(model.parameters(), lr=0.001)
    for epoch in range(epochs):
        model.train()
        for batch_index, ids in enumerate(torch.randperm(len(train),device=device).split(128)):
            opt.zero_grad()
            loss = nn.functional.cross_entropy(model(train[ids]), labels[ids])
            loss.backward()
            opt.step()
            if batch_index == 0:
                print(f"Started epoch {epoch+1}", flush=True)
        print(f"Training epoch {epoch+1}/{epochs}, last batch loss {loss.item():.4f}", flush=True)
    model.eval()
    model.cpu()
    train = train.cpu()
    torch.save(model.state_dict(), OUT / "lenet.pt")
    maxima = [0.] * 5
    with torch.no_grad():
        for batch in train[:2048].split(128):
            model(batch, maxima)
        pred = torch.cat([model(batch[:, None].float()/255).argmax(1) for batch in
                          torch.from_numpy(test_raw).split(128)]).numpy()
    scales = [1 / 127] + [v / 127 for v in maxima]
    params, header, quant = [], ["#pragma once\n#include <stdint.h>\n"], []
    for i, (name, layer) in enumerate(zip(NAMES, model.layers)):
        weights = layer.weight.detach().numpy()
        sw = float(np.max(np.abs(weights))) / 127
        w = np.rint(weights.astype(np.float64) / sw).clip(-127, 127).astype(np.int32)
        bias = np.rint(layer.bias.detach().numpy().astype(np.float64) / (scales[i] * sw))
        assert np.max(np.abs(bias)) + w[0].size * 127**2 < 2**31
        b = bias.astype(np.int32)
        mantissa, exp = math.frexp(scales[i] * sw / scales[i+1])
        mult, shift = round(mantissa * 32768), 15 - exp
        if mult == 32768:
            mult, shift = 16384, shift - 1
        assert 0 < shift < 48
        params.append((w, b, mult, shift))
        header.extend([declaration(name+"_w", w, "int8_t"), declaration(name+"_b", b, "int32_t"),
                       f"#define {name}_M {mult}\n#define {name}_S {shift}\n"])
        quant.append(dict(layer=name, scale_w=sw, scale_in=scales[i], scale_out=scales[i+1],
                          multiplier=mult, shift=shift))
    (OUT / "weights.h").write_text("".join(header), encoding="ascii")
    scores = np.concatenate([integers(batch, params) for batch in np.array_split(test_raw, 100)])
    pred8 = scores.argmax(1)
    report = dict(seed=7020, epochs=epochs, device=device, torch=torch.__version__, numpy=np.__version__,
                  archive_sha256=hashlib.sha256(DATA.read_bytes()).hexdigest(), calibration_train_count=2048,
                  test_count=len(test_labels), fp32_correct=int((pred==test_labels).sum()),
                  int8_correct=int((pred8==test_labels).sum()), quant=quant)
    (OUT / "metrics.json").write_text(json.dumps(report, indent=2), encoding="ascii")
    # First example of each true class, regardless of model prediction.
    ids = [int(np.flatnonzero(test_labels==i)[0]) for i in range(10)]
    trace = {}
    integers(test_raw[ids], params, trace)
    np.savez_compressed(OUT/"vectors.npz", ids=ids, labels=test_labels[ids], **trace)
    fixture = "#pragma once\n#include <stdint.h>\n"
    for name in ("input", "fc3"):
        fixture += declaration("test_"+name, trace[name], "int8_t")
    (OUT / "fixtures.h").write_text(fixture, encoding="ascii")
    for name in ("input", "conv1", "fc3"):
        with (OUT/(name+".hex")).open("w") as f:
            np.savetxt(f, trace[name].ravel() & 255, fmt="%02x")
    w, b, mult, shift = params[0]
    np.savetxt(OUT/"conv1_weights.hex", w.ravel() & 255, fmt="%02x")
    np.savetxt(OUT/"conv1_bias.hex", b.astype(np.uint32), fmt="%08x")
    (OUT/"conv1_quant.vh").write_text(f"`define CONV1_MULT {mult}\n`define CONV1_SHIFT {shift}\n")
    print(json.dumps(report), flush=True)
    if report["fp32_correct"] < 9850 or report["int8_correct"] < report["fp32_correct"] - 50:
        raise RuntimeError("Accuracy gate missed; inspect calibration and model before deployment")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--epochs", type=int, default=6)
    parser.add_argument("--device", choices=["cpu","cuda"], default="cpu")
    args = parser.parse_args()
    run(args.epochs, args.device)
