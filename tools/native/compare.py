"""Runs every Turbine header and plain D8 action of a built Ninja graph through the JVM and the native tool.

Run it from the root of the Android tree, for example: compare.py /work/commands.txt /work/native 8
Prints a summary per tool; exits 1 when an output differs or a tool fails. Ctrl-C drops the actions not yet started.
"""

from __future__ import annotations

import argparse
import collections
import concurrent.futures
import dataclasses
import functools
import hashlib
import os
import re
import shlex
import sys
import tempfile
from collections.abc import Iterable
from typing import Literal

ENVIRONMENT = {"MALLOC_ARENA_MAX": "2", "PATH": "prebuilts/jdk/jdk25/linux-x86/bin:/usr/bin:/bin"}
SYSTEM_MODULES = "/jarsToSystemModulesOut"


@dataclasses.dataclass(frozen=True)
class Action:
    tool: Literal["d8", "turbine"]
    jvm: list[str]
    native: list[str]


@dataclasses.dataclass(frozen=True)
class Run:
    digest: str
    cpu_seconds: float
    memory_mib: int


def system_jars(commands: Iterable[str]) -> dict[str, list[str]]:
    """Maps each module image directory to the jars it was made from."""
    found: dict[str, list[str]] = {}
    for line in commands:
        jars = re.search(r"--patch-module=java\.base=(\S+)", line)
        directory = re.search(rf"(out/soong/\.intermediates/\S+{SYSTEM_MODULES})", line)
        if jars and directory:
            found[directory.group(1) + "/system"] = jars.group(1).split(":")
    return found


def turbine(line: str, images: dict[str, list[str]], tools: str) -> Action:
    argv = shlex.split(line.split(" && ")[0])
    arguments = argv[argv.index("-jar") + 2 :]
    if "--system" in arguments:
        at = arguments.index("--system")
        arguments[at : at + 2] = ["--bootclasspath", *images[arguments[at + 1]]]
    return Action("turbine", argv, [f"{tools}/turbine", *arguments])


def d8(line: str, tools: str) -> Action:
    step = next(part for part in line.split(" && ") if "/bin/d8 -J" in part)
    argv = [word for word in shlex.split(step) if not re.match(r"[A-Z_]+=", word)]
    flags = [word.replace("-JD", "-D", 1) if word.startswith("-JD") else word for word in argv[1:]]
    native = [f"{tools}/d8", "-Xmx4096M", *(word for word in flags if not word.startswith("-J"))]
    return Action("d8", ["/bin/bash", *argv], native)


def digest(path: str) -> str:
    if not os.path.isdir(path):
        with open(path, "rb") as source:
            return hashlib.file_digest(source, "sha256").hexdigest()
    return " ".join(f"{name}:{digest(os.path.join(path, name))}" for name in sorted(os.listdir(path)))


def execute(argv: list[str], makes_directory: bool) -> Run:
    with tempfile.TemporaryDirectory(prefix="compare-") as work:
        output, log = f"{work}/out", f"{work}/log"
        if makes_directory:
            os.mkdir(output)
        child = os.posix_spawn(
            argv[0],
            [*argv[: argv.index("--output") + 1], output, *argv[argv.index("--output") + 2 :]],
            ENVIRONMENT,
            file_actions=[
                (os.POSIX_SPAWN_OPEN, 1, log, os.O_CREAT | os.O_WRONLY, 0o600),
                (os.POSIX_SPAWN_DUP2, 1, 2),
            ],
        )
        _, status, usage = os.wait4(child, 0)
        if status:
            with open(log, encoding="utf-8", errors="replace") as text:
                raise RuntimeError(f"{argv[0]} failed: {text.read(1500)}")
        if not (os.listdir(output) if makes_directory else os.path.exists(output)):
            raise RuntimeError(f"{argv[0]} wrote no output")
        return Run(digest(output), usage.ru_utime + usage.ru_stime, usage.ru_maxrss // 1024)


def compare(action: Action) -> tuple[Run, Run]:
    pair = functools.partial(execute, makes_directory=action.tool == "d8")
    return pair(action.jvm), pair(action.native)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("commands", type=argparse.FileType(encoding="utf-8"), help="output of `ninja -t commands` for a build without the native tools")
    parser.add_argument("native_dir", help="directory holding the native d8 and turbine")
    parser.add_argument("jobs", type=int, help="actions to run at once")
    chosen = parser.parse_args()
    with chosen.commands as source:
        commands = source.read().splitlines()
    images = system_jars(commands)
    actions = [turbine(line, images, chosen.native_dir) for line in commands if "turbine.jar --output " in line]
    actions += [d8(line, chosen.native_dir) for line in commands if "/bin/d8 -J" in line and "/bin/r8 " not in line]
    runs: dict[str, list[tuple[Run, Run]]] = collections.defaultdict(list)
    problems: list[str] = []
    with concurrent.futures.ThreadPoolExecutor(chosen.jobs) as pool:
        futures = {pool.submit(compare, action): action for action in actions}
        try:
            for future in concurrent.futures.as_completed(futures):
                action = futures[future]
                try:
                    jvm, native = future.result()
                except RuntimeError as error:
                    problems.append(f"{action.tool}: {error}")
                    continue
                runs[action.tool].append((jvm, native))
                if jvm.digest != native.digest:
                    problems.append(f"{action.tool} output differs: {' '.join(action.native)[:1500]}")
        except KeyboardInterrupt:
            pool.shutdown(wait=False, cancel_futures=True)
            raise
    for tool, pairs in runs.items():
        for label, side in (("JVM", 0), ("native", 1)):
            cpu = sum(pair[side].cpu_seconds for pair in pairs)
            print(f"{tool} {label}: {len(pairs)} actions, {cpu:.0f} CPU s, peak {max(pair[side].memory_mib for pair in pairs)} MiB")
    print(f"{len(problems)} problems")
    print("\n".join(problems[:20]))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
