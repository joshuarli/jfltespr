"""Keep the symbols of a phone's images: the unstripped file of every native program in them, found by its build ID.

Usage: symbols.py UNPACKED INTERMEDIATES CLANG KERNEL_OUT KEPT

UNPACKED is what unpack.sh leaves. INTERMEDIATES is Soong's directory; without it only files already in KEPT count.
CLANG is the compiler's directory, which holds the runtime libraries that Soong takes from there and only strips.
KEPT gets .build-id/XX/REST.debug, where llvm-symbolizer and debuggers look. UNPACKED/symbols.json says what is missing.
"""

import json
import os
import shutil
import struct
import sys
import zipfile
from collections.abc import Iterator
from pathlib import Path
from typing import BinaryIO

PROGRAM_TYPES = (2, 3)
PT_NOTE = 4
NT_GNU_BUILD_ID = 3
COMPILED_JAVA = {".odex", ".oat", ".art", ".vdex"}


def build_id(opened: BinaryIO) -> str | None:
    """Return the build ID of the program or library OPENED, "" when it has none, or None when it is something else."""
    with opened as file:
        start = file.read(64)
        if len(start) < 52 or start[:4] != b"\x7fELF" or start[5] != 1:
            return None
        wide = start[4] == 2
        if struct.unpack_from("<H", start, 16)[0] not in PROGRAM_TYPES:
            return None
        table = struct.unpack_from("<Q", start, 32)[0] if wide else struct.unpack_from("<I", start, 28)[0]
        size, count = struct.unpack_from("<HH", start, 54 if wide else 42)
        file.seek(table)
        headers = file.read(size * count)
        for at in range(0, len(headers), size):
            if struct.unpack_from("<I", headers, at)[0] != PT_NOTE:
                continue
            offset, length = (
                (struct.unpack_from("<Q", headers, at + 8)[0], struct.unpack_from("<Q", headers, at + 32)[0])
                if wide
                else (struct.unpack_from("<I", headers, at + 4)[0], struct.unpack_from("<I", headers, at + 16)[0])
            )
            file.seek(offset)
            notes = file.read(length)
            here = 0
            while here + 12 <= len(notes):
                name, value, kind = struct.unpack_from("<III", notes, here)
                begin = here + 12 + (name + 3 & ~3)
                if kind == NT_GNU_BUILD_ID and notes[here + 12 : here + 16] == b"GNU\0":
                    return notes[begin : begin + value].hex()
                here = begin + (value + 3 & ~3)
    return ""


def files(top: Path) -> list[Path]:
    """Every regular file below TOP."""
    found = [Path(directory, name) for directory, _, names in os.walk(top) for name in names]
    return [path for path in found if path.is_file() and not path.is_symlink()]


def programs(unpacked: Path) -> Iterator[tuple[str, str]]:
    """The name and build ID of every native program in the images, those inside apps included."""
    for tree in ("root", "apex"):
        for path in files(unpacked / tree):
            name = str(path.relative_to(unpacked))
            if path.suffix == ".apk":
                with zipfile.ZipFile(path) as app:
                    for entry in app.namelist():
                        identity = build_id(app.open(entry)) if entry.endswith(".so") else None
                        if identity is not None:
                            yield f"{name}!{entry}", identity
            elif path.suffix not in COMPILED_JAVA:
                identity = build_id(path.open("rb"))
                if identity is not None:
                    yield name, identity


def unstripped(intermediates: Path, clang: Path) -> list[Path]:
    """Every program Soong linked and has not stripped yet, and the compiler's libraries for Android."""
    linked = [
        Path(directory, name)
        for directory, _, names in os.walk(intermediates)
        if Path(directory).name == "unstripped"
        for name in names
        if not name.endswith(".rsp")
    ]
    delivered = [*clang.glob("android_libc++/**/*.so"), *clang.glob("lib/clang/*/lib/linux/*-android.so")]
    return linked + delivered


def keep(source: Path, identity: str, kept: Path) -> None:
    """Copy SOURCE to its place in KEPT."""
    place = kept / ".build-id" / identity[:2] / f"{identity[2:]}.debug"
    if place.exists():
        return
    place.parent.mkdir(parents=True, exist_ok=True)
    partial = place.with_suffix(".partial")
    with source.open("rb") as whole, partial.open("wb") as copy:
        shutil.copyfileobj(whole, copy)
        copy.flush()
        os.fsync(copy.fileno())
    partial.rename(place)


def same_kernel(boot: Path, out: Path) -> bool:
    """Whether the boot image parts BOOT hold the kernel that was built in OUT."""
    image = boot / "Image"
    held = (image if image.exists() else boot / "kernel").read_bytes()
    name = "Image" if image.exists() else "zImage"
    return any(held.startswith(built.read_bytes()) for built in out.glob(f"arch/*/boot/{name}"))


def main() -> None:
    """Collect the symbols and report what has none."""
    unpacked, intermediates, clang, kernel, kept = map(Path, sys.argv[1:])
    wanted: dict[str, str] = {}
    missing: list[str] = []
    for name, identity in programs(unpacked):
        if identity:
            wanted[identity] = name
        else:
            missing.append(f"{name} has no build ID")

    for path in unstripped(intermediates, clang):
        identity = build_id(path.open("rb"))
        if identity in wanted:
            keep(path, identity, kept)

    vmlinux = kernel / "vmlinux"
    identity = build_id(vmlinux.open("rb")) if vmlinux.exists() else None
    boots = list((unpacked / "boot").iterdir())
    if identity and boots and all(same_kernel(boot, kernel) for boot in boots):
        wanted[identity] = "the kernel"
        keep(vmlinux, identity, kept)
    else:
        missing.append("the kernel in the boot images is not the one in the kernel's build directory")

    held = {place.parent.name + place.stem: place for place in kept.glob(".build-id/*/*.debug")}
    for identity in held.keys() - wanted.keys():
        held[identity].unlink()
    missing += [name for identity, name in wanted.items() if identity not in held]
    (unpacked / "symbols.json").write_text(json.dumps({"programs": len(wanted), "missing": sorted(missing)}))


main()
