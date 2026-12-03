from pathlib import Path
import subprocess
import shutil
import numpy as np
from PIL import Image
from test_vectors import ROOT, generate

work=ROOT/"build"/"sim"
work.mkdir(parents=True,exist_ok=True)
generate(work)
import os
sources = {}
for line in (ROOT/"sources.list").read_text().splitlines():
    kind, rel = line.split()
    path = ROOT / rel
    if not path.is_file():
        raise FileNotFoundError(path)
    sources.setdefault(kind, []).append(path)
for rom in sources["rom"]:
    shutil.copyfile(rom, work / rom.name)
vivado = Path(os.environ.get("XILINX_VIVADO", "D:/Xilinx/Vivado/2022.2"))
bin = vivado / "bin"
src = sources["rtl"] + sources["test"] + [vivado/"data/verilog/src/glbl.v"]
include_dirs = sorted({p.parent for p in sources["header"]})
def run(name,args):
    result=subprocess.run([str(bin/(name+".bat")),*map(str,args)],cwd=work,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    log=result.stdout.decode(errors="replace")
    (work/(name+"-stdout.txt")).write_text(log,encoding="utf-8")
    if result.returncode or "ERROR:" in log or "Fatal:" in log:
        raise RuntimeError(log[-2500:])
    return log
run("xvlog",["--sv",*[arg for path in include_dirs for arg in ("-i",path)],*src])
run("xelab",["--timescale","1ns/1ps","-L","unisims_ver","tb_live","glbl","-s","live"])
log=run("xsim",["live","-runall","-log","live.log"])
if "TEST_PASS: 3 camera frames" not in log: raise RuntimeError(log[-2500:])
scores=np.loadtxt(work/"scores.hex",dtype=str)
scores=np.array([int(s,16) for s in scores],dtype=np.uint8).view(np.int8).reshape(3,10)
out=ROOT/"output"
out.mkdir(exist_ok=True)
segments=["abcdef","bc","abdeg","abcdg","bcfg","acdfg","acdefg","abc","abcdefg","abcdfg"]
rects={"a":(555,128,645,148),"b":(645,148,665,230),"c":(645,250,665,332),"d":(555,332,645,352),
       "e":(535,250,555,332),"f":(535,148,555,230),"g":(555,230,645,250)}
for f,row in enumerate(scores):
    rgb=np.fromfile(work/f"scan_{f}.rgb",np.uint8).reshape(480,800,3)
    target=np.empty((240,200,3),np.uint8)
    target[:]=[16,32,41]
    for key in ("g" if f==2 else segments[row.argmax()]):
        x,y,xx,yy=rects[key]
        target[y-120:yy-120,x-500:xx-500]=[129,147,154] if f==2 else [86,232,167]
    if not np.array_equal(rgb[120:360,500:700],target): raise ValueError(f"Incorrect displayed class for scene {f}")
    Image.fromarray(rgb).save(out/f"simulation_screen_{f}.png")
print("TEST_PASS: LCD capture and all 3 displayed result glyphs")
