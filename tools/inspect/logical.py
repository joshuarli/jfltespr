"""Print the names of the logical partitions in a super image, sparse or not."""
import struct
import sys

with open(sys.argv[1], "rb") as image:
    start = image.read(1 << 20)
header = start.index(struct.pack("<I", 0x414C5030))
size = struct.unpack_from("<I", start, header + 8)[0]
offset, count, entry = struct.unpack_from("<III", start, header + 80)
for number in range(count):
    at = header + size + offset + number * entry
    print(start[at : at + 36].rstrip(b"\0").decode())
