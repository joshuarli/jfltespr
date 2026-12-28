# Host tooling

Everything runs on a Linux x86_64 host without a phone. `make TASK` forwards to the catalog in `tools/tasks.xsh`, which Buildlib executes with the XSH runtime pinned in `bootstrap/`.

| Task | Result |
| --- | --- |
| `preflight` | One JSON receipt of host tools, memory, disk, KVM and fetched inputs |
| `check` | Type checks, host tests and shell lint; needs neither the Android tree nor a container |
| `images` | The two pinned container root filesystems |
| `sync` | The Android tree at the locked tag, after checking the manifest signature and commit |
| `build-virtual-x86_64`, `build-virtual-armv7`, `build-virtual-arm64` | Android images for the emulator and for 32-bit and 64-bit ARM |
| `boot-virtual-x86_64` | The unmodified GrapheneOS emulator product booted headless at 2 GiB, with the checks below |
| `boot-virtual-armv7` | The 32-bit ARM phone product booted at 2 GiB on QEMU's emulated Cortex-A15, with the same checks |
| `boot-virtual-arm64` | The 64-bit ARM phone product on an emulated Cortex-A53, with the same checks |
| `build-virtual-arm64-webview`, `boot-virtual-arm64-webview` | The same phone with a WebView, a variant described below |
| `kernel-jfltespr` | The phone's kernel with its device tree appended, checked against the space below the ramdisk |
| `build-jfltespr` | The phone's Android images, including a boot image that fits its 10 MiB partition |
| `kernel-whyred`, `build-whyred` | The Redmi Note 5 Pro's kernel, Android images, and a boot image for each display panel |
| `mesa-whyred` | Mesa's OpenGL ES driver for the Redmi Note 5 Pro's graphics processor, compiled apart from the images |
| `build-whyred-webview`, `check-whyred-webview`, `rehearse-whyred-webview` | The variant of the Redmi Note 5 Pro's images that has a WebView |
| `check-jfltespr`, `check-whyred` | The phone's finished images taken apart and checked, as described below |
| `rehearse-jfltespr`, `rehearse-whyred` | A phone's own Android images on the virtual phone's kernel and hardware, with the same checks |
| `probe-virtual-armv7`, `probe-virtual-arm64` | The locked kernel booted alone with the kernel and binder probe |
| `report-virtual-armv7`, `report-virtual-arm64` | The phones' diagnostic boot program, run on that kernel |
| `bpf-virtual-armv7` | Android's network BPF programs loaded one by one on the ARMv7 guest |
| `userspace-virtual-armv7` | Android's ARMv7 linker, C library and shell, built and run on the guest |
| `native-tools` | Soong's D8 wrapper and Turbine compiled to native programs with the locked GraalVM |
| `apk` | Versions 1 and 2 of the fixture app, built without Soong or Gradle and signed with AOSP's public test key |

Run `make sync` once before any task that reads the Android tree. The other tasks do not run it, because it fetches from the network every time.

`sh bootstrap/buildlib-tasks tools/tasks.xsh tasks --json` lists tasks, and `plan TASK --json` shows the steps a task would run.

After a build, `tools/graph.xsh` reads its Ninja graph and log: `query` finds outputs, `why` explains a rebuild, `cost` ranks actions by time, `artifact` prints a file's SHA-256, and `failure` prints the failed action.

## Where things live

Large inputs, outputs and logs stay in `~/.cache/jfltespr`, or in `$JFLTESPR_CACHE`. Every tool writes its log to `logs/` there and prints the end of it when a command fails.

The Android sources took 155 GB and now take 116 GB. `manifests/local.xml` leaves out prebuilt projects that no target here uses. The versions of Clang and Rust in `prebuilts` that this Android does not compile with were deleted by hand; a sync does not delete them, and may bring them back. Build outputs go to `out/virtual-x86_64`, `out/armv7` and `out/arm64`, one directory for all products of an architecture, so that they share compiled files. Both ARMv7 products together take 65 GB, of which `soong/` holds 53 GB of intermediate files. They take that little because the builds leave out what nobody here reads:

- C and C++ are compiled without debug information, except the C library, whose unwind tables need line tables on 32-bit ARM (`patches/lean/0002`).
- Rust is compiled without it too (`patches/lean/0001`).
- The dependency files that Ninja has already read into its log are deleted after each build.
- So are the copies of the finished images and their files that Soong keeps among its intermediate files, 5 to 6 GB for each product.

Without them the first ARMv7 product and a fifth of the second took 76 GB. Once an architecture's images are built and `tools/inspect.xsh` has kept their symbols, its `soong/` directory can be deleted. The images in `target/product` and the tools in `host` are all that the checks and boots need. The next build then compiles everything again.

## Symbols for crash logs

Android's crash logs name each library by its build ID and give addresses in it. The files in the images are stripped, so those addresses mean nothing without the unstripped file of the same build. `tools/inspect.xsh TARGET` finds that file for every native program in a phone's images, the compiler's runtime libraries included, and the kernel's `vmlinux`, and keeps them in `phone/TARGET/symbols` beside the boot images. Its `symbols` check names every program that has none, except in the ready-made apps of `tools/inspect/without_symbols.txt`, which came without.

Run it before deleting `soong/`. The unstripped files exist only there: this kind of build leaves `target/product/DEVICE/symbols` empty. Images whose symbols are lost have to be built again before they go on a phone.

To turn an address from a crash log into a function, run this in the build container:

    llvm-symbolizer --debug-file-directory=phone/TARGET/symbols 'BUILDID:5ac15c56… 0x1234'

A normal build has function names only. Every target also has a second one, `TARGET-symbols`, which keeps line tables too, by leaving out `patches/lean` and raising Soong's debug level. It has directories of its own, such as `out/arm64-symbols` and `phone/whyred-symbols`, and takes the same commands. Use its symbols with its own images: nothing here has shown that a normal build has the same addresses. It takes more disk space and has not been built for a whole phone yet.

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

## The Arm virtual phones

`device/virt` holds the virtual phones, and `device/virt_arm` and `device/virt_arm64` add only the processor. Both are built on Cuttlefish's vendor side, without radio, Bluetooth, GNSS, camera, NFC and UWB hardware. `tools/virt_arm.xsh` packs the images into one disk with a verified-boot chain and boots it with the mainline kernel. The checks are the emulator's, plus one that the virtual display shows a picture and changes with the app, which an Android screenshot cannot prove. The ARM64 one takes `--target=virtual-arm64`. Results go to `TARGET-phone/results` in the cache.

On the Linux host the processor is emulated, not virtualized, so it is slow: on a busy host first boots took 6 to 14 minutes and cold boots 4 to 6. Its timings say nothing about the phone.

An Apple silicon Mac runs the ARM64 phone under its own hypervisor. It needs Homebrew's QEMU, and the packed images from the Linux host, where `tools/virt_arm.xsh --target=virtual-arm64 --pack-only` or `make boot-virtual-arm64` leaves them:

```sh
cache=.cache/jfltespr
mkdir -p ~/$cache
rm -rf ~/$cache/virtual-arm64-phone/image
ssh BUILD-HOST "cd $cache && tar -c --exclude=image/data.img virtual-arm64-phone/image out/apk | gzip -1" | tar -xz -C ~/$cache
sh bootstrap/buildlib-tasks tools/virt_arm.xsh --target=virtual-arm64
```

There is no container on the Mac, so QEMU itself cuts the guest off from every network; only the checks' own test server is passed through. `adb` comes from Google's platform tools at the version in the lock.

The product is minimal and has no WebView. The `jfltespr_exclusions` module in `device/common/Android.bp` names every package left out; installing it keeps them out of the images. That removes calls, messages, camera and NFC payment services, the gallery, calendar, contacts, clock, backup and the other optional apps. The `packages.txt` files in `device` list what remains, and the run fails when the phone differs from it, advertises an excluded feature or runs an excluded service.

Some parts of excluded features stay as unused code. The Bluetooth, NFC and UWB modules hold classes that Android loads at startup, and the call and message databases answer system queries. The run checks that no Bluetooth, camera, GNSS, NFC, radio or UWB process exists.

- `androidboot.force_normal_boot` is set because the vendor ramdisk also holds recovery, which would start instead.
- The run goes through first-boot setup by tapping its buttons, as an owner would, and fails when that does not end on a home screen with Files and Settings. Then it turns the lock screen off, which a slow guest would otherwise show between two checks.
- `/data` has file-based encryption without the metadata encryption above it, because mainline Linux has no `dm-default-key`.

## The variant with a WebView

`virtual-arm64-webview` is `virtual-arm64` plus GrapheneOS's own WebView, Vanadium, from the locked tree. It still has no browser. It exists because Google's sign-in page is drawn in a WebView, so nobody can sign in on the default product; the [report on the Redmi Note 5 Pro](../compatibility/whyred.md) has the evidence. `whyred-webview` is the same variant of the images for the Redmi Note 5 Pro. Both depart from the product the README describes and never replace it. A product becomes this variant by setting `JFLTESPR_WEBVIEW` before it inherits the shared part. There is none for 32-bit ARM, for which GrapheneOS builds no Vanadium.

## The products for real phones

`device/jfltespr` is the product for the SPH-L720 and `device/whyred` the one for the Redmi Note 5 Pro. Every product takes its system half from `device/common/system.mk`. The real phones also share their hardware services, which use only standard kernel interfaces, through `phone.mk` and `BoardConfigPhone.mk` there. A board's own directory holds its partitions, kernel image, firmware and device paths. Nothing has run on a phone, so no image may be flashed before the checks in the reports on the [SPH-L720](../compatibility/sph-l720.md) and the [Redmi Note 5 Pro](../compatibility/whyred.md), and the owner's approval.

On the SPH-L720, Android's logical partitions live inside the `system` partition, and `cache` and `fota` hold `/metadata` and `/misc`. On both phones all drawing is done by the processor, and keys are protected by software only.

`make check-whyred` and `make check-jfltespr` take the finished images apart with `tools/inspect.xsh`. They compare the boot images with what the bootloader accepts, and look for images that exceed their partition, logical partitions whose names differ from the ones the phone mounts, firmware that is not in the board's `firmware.json`, excluded packages, services without a program, missing libraries, and hardware interfaces that Android and the vendor side disagree on. The result is in `inspect/TARGET/report.json` in the cache. These checks cannot show that a phone starts.

`make rehearse-whyred` and `make rehearse-jfltespr` go one step further: they start the phone's unmodified system and vendor images, and the ramdisk of its boot image, on the virtual phone's kernel and hardware. The guest has the phone's screen size and its smallest memory. That runs the phone's own SELinux policy, services, settings and packages, and has found faults that no offline check did. It says nothing about the phone's kernel, drivers, firmware or bootloader. Its adb is closed as on the real phone, so `tools/vm/console.py` opens it over the debug build's serial console and keeps the phone awake. The network check is skipped, because the phone's only network is Wi-Fi. An Apple silicon Mac rehearses `whyred` the way it runs the ARM64 phone; the images are in `whyred-rehearsal`.

## Targets and kernels

`tools/registry.xsh` lists every target and kernel with its architecture, sources, patches and artifacts; the builds, checks and tasks read it. `tools/kernel.xsh --board=BOARD` builds one kernel. `kernel/android.config` holds what Android needs everywhere, `android-arm.config` and `android-arm64.config` what it needs on one architecture, `virtio.config` the virtual hardware, and one file per board the rest. The build fails when the kernel drops a requested option. ARM64 kernels are compiled with the Android tree's own Clang. Each build leaves `receipt.json` beside its output, with the hashes of the source, patches, options and images.

Both phones' kernels are Linux 7.3, a long-term series, with one community's changes for a family of phones merged in. The lock names the release, the community's commit and the release that commit started from. `tools/kernel.xsh` merges the two and compares the result with the locked tree hash. Where both changed the same lines the release wins, and a patch beside it in `patches/kernel` restores what the phone needs. To move to a newer release, change its commit in `.kernels`, run the kernel build, put the tree hash it reports into the lock after reviewing the merge, and rerun the probes and a boot. The two phones keep separate trees, because the communities change the same files.

The kernels with every driver built in ship no module. By default the kernel build signs modules with a key it makes up, whose certificate ends up in the image and changes it every time. `builtin.config` leaves the key out and enforces signatures, so no module can be loaded and a clean build gives the same bytes.

## A phone with a network

The boot checks run without a network. `sh bootstrap/buildlib-tasks tools/virt_arm.xsh --play` starts a second virtual phone that has one, to try Google Play. With `--target=virtual-arm64` it starts the ARM64 one, and with `--target=virtual-arm64-webview` its variant. Both use `play-arm64` instead of `play`, each with its own data; `sh bootstrap/buildlib-tasks tools/play.xsh` fills its mirror with Google's unmodified packages from GrapheneOS's app repository, after checking the repository's signature. The phone keeps its data in `play/phone` in the cache, readable only by the user, and installs the Play packages found in `play/mirror`. Only the public internet is reachable: private address ranges are cut off, and nothing outside the container can reach the phone. Once the packages are installed, the phone's own adb port is closed too, because any app on the phone could use it. `--fresh` starts over with an empty phone.

The screen is on a VNC socket, and the command prints how to reach it over SSH. Move the pointer into the top left corner once, so that the phone's pointer meets the viewer's. The first session takes about 25 minutes until it is ready, later ones 4 to 5, and the phone stays sluggish for a while after that; the log says `adb closed` when it is ready. Type account credentials only on that screen; no tool here reads or stores them. Power the phone off from its own menu to end the session.

## Patches

`patches/build` changes build tools and applies to every target. `patches/lean` leaves out debug information and applies to every target except the `-symbols` ones. `patches/mainline` is for every target with a mainline kernel, `patches/product` holds what the minimal product needs on any processor, and `patches/armv7` applies only to 32-bit ARM, so the emulator product stays unmodified GrapheneOS. The registry names the directories of each target, and `tools/aosp.xsh` leaves exactly those applied before each build. `patches/kernel/common` applies to every locked kernel, and the directories beside it to one. The kernel build skips a patch that is already applied, so after editing one, delete the kernel checkout.

## Trust

- The manifest tag is checked against the keys published at grapheneos.org, which were first fetched over TLS.
- The kernel releases are commits of kernel.org's stable tree, named by hash in the lock. The signatures on their tags were checked by hand against the maintainers' keys; the build compares hashes only.
- The changes merged into them, from the communities carrying the Galaxy S4 and the SDM660 work, and Samsung's own release for the S4's boards are git commits named by hash too. None of these publishes signatures.
- Containers are pinned by base digest and by package snapshot or version.
