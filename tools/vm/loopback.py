"""Make loopback usable by the emulator in a network namespace that has no other interface.

glibc refuses to resolve even a numeric address when the only configured one is 127.0.0.1, so QEMU cannot reach the
modem simulator. Loopback gets a second IPv4 address, and IPv6 is turned off so that both sides use IPv4.
"""

import fcntl
import pathlib
import socket
import struct

SIOCSIFADDR = 0x8916

pathlib.Path("/proc/sys/net/ipv6/conf/all/disable_ipv6").write_text("1")
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as control:
    request = struct.pack("16sH2s4s8s", b"lo:1", socket.AF_INET, b"", socket.inet_aton("127.0.0.2"), b"")
    fcntl.ioctl(control, SIOCSIFADDR, request)
