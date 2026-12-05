"""Verify recorded SPI transactions and camera-to-LCD updates. Run after board.cmd check and length."""
import argparse
import csv
import hashlib
import json
from pathlib import Path

root=Path(__file__).resolve().parents[1]



def rows(path):
    with path.open(newline="") as f:
        return [r for r in csv.DictReader(f) if r["TRIGGER"] in ("0","1")]


def number(row,name):
    matches=[v for k,v in row.items() if k.split("[")[0]==name]
    if len(matches)!=1: raise ValueError("Missing or ambiguous "+name)
    return int(matches[0],16)


def probe_field(probes, first_bit, last_bit):
    matches = [pin["nets"][0]["name"] for design in probes for core in design["debug_cores"]
               for pin in core.get("pins", []) if pin["portIndex"] == 34
               and pin["leftIndex"] == first_bit and pin["rightIndex"] == last_bit]
    if len(matches) > 1:
        raise ValueError(f"Ambiguous probe34[{last_bit}:{first_bit}]")
    return matches[0] if matches else None


def check(image, baseline):
    images = root / ("prebuilt" if image == "prebuilt" else "output")
    out = root/"evidence/baseline" if baseline else root/"output/captures"/image
    probes = json.loads((images/"lcd_top.ltx").read_text())["ltx_root"]["ltx_data"]
    prediction = probe_field(probes, 8, 12)
    hand_position = probe_field(probes, 22, 31)
    if prediction is None:
        raise ValueError("Expected probe34[12:8] in selected LTX")

    snapshots=[]
    for i in range(3):
        row=rows(out/f"capture_{i}.csv")[-1]
        values={k:number(row,k) for k in ("lcd_id","frame_count","swap_count","completed_frame_id",
                    "image_good_count","image_bad_count","payload_crc_error_count","spi_abort_count",
                    "spi_timeout_count","spi_ready_dip_count","image_ready_sync")}
        value=number(row,prediction)
        values.update(displayed_digit=value&15, display_digit_enabled=bool(value&16))
        if hand_position is not None:
            location = number(row,hand_position)
            values["hand_detected"] = bool(location & 512)
            if values["hand_detected"]:
                x, y = ((location >> 4) & 31) * 16, (location & 15) * 16
                if x >= 320 or y >= 240:
                    raise ValueError(f"Invalid hand origin bin {(x, y)}")
                values["hand_box_origin_bin_px"] = [x, y]
        if values["lcd_id"]!=0x7084 or not values["image_ready_sync"]: raise ValueError(values)
        if values["display_digit_enabled"] and values["displayed_digit"] > 5:
            raise ValueError(f"Expected a gesture label from 0 through 5: {values}")
        snapshots.append(values)
    for a,b in zip(snapshots,snapshots[1:]):
        if any(a[k]>=b[k] for k in ("frame_count","swap_count","image_good_count")):
            raise ValueError("Camera or display stopped during snapshots")
    full=rows(out/"full_packet.csv")
    full_length=any(number(row,"spi_debug_sampled_bits")==20736 for row in full)
    if not full_length: raise ValueError("No complete SPI transaction")
    report={"bit_sha256":hashlib.sha256((images/"lcd_top.bit").read_bytes()).hexdigest(),
            "ltx_sha256":hashlib.sha256((images/"lcd_top.ltx").read_bytes()).hexdigest(),
            "spi_packet_bits":20736,"snapshots":snapshots}
    if baseline:
        if json.loads((out/"board_capture.json").read_text()) != report:
            raise ValueError("Baseline captures or image hashes disagree")
    else:
        (out/"board_capture.json").write_text(json.dumps(report,indent=2))
    print(json.dumps(report,indent=2))


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--image",choices=["prebuilt","rebuilt"],default="prebuilt")
    parser.add_argument("--baseline",action="store_true",help="Replay archived captures and verify prebuilt hashes")
    args = parser.parse_args()
    if args.baseline and args.image != "prebuilt":
        parser.error("Archived captures belong to prebuilt")
    check(args.image, args.baseline)
