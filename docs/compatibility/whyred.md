# Xiaomi Redmi Note 5 Pro (`whyred`)

What is known about running this Android on the phone, and the first steps to take with one. No phone has been used yet. The images are built, and checked offline by `make check-whyred`; `make rehearse-whyred` boots their Android on a virtual phone. The state of each part is in the [roadmap](../roadmap.md).

## The phone

| Part | Value | Source |
| --- | --- | --- |
| Processor | Snapdragon 636, 64-bit ARM, Adreno 512 | Linux device tree |
| Memory | 3, 4 or 6 GiB by model | Xiaomi |
| Display | 1080 × 2160, one of two panels: Tianma or Shenchao | Linux device tree |
| Storage | eMMC at `soc@0/c0c4000.mmc` | Linux device tree |
| Touch, buttons | Synaptics RMI4 on I2C, PM660 power and volume keys | Linux device tree |
| Wi-Fi | WCN3990, run by the modem's processor | Linux device tree |
| Boot image | Header version 0, 4096-byte pages, device tree after the gzipped kernel | postmarketOS, LineageOS |
| Partitions | `boot` and `recovery` 64 MiB, `system` 3 GiB, `vendor` 800 MiB, `cache` 256 MiB | LineageOS |

The names `Redmi Note 5` and `Redmi Note 5 Plus` also belong to another phone, `vince`. Its images do not fit.

## Choices

**Kernel.** Linux 7.3.11 with the changes from the SDM660 community's 7.3.6 branch. 7.3 is a long-term series, which kernel.org plans to maintain until October 2028. Donor projects report the community's 7.0.14 and 7.2.15 starting on the phone; nobody has reported 7.3 there. The older long-term 6.18 was not chosen because the community's branch for it has neither display panel.

**One kernel image for each panel.** The bootloader hands over the only device tree it finds after the kernel and cannot tell the panels apart, so there are two boot images. The wrong one leaves the screen dark and does no other harm that is known.

**Load limit.** The source of Qualcomm's bootloader for this processor shows that it ignores the addresses in the boot image. It unpacks the kernel 512 KiB above the start of memory and refuses one that reaches 50 MiB, where the device tree goes; the ramdisk may take 35 MiB. All five releases read, from Android 8 to 9, agree. The kernel build fails above the limit. Xiaomi's own changes to the bootloader are not public.

**Partitions.** `system` has room for Android's system, system_ext and product together, so every image is written to the partition of its own name. Nothing is repartitioned, and stock fastboot can put each original image back. `cache` becomes `/metadata`. The SPH-L720 needs logical partitions instead, because its `system` partition is smaller.

**Wi-Fi firmware.** The radio's program is on the phone's `modem` partition, which is mounted read-only. The modem's processor boots because it runs the radio, not to offer telephony. `rmtfs` serves it copies of its settings and keeps its writes in memory, and SELinux gives no program write access to those partitions. Four small files that linux-firmware may redistribute are in the images. [`firmware.json`](../../device/whyred/firmware.json) lists every file, its source, licence and hash, and those that come from the phone. The Wi-Fi calibration among the four belongs to other phones: range and speed may suffer until this phone's own is extracted.

**Graphics.** The processor draws everything, as on the other phones.

**Keys.** Keys and lock screen attempts are protected by software only. The phone's secure hardware runs firmware from 2018 or 2019 that this project cannot update, and nothing here uses it. With the bootloader unlocked, no image is verified at start. This is not GrapheneOS's level of protection.

**Sound.** Android's sound service runs and discards what it is given, because the mixer settings that connect the speaker have not been written for this phone. They need the phone to be tried.

**Sleep.** A donor project reports that the phone does not wake up again. `init.whyred.rc` therefore keeps the kernel from suspending, which costs battery life. Remove that line to test sleep.

## Weaker than GrapheneOS

The images have GrapheneOS's app sandbox and its unprivileged Google Play. They do not have these of its protections:

| Missing | Why |
| --- | --- |
| Verified boot | The bootloader stays unlocked, and images are signed with public test keys |
| Hardware-backed keys and lock screen attempts | Software only. The phone's secure firmware is out of support |
| Encryption of file system metadata | Mainline Linux has no `dm-default-key`. File contents and names are encrypted |
| GrapheneOS's kernel | The kernel is mainline Linux with the SDM660 community's changes and GrapheneOS's per-app SELinux restrictions |
| The restriction on executable memory, for apps outside an isolated process | SwiftShader needs such memory in every app that draws. The other restrictions hold, and this one returns when a driver for the graphics processor replaces SwiftShader |
| Current firmware for the modem, Wi-Fi and boot chain | Xiaomi's last release is all there is |

## Never do

- **Do not flash an older MIUI.** Phones that answer 4 to `fastboot getvar anti` can stop working for good when firmware with a lower number is written, above all through a custom recovery. Owners report that repair then needs an authorized Xiaomi service account.
- **Do not write** `modem`, `modemst1`, `modemst2`, `fsg`, `fsc`, `persist`, `vbmeta`, `abl`, `xbl`, `tz`, `rpm` or any other firmware partition. No step here needs it.
- **Do not lock the bootloader** while anything but Xiaomi's own software is on the phone.

## First steps with a phone

Each step ends with a decision. Steps 1 to 4 write nothing to the phone. The owner approves every later one separately.

1. **Inventory, running stock Android.** `sh bootstrap/buildlib-tasks tools/inventory.xsh whyred` stores what the phone says about itself in `inventory/whyred` in the cache, without serial numbers. It refuses any phone that does not call itself `whyred`. Stop when a partition is smaller than in the table above.
2. **Inventory, in fastboot mode.** Repeat with `--mode=bootloader`. Note `anti` and whether the phone is unlocked. Unlocking erases it and is the owner's step, with Xiaomi's tool.
3. **Recovery ready.** The owner downloads the fastboot package of the MIUI version the phone runs, with the same `anti` number or a higher one, and keeps it with its checksum. Stop without it. Then run `make check-whyred` on the images that will be written, and copy `system.img`, `vendor.img` and the whole of `phone/whyred` out of the cache: the next build replaces them. `phone/whyred/symbols` has the symbols of exactly these images, without which a crash log cannot be read (`docs/tooling/host.md`). Stop when the `symbols` check fails.
4. **Diagnostic start.** `fastboot boot report-PANEL.img`, from `phone/whyred` in the cache, with the panel that step 1 named. The program opens no storage. The screen shows the kernel's report, and sending a line to the phone's USB serial port prints it again. Hold the power key to leave. When the screen stays dark but the serial port appears, use the other panel's image.
5. **Android, first start.** The owner approves: `fastboot flash system`, `fastboot flash vendor`, and erasing `cache` and `userdata`. Then `fastboot boot boot-PANEL.img`, so that the phone's own `boot` partition stays as it was.
6. **Permanent start.** Only after step 5 has worked: `fastboot flash boot boot-PANEL.img`.

**Going back.** Write the `boot`, `system`, `vendor`, `cache` and `userdata` images of the package from step 3 with `fastboot flash`. Do not run its `flash_all_lock` script, which locks the bootloader. When a start fails before Android has a log, start the diagnostic image again: the kernel keeps its last messages in memory at `0xa0000000` across a restart, and the report shows them as `console-ramoops` unless the bootloader cleared them.

## What the rehearsal showed

`make rehearse-whyred` starts the phone's Android images on the ARM64 virtual phone, as [Host tooling](../tooling/host.md) explains. With SELinux enforcing, 3 GiB and a 1080 × 2160 screen they pass first-boot setup, home screen, Settings, input, display, app install, update and removal, the app sandbox, the package and feature lists, and a second cold start. The first runs found faults that a phone would have had too, all fixed: Android waited forever for a missing sound configuration; `/product` and `/system_ext` were empty; and the vendor side's SELinux policy denied shared memory, the shared secret between lock screen and key service, and the backlight.

`rmtfs` and `tqftpserv` restart over and over there, because the virtual phone has no modem processor.

## Google Play

Tried on the ARM64 virtual phone with a network, with Google's unmodified packages from GrapheneOS's app repository installed as ordinary sandboxed apps. No account was entered, so nothing beyond the sign-in page is known.

| Product | Result |
| --- | --- |
| Default, no WebView | The Play Store reaches Google's servers and shows its own "Sign in" button. Pressing it crashes Play services in `WebViewFactory.getProvider`: Google draws the sign-in page in a WebView |
| `virtual-arm64-webview` | Google's sign-in page appears and asks for an email address or phone number. The first try ended in a network error after minutes on the emulated processor; the second worked |

So nobody can sign in to Google on the default product. The phone therefore has two sets of images. `whyred` is the default product. `whyred-webview` adds GrapheneOS's WebView and nothing else, and is the one to use for Google Play. `make build-whyred-webview`, `check-whyred-webview` and `rehearse-whyred-webview` treat it like the default, and its boot images are in `phone/whyred-webview` in the cache.

## Questions only the phone can answer

| Question | How it is answered |
| --- | --- |
| Does Xiaomi's bootloader accept this kernel, and does `fastboot boot` work? | Step 4. A donor project reports both, for its own 7.0 kernel |
| Which panel does it have? | The kernel command line in step 1 |
| Does it have a valid `dtbo` partition? With one, Qualcomm's bootloader looks for a device tree with Qualcomm's ids, which these images lack | The partition list in step 1, then step 4 |
| Do display, touch, buttons and backlight work? | Step 4 for the drivers, step 5 for Android |
| Are `mba.mbn`, `modem.mdt` and `wlanmdsp.mbn` on the `modem` partition under these names? | The firmware list in step 1 |
| Does Wi-Fi start, and which calibration does the radio ask for? | `qmi` lines of the kernel log in step 5 |
| Are the paths in `device/whyred/sepolicy/genfs_contexts` right? | SELinux denials in the log of step 5 |
| Do charging, battery level and temperature read right? | `power_supply` in step 4. Watch the first charge |
| Does the phone sleep and wake? A donor project reports that it does not | After step 5, without the wake lock in `init.whyred.rc` |
| Which mixer settings connect speaker and headphones? | By trying the sound card's controls after step 5 |
| Does Adreno graphics work? | After step 5, with the separately built driver |
