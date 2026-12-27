# Host tooling

Everything runs on a Linux x86_64 host without a phone. `make TASK` forwards to the catalog in `tools/tasks.xsh`, which Buildlib executes with the XSH runtime pinned in `bootstrap/`.

| Task | Result |
| --- | --- |
| `preflight` | One JSON receipt of host tools, memory, disk, KVM and fetched inputs |
| `check` | Type checks, host tests and shell lint; needs neither the Android tree nor a container |
| `images` | The two pinned container root filesystems |
| `sync` | The Android tree at the locked tag, after checking the manifest signature and commit |
| `build-virtual-x86_64`, `build-virtual-armv7` | Android images for the emulator and for 32-bit ARM |
| `boot-virtual-x86_64` | The unmodified GrapheneOS emulator product booted headless at 2 GiB, with the checks below |
| `boot-virtual-armv7` | The 32-bit ARM phone product booted at 2 GiB on QEMU's emulated Cortex-A15, with the same checks |
| `kernel-jfltespr` | The phone's kernel with its device tree appended, checked against the space below the ramdisk |
| `build-jfltespr` | The phone's Android images, including a boot image that fits its 10 MiB partition |
| `probe-virtual-armv7` | The locked kernel booted alone with the kernel and binder probe |
| `bpf-virtual-armv7` | Android's network BPF programs loaded one by one on the ARMv7 guest |
| `userspace-virtual-armv7` | Android's ARMv7 linker, C library and shell, built and run on the guest |
| `native-tools` | Soong's D8 wrapper and Turbine compiled to native programs with the locked GraalVM |
| `apk` | Versions 1 and 2 of the fixture app, built without Soong or Gradle and signed with AOSP's public test key |

Run `make sync` once before any task that reads the Android tree. The other tasks do not run it, because it fetches from the network every time.

`sh bootstrap/buildlib-tasks tools/tasks.xsh tasks --json` lists tasks, and `plan TASK --json` shows the steps a task would run.

After a build, `tools/graph.xsh` reads its Ninja graph and log: `query` finds outputs, `why` explains a rebuild, `cost` ranks actions by time, `artifact` prints a file's SHA-256, and `failure` prints the failed action.

## Where things live

Large inputs, outputs and logs stay in `~/.cache/jfltespr`, or in `$JFLTESPR_CACHE`. The Android sources take 155 GB. Every tool writes its log to `logs/` there and prints the end of it when a command fails.

## Isolation and memory

Builds run in `bwrap` on the pinned root filesystem with a cleared environment. Among the build containers only `sync` has network access; the kernel sources and GraalVM are fetched on the host and checked against the lock first. The repository is mounted read-only, except for `apk`, which may write its output there. On a host with `agent-admit`, each heavy command runs in its own memory budget and waits for room.

Soong normally analyzes every module in the tree. For the emulator product that took 188 s and a 17 GiB budget, and produced 177,488 actions. `SOONG_PARTIAL_ANALYSIS` limits it to requested modules: about 45 s, 11 GiB and 135,935 actions. The request must include `droid`, which stands for the product's packages. Without it Soong reports no error and leaves most packages out of the images. The times are single runs on a busy host.

The complete emulator product builds and boots from that graph with eight jobs in 11 GiB. It was killed at 8 GiB. The ARMv7 product was killed at 14 GiB with twelve jobs, so every build now gets 14 GiB and eight jobs. After a change to Soong itself, a rebuild took under three minutes.

The classic Ninja executor is selected because Siso, the tree's default, holds 4.3 GB for this product and leaves little room for compilers.

## Native build tools

`patches/build` makes Soong run D8 and Turbine as the native programs `native-tools` compiles. Their output is byte-identical to the JVM versions' on every such action of the emulator product: 537 Turbine headers and 140 D8 runs. All together, native Turbine took 23 CPU seconds instead of 390 and native D8 took 211 instead of 740; both used less memory. This is one run on a busy host, with the JVM started for each action as Soong does. R8, and Turbine with annotation processors, still run on the JVM and are not compared.

After a change to either tool, repeat the comparison with `tools/native/compare.py`, in the build container and from the root of the tree. It reads the output of `ninja -t commands` for a graph made without `patches/build/0002`, whose outputs must still exist.

## The emulator

`tools/emulator.xsh` packs a Soong build into the files the emulator reads, because only Make has rules for that, and boots it under KVM in a container with no network. It checks the launcher, Settings, key input, enforcing SELinux, guest networking, install, update, refused downgrade, uninstall and reinstall of the fixture app, the app's sandbox, and repeated cold boots. `--memory` and `--boots` change the defaults. Logs, a screenshot and the guest's records go to `emulator/results` in the cache.

Four settings are there for a reason:

- The emulator raises any smaller size to 4 GiB of RAM, so a 2 GiB guest is limited with the kernel's `mem=` option. The check reads the size back from the guest.
- Asynchronous buffer swaps are off. With them on, the emulator's `goldfish_sync` driver sometimes left a lock held during boot and hung the guest: 2 of 29 boots. With them off, 12 of 12 passed.
- Loopback in the container gets a second address, because the C library refuses to resolve `127.0.0.1` when it is the only one. The simulated modem needs it, and mobile data is the guest's network.
- Simulated Wi-Fi finds no networks. The guest kernel rejects the emulator's frames.

The UWB service restarts in a loop because the emulator has no UWB device.

## The ARMv7 phone

`device/virt_arm` is a 32-bit phone built on Cuttlefish's vendor side, without radio, Bluetooth, GNSS, camera, NFC and UWB hardware. `tools/virt_arm.xsh` packs its images into one disk with a verified-boot chain and boots it with the mainline kernel. The checks are the emulator's, plus one that the virtual display shows a picture and changes with the app, which an Android screenshot cannot prove. Results go to `virt-arm/results` in the cache.

The processor is emulated, not virtualized, so it is slow: on a busy host first boots took 6 to 14 minutes and cold boots 4 to 6. Its timings say nothing about the phone.

The product is minimal and has no WebView. The `jfltespr_exclusions` module in `device/common/Android.bp` names every package left out; installing it keeps them out of the images. That removes calls, messages, camera and NFC payment services, the gallery, calendar, contacts, clock, backup and the other optional apps: 94 packages remain of 152. `device/virt_arm/packages.txt` lists what remains, and the run fails when the phone differs from it, advertises an excluded feature or runs an excluded service.

Some parts of excluded features stay as unused code. The Bluetooth, NFC and UWB modules hold classes that Android loads at startup, and the call and message databases answer system queries. The run checks that no Bluetooth, camera, GNSS, NFC, radio or UWB process exists.

- `androidboot.force_normal_boot` is set because the vendor ramdisk also holds recovery, which would start instead.
- The run goes through first-boot setup by tapping its buttons, as an owner would, and fails when that does not end on a home screen with Files and Settings. Then it turns the lock screen off, which a slow guest would otherwise show between two checks.
- `/data` has file-based encryption without the metadata encryption above it, because mainline Linux has no `dm-default-key`.

## The phone product

`device/jfltespr` is the product for the SPH-L720 itself. It shares its system half with the virtual phone through `device/common/system.mk`, and differs in the kernel, the partitions, `init` files and hardware services. Nothing has run on a phone, so its images must not be flashed before the checks in the [compatibility report](../compatibility/sph-l720.md) and the owner's approval.

Android's logical partitions live inside the phone's `system` partition, and `cache` and `fota` hold `/metadata` and `/misc`. All drawing is done by the processor, and keys are protected by software only.

`tools/kernel.xsh --board=virt|jfltespr` builds either kernel. `kernel/android-armv7.config` holds what Android needs, and one file per board holds the rest; the build fails when the kernel drops a requested option.

## A phone with a network

The boot checks run without a network. `sh bootstrap/buildlib-tasks tools/virt_arm.xsh --play` starts a second virtual phone that has one, to try Google Play. It keeps its data in `play/phone` in the cache, readable only by the user, and installs the Play packages found in `play/mirror`. Only the public internet is reachable: private address ranges are cut off, and nothing outside the container can reach the phone. Once the packages are installed, the phone's own adb port is closed too, because any app on the phone could use it. `--fresh` starts over with an empty phone.

The screen is on a VNC socket, and the command prints how to reach it over SSH. Move the pointer into the top left corner once, so that the phone's pointer meets the viewer's. The first session takes about 25 minutes until it is ready, later ones 4 to 5, and the phone stays sluggish for a while after that; the log says `adb closed` when it is ready. Type account credentials only on that screen; no tool here reads or stores them. Power the phone off from its own menu to end the session.

## Patches

`patches/build` changes build tools and applies to every target. `patches/mainline` is for every target with a mainline kernel, `patches/product` holds what the minimal product needs on any processor, and `patches/armv7` applies only to 32-bit ARM, so the emulator product stays unmodified GrapheneOS. The registry names the directories of each target, and `tools/aosp.xsh` leaves exactly those applied before each build. `patches/kernel/common` applies to every locked kernel, and the directories beside it to one. The kernel build skips a patch that is already applied, so after editing one, delete the kernel checkout.

## Trust

- The manifest tag is checked against the keys published at grapheneos.org, which were first fetched over TLS.
- The two kernel sources are git commits named by hash in the lock: the mainline tree carrying the Galaxy S4 work, and Samsung's own release for this phone's boards. Neither publishes signatures.
- Containers are pinned by base digest and by package snapshot or version.
