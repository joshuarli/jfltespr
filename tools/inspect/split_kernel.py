"""Take a boot image's kernel apart: Image is the unpacked kernel, and N.dtb is the Nth device tree appended to it.

Usage: split_kernel.py KERNEL DEST
"""

import sys
import zlib
from pathlib import Path

GZIP = b"\x1f\x8b"
TREE = b"\xd0\x0d\xfe\xed"
TREE_VERSION = b"\0\0\0\x11"


def main() -> None:
    """Write the parts of the kernel named on the command line."""
    data = Path(sys.argv[1]).read_bytes()
    dest = Path(sys.argv[2])
    start = 0
    if data.startswith(GZIP):
        inflate = zlib.decompressobj(31)
        (dest / "Image").write_bytes(inflate.decompress(data) + inflate.flush())
        start = len(data) - len(inflate.unused_data)
    count = 0
    at = data.find(TREE, start)
    while at >= 0:
        size = int.from_bytes(data[at + 4 : at + 8], "big")
        if at + size <= len(data) and data[at + 20 : at + 24] == TREE_VERSION:
            (dest / f"{count}.dtb").write_bytes(data[at : at + size])
            count += 1
            at += size
        else:
            at += 4
        at = data.find(TREE, at)


main()
