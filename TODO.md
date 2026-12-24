# Open work

Evidence so far is host and virtual only. Physical work waits for the phone and the owner's approval.

- **F2, first:** examine a 2026 ARMv7 Play services package, then install it and Play Store 52.9.21 as ordinary apps on the ARMv7 guest with the locked GmsCompat. [The compatibility report](docs/compatibility/sph-l720.md) lists what has been checked. Sign-in is owner-only.
- **V0:** the unmodified product passes at 2 GiB and 4 GiB. Next, add the minimal product: the inventory of excluded packages and services, a build without WebView, and the same checks on it.
- **ARMv7 phone:** apply the minimal product to it as well. It still carries telephony and other excluded packages, although their hardware is absent.
- **T1, T2:** compare Siso with Ninja, and check native D8 and Turbine against the JVM versions on every action of a real build. Three D8 inputs and one Turbine action matched byte for byte so far.
- **F1:** reproduce the Lineage 18.1 build. It needs vendor blobs from an L720 firmware image.
- **Buildlib, upstream:** library acquisition in `bootstrap/` exits 1 instead of the signal's status when interrupted. Its scripts are copied unchanged, so the fix belongs there.
- **Hardening:** mount the build containers' root filesystem read-only. It is writable today; find out first which steps write there.
- **Lock:** record the emulator version and Play package digests in `sources.lock.json`.
- **Kernel, deferred:** add atomic operations to the 32-bit Arm BPF JIT, so traffic accounting is not interpreted. ART, system_server and package installation now work on ARMv7, so this can be weighed against the device kernel. Until then every ARMv7 build here accepts interpreted programs, which is a departure from Android's `BPF_JIT_ALWAYS_ON` hardening.
