"""Install a completed Vitis HLS tail and synchronize the Vivado/XSim source list."""
from pathlib import Path
import re
import shutil


root = Path(__file__).resolve().parents[1]
source = root / "model/build/lenet_tail/solution/syn/verilog"
target = root / "rtl/network/tail"
log = root / "model/build/lenet_tail-hls.log"
text = log.read_text(encoding="utf-8", errors="replace")
if ("C/RTL co-simulation finished: PASS" not in text
        or "TEST_PASS: ten packets, all 60 logits and final byte flags" not in text):
    raise SystemExit("No successful six-class HLS C/RTL verification in " + str(log))
files = {p.name: p for p in source.iterdir() if p.suffix in {".v", ".dat"} and p.is_file()}
if "lenet_tail.v" not in files:
    raise SystemExit("Generated HLS top is missing")
for path in files.values():
    if path.suffix == ".v":
        for name in re.findall(r'\$readmem[hb]\s*\(\s*"([^"]+)"', path.read_text(encoding="ascii", errors="replace")):
            if name.removeprefix("./") not in files:
                raise SystemExit(f"Missing ROM {name} referenced in {path.name}")

manifest = root / "sources.list"
kept = [line for line in manifest.read_text().splitlines() if " rtl/network/tail/" not in line]
for name, path in sorted(files.items()):
    destination = target / name
    if not destination.exists() or destination.read_bytes() != path.read_bytes():
        shutil.copyfile(path, destination)
    role = "rtl" if path.suffix == ".v" else "rom"
    kept.append(f"{role} rtl/network/tail/{name}")
for path in target.iterdir():
    if path.suffix in {".v", ".dat"} and path.name not in files:
        path.unlink()
inventory = "\n".join(kept) + "\n"
if manifest.read_text() != inventory:
    manifest.write_text(inventory, encoding="ascii")
print("Installed", len(files), "validated HLS Verilog/ROM files")
