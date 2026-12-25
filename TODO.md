# Open work

Evidence so far is host and virtual only. Physical work waits for the phone and the owner's approval.

- **F2:** examine a 2026 ARMv7 Play services package; the mirrors that list one require a browser check, so the owner has to fetch it. Then repeat the install in [the compatibility report](docs/compatibility/sph-l720.md) with it, on a guest with a network. Sign-in is owner-only.
- **V0:** the unmodified x86-64 product passes at 2 GiB and 4 GiB. The minimal product exists for ARMv7 only; build the same exclusions for x86-64 if the slow ARMv7 guest holds up work.
- **Minimal product:** review what `device/virt_arm/packages.txt` still holds. Candidates are ad services, on-device personalization, health data, device lock and the Cuttlefish helper apps. Printing and web app support need a dependency check first.
- **Launcher and Settings:** the home screen starts empty, because its default icons are all for excluded apps; put Settings and Play Store there. Settings still mentions Bluetooth, and the home screen menu still offers the removed wallpaper picker. The app list opens from that menu, but swiping up did not open it on the slow ARMv7 guest; try that on a fast guest or the phone.
- **T1, T2:** compare Siso with Ninja, and check native D8 and Turbine against the JVM versions on every action of a real build. Three D8 inputs and one Turbine action matched byte for byte so far.
- **F1:** reproduce the Lineage 18.1 build. It needs vendor blobs from an L720 firmware image.
- **Buildlib, upstream:** library acquisition in `bootstrap/` exits 1 instead of the signal's status when interrupted. Its scripts are copied unchanged, so the fix belongs there.
- **Hardening:** mount the build containers' root filesystem read-only. It is writable today; find out first which steps write there.
- **Kernel, deferred:** add atomic operations to the 32-bit Arm BPF JIT, so traffic accounting is not interpreted. ART, system_server and package installation now work on ARMv7, so this can be weighed against the device kernel. Until then every ARMv7 build here accepts interpreted programs, which is a departure from Android's `BPF_JIT_ALWAYS_ON` hardening.
