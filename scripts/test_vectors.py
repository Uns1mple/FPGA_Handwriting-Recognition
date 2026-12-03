from pathlib import Path
import binascii
import re
import struct
import sys
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
NN = ROOT/"model"
sys.path.insert(0, str(NN/"tools"))
from int_reference import NAMES, integers


def model_params():
    hdr = (NN/"generated/weights.h").read_text()
    params = []
    for name, shape in zip(NAMES, [(6,1,5,5),(16,6,5,5),(120,400),(84,120),(10,84)]):
        def array(suffix):
            text = re.search(rf"{name}_{suffix}\[\d+\] = \{{([^}}]+)\}}",hdr).group(1)
            return np.fromstring(text,sep=",",dtype=np.int32)
        m,s = [int(re.search(rf"#define {name}_{key} (\d+)",hdr).group(1)) for key in ("M","S")]
        params.append((array("w").reshape(shape),array("b"),m,s))
    return params


def generate(folder):
    data = np.load(ROOT/"tb/digits.npz")
    packets, refs, inputs, colors = bytearray(), [], [], []
    for idx, sample in enumerate(range(3)):
        image = data["x_test"][sample]
        scene = np.zeros((240,320,3),np.uint16)
        scene[:,:,:] = [60,90,180]
        tile = np.repeat(np.repeat(image,4,0),4,1)
        if idx==1: tile = 255-tile
        if idx==2: tile = np.full_like(tile,160)
        scene[64:176,104:216] = tile[:,:,None]
        r,g,b = scene.transpose(2,0,1)
        packed = ((r>>3)<<11)|((g>>2)<<5)|(b>>3)
        payload=packed.astype(">u2").tobytes()
        for n in range(60):
            part=payload[n*2560:(n+1)*2560]
            head=struct.pack("<4sBBBBIIHHHHI",b"EIMG",1,2,1,1 if n==0 else 2 if n==59 else 0,
                             idx+1,n*2560,320,240,2560,n,binascii.crc32(part))
            packets.extend(head+struct.pack("<I",binascii.crc32(head))+part)
        luminance=((r&248)+(r>>5)+2*((g&252)+(g>>6))+(b&248)+(b>>5))//4
        cells=luminance[64:176,104:216].reshape(28,4,28,4).sum((1,3))//16
        cells=cells.astype(int)
        span=int(cells.max()-cells.min())
        bright=cells[::27,::27].sum()>=2*(cells.min()+cells.max())
        ink=cells.max()-cells if bright else cells-cells.min()
        q=np.select([4*ink<=span,4*ink<2*span,4*ink<3*span],[0,42,85],default=127) if span>=32 else np.zeros_like(ink)
        raw=np.rint(q*255/127).astype(np.uint8)
        logits=integers(raw[None],model_params())[0]
        inputs.extend(q.ravel())
        refs.extend(logits)
        packed_preview=((r>>5)<<5)|((g>>5)<<2)|(b>>6)
        colors.extend(packed_preview.ravel())
        print("Test scene",idx,"contrast",span,"prediction",int(logits.argmax()),"expected label",data["y_test"][sample])
    for name,values in [("packets",np.frombuffer(packets,np.uint8)),("pixels",colors),("input",inputs),("scores",np.asarray(refs)&255)]:
        np.savetxt(folder/(name+".hex"),np.asarray(values),fmt="%02x")
