"""Build the ready-to-flash kit using only the verified prebuilt pair and CAM6D."""
import hashlib
from pathlib import Path
from tempfile import NamedTemporaryFile
import zipfile

root = Path(__file__).resolve().parents[1]
out = root/"packages/FPGA-Handwriting-board.zip"
out.parent.mkdir(exist_ok=True)
images = ["prebuilt/lcd_top.bit", "prebuilt/lcd_top.ltx", "prebuilt/cam6d.bin"]
tools = ["LICENSE", "board.cmd", "scripts/board.tcl", "scripts/verify_board.py"]
readme = (root/"README.md").read_text(encoding="utf-8")
steps = readme.split("## 接线和首次启动", 1)[1].split("[板级排查]", 1)[0]
url = "https://github.com/Uns1mple/FPGA_Handwriting-Recognition"
hashes = dict(line.split()[::-1] for line in (root/"prebuilt/SHA256SUMS").read_text().splitlines())
def add(archive, name, data):
    info = zipfile.ZipInfo(name, (2026, 12, 3, 0, 0, 0))
    archive.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED)


def write_kit(archive):
    for name in images + tools:
        data = (root/name).read_bytes()
        if name in images and hashlib.sha256(data).hexdigest() != hashes[Path(name).name]:
            raise ValueError(f"Published checksum differs: {name}")
        if name in tools:
            data = data.replace(b"\r\n", b"\n")
            if name.endswith(".cmd"):
                data = data.replace(b"\n", b"\r\n")
        add(archive, name, data)
    add(archive, "README.md", "# ESP32-CAM 手势识别烧录包\n\n"+steps.strip()+"\n\n[完整源码与排查说明]("+url+")\n")
    add(archive, "prebuilt/SHA256SUMS", "".join(hashes[Path(name).name]+"  "+Path(name).name+"\n" for name in images))
with NamedTemporaryFile(dir=out.parent, suffix=".tmp", delete=False) as temp:
    temp_path = Path(temp.name)
try:
    with zipfile.ZipFile(temp_path, "w") as archive:
        write_kit(archive)
    temp_path.replace(out)
finally:
    temp_path.unlink(missing_ok=True)
print(out)
