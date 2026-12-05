"""Train six hand gestures and export the fixed-point FPGA model."""
import argparse
import hashlib
import json
import math
import os
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps
import torch
from torch import nn

from gesture_input import roi_input, synthetic_hand
from int_reference import NAMES, integers
from tracking_reference import hand_box, hand_crop

ROOT = Path(__file__).resolve().parents[1]
FOLDERS = ("train", "validation", "test")


def dataset(root):
    splits = {name: [] for name in FOLDERS}
    seen = {}
    digest = hashlib.sha256()
    for label in range(6):
        files = sorted(p for p in (root / str(label)).iterdir() if p.suffix.lower() in (".jpg", ".jpeg"))
        for path in files:
            content_sha = hashlib.sha256(path.read_bytes()).digest()
            digest.update(bytes([label]) + content_sha)
            with Image.open(path) as image:
                timestamp = image.getexif().get(306, "")
                if timestamp[:10] not in {"2017:12:12", "2017:12:13", "2017:12:14", "2017:12:15"}:
                    raise ValueError(f"Unexpected capture date in {path}: {timestamp}")
                split = "test" if timestamp.startswith("2017:12:15") else (
                    "validation" if timestamp.startswith("2017:12:14 13:") else "train")
                if content_sha in seen and seen[content_sha] != (split, label):
                    raise ValueError(f"Duplicate image crosses a split or label: {path}")
                seen[content_sha] = (split, label)
                image = ImageOps.exif_transpose(image).convert("RGB").resize((112, 112), Image.Resampling.BILINEAR)
                splits[split].append((image, label))
    for name in FOLDERS:
        if set(label for _, label in splits[name]) != set(range(6)):
            raise ValueError(f"The {name} split must contain all six labels")
    return splits, digest.hexdigest()


def reframe(image, scale, dx, dy, angle=0):
    a = math.radians(angle)
    c, s = math.cos(a) / scale, math.sin(a) / scale
    x, y = 55.5 + dx, 55.5 + dy
    border = tuple(int(v) for v in np.median(np.asarray(image)[:8], axis=(0, 1)))
    return image.transform(image.size, Image.Transform.AFFINE,
        (c, s, 55.5-c*x-s*y, -s, c, 55.5+s*x-c*y),
        Image.Resampling.BILINEAR, fillcolor=border)


def augment(image, rng):
    if rng.random() < 0.5:
        image = ImageOps.mirror(image)
    scale = rng.uniform(0.78, 1.11) if rng.random() < 0.55 else rng.uniform(0.54, 0.90)
    offset = min(19, (112 - 112 * scale) / 2 + 8) if scale < 1 else 11
    return reframe(image, scale, rng.uniform(-offset, offset), rng.uniform(-offset, offset),
                   rng.uniform(-16, 16))


def tensor(raw):
    q = (raw.astype(np.int32) * 127 + 127) // 255
    return torch.from_numpy(q.astype(np.float32)[:, None]) / 127


def sample(split, repeats, rng):
    originals = [roi_input(image)[0] for image, _ in split]
    images = originals + [roi_input(augment(image, rng))[0] for _ in range(repeats) for image, _ in split]
    labels = np.tile(np.array([label for _, label in split], dtype=np.int64), repeats + 1)
    return np.stack(images), labels


def tracking_samples(split, placements, rng=None):
    images, labels, valid = [], [], []
    for size, x, y in placements:
        for image, label in split:
            if rng is not None:
                size = rng.randint(72, 156)
                x_limit, y_limit = 320-size, 240-size
                x = rng.choice((0, x_limit)) if rng.random() < 0.30 else rng.randrange(x_limit+1)
                y = y_limit if rng.random() < 0.40 else rng.randrange(y_limit+1)
                if rng.random() < 0.5:
                    image = ImageOps.mirror(image)
                image = reframe(image, 1, 0, 0, rng.uniform(-10, 10))
            level = 220 if rng is None else rng.randint(180, 240)
            scene = np.full((240, 320, 3), level, dtype=np.uint8)
            scene[y:y+size, x:x+size] = image.resize((size, size), Image.Resampling.BILINEAR)
            box = hand_box(scene)
            raw, _, span = roi_input(hand_crop(scene, box)) if box else (np.zeros((28, 28), np.uint8), None, 0)
            images.append(raw)
            labels.append(label)
            valid.append(span >= 32)
    return np.stack(images), np.asarray(labels, dtype=np.int64), np.asarray(valid)


def predict(model, data):
    device = next(model.parameters()).device
    with torch.no_grad():
        return np.concatenate([model(batch.to(device)).argmax(1).cpu().numpy()
                               for batch in tensor(data).split(128)])


class LeNet(nn.Module):
    def __init__(self):
        super().__init__()
        self.layers = nn.ModuleList([
            nn.Conv2d(1, 6, 5, padding=2), nn.Conv2d(6, 16, 5),
            nn.Linear(400, 120), nn.Linear(120, 84), nn.Linear(84, 6)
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


def run(root, out, epochs, device, tracking):
    seed = 7020
    os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")
    torch.manual_seed(seed)
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    rng = random.Random(seed)
    splits, digest = dataset(root)
    counts = {name: np.bincount([label for _, label in rows], minlength=6).tolist()
              for name, rows in splits.items()}
    print("Split counts by label:", counts, flush=True)
    raw_val, y_val = sample(splits["validation"], 0, rng)
    if tracking:
        raw_train, y_train, training_valid = tracking_samples(splits["train"], [(0, 0, 0)] * 12, rng)
        fixed_train, fixed_labels = sample(splits["train"], 5, rng)
        raw_train = np.concatenate((raw_train[training_valid], fixed_train))
        y_train = np.concatenate((y_train[training_valid], fixed_labels))
        val_framed, labels_framed, validation_valid = tracking_samples(
            splits["validation"], [(94, 26, 34), (127, 181, 18), (76, 127, 148),
                                   (147, 21, 93), (137, 183, 103), (148, 0, 92)])
        val_framed = np.concatenate((val_framed, raw_val))
        labels_framed = np.concatenate((labels_framed, y_val))
        validation_valid = np.concatenate((validation_valid, np.ones(len(raw_val), dtype=bool)))
    else:
        raw_train, y_train = sample(splits["train"], 16, rng)
        val_transforms = [(1.0, 0, 0), (0.60, 0, 0), (0.80, -13, 10), (0.80, 13, -10)]
        variants = [roi_input(reframe(image, *transform))[0] for transform in val_transforms
                    for image, _ in splits["validation"]]
        val_framed = np.concatenate((raw_val, variants))
        labels_framed = np.tile(y_val, 1 + len(val_transforms))
        validation_valid = np.ones(len(labels_framed), dtype=bool)
    data = tensor(raw_train).to(device)
    labels = torch.from_numpy(y_train).to(device)
    model = LeNet().to(device)
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.001, weight_decay=0.005)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, epochs, eta_min=0.0001)
    best, best_state = -1, None
    for epoch in range(epochs):
        model.train()
        for ids in torch.randperm(len(data), device=device).split(96):
            optimizer.zero_grad()
            loss = nn.functional.cross_entropy(model(data[ids]), labels[ids])
            loss.backward()
            optimizer.step()
        scheduler.step()
        model.eval()
        val = int(((predict(model, val_framed) == labels_framed) & validation_valid).sum())
        if val > best:
            best = val
            best_state = {key: value.clone() for key, value in model.state_dict().items()}
        print(f"epoch {epoch+1:02d}/{epochs}: validation {val}/{len(labels_framed)}, best {best}", flush=True)

    model.load_state_dict(best_state)
    model.cpu()
    maxima = [0.] * len(NAMES)
    calibration = np.random.default_rng(seed).choice(len(data), size=min(2048, len(data)), replace=False)
    with torch.no_grad():
        for batch in data[calibration].cpu().split(128):
            model(batch, maxima)
    scales = [1 / 127] + [max(v, 1e-8) / 127 for v in maxima]
    params, header, quant = [], ["#pragma once\n#include <stdint.h>\n#define MODEL_CLASSES 6\n"], []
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
    test_placements = [(112, 15, 65), (112, 192, 55), (84, 208, 90), (140, 180, 100)]
    if tracking:
        raw_test, y_test, test_valid = tracking_samples(splits["test"], test_placements)
    else:
        raw_test, y_test = sample(splits["test"], 0, rng)
        test_valid = np.asarray([roi_input(image)[2] >= 32 for image, _ in splits["test"]])
    fp32 = predict(model, raw_test)
    scores = np.concatenate([integers(batch, params) for batch in np.array_split(raw_test, 12)])
    predicted = scores.argmax(1)
    matrix = np.zeros((6, 6), dtype=int)
    np.add.at(matrix, (y_test, predicted), 1)
    blank = int((~test_valid).sum())
    gated = int(((predicted == y_test) & test_valid).sum())
    report = dict(seed=seed, epochs=epochs, device=device, torch=torch.__version__, numpy=np.__version__,
                  dataset_sha256=digest, split_counts=counts,
                  validation_correct=int((predict(model, raw_val) == y_val).sum()),
                  validation_framing_correct=best, validation_framing_total=len(labels_framed),
                  test_count=len(y_test), fp32_correct=int((fp32 == y_test).sum()),
                  int8_correct=int((predicted == y_test).sum()), int8_with_contrast_correct=gated,
                  test_low_contrast=blank, int8_confusion=matrix.tolist(), quant=quant)
    if tracking:
        counts = ((predicted == y_test) & test_valid).reshape(len(test_placements), -1).sum(1)
        report.update(tracking=True, test_placements=test_placements, correct_per_placement=counts.tolist())
    print(json.dumps(report, indent=2), flush=True)

    out.mkdir(parents=True, exist_ok=True)
    torch.save(model.state_dict(), out / "lenet.pt")
    (out / "weights.h").write_text("".join(header), encoding="ascii")
    (out / "metrics.json").write_text(json.dumps(report, indent=2) + "\n", encoding="ascii")
    w, b, mult, shift = params[0]
    (out / "conv1_quant.vh").write_text(f"`define CONV1_MULT {mult}\n`define CONV1_SHIFT {shift}\n", encoding="ascii")
    lines = []
    for name, values, width, addr in [("kernel_weight", w, 8, 8), ("kernel_bias", b, 32, 3)]:
        lines.extend([f"function signed [{width-1}:0] {name};", f"input [{addr-1}:0] index;", "begin", "case (index)"])
        for i, value in enumerate(values.ravel()):
            lines.append(f"  {addr}'d{i}: {name} = {width}'sh{int(value) & ((1 << width)-1):0{width//4}x};")
        lines.extend([f"  default: {name} = 0;", "endcase", "end", "endfunction"])
    (out / "conv1_rom.vh").write_text("\n".join(lines) + "\n", encoding="ascii")
    # Synthetic fixtures exercise the exact deployment arithmetic without shipping source images.
    fixtures = [roi_input(synthetic_hand(i))[0] for i in range(6)]
    fixtures += [np.full((28, 28), fill, np.uint8) for fill in (0, 85, 171, 255)]
    trace = {}
    integers(np.stack(fixtures), params, trace)
    (out / "fixtures.h").write_text(
        "#pragma once\n#include <stdint.h>\n#define MODEL_CLASSES 6\n"
        + declaration("test_input", trace["input"], "int8_t")
        + declaration("test_fc3", trace["fc3"], "int8_t"), encoding="ascii")
    (out / "test_conv1.h").write_text(
        "#pragma once\n#include <stdint.h>\n" + declaration("test_conv1", trace["conv1"], "int8_t"), encoding="ascii")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dataset", type=Path, required=True)
    parser.add_argument("--out", type=Path, default=ROOT / "generated")
    parser.add_argument("--epochs", type=int, default=35)
    parser.add_argument("--device", choices=["cpu", "cuda"], default="cpu")
    parser.add_argument("--tracking", action="store_true", help="Train on crops from the full-frame tracker")
    args = parser.parse_args()
    if args.epochs < 1:
        parser.error("epochs must be positive")
    run(args.dataset, args.out, args.epochs, args.device, args.tracking)
