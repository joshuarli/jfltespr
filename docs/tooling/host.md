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
| `bpf-virtual-armv7` | Android's network BPF programs loaded one by one on the ARMv7 guest |
| `userspace-virtual-armv7` | Android's ARMv7 linker, C library and shell, built and run on the guest |
| `apk` | Versions 1 and 2 of the fixture app, built without Soong or Gradle and signed with AOSP's public test key |

`sh bootstrap/buildlib-tasks tools/tasks.xsh tasks --json` lists tasks, and `plan TASK --json` shows the steps a task would run.

## Where things live

Large inputs, outputs and logs stay in `~/.cache/jfltespr`, or in `$JFLTESPR_CACHE`. The Android sources take 155 GB. Every tool writes its log to `logs/` there and prints the end of it when a command fails.

## Isolation and memory

Builds run in `bwrap` on the pinned root filesystem with a cleared environment. Only `sync` has network access. On a host with `agent-admit`, each heavy command runs in its own memory budget and waits for room.

Soong normally analyzes every module in the tree. For the emulator product that took 188 s, a 17 GiB budget and a list of hidden modules, and produced 177,488 actions. `SOONG_PARTIAL_ANALYSIS` limits it to requested modules, but the request must include `droid`, which stands for the product's packages. Without it Soong reports no error and leaves most packages out of the images. An earlier version of this page reported 44 s and less than 8 GiB for 24,034 actions; that graph had the fault and was not a usable build of the product. With `droid`, analysis took about 45 s, was killed at 8 GiB, passed with 11 GiB, and produced 135,935 actions. These are single runs on a busy host, and no complete image has been built from that graph yet. One upstream gap needed a fix, in `patches/build`.

The classic Ninja executor is selected because Siso, the tree's default, holds 4.3 GB for this product and does not leave room for compilers in an 8 GiB budget.

## Patches

`patches/build` changes build tools and applies to every target. `patches/framework` applies only to the ARMv7 target, so the emulator product stays unmodified GrapheneOS. `tools/aosp.xsh` switches the tree between the two before each build.

## Trust

- The manifest tag is checked against the keys published at grapheneos.org, which were first fetched over TLS.
- The kernel archive is checked against the SHA-256 in the lock. Its PGP signature was verified when the lock was written.
- Containers are pinned by base digest and by package snapshot or version.
