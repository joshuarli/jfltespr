##! This repository's task catalog. Buildlib owns ordering, exclusive resources and cancellation.

use task_runner

let root = process.script_path()?.resolve()?.parent().parent()

pure tool(name: Str, arguments: List[Str]) -> List[Str] {
  ["sh", "bootstrap/buildlib-tasks", f"tools/{name}.xsh", @arguments]
}

let catalog = task_runner.Catalog(
  steps: [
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
      name: "native-tools",
      needs: ["images"],
      resources: ["android-tree"],
      effects: [.Network, .Write, .Delete],
      action: .Argv(tool("native", [])),
    ),
    task_runner.Step(
      name: "build-virtual-x86_64",
      needs: ["native-tools"],
      resources: ["android-tree"],
      effects: [.Write],
      action: .Argv(tool("aosp", ["build", "virtual-x86_64"])),
    ),
    task_runner.Step(
      name: "boot-virtual-x86_64",
      needs: ["build-virtual-x86_64", "apk-fixture-2"],
      resources: ["emulator"],
      effects: [.Write, .Delete],
      action: .Argv(tool("emulator", [])),
    ),
    task_runner.Step(
      name: "build-virtual-armv7",
      needs: ["native-tools", "kernel-virtual-armv7"],
      resources: ["android-tree"],
      effects: [.Write],
      action: .Argv(tool("aosp", ["build", "virtual-armv7"])),
    ),
    task_runner.Step(
      name: "kernel-virtual-armv7",
      needs: ["images"],
      resources: ["kernel"],
      effects: [.Network, .Write, .Delete],
      action: .Argv(tool("kernel", [])),
    ),
    task_runner.Step(
      name: "kernel-jfltespr",
      needs: ["images"],
      resources: ["kernel"],
      effects: [.Network, .Write, .Delete],
      action: .Argv(tool("kernel", ["--board=jfltespr"])),
    ),
    task_runner.Step(
      name: "build-jfltespr",
      needs: ["native-tools", "kernel-jfltespr"],
      resources: ["android-tree"],
      effects: [.Write],
      action: .Argv(tool("aosp", ["build", "jfltespr"])),
    ),
    task_runner.Step(
      name: "boot-virtual-armv7",
      needs: ["build-virtual-armv7", "apk-fixture-2"],
      resources: ["armv7-guest"],
      effects: [.Write, .Delete],
      action: .Argv(tool("virt_arm", [])),
    ),
    task_runner.Step(
      name: "probe-virtual-armv7",
      needs: ["kernel-virtual-armv7"],
      resources: ["armv7-guest"],
      effects: [.Write],
      action: .Argv(tool("armv7", [])),
    ),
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
    task_runner.Task(name: "probe-virtual-armv7", summary: "Boot the ARMv7 kernel under QEMU and run the kernel and binder probes", targets: ["probe-virtual-armv7"]),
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
