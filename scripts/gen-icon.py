#!/usr/bin/env python3
"""Generate crisp minimal TailDesk app icons (120x120 @2x and 180x180 @3x)."""
import math
import os
import struct
import sys
import zlib


def make_icon(size: int) -> bytes:
    rows = []
    cx = cy = size / 2.0
    # 3x3 Tailscale-inspired mesh dot grid with highlighted active nodes
    step = size * 0.21
    dot_r = size * 0.068
    active = {(1, 0), (0, 1), (1, 1), (2, 1), (1, 2)}

    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            t = (x + y) / (2.0 * size)
            bg_r = int(15 + 16 * t)
            bg_g = int(23 + 22 * t)
            bg_b = int(42 + 38 * t)

            r, g, b = bg_r, bg_g, bg_b
            for gy in range(3):
                for gx in range(3):
                    px = cx + (gx - 1) * step
                    py = cy + (gy - 1) * step
                    d = math.hypot(x - px, y - py)
                    if d <= dot_r:
                        if (gx, gy) in active:
                            r, g, b = 96, 165, 250  # bright sky blue
                        else:
                            r, g, b = 71, 85, 105   # muted slate
                    elif d <= dot_r + 1.2:
                        alpha = max(0.0, 1.0 - (d - dot_r) / 1.2)
                        tr, tg, tb = (96, 165, 250) if (gx, gy) in active else (71, 85, 105)
                        r = int(r * (1 - alpha) + tr * alpha)
                        g = int(g * (1 - alpha) + tg * alpha)
                        b = int(b * (1 - alpha) + tb * alpha)
            row.extend((r, g, b, 255))
        rows.append(bytes(row))

    raw = b"".join(rows)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def main() -> None:
    out_dir = sys.argv[1]
    for name, sz in (("AppIcon60x60@2x.png", 120), ("AppIcon60x60@3x.png", 180)):
        with open(os.path.join(out_dir, name), "wb") as f:
            f.write(make_icon(sz))


if __name__ == "__main__":
    main()
