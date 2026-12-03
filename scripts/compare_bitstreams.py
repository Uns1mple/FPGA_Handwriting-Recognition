"""Compare configuration bytes in two Xilinx .bit containers (ignore build headers)."""
import argparse
import hashlib
from pathlib import Path


def configuration(path):
    with path.open("rb") as stream:
        def take(size):
            data = stream.read(size)
            if len(data) != size:
                raise ValueError(f"{path}: incomplete bitstream")
            return data

        def length(size):
            return int.from_bytes(take(size), "big")

        take(length(2))
        if take(2) != bytes([0, 1]):
            raise ValueError(f"{path}: invalid bit header")
        for key in b"abcde":
            if take(1) != bytes([key]):
                raise ValueError(f"{path}: missing field {chr(key)}")
            data = take(length(4 if key == ord("e") else 2))
        if not data or stream.read(1):
            raise ValueError(f"{path}: invalid configuration length")
        return data


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("rebuilt", type=Path)
    args = parser.parse_args()
    baseline = configuration(args.baseline)
    rebuilt = configuration(args.rebuilt)
    print("Configuration SHA-256:", hashlib.sha256(rebuilt).hexdigest())
    if baseline != rebuilt:
        raise SystemExit("Configuration bytes differ")
    print(f"Matched all {len(rebuilt):,} configuration bytes")
