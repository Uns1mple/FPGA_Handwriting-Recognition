from pathlib import Path
import binascii
import re
import struct
import sys
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
NN = ROOT/"model"
sys.path.insert(0, str(NN/"tools"))
from int_reference import NAMES, integers
from gesture_input import roi_input, synthetic_hand
from tracking_reference import hand_box, hand_crop


def model_params():
    hdr = (NN/"generated/weights.h").read_text()
    params = []
    for name, shape in zip(NAMES, [(6,1,5,5),(16,6,5,5),(120,400),(84,120),(6,84)]):
        def array(suffix):
            text = re.search(rf"{name}_{suffix}\[\d+\] = \{{([^}}]+)\}}",hdr).group(1)
            return np.fromstring(text,sep=",",dtype=np.int32)
        m,s = [int(re.search(rf"#define {name}_{key} (\d+)",hdr).group(1)) for key in ("M","S")]
        params.append((array("w").reshape(shape),array("b"),m,s))
    return params


def generate(folder):
    params = model_params()
    packets, refs, inputs, colors, boxes = bytearray(), [], [], [], []
    for idx in range(3):
        scene = np.full((240,320,3),220,np.uint16)
        scene[168:192,136:160] = [174,116,82]  # Smaller warm object.
        scene[80:150,168:200] = [36,64,145]    # High contrast, outside the skin rule.
        if idx < 2:
            shape = np.asarray(synthetic_hand((0, 5)[idx]))[:,:,0] < 200
            yy, xx = np.nonzero(shape)
            shape = shape[yy.min():yy.max()+1,xx.min():xx.max()+1]
            if idx == 0:
                x, y = 22, 15
            else:
                shape = np.asarray(Image.fromarray(shape).resize((104,127),Image.Resampling.NEAREST))
                x, y = 216, 113  # Flush against both frame edges.
            height, width = shape.shape
            scene[y:y+height,x:x+width][shape] = [174,116,82]
        else:
            scene[168:192,136:160] = 220
            scene[9,9] = [174,116,82]
        box = hand_box(scene)
        if idx == 0 and (box is None or box[0] >= 80):
            raise ValueError(f"Expected hand on the left, got {box}")
        if idx == 1 and (box is None or box[0] < 200 or box[1] < 311 or box[3] < 231):
            raise ValueError(f"Expected hand at the right/bottom border, got {box}")
        if idx == 2 and box is not None:
            raise ValueError(f"Expected no hand with a high-contrast background, got {box}")
        r,g,b = scene.transpose(2,0,1)
        packed = ((r>>3)<<11)|((g>>2)<<5)|(b>>3)
        payload=packed.astype(">u2").tobytes()
        for n in range(60):
            part=payload[n*2560:(n+1)*2560]
            head=struct.pack("<4sBBBBIIHHHHI",b"EIMG",1,2,1,1 if n==0 else 2 if n==59 else 0,
                             idx+1,n*2560,320,240,2560,n,binascii.crc32(part))
            packets.extend(head+struct.pack("<I",binascii.crc32(head))+part)
        if box is None:
            boxes.append(0)
            print("Scene", idx, "no hand")
        else:
            x0,x1,y0,y1 = box
            boxes.append((1<<34) | (x0<<25) | (x1<<16) | (y0<<8) | y1)
            raw, q, span = roi_input(hand_crop(scene,box))
            if span < 32:
                raise ValueError(f"Insufficient contrast in tracking scene {idx}")
            logits = integers(raw[None], params)[0]
            inputs.extend(q.ravel())
            refs.extend(logits)
            print("Scene", idx, "hand", box, "contrast", span, "prediction", int(logits.argmax()))
        packed_preview=((r>>5)<<5)|((g>>5)<<2)|(b>>6)
        colors.extend(packed_preview.ravel())
    for name,values in [("packets",np.frombuffer(packets,np.uint8)),("pixels",colors),("input",inputs),("scores",np.asarray(refs)&255)]:
        np.savetxt(folder/(name+".hex"),np.asarray(values),fmt="%02x")
    np.savetxt(folder/"boxes.hex",np.asarray(boxes,dtype=np.int64),fmt="%09x")
