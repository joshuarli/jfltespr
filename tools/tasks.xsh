##! This repository's task catalog. Buildlib owns ordering, exclusive resources and cancellation.

use layout
use registry
use task_runner

let root = process.script_path()?.resolve()?.parent().parent()

pure tool(name: Str, arguments: List[Str]) -> List[Str] {
  ["sh", "bootstrap/buildlib-tasks", f"tools/{name}.xsh", @arguments]
}

# The step that builds the kernel of a target, named after the target.
pure kernel_step(target: registry.Target, board: Str) -> task_runner.Step {
  task_runner.Step(
    name: f"kernel-{target.name}",
    needs: ["images"],
    resources: ["kernel"],
    effects: [.Network, .Write, .Delete],
    action: .Argv(tool("kernel", [f"--board={board}"])),
  )
}

pure build_step(target: registry.Target) -> task_runner.Step {
  let kernel = if target.kernel != null { [f"kernel-{target.name}"] } else { [] }
  let firmware = if target.kernel == "whyred" { ["firmware-whyred"] } else { [] }
  let mesa = if layout.layout(target.name)?.drawing == .Mesa { ["mesa-whyred"] } else { [] }
  task_runner.Step(
    name: f"build-{target.name}",
    needs: ["native-tools", @kernel, @firmware, @mesa],
    resources: ["android-tree"],
    effects: [.Write],
    action: .Argv(tool("aosp", ["build", target.name])),
  )
}

let catalog = task_runner.Catalog(
  steps: [
    @[kernel_step(target, target.kernel ?? "") for target in registry.all() if target.kernel != null],
    @[build_step(target) for target in registry.all()],
    task_runner.Step(
      name: "preflight",
      needs: [],
      resources: [],
      effects: [],
      action: .Argv(tool("preflight", [])),
    ),
    task_runner.Step(
      name: "check",
      needs: [],
      resources: [],
      effects: [],
      action: .Argv(["sh", "tools/check.sh"]),
    ),
    task_runner.Step(
      name: "images",
      needs: [],
      resources: ["images"],
      effects: [.Network, .Write, .Delete],
      action: .Argv(tool("images", [])),
    ),
    task_runner.Step(
      name: "sync",
      needs: ["images"],
      resources: ["android-tree"],
      effects: [.Network, .Write, .Delete],
      action: .Argv(tool("aosp", ["sync"])),
    ),
    task_runner.Step(
      name: "firmware-whyred",
      needs: [],
      resources: ["firmware"],
      effects: [.Network, .Write, .Delete],
      action: .Argv(tool("firmware", ["whyred"])),
    ),
    @[
      task_runner.Step(
        name: f"check-{phone}",
        needs: [f"build-{phone}"],
        resources: ["android-tree"],
        effects: [.Write, .Delete],
        action: .Argv(tool("inspect", [phone])),
      ) for phone in ["jfltespr", "whyred", "whyred-webview", "whyred-mesa"]
    ],
    @[
      task_runner.Step(
        name: f"rehearse-{phone}",
        needs: [f"build-{phone}", kernel, "apk-fixture-2"],
        resources: [guest],
        effects: [.Write, .Delete],
        action: .Argv(tool("virt_arm", [f"--target={phone}"])),
      ) for {phone, kernel, guest} in [
        {phone: "jfltespr", kernel: "kernel-virtual-armv7", guest: "armv7-guest"},
        {phone: "whyred", kernel: "kernel-virtual-arm64", guest: "arm64-guest"},
        {phone: "whyred-webview", kernel: "kernel-virtual-arm64", guest: "arm64-guest"},
      ]
    ],
    task_runner.Step(
      name: "mesa-whyred",
      needs: ["build-whyred"],
      resources: ["android-tree"],
      effects: [.Write, .Delete],
      action: .Argv(tool("mesa", [])),
    ),
    task_runner.Step(
      name: "native-tools",
      needs: ["images"],
      resources: ["android-tree"],
      effects: [.Network, .Write, .Delete],
      action: .Argv(tool("native", [])),
    ),
    task_runner.Step(
      name: "boot-virtual-x86_64",
      needs: ["build-virtual-x86_64", "apk-fixture-2"],
      resources: ["emulator"],
      effects: [.Write, .Delete],
      action: .Argv(tool("emulator", [])),
    ),
    task_runner.Step(
      name: "boot-virtual-armv7",
      needs: ["build-virtual-armv7", "apk-fixture-2"],
      resources: ["armv7-guest"],
      effects: [.Write, .Delete],
      action: .Argv(tool("virt_arm", [])),
    ),
    task_runner.Step(
      name: "boot-virtual-arm64",
      needs: ["build-virtual-arm64", "apk-fixture-2"],
      resources: ["arm64-guest"],
      effects: [.Write, .Delete],
      action: .Argv(tool("virt_arm", ["--target=virtual-arm64"])),
    ),
    task_runner.Step(
      name: "boot-virtual-arm64-webview",
      needs: ["build-virtual-arm64-webview", "apk-fixture-2"],
      resources: ["arm64-guest"],
      effects: [.Write, .Delete],
      action: .Argv(tool("virt_arm", ["--target=virtual-arm64-webview"])),
    ),
    task_runner.Step(
      name: "probe-virtual-armv7",
      needs: ["kernel-virtual-armv7"],
      resources: ["armv7-guest"],
      effects: [.Write],
      action: .Argv(tool("armv7", [])),
    ),
    task_runner.Step(
      name: "report-virtual-armv7",
      needs: ["kernel-virtual-armv7"],
      resources: ["armv7-guest"],
      effects: [.Write],
      action: .Argv(tool("armv7", ["--probe=report"])),
    ),
    @[
      task_runner.Step(
        name: f"{task}-virtual-arm64",
        needs: ["kernel-virtual-arm64"],
        resources: ["arm64-guest"],
        effects: [.Write],
        action: .Argv(tool("armv7", ["--board=virt-arm64", f"--probe={probe}"])),
      ) for {task, probe} in [{task: "probe", probe: "kernel"}, {task: "report", probe: "report"}]
    ],
    task_runner.Step(
      name: "build-armv7-userspace",
      needs: ["native-tools", "kernel-virtual-armv7"],
      resources: ["android-tree"],
      effects: [.Write],
      action: .Argv(tool("aosp", ["build", "virtual-armv7", "toybox", "sh", "linker", "libc", "libm", "libdl"])),
    ),
    task_runner.Step(
      name: "userspace-virtual-armv7",
      needs: ["build-armv7-userspace", "kernel-virtual-armv7"],
      resources: ["armv7-guest"],
      effects: [.Write],
      action: .Argv(tool("armv7", ["--probe=userspace"])),
    ),
    task_runner.Step(
      name: "bpf-virtual-armv7",
      needs: ["probe-virtual-armv7"],
      resources: ["armv7-guest"],
      effects: [.Write],
      action: .Argv(tool("armv7", ["--probe=bpf"])),
    ),
    task_runner.Step(
      name: "apk-fixture-1",
      needs: ["native-tools"],
      resources: ["android-tree"],
      effects: [.Write],
      action: .Argv(tool("apk", ["tests/fixture-app", "--version=1"])),
    ),
    task_runner.Step(
      name: "apk-fixture-2",
      needs: ["apk-fixture-1"],
      resources: ["android-tree"],
      effects: [.Write],
      action: .Argv(tool("apk", ["tests/fixture-app", "--version=2"])),
    ),
  ],
  tasks: [
    task_runner.Task(name: "preflight", summary: "Report whether this host can run the hardware-free lanes", targets: ["preflight"]),
    task_runner.Task(name: "check", summary: "Type-check the tools and run the host tests", targets: ["check"]),
    task_runner.Task(name: "images", summary: "Build the pinned container images and unpack their root filesystems", targets: ["images"]),
    task_runner.Task(name: "sync", summary: "Fetch the Android tree at the locked, signature-checked manifest", targets: ["sync"]),
    task_runner.Task(name: "native-tools", summary: "Compile the tree's D8 and Turbine ahead of time, which the Android and APK builds run", targets: ["native-tools"]),
    task_runner.Task(name: "build-virtual-x86_64", summary: "Build the unmodified GrapheneOS emulator product", targets: ["build-virtual-x86_64"]),
    task_runner.Task(name: "boot-virtual-x86_64", summary: "Boot that product at 2 GiB under KVM and check app lifecycle, sandbox, network and repeated cold boots", targets: ["boot-virtual-x86_64"]),
    task_runner.Task(name: "build-virtual-armv7", summary: "Build the 32-bit ARM Android product", targets: ["build-virtual-armv7"]),
    task_runner.Task(name: "boot-virtual-armv7", summary: "Boot that product at 2 GiB under QEMU emulation with the same checks as the x86-64 one", targets: ["boot-virtual-armv7"]),
    task_runner.Task(name: "kernel-jfltespr", summary: "Build the phone's kernel and device tree", targets: ["kernel-jfltespr"]),
    task_runner.Task(name: "build-jfltespr", summary: "Build the images for the phone itself, which fails when one exceeds its partition", targets: ["build-jfltespr"]),
    task_runner.Task(name: "kernel-virtual-arm64", summary: "Build the 64-bit ARM virtual phone's kernel from whyred's source", targets: ["kernel-virtual-arm64"]),
    task_runner.Task(name: "build-virtual-arm64", summary: "Build the 64-bit ARM Android product", targets: ["build-virtual-arm64"]),
    task_runner.Task(name: "boot-virtual-arm64", summary: "Boot that product at 2 GiB under QEMU emulation with the same checks as the ARMv7 one", targets: ["boot-virtual-arm64"]),
    task_runner.Task(
      name: "build-virtual-arm64-webview",
      summary: "Build the ARM64 variant that adds GrapheneOS's WebView, which Google sign-in needs, and departs from the default product",
      targets: ["build-virtual-arm64-webview"],
    ),
    task_runner.Task(name: "boot-virtual-arm64-webview", summary: "Boot that variant with the same checks", targets: ["boot-virtual-arm64-webview"]),
    task_runner.Task(name: "kernel-whyred", summary: "Build the Redmi Note 5's kernel and the device tree of each display panel", targets: ["kernel-whyred"]),
    task_runner.Task(name: "build-whyred", summary: "Build the images for the Redmi Note 5, which fails when one exceeds its partition", targets: ["build-whyred"]),
    task_runner.Task(name: "check-whyred", summary: "Take those images apart and check them against the phone's bootloader, partitions, firmware and exclusions", targets: ["check-whyred"]),
    task_runner.Task(name: "rehearse-whyred", summary: "Boot the Redmi Note 5's Android images on the ARM64 virtual phone's kernel and hardware, with its checks", targets: ["rehearse-whyred"]),
    task_runner.Task(
      name: "build-whyred-webview",
      summary: "Build the Redmi Note 5 variant that adds GrapheneOS's WebView, which Google sign-in needs, and departs from the default product",
      targets: ["build-whyred-webview"],
    ),
    task_runner.Task(name: "check-whyred-webview", summary: "Take that variant's images apart with the same checks", targets: ["check-whyred-webview"]),
    task_runner.Task(name: "rehearse-whyred-webview", summary: "The same rehearsal for that variant's images", targets: ["rehearse-whyred-webview"]),
    task_runner.Task(
      name: "build-whyred-mesa",
      summary: "Build the Redmi Note 5 variant that its graphics processor draws, without the exception for executable memory; not for a first start",
      targets: ["build-whyred-mesa"],
    ),
    task_runner.Task(name: "check-whyred-mesa", summary: "Take that variant's images apart with the same checks", targets: ["check-whyred-mesa"]),
    task_runner.Task(name: "rehearse-jfltespr", summary: "The same rehearsal for the SPH-L720's images on the ARMv7 virtual phone", targets: ["rehearse-jfltespr"]),
    task_runner.Task(name: "mesa-whyred", summary: "Compile Mesa's driver for the Redmi Note 5's graphics processor, apart from the images", targets: ["mesa-whyred"]),
    task_runner.Task(name: "check-jfltespr", summary: "The same checks for the SPH-L720's images", targets: ["check-jfltespr"]),
    task_runner.Task(name: "probe-virtual-armv7", summary: "Boot the ARMv7 kernel under QEMU and run the kernel and binder probes", targets: ["probe-virtual-armv7"]),
    task_runner.Task(name: "probe-virtual-arm64", summary: "Boot the ARM64 kernel under QEMU and run the kernel and binder probes", targets: ["probe-virtual-arm64"]),
    task_runner.Task(name: "report-virtual-armv7", summary: "Run the phones' diagnostic boot program on the ARMv7 kernel", targets: ["report-virtual-armv7"]),
    task_runner.Task(name: "report-virtual-arm64", summary: "Run the phones' diagnostic boot program on that kernel", targets: ["report-virtual-arm64"]),
    task_runner.Task(name: "bpf-virtual-armv7", summary: "Load Android's network BPF programs on the ARMv7 kernel", targets: ["bpf-virtual-armv7"]),
    task_runner.Task(name: "userspace-virtual-armv7", summary: "Build Android's ARMv7 linker, C library and shell and run them on the ARMv7 kernel", targets: ["userspace-virtual-armv7"]),
    task_runner.Task(name: "apk", summary: "Build both signed versions of the fixture app without Soong or Gradle", targets: ["apk-fixture-2"]),
  ],
)

let scratch = fp"{root}/.work/tmp"
scratch.mkdir()
let interrupted = fs.temp_sibling(fp"{scratch}/tasks")?
defer task_runner.reraise(interrupted)
on SIGHUP [fs, process, error] { interrupted.write("HUP"); exit 129 }
on SIGINT [fs, process, error] { interrupted.write("INT"); exit 130 }
on SIGQUIT [fs, process, error] { interrupted.write("QUIT"); exit 131 }
on SIGTERM [fs, process, error] { interrupted.write("TERM"); exit 143 }

proc apply(name: Str) {
  task_runner.execute(catalog, root, name)
}

exit task_runner.run_cli(catalog, root, args, apply)?
