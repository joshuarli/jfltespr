# Open work

Evidence so far is host and virtual only. Physical work waits for the phones and the owner's approval. The plan for the Redmi Note 5 Pro is in the [roadmap](docs/roadmap.md).

- **F2:** get an ARMv7 phone build of Play services for Android 12 or later (variant 190300, for example 26.49.65). Sign-in fails with the build at hand, most likely because it lacks a provider Android 17 needs; see [the compatibility report](docs/compatibility/sph-l720.md). The mirrors that list one require a browser check, so the owner has to fetch it. Verify its signature, look for `GservicesProvider` in its manifest, put it at `play/mirror/gms-VERSION/base.apk` in the cache and start `virt_arm.xsh --play --fresh`. The owner signs in on its screen.
- **WebView, the owner's decision:** Google sign-in needs one, and the default product has none. Decide whether the images for `whyred` become the labelled WebView variant before its Play acceptance. For the SPH-L720, find a maintained 32-bit ARM WebView or accept that nobody can sign in.
- **Play on ARM64:** the owner starts `virt_arm.xsh --target=virtual-arm64-webview --play` on the build host and signs in with a test account on the phone's screen. Then check store, download, update and push messages.
- **Home screen:** Play Store cannot be placed there at first boot, because the launcher drops icons of apps that are not installed yet. Swiping up did not open the app list on the slow ARMv7 guest, but the home screen menu does; try the swipe on a fast guest or the phone.
- **T1:** compare Siso with Ninja.
- **F1:** reproduce the Lineage 18.1 build. It needs vendor blobs from an L720 firmware image.
- **Buildlib, upstream:** library acquisition in `bootstrap/` exits 1 instead of the signal's status when interrupted. Its scripts are copied unchanged, so the fix belongs there.
- **Hardening:** mount the build containers' root filesystem read-only. It is writable today; find out first which steps write there.
- **Kernel, deferred:** add atomic operations to the 32-bit Arm BPF JIT, so traffic accounting is not interpreted. ART, system_server and package installation now work on ARMv7, so this can be weighed against the device kernel. Until then every ARMv7 build here accepts interpreted programs, which is a departure from Android's `BPF_JIT_ALWAYS_ON` hardening.
- **Board, on the phone:** everything in `device/jfltespr` and its kernel is built but never run. First boot has to answer: does Samsung's bootloader start this kernel without lk2nd, do the display, touch and Wi-Fi drivers work on the L720's revision, and which firmware files does it need from the phone. Test without writing to the phone's partitions where the bootloader allows it.
- **Board, hardware services:** the phone products have none for sensors, lights, vibration and temperature. Add them once the kernel side is known to work.
- **Board, sound:** both phones discard sound until someone writes the mixer settings that connect speaker and headphones, which takes the phone.
- **Kernel, hardening:** carry GrapheneOS's per-app SELinux switches in the mainline kernels, or record why not. Without them its restrictions on dynamic code loading and debugging do nothing.
