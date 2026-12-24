# Host tooling

Everything runs on a Linux x86_64 host without a phone. `make TASK` forwards to the catalog in `tools/tasks.xsh`, which Buildlib executes with the XSH runtime pinned in `bootstrap/`.

| Task | Result |
| --- | --- |
| `preflight` | One JSON receipt of host tools, memory, disk, KVM and fetched inputs |
| `check` | Type checks, host tests and shell lint; needs neither the Android tree nor a container |
| `images` | The two pinned container root filesystems |
| `sync` | The Android tree at the locked tag, after checking the manifest signature and commit |
| `build-virtual-x86_64`, `build-virtual-armv7` | Android images for the emulator and for 32-bit ARM |
| `boot-virtual-armv7` | The locked kernel built for QEMU's `virt` board, booted with the kernel and binder probe |
| `apk` | Versions 1 and 2 of the fixture app, built without Soong or Gradle and signed with AOSP's public test key |

`sh bootstrap/buildlib-tasks tools/tasks.xsh tasks --json` lists tasks, and `plan TASK --json` shows the steps a task would run.

## Where things live

Large inputs, outputs and logs stay in `~/.cache/jfltespr`, or in `$JFLTESPR_CACHE`. The Android sources take 155 GB. Every tool writes its log to `logs/` there and prints the end of it when a command fails.

## Isolation and memory

Builds run in `bwrap` on the pinned root filesystem with a cleared environment. Only `sync` has network access. On a host with `agent-admit`, each heavy command runs in its own memory budget and waits for room.

Soong's module graph for the whole tree needs more than 22 GiB to analyze. `manifests/module-scope.json` hides modules the products do not use, mostly tests, automotive and Cuttlefish, which brings analysis to 188 s in a 17 GiB budget. A hidden module that something needs is reported as a missing dependency; add its directory to `keep`.

## Trust

- The manifest tag is checked against the keys published at grapheneos.org, which were first fetched over TLS.
- The kernel archive is checked against the SHA-256 in the lock. Its PGP signature was verified when the lock was written.
- Containers are pinned by base digest and by package snapshot or version.
