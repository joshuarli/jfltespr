# Roadmap

The plan of every open campaign. A campaign's section goes when it is finished and its lasting facts are in the topic documents. Small open items are in [work/tickets](../work/tickets).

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
9. **Maintained kernels.** Done. Both kernel sources are on Linux 7.3.11, a long-term release, and are still separate. Every kernel carries GrapheneOS's per-app SELinux restrictions. Android sets all of them for an app except the ban on executable memory, which software drawing needs. Every virtual target and rehearsal passes again.

The section below closes what can be done without a phone.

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

## Closing the work without a phone

Work without a phone has found most of the faults it can find. What was started is to be finished and frozen as `v0.1.0-prehardware`, and then the work stops until a phone answers the open questions. The owner paused it before that. The build tree, every image and the virtual phones' data were deleted to free the disk, so the next build starts from `make sync`.

| | Work | State |
| --- | --- | --- |
| 1 | Linux 7.3 and GrapheneOS's restrictions pass every check and are merged | Done |
| 2 | One pass over the system modules of excluded features | Written on the branch `feat/prehardware`. A first version kept Android from starting; the corrected one has not been built |
| 3 | An optional `whyred-mesa` that the graphics processor draws, built and checked offline. `whyred` keeps drawing in software | Written on the same branch, not built |
| 4 | Every target passes its checks again | Open. Every ARM target passed on Linux 7.3.11. `virtual-x86_64`, whose build does not use these kernels, last passed before them |
| 5 | The images for the phones, with diagnostic images, checksums, symbols, firmware needs and first-start and recovery procedures | The procedures are written, and both phones have a diagnostic image. No image was kept |
| 6 | `virtual-arm64-webview` ready for the owner to sign in to Google and install an app | Open. On Linux 7.3.11 the store shows its sign-in button; Google's page timed out twice on the busy host |
| 7 | The tag, and one ordered list for the first days with a phone | The list is below. No tag, because lines 2 to 6 are open |

**To go on:** build and boot `virtual-armv7` from `feat/prehardware` first, because that is where the module change failed. Then build `jfltespr` and the ARM64 targets, and `whyred-mesa` after `make mesa-whyred`. Merge the branch when all pass.

**The pass over the modules** removes only apps in them that no user of the product has, with the libraries only those apps load: those for Bluetooth, NFC, financed phones, installed web pages, federated learning and health backups. The modules' classes stay, because any app may link them, and so do the SDK extension versions. Three more apps that no user has must stay for the permissions they define. Without the health app, which defines the one for heart rate, Android does not start. What would need changes to Android's framework stays too: `uwb`, whose library belongs to a system service, `npumanager`, whose classes are public, and all system services of the other modules.

**The first days with a phone**, in this order. The `whyred` comes first: a computer can start a kernel on it without writing anything, its Android is 64-bit, and Google still makes Play services for it. Numbered steps are those of the [Redmi Note 5 Pro](compatibility/whyred.md) and the [Galaxy S4](compatibility/sph-l720.md).

| | What to do | It passes when |
| --- | --- | --- |
| 1 | `whyred`, steps 1 to 3: inventory, unlocking, stock firmware, frozen images. The owner's work, except for the inventory | The names, sizes and panel fit, and the stock package is at hand |
| 2 | Step 4: the diagnostic start | The kernel's report is on the screen or on the serial port |
| 3 | Step 5: Android's first start, with plain `whyred` | Setup ends at the home screen, with touch and backlight, and `adb` works |
| 4 | Charging, battery level and temperature. Until this passes, do not leave the phone charging alone | `power_supply` agrees with a USB meter, and charging stops at full |
| 5 | Wi-Fi | It joins a WPA2 network, and still does after a restart |
| 6 | **The security gate.** Write `whyred-mesa` and read `su 0 sh -c 'cat /proc/$(pidof com.android.systemui)/attr/grapheneos_flags'` | Everything that draws works, and the answer is `1ff`, not `1fe`. Then `whyred` draws with Mesa, and SwiftShader with its exception for executable memory stays only in a diagnostic build |
| 7 | Google Play on `whyred-webview`, after the owner has signed in on the virtual phone | An app installs and updates |
| 8 | Sleep and wake, then battery life. Donors report that sleep does not work | The phone wakes by its power key and loses little charge overnight |
| 9 | Speaker, headphones, sensors and vibration | Each works in Android |
| 10 | `jfltespr`, steps 1 to 6, then its Wi-Fi firmware | The same as for lines 1 to 5 |

Not before these: the BPF compiler on 32-bit ARM, Vulkan, faster builds, and more phones.
