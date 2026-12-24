# Open work

Evidence so far is host and virtual only. Physical work waits for the phone and the owner's approval.

- **V0:** build `sdk_phone64_x86_64`, boot it in the in-tree emulator, then test install, update, uninstall and reboot with the fixture app. After that, add the minimal product.
- **V1, V2:** build `aosp_arm`, remove the 32-bit kernel checks from the network BPF loader, and boot on the QEMU ARMv7 guest. [The compatibility report](docs/compatibility/sph-l720.md) sets the go or no-go rule.
- **T0:** query tool over the generated Ninja graph: targets, reasons for rebuilds, artifacts.
- **T1, T2:** compare Siso with Ninja, and native-image D8 and Turbine with the JVM versions, on real module actions.
- **F1:** reproduce the Lineage 18.1 build. It needs vendor blobs from an L720 firmware image.
- **F2:** check whether the combined arm64 and ARMv7 Play Store builds are complete on ARMv7.
- **Lock:** record the emulator version and Play package digests in `sources.lock.json`.
