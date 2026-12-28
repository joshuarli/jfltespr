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

**Status:** both phones' images are built, checked offline and boot on emulated hardware, and the older targets still pass their checks. `whyred` has a second set of images with a WebView, for Google Play. Bring-up waits for a phone.

| | `whyred` | `whyred-webview` | `virtual-arm64` | `virtual-arm64-webview` | `jfltespr` | `virtual-armv7` | `virtual-x86_64` |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Kernel | Built | The same | Emulator-executed | Emulator-executed | Built | Emulator-executed | Android's prebuilt |
| Android images | Built | Built | Built | Built | Built | Built | Built |
| Images taken apart | Statically validated | Statically validated | – | – | Statically validated | – | – |
| Android boots, with the checks | Emulator-executed on the virtual kernel | Emulator-executed on the virtual kernel | Emulator-executed | Emulator-executed | Emulator-executed on the virtual kernel | Emulator-executed | Emulator-executed |
| Google Play | Not tried; its virtual twin is Blocked at sign-in | Not tried; its virtual twin reaches Google's sign-in page | Emulator-executed up to the store's sign-in button; Blocked there without a WebView | Emulator-executed up to Google's sign-in page | Not tried | Blocked: no current Play services package | Not tried |
| Bootloader, display, touch, Wi-Fi, charging | Hardware-unverified. Donor-reported for the same kernel source | The same | – | – | Hardware-unverified. Donor-reported on the GT-I9505 | – | – |
| Sleep | Hardware-unverified. Donors report it broken | The same | – | – | Hardware-unverified | – | – |
| Graphics processor | OpenGL ES driver Built, not in the images; Vulkan Unsupported by Mesa | The same | – | – | Not built | – | – |
| Phone calls, camera, NFC, Bluetooth, GNSS | Unsupported on purpose, on every target | | | | | | |

**Sequence**

1. **Shared boundary.** Done. `tools/registry.xsh` names every target and kernel; the task catalog, the builds and the checks read it. Patches and kernel options are sorted by what they apply to: every kernel, one kernel source, one architecture, or the product.
2. **ARM64 virtual phone.** Done. The same product as the ARMv7 one, 64-bit only, on `whyred`'s kernel source.
3. **Board.** Built, with and without a WebView. Kernel with both display panels' device trees, software-drawn graphics, Wi-Fi with the firmware that is on the phone, power, storage and USB.
4. **Offline proof.** Done. `make check-whyred` takes the finished images apart, and `make rehearse-whyred` boots their Android on the virtual phone.
5. **Graphics.** Mesa's driver for the Adreno 512 builds separately with `make mesa-whyred`. It replaces software drawing only after it has run on a phone.
6. **Regression.** Done. `check-jfltespr`, `rehearse-jfltespr`, `boot-virtual-armv7` and `boot-virtual-x86_64` pass on images built from this tree. The rehearsal was the first run of the Galaxy S4's own images and found two faults that kept Android from starting; both are fixed. The x86-64 run found that its checks could no longer install the test app, which is fixed too.
7. **Bring-up.** Open. With a phone and the owner's approval, follow the [bring-up procedure](compatibility/whyred.md), which starts with steps that write nothing to the phone. It also lists the questions only the phone can answer.
8. **WebView variant.** Done. Google's sign-in needs a WebView, so the owner approved a labelled `whyred-webview` with GrapheneOS's own provider and no browser. Both variants pass the image checks and the rehearsal. Plain `whyred` stays without one and is the default.
9. **Maintained kernels.** Open. Move both kernel sources to a long-term Linux series without merging them, and carry GrapheneOS's per-app SELinux restrictions. Every virtual target and rehearsal has to pass again first.

After these, a campaign of its own removes the system modules of excluded features and what depends on them in the framework, for every phone. It is described in [TODO.md](../TODO.md), uses `virtual-arm64` for quick checks, and must not break sandboxed Google Play.

**Needs environment**

- Every step but 7 needs the Linux build host and no phone.
- Step 7 needs an unlocked `whyred`, its stock firmware package for recovery, and the owner's approval of each write.
- Signing in to Google needs the owner at the screen of `virtual-arm64-webview`, and nothing after the sign-in page has been tried.

**Shared and separate code**

| Part | Shared | Only `whyred` | Only `jfltespr` | Only the virtual phones |
| --- | --- | --- | --- | --- |
| Product and board files | 557 lines | 276 lines | 103 lines | 153 lines |
| Kernel options | 295 lines for all, one architecture or one kind of driver | 67 lines | 184 lines with its device tree | 5 lines |
| Patches to Android | 657 lines | none | 191 lines, for 32-bit ARM | none |
| Patches to Linux | 104 lines | none | 44 lines, for its kernel source | none |

`whyred` needs more of its own because its Wi-Fi depends on the modem's processor, and because every firmware file is listed with its origin. Some things exist twice on purpose. There are two kernel sources, because each phone's drivers are maintained by a different community, and no merged tree. Each board has its own mount table, boot image header and partition sizes, because these describe the phone and must not follow the other one's.
