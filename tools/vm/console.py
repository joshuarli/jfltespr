#!/usr/bin/env python3
"""Opens a rehearsed phone's adb port over its serial console. Usage: console.py SOCKET PUBLIC_KEY SECONDS

A phone answers only adb keys its owner approved, and only over USB. A debug build has a root shell on its console, which
only this side can reach. It adds the key, gives the wired interface QEMU's address, and restarts adb on a TCP port. It also keeps the phone
from suspending, which nothing here could end."""
import pathlib
import socket
import sys
import time

path, key, seconds = sys.argv[1], pathlib.Path(sys.argv[2]).read_text().strip(), float(sys.argv[3])
steps = "; ".join([
    f"echo {key} > /data/misc/adb/adb_keys",
    "chown system:shell /data/misc/adb/adb_keys",
    "chmod 640 /data/misc/adb/adb_keys",
    "restorecon -R /data/misc/adb",
    "echo rehearsal > /sys/power/wake_lock",
    "ip link set eth0 up",
    "ip address add 10.0.2.15/24 dev eth0",
    "ip rule add lookup main pref 1",
    "setprop service.adb.tcp.port 5555",
    "setprop ctl.restart adbd",
])
# The console echoes what is typed, so what is waited for differs from what is sent.
# Kernel messages go to the same console and would break the answers up; the first line silences them and the last lets them in again.
waits = [
    ("su 0 dmesg -n 1; echo shell-$((20 + 22))", b"shell-42"),
    # Android refuses to encrypt a data partition that already has files where it puts its own, and its network daemon removes
    # every routing rule it finds when it starts.
    ("su 0 sh -c '[ -d /data/misc/adb ] && ip rule | grep -q local_network && echo ready-$((20 + 22))'", b"ready-42"),
    (f"su 0 sh -c '{steps}'; echo open-$((20 + 22)); su 0 dmesg -n 8", b"open-42"),
]

deadline = time.monotonic() + seconds
# QEMU makes the socket a moment after it starts.
while not pathlib.Path(path).is_socket() and time.monotonic() < deadline:
    time.sleep(0.1)
with socket.socket(socket.AF_UNIX) as console:
    console.connect(path)
    console.settimeout(5)
    # What arrives before Linux opens the port fills its queue, and the port then takes no more.
    booted = b""
    while b"starting service 'console'" not in booted:
        if time.monotonic() > deadline:
            sys.exit("the phone started no console")
        try:
            received = console.recv(65536)
        except TimeoutError:
            continue
        if not received:
            sys.exit("the phone stopped")
        booted += received
    for line, wanted in waits:
        seen = b""
        while wanted not in seen:
            if time.monotonic() > deadline:
                sys.exit(f"the console did not answer {wanted.decode()}")
            console.sendall(line.encode() + b"\n")
            pause = time.monotonic() + 5
            while time.monotonic() < pause and wanted not in seen:
                try:
                    received = console.recv(65536)
                except TimeoutError:
                    break
                if not received:
                    sys.exit("the phone stopped")
                seen += received
