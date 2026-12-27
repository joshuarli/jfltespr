# Roadmap

The plan of every open campaign. A campaign's section goes when it is finished and its lasting facts are in the topic documents. Small open items are in [TODO.md](../TODO.md).

## Second phone: Xiaomi Redmi Note 5 Pro (`whyred`)

Add an ARM64 phone to the project without giving up the first one, and prove everything that can be proven before a phone is on the desk. Both phones and all virtual ones share one repository, one Android source lock, one product policy, one build system and one set of checks. What differs by processor, chip or board stays in that board's own files.

**Rules**

- The SPH-L720 stays a full target. A change that breaks its build or an existing virtual target is not finished.
- The Android version is not lowered for either phone.
- The permanent exclusions of the [README](../README.md) hold for every target: cellular, telephony, messages, camera, NFC, Bluetooth, satellite positioning and the optional apps, including a browser. No WebView by default.
- Nothing in this campaign unlocks, flashes, repartitions or changes firmware on a phone. Bootloader and modem firmware are never downgraded, rollback counters are never touched, and images of other models, such as the Redmi Note 5 `vince`, are not used.
- Proprietary firmware, Google's packages, credentials and personal data stay out of the repository.
- Missing hardware is never a passed test. Results say whether something was built, checked offline, run in an emulator, reported by a donor project, or not verified.

**Status**

| Part | State |
| --- | --- |
| Target registry, split kernel options and patches by where they apply | Done |
| Kernel for `whyred` and for the ARM64 virtual phone, from one source | Built |
| ARM64 virtual phone | Building; not booted yet |
| `device/whyred` and its image checks | Written; not built yet |
| Regression runs of the older targets | Pending |

**Sequence**

1. **Shared boundary.** `tools/registry.xsh` names every target and kernel; the task catalog, the builds and the checks read it. Patches and kernel options are sorted by what they apply to: every kernel, one kernel source, one architecture, or the product.
2. **ARM64 virtual phone.** The same product as the ARMv7 one, 64-bit only, on `whyred`'s kernel source. It has to pass the checks the ARMv7 phone passes. Then run the kernel probes and try Google's ARM64 packages up to the point where the owner has to sign in.
3. **Board.** Kernel with both display panels' device trees, software-drawn graphics, Wi-Fi with the firmware that is on the phone, power, storage and USB.
4. **Offline proof.** `make check-whyred` takes the finished images apart and checks boot header, load limits, device tree, partition sizes, firmware, packages, services, libraries and interfaces.
5. **Graphics.** Build Mesa's driver for the Adreno 512 separately. It replaces software drawing only after it has run on a phone.
6. **Regression.** Build and boot the ARMv7 and x86-64 phones again, and build and check the SPH-L720's images.
7. **Bring-up.** With a phone and the owner's approval, follow the [bring-up procedure](compatibility/whyred.md), which starts with steps that write nothing to the phone.

**Needs environment**

- Steps 1 to 6 need the Linux build host and no phone.
- Step 7 needs an unlocked `whyred`, its stock firmware package for recovery, and the owner's approval of each write.
- Signing in to Google needs the owner at the virtual phone's screen.
