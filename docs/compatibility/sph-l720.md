# Android 17 on SPH-L720: compatibility

What the locked sources (`sources.lock.json`) say about running GrapheneOS 2026121600 (Android 17) on a 32-bit-only Snapdragon 600. Everything here comes from source, configuration and package metadata, or from a QEMU ARMv7 guest. Nothing was observed on a phone.

## Verdict

| Route | State | Why |
| --- | --- | --- |
| Android 17 framework, 32-bit userspace | Partly shown | The linker, Bionic, shell and BoringSSL build for ARMv7 and run on the QEMU guest. ART and system_server have not run yet. |
| Android 17 on the Samsung 3.4 kernel | Ruled out | The network BPF loader needs Linux 5.10 or newer, and 3.4 has no `bpf()` syscall. |
| Android 17 on a modern 32-bit kernel | Possible with one patch | The network BPF loader refuses every 32-bit kernel, but the programs it guards load on ARMv7. |
| Lineage 18.1 hardware services with Android 17 | Mostly need replacing | All of them are HIDL services, and only a few donor versions are still accepted. See below. |
| Current Google Play packages on ARMv7 | Statically available | A December 2026 Play Store is genuine and complete on ARMv7. The Play services build examined is from 2025. Neither has run, and server acceptance is unverified. |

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

Linux 5.15 needs one check removed, but 5.15 and 5.10 both reached end of life upstream on 2026-12-01. Linux 6.18 is maintained and is the base of the current mainline S4 work, but needs four or five removed. This repository locks 6.18.

GrapheneOS also expects its own SELinux kernel flags (`SELinuxFlags.kernelSupportsSELinuxFlags()`). Without them, its restrictions on dynamic code loading and ptrace do not work. A mainline kernel lacks that patch set.

### What happens without the checks

The loader also rejects any program that the kernel could not compile to machine code. The 32-bit Arm JIT in Linux 6.18 has no support for atomic operations or function references, and Android's traffic accounting, tethering and IPv4-over-IPv6 programs use them.

`make bpf-virtual-armv7` compiles Android's programs with the locked compiler and loads each one on the 6.18.71 guest:

| Objects | Programs | JIT only | JIT with interpreter |
| --- | --- | --- | --- |
| Standard (`netd.o`, `offload.o`, `clatd.o`, `dscpPolicy.o`) | 34 | 20 load | 34 load, 14 of them interpreted |
| Newer `@funcs` variants, chosen on 6.6.118 and later | 36 | 17 load | 34 load, 17 of them interpreted |

The two `@funcs` programs that still fail use callbacks, which Linux allows only in compiled programs. Every program Android needs therefore runs on this CPU if the kernel keeps its BPF interpreter and the loader picks the standard objects. `patches/framework/0001-netbpfload-armv7.patch` makes both changes and lifts the 32-bit checks, on ARMv7 only. The patch has not been compiled yet.

Interpreted accounting costs CPU time on every packet; how much has not been measured. Keeping the interpreter also departs from Android's base configuration, which requires `BPF_JIT_ALWAYS_ON` as a hardening measure. Adding atomics to the kernel's Arm JIT would remove most of both costs.

## Kernel configuration

Compared with the 260 entries of the newest populated base fragment, `kernel/configs/b/android-6.12` (the 6.18 fragments are empty at this tag):

- **`lineageos_jf_defconfig`, Linux 3.4.113:** 150 match. The gaps that no configuration can close include `BPF_SYSCALL`, `CGROUP_BPF`, `NET_CLS_BPF`, `ANDROID_BINDERFS`, `PSI`, `FS_VERITY`, `SYNC_FILE`, `XFRM_INTERFACE` and `USB_CONFIGFS`.
- **`kernel/virt-armv7.config`, Linux 6.18.71:** carries every entry that applies to a virtual ARMv7 machine. Android-only out-of-tree options (`UID_SYS_STATS`, `CPU_FREQ_TIMES`, `NETFILTER_XT_MATCH_QUOTA2`, `DM_DEFAULT_KEY`) do not exist in mainline.

The 6.18.71 kernel boots under QEMU as `armv7l` with 32-bit userspace. The probe in `tests/armv7/probe_init.c` passes for binder protocol 8, hwbinder, binderfs, SELinux, bpffs, BPF maps, cgroup v2, seccomp filters, PSI, memfd sealing, userfaultfd and pidfd.

## Mainline support for the phone

Linux 6.18 and master have no jflte device tree. A Samsung S4 series was posted between April and June 2026, covers basic devices only, and depends on an MSM IOMMU fix. postmarketOS users report display, touch and Wi-Fi on the sibling GT-I9505, with conflicting results for Wi-Fi. No SPH-L720 result was found.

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
| boot, recovery | 10,485,760 each | The virtual kernel image is 14 MB before any ramdisk, so a device kernel must be much smaller. |
| system | 2,894,069,760 | Must hold system, system_ext, product and vendor, because the phone has no dynamic partitions. |
| cache | 2,170,552,320 | Unused by a non-A/B Android 17 image, so it could hold vendor and product. |
| userdata | 9,961,472,000 | |

There is no `vbmeta` partition or verified-boot support in the donor layout.

## Security differences on 32-bit

- Bionic uses Scudo. GrapheneOS builds `hardened_malloc` for 64-bit only and already selects Scudo for 32-bit, so no patch is needed, but the allocator hardening is lost.
- There is no memory tagging, pointer authentication or branch target identification, and address randomization has far less entropy.
- Firmware for the bootloader, modem, Wi-Fi and TrustZone is no longer maintained.

## Google Play packages

- Play services 26.40.32 as redistributed by GrapheneOS (264032035) lists `armeabi-v7a` but has no ARMv7 `libgmscore.so`, so it cannot serve a 32-bit-only device. GrapheneOS's Play Store packages are 64-bit only.
- Third-party listings show Google still publishing ARMv7-only Play services: variant 190300, Android 12 or later, up to 26.49.65 on 2026-12-17.
- Play Store 52.9.21 (December 2026, version code 85292100) is a single APK with native code for four architectures. Its nine ARMv7 libraries are all ELF32 Arm and match the arm64 set by name. SHA-256 `444e41ee8ef6ec8c55815087c51c28e516ea32f93d856f8bdd0025bb6fc36bc2`.
- Play services 25.16.33 (April 2025, version code 251633118) is ARMv7-only and includes `libgmscore.so`. SHA-256 `2d0796edbd2f85aa7f74ff8a578f38b66364bb13a07333e954e834027bbd8ea6`.
- Both came from the Aptoide mirror with the owner's approval and are kept out of git. Their APK signatures verify, and their signers are the two Google certificates that the locked GrapheneOS `PackageExtInit.java` accepts. Its minimum version for Play services is 21.00, and it sets none for the Play Store.
- No 2026 ARMv7 Play services package has been examined: the mirrors that list them require a browser check.
- Nothing here has been installed or run. Whether this Play Store works with Play services that old, and whether Google's servers accept either, is unknown.
- GrapheneOS's GmsCompat configuration is versioned against the builds it redistributes, so ARMv7 builds from Google need their own compatibility check.

Account login, store access and updates on ARMv7 are unverified and need the owner's account.

## Go or no-go

Go, for the next step only. The BPF programs load, so the first of two discriminating experiments passed. The second is to boot `aosp_arm` on the QEMU guest as far as system_server. If it starts, the framework route is viable and the device kernel becomes the main risk. If it does not, evaluate Android 15: its loader still accepts 32-bit kernels from 4.19 up to, but not including, 5.16.
