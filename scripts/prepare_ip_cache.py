"""Seed the project-local Vivado 2022.2 debug hub cache from the verified bundle."""
import hashlib
from pathlib import Path
import zipfile

root = Path(__file__).resolve().parents[1]
archive = root / "prebuilt/debug_hub_2022_2.zip"
if hashlib.sha256(archive.read_bytes()).hexdigest() != "c2772bcfe26edbcd276055de9013f1c0b755dbd7cb4f00b6060ed6b1558de21c":
    raise ValueError("Invalid debug hub bundle; restore prebuilt/debug_hub_2022_2.zip")
cache = root / "build/ip_cache"
with zipfile.ZipFile(archive) as bundle:
    config, = [Path(name) for name in bundle.namelist() if name.endswith(".xci")]
    key = config.stem
    for base in (cache, cache/"2022.2"):
        target = base / key[0] / key[1] / key
        target.mkdir(parents=True, exist_ok=True)
        for name in bundle.namelist():
            if Path(name).name != name:
                raise ValueError(f"Unexpected cache entry: {name}")
            (target/name).write_bytes(bundle.read(name))
