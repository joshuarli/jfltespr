# Android 17 on SPH-L720: compatibility

What the locked sources (`sources.lock.json`) say about running GrapheneOS 2026121600 (Android 17) on a 32-bit-only Snapdragon 600. Everything here comes from source, configuration, builds and package metadata, or from QEMU ARMv7 guests. Nothing was observed on a phone.

## Verdict

| Route | State | Why |
| --- | --- | --- |
| Android 17 framework, 32-bit userspace | Shown on an emulated CPU | A full 32-bit product boots to the launcher on a QEMU Cortex-A15 with 2 GiB, with SELinux enforcing. Settings, networking and the app lifecycle work. It needs the patches below. |
| Android 17 on the Samsung 3.4 kernel | Ruled out | The network BPF loader needs Linux 5.10 or newer, and 3.4 has no `bpf()` syscall. |
| Android 17 on a modern 32-bit kernel | Shown on an emulated CPU | Linux 7.3 with the mainline Galaxy S4 work runs it with a few kernel patches. The network BPF loader refuses every 32-bit kernel, but the programs it guards load on ARMv7. |
| A kernel and images for this phone | Kernel built, never run. Images run on emulated hardware | The same tree has drivers for the display, touchscreen, Wi-Fi, audio and charging, reported working on the GT-I9505. It builds with an SPH-L720 device tree, and Android's images for the phone fit its partitions. Those images, unmodified, reach the home screen on the virtual phone's kernel at 2 GiB and pass every check there except the network, for which they have only Wi-Fi. |
| Lineage 18.1 hardware services with Android 17 | Mostly need replacing | All of them are HIDL services, and only a few donor versions are still accepted. See below. |
| Current Google Play packages on ARMv7 | Reach Google's servers; sign-in needs another Play services build | On an emulated phone with a network, Google's check-in server accepted the phone, and the Play Store opened its sign-in page. The only phone build of Play services at hand lacks a part that Android 15 and later need, so sign-in stops before asking for an account. That cause is inferred from the logs. |

## What a 32-bit-only phone needed

GrapheneOS supports only 64-bit devices, and it shows in the places where a 32-bit primary zygote is not expected. All but the last two stopped the product from building or reaching the launcher.

| Problem | Fix |
| --- | --- |
| The network BPF loader refuses 32-bit kernels | `patches/armv7/0001`, explained below |
| The product includes Vanadium, which is prebuilt for 64-bit only | `patches/product/0001` leaves WebView and the browser out |
| system_server raises its open-file limit above what a 32-bit zygote may have | `patches/armv7/0002` keeps the 32-bit limit |
| Secure app spawning recognizes only a 64-bit primary zygote, so no app starts | `patches/armv7/0003` enables it for a 32-bit one, and stops sending apps to a compat zygote that exists only on 64-bit |
| Shared memory uses the ashmem driver, which mainline Linux lacks | The product sets `sys.use_memfd` |
| Apps cannot allocate display buffers | `patches/kernel/common/0001`, which Android's own kernels carry too |
| The virtual display refuses every composed frame, because SurfaceFlinger draws RGBA and the driver takes only BGRA | `patches/kernel/common/0002`, which Android's own kernels carry too |
| `netd` aborts because BPF programs cannot store per-socket data: in Linux 7.2 and 7.3, unlike 6.18, that storage uses an allocator that refuses processors without a double-width compare-and-swap | `patches/kernel/apq8064/0001` lets it refuse only inside non-maskable interrupts, the one case it guards against |
| Android cannot put apps in its foreground and background processor groups, so all compete equally | `patches/kernel/common/0003`, which Android's own kernels carry too |
| `netd` aborts and the phone restarts, because this Android release offers its network programs for Linux 7.3 only to later releases | `patches/mainline/0002` offers them to this one |
| With GrapheneOS's restrictions in the kernel, every system app that draws crashes: SwiftShader has to make memory executable | `patches/product/0006` lifts that one restriction while SwiftShader draws |
| The image check knows no kernel newer than 6.18 | `patches/mainline/0001` skips the kernel part of that check |

The other patches in `patches/product` come from the minimal product, not from the processor. GrapheneOS's setup wizard assumes a backup app (`0003`) and a fingerprint or face sensor (`0004`), and it treats skipping the screen lock as going back (`0005`). `0002` hides the wallpaper entry when no picker is installed.

The kernel patches, the two for Linux 7.3 and SwiftShader, and `sys.use_memfd` follow from using mainline Linux, not from 32-bit. The BPF storage patch is needed on every 32-bit ARM phone. The buffer patch matters for a display without 3D acceleration, and the RGBA patch only for QEMU's. The virtual display shows red and blue swapped, so pictures taken from QEMU have wrong colors and Android's own screenshots do not.

## Kernel gates in the network BPF loader

`packages/modules/Connectivity/bpf/loader/NetBpfLoad.cpp` exits with an error, and the boot never reaches `bpf.progs_loaded`, when any of these holds:

| Check | Exit | 5.15, 32-bit | 6.18, 32-bit |
| --- | --- | --- | --- |
| Android 25Q4 or later on a kernel older than 5.10 | | passes | passes |
| 32-bit kernel 5.16 or newer, unless a TV | 8 | passes | **fails** |
| 32-bit kernel on Android 25Q2 or later | 9 | **fails** | **fails** |
| 32-bit kernel 6.7 or newer | 10 | passes | **fails** |
| 32-bit userspace on 6.2 or newer, unless TV, Wear or first API level 33 or lower | 12 | passes | depends on first API level |
| 32-bit userspace on 6.13 or newer | 14 | passes | **fails** |

These are support-policy checks. The comments beside them name real problems: a weak 32-bit BPF JIT, and ABI layout faults that concern 32-bit userspace on 64-bit kernels or x86. Removing the checks is an architecture patch that leaves the project outside what upstream tests.

Linux 5.15 needs one check removed, but 5.15 and 5.10 both reached end of life upstream on 2026-12-01. Newer kernels need four or five removed. This repository uses Linux 7.3, the long-term series closest to the 7.2 that the Galaxy S4 drivers are written against; the checks treat it like 6.18.

GrapheneOS also expects its own SELinux kernel flags (`SELinuxFlags.kernelSupportsSELinuxFlags()`). Without them, its restrictions on dynamic code loading and ptrace do not work. `patches/kernel/common/0004` carries them from GrapheneOS's 6.18 kernel.

### What happens without the checks

The loader also rejects any program that the kernel could not compile to machine code. The 32-bit Arm JIT, in Linux 6.18, 7.2 and 7.3 alike, has no support for atomic operations or function references, and Android's traffic accounting, tethering and IPv4-over-IPv6 programs use them.

`make bpf-virtual-armv7` compiles Android's programs with the locked compiler and loads each one on the virtual phone's kernel. On Linux 7.3:

| Objects | Programs | JIT only | JIT with interpreter |
| --- | --- | --- | --- |
| Standard (`netd.o`, `offload.o`, `clatd.o`, `dscpPolicy.o`) | 32 | 16 load | 32 load, 16 of them interpreted |
| Newer `@funcs` variants, chosen on 6.6.118 and later | 32 | 13 load | 31 load, 18 of them interpreted |

Linux 6.18 and 7.2 have four more programs in each row, all compiled. These handle a TCP congestion signal, and Android leaves them out from 7.3 on. The `@funcs` program that still fails uses callbacks, which Linux allows only in compiled programs. The standard objects work, but upstream leaves the traffic accounting programs for Linux 6.12 and later out of them, because it expects such kernels to take the `@funcs` variants. Without those programs `netd` aborts and the phone reboots.

`patches/armv7/0001-netbpfload-armv7.patch` lifts the 32-bit checks, picks the standard objects, builds the missing programs into them and accepts interpreted programs, on ARMv7 only. With it and a kernel that keeps its BPF interpreter, `netd` starts. The probe fails when a program has no version for the running kernel, unless Android ended that program with an older one. It compiles the sources as the last build left them, so run it after a build of an ARMv7 product.

Interpreted accounting costs CPU time on every packet; how much has not been measured. Keeping the interpreter also departs from Android's base configuration, which requires `BPF_JIT_ALWAYS_ON` as a hardening measure. Adding atomics to the kernel's Arm JIT would remove most of both costs.

## Kernel configuration

Compared with the 260 entries of the newest populated base fragment, `kernel/configs/b/android-6.12` (the 6.18 fragments are empty at this tag):

- **`lineageos_jf_defconfig`, Linux 3.4.113:** 150 match. The gaps that no configuration can close include `BPF_SYSCALL`, `CGROUP_BPF`, `NET_CLS_BPF`, `ANDROID_BINDERFS`, `PSI`, `FS_VERITY`, `SYNC_FILE`, `XFRM_INTERFACE` and `USB_CONFIGFS`.
- **`kernel/android.config` and `kernel/android-arm.config`, Linux 7.3:** carry every entry that applies to an ARMv7 machine; the board files add drivers. Android-only out-of-tree options (`UID_SYS_STATS`, `CPU_FREQ_TIMES`, `NETFILTER_XT_MATCH_QUOTA2`, `DM_DEFAULT_KEY`) do not exist in mainline. Beyond that fragment, booting Android also needed `DM_VERITY_FEC`, `CPUSETS_V1`, `BLK_CGROUP`, `BOOT_CONFIG` and `ZRAM_BACKEND_LZ4`.

The virtual kernel boots under QEMU as `armv7l` with 32-bit userspace. The probe in `tests/kernel/probe_init.c` passes for binder protocol 8, hwbinder, binderfs, SELinux, bpffs, BPF maps, cgroup v2, seccomp filters, PSI, memfd sealing, userfaultfd and pidfd.

## Mainline support for the phone

Linux master has no Galaxy S4 device tree. `apq8064-mainline/linux`, whose changes the locked kernel carries, does. Its testers report the display at 60 Hz, touch, GPU, Wi-Fi, audio, charging, USB, keys and frequency scaling working on the GT-I9505, the closest sibling. Nobody has reported an SPH-L720.

Samsung's Linux 3.4 release has board files for both phones. Their pin assignments are the same, apart from two I2C lines to the infrared chip on early board revisions and the way the earpiece bias is discharged. So `kernel/qcom-apq8064-samsung-jfltespr.dts` starts from the GT-I9505 tree, removes the camera, flash and Bluetooth, and loads the infrared chip's firmware that Samsung uses for the L720.

Known limits from the GT-I9505 reports, none checked here:

- Wi-Fi rejects some WPA2 networks with a wrong-password error unless `brcmfmac` gets `feature_disable=0x82000`.
- Audio plays only at 48 kHz.
- The Menu and Back touch keys do not work, and the phone sleeps only lightly.
- That phone starts through the lk2nd bootloader. Starting straight from Samsung's bootloader, as planned here, is untested.

The kernel needs firmware files from the phone at run time, for Wi-Fi (`brcmfmac4335` with its board settings) and the GPU. They are not in this repository.

The boot partition holds 10,485,760 bytes. The kernel with its device tree takes 7,345,137 of them and the whole image 10,215,424, so 270,336 are left; the kernel has little room to grow unless the ramdisk shrinks. The build fails when the image is too large, has no ramdisk or carries the wrong load addresses. `tools/kernel/build.sh` also fails when the kernel, while unpacking itself, would reach the ramdisk that the bootloader put 32 MiB into memory; 1.5 MB are left.

## Hardware services

Android 17's compatibility matrices accept HIDL services only at target levels 7 and 8. Against level 7, the donor manifest compares as follows, leaving out permanently excluded hardware:

- **Accepted:** graphics allocator 2.0, graphics composer 2.1, keymaster 3.0, OMX 1.0, RenderScript 1.0.
- **Too old:** audio 2.0 (needs 6.0), graphics mapper 2.0 (needs 2.1), DRM 1.0 (needs 1.3).
- **No longer listed:** light, memtrack, configstore, infrared, VR.

A matching interface version does not make the old graphics blobs work on a modern kernel: they talk to the 3.4 display and GPU drivers. Mainline would replace them with the freedreno driver, whose Adreno 3xx support is present in the tree's Mesa. Neither has been run.

## Partitions

Sizes from the donor `BoardConfigCommon.mk`; the phone itself has not been read.

| Partition | Bytes | Consequence |
| --- | --- | --- |
| boot, recovery | 10,485,760 each | The phone's kernel and ramdisk fit; see above. |
| system | 2,894,069,760 | Holds Android's logical partitions: system, system_ext, product and vendor, 1.32 GB in all. |
| cache | 2,170,552,320 | Unused by a non-A/B Android 17 image, so it is mounted as `/metadata`. |
| userdata | 9,961,472,000 | |

There is no `vbmeta` partition or verified-boot support in the donor layout.

## Never do

- **Do not write an older bootloader or any modem firmware.** Samsung's bootloaders refuse older versions of themselves, and a mismatch can stop the phone from starting. Compare with `ro.bootloader` in the inventory.
- **Do not write** `aboot`, `sbl1`, `sbl2`, `sbl3`, `tz`, `rpm`, `modem`, `modemst1`, `modemst2`, `efs`, `fsg`, `persist` or the partition table. No step here needs it, and `efs` and `modemst` hold data that no download can restore.
- **Do not use images of another Galaxy S4.** The SPH-L720T is another phone too, although its name differs by one letter.

## First steps with a phone

Each step ends with a decision. Steps 1 to 3 write nothing to the phone. The owner approves every later one separately. Samsung's bootloader has no counterpart of `fastboot boot`: whatever it starts must first be written, to `recovery` or to `boot`. Writing any unofficial image may set Samsung's warranty flag for good.

Download Mode: with the phone off, hold Home, Volume Down and Power, then confirm with Volume Up. Recovery: hold Home, Volume Up and Power, and let go of Power when the phone vibrates. The [LineageOS guide for this phone](https://lineageos.github.io/lineage_wiki/devices/jfltespr/install/) writes partitions from Download Mode with `samloader`, and so do the steps here.

1. **Inventory, running its present Android.** `sh bootstrap/buildlib-tasks tools/inventory.xsh jfltespr` stores what the phone says about itself in `inventory/jfltespr` in the cache, without serial numbers. It refuses any phone that does not call itself `SPH-L720`. Then read the partition table in Download Mode with `samloader print-pit`. Stop when `boot`, `recovery`, `system` or `cache` is smaller than in the table above, or `fota` is missing.
2. **Recovery ready.** The owner obtains Samsung's complete firmware for the SPH-L720, with the bootloader version of step 1 or a later one, and a recovery image known to start on this model, and keeps both with their checksums. Copies of the phone's own `efs`, `modemst1`, `modemst2` and `persist`, read through such a recovery, are private and stay with the owner. Stop without the firmware.
3. **Images ready.** Run `make check-jfltespr` on the images that will be written, and copy `super.img` and the whole of `phone/jfltespr` out of the cache: the next build replaces them. `phone/jfltespr/symbols` has the symbols of exactly these images (`docs/tooling/host.md`). Stop when the `symbols` check fails.
4. **Diagnostic start.** The owner approves: `samloader flash --partition RECOVERY report.img --no-reboot`, from `phone/jfltespr`. Take the battery out, then start recovery with the keys. Android in `boot` and `system` stays as it was. This kernel has no text screen, so the screen may stay on Samsung's logo: the sign of life is a USB serial port on the computer after about ten seconds. Sending it a line prints the kernel's report. The program opens no storage. Take the battery out to leave. Stop when no serial port appears: the kernel did not start, and nothing further can work.
5. **Recovery back.** Write the recovery image of step 2 to `RECOVERY`, start it once, and leave it there.
6. **Android, first start.** The owner approves: format `cache` and `userdata` in that recovery, then in Download Mode write `super.img` to `SYSTEM` and `boot.img` to `BOOT`. This replaces the phone's Android. The first start may take many minutes.

**Going back.** Download Mode does not depend on anything written here. Write the `boot`, `recovery`, `system`, `cache` and `userdata` images of the firmware from step 2, not the rest of it. When a start fails before Android has a log, write `report.img` to `RECOVERY` and start it without taking the battery out: the kernel keeps its last messages in memory at `0x88d00000`, and the report shows them as `console-ramoops` unless the bootloader cleared them.

**Wi-Fi firmware.** The images hold none, so the first start has no Wi-Fi. `brcmfmac` asks for two files in `/vendor/firmware/brcm`: `brcmfmac4335-sdio.bin`, which linux-firmware may redistribute, and the board settings `brcmfmac4335-sdio.txt`, which exist only in the phone's own firmware, probably as an `nvram` file in `/system/etc/wifi`. The first start's kernel log gives the exact names. Then a `device/jfltespr/firmware.json` as for the [Redmi Note 5 Pro](whyred.md) and a rebuild add them; the settings stay out of git.

## Security differences on 32-bit

- Bionic uses Scudo. GrapheneOS builds `hardened_malloc` for 64-bit only and already selects Scudo for 32-bit, so no patch is needed, but the allocator hardening is lost.
- There is no memory tagging, pointer authentication or branch target identification, and address randomization has far less entropy.
- Firmware for the bootloader, modem, Wi-Fi and TrustZone is no longer maintained.

## Google Play packages

- Play services 26.40.32 as redistributed by GrapheneOS (264032035) lists `armeabi-v7a` but has no ARMv7 `libgmscore.so`, so it cannot serve a 32-bit-only device. GrapheneOS's Play Store packages are 64-bit only.
- Third-party listings show Google still publishing ARMv7-only Play services: variant 190300, Android 12 or later, up to 26.49.65 on 2026-12-17.
- Play Store 52.9.21 (December 2026, version code 85292100) is a single APK with native code for four architectures. Its nine ARMv7 libraries are all ELF32 Arm and match the arm64 set by name. SHA-256 `444e41ee8ef6ec8c55815087c51c28e516ea32f93d856f8bdd0025bb6fc36bc2`.
- Play services 25.18.33 (2025, version code 251833000, variant 040300) is the newest ARMv7 phone build the mirror could serve. It includes `libgmscore.so` but is made for older Android versions and cannot sign in on Android 17; see below. SHA-256 `23373e4c9cdb842e16475e61f517683d11daba4fd777e18e6ed7f98feee8952d`.
- Play services 25.16.33 (variant 180306), used in earlier runs, is Google's Android TV build. It installs and runs, but its sign-in screen crashes on a television-only layout. Check that a package does not require `android.software.leanback` before using it.
- All three came from the Aptoide mirror with the owner's approval and are kept out of git. Their APK signatures verify, and their signers are Google certificates that the locked GrapheneOS `PackageExtInit.java` accepts. Its minimum version for Play services is 21.00, and it sets none for the Play Store.
- No 2026 ARMv7 Play services package has been examined: the mirrors that list them require a browser check.
- Both installed over adb on the ARMv7 phone (2 GiB, no network) and stayed ordinary sandboxed apps: `armeabi-v7a`, in SELinux's `untrusted_app` domains, with GrapheneOS's GmsCompat process beside them. Play Store opened its sign-in page and Play services kept its three processes running for four minutes. Neither crashed. Memory was tight during installation: Android killed idle system apps. The minimal product gives the same result. Right after a boot the store can exit at launch, because GrapheneOS stops it when its helper app does not answer in time; the emulated phone is that slow while it is still busy starting.
- To repeat it, install Play services first, then Play Store, with `adb install` on a booted `boot-virtual-armv7` image, and start `com.android.vending`. Compiling Play services took eleven minutes under emulation.
- With a network, on Linux 7.2: check-in returned 647 settings from Google, and the store showed its sign-in page. Tapping "Sign in" shows "Checking info", and after a few minutes "There was a problem communicating with Google servers".
- The most likely cause is the package, not the network. Since Android 15, Play services itself must provide the phone's Android ID to other apps (`GservicesProvider`, authority `com.google.android.gsf.gservices`). The 040300 variant leaves that to the old Services Framework package, whose provider GrapheneOS ignores on purpose. The store then logs Android ID 0, and Play services reports check-in as failed just before the error. Google's servers also answered one of its key requests with HTTP 400, which was not explained. The 180306 television build and GrapheneOS's 26.40.32 both declare the provider, so a phone build for Android 12 or later, variant 190300, should too. Check for it in the manifest first.
- The 040300 variant also needed two app compatibility rules switched off to run at all: `DYNAMIC_RECEIVER_EXPLICIT_EXPORT_REQUIRED`, or it crashes, and `218865702` (read-only code files), or DroidGuard, Google's device check, cannot load. This was done only on the trial phone and is not part of any product. A build for newer Android should need neither.
- A current Play services package will not be enough by itself. On the ARM64 virtual phone Google's sign-in page needs a WebView, and the default product has none; the [Redmi Note 5 Pro report](whyred.md) has the evidence. GrapheneOS builds Vanadium's WebView for 64-bit processors only, so an SPH-L720 variant with a WebView needs a maintained 32-bit ARM build from another source.
- Still unknown: whether Google accepts a sign-in from this phone, and whether app downloads and push messages work. Those need that package and the owner's account.
- GrapheneOS's GmsCompat configuration is versioned against the builds it redistributes, so ARMv7 builds from Google need their own compatibility check.

Account login, store access and updates on ARMv7 are unverified and need the owner's account.

## Go or no-go

Go for the framework. Both discriminating experiments passed on an emulated CPU: the BPF programs load, and Android 17 boots to the launcher and runs apps in 32 bits at 2 GiB. Android 15 is no longer needed as a fallback for the framework.

The device kernel and its drivers are now the main risk. The kernel for this phone builds with drivers for display, touch, Wi-Fi, audio and charging, but none has run on an SPH-L720. The virtual phone uses software rendering and says nothing about speed on the Snapdragon 600.
