use host
use layout
use registry

pure distinct(names: List[Str]) -> Bool {
  (names |> unique-by { . }).len() == names.len()
}

test every_target_names_real_sources { |ctx|
  let root = ctx.file.parent().parent().parent()
  let lock = host.lock(root)?
  for kernel in registry.kernels() {
    assert lock.kernels.get(kernel.source) is Ok(_)
    for fragment in kernel.fragments { assert fp"{root}/kernel/{fragment}.config".exists()? }
  }
  for target in registry.all() {
    for directory in target.patches { assert fp"{root}/patches/{directory}".is_dir()? }
    if target.kernel != null { assert registry.kernel(target.kernel) != null }
  }
}

test every_patch_is_well_formed { |ctx|
  let patches = ctx.file.parent().parent().parent() / "patches"
  for entry in fs.walk(patches, gitignore: false)? |> where .kind == "file" {
    let read = run.status git apply --numstat $entry.path
    assert read.ok, f"git cannot read {entry.path}"
  }
}

test targets_do_not_share_names_products_or_images {
  assert distinct([target.name for target in registry.all()])
  assert distinct([target.product for target in registry.all()])
  assert distinct([target.device for target in registry.all()])
  assert distinct([kernel.board for kernel in registry.kernels()])
}

test only_targets_of_one_processor_share_an_output_directory {
  for target in registry.all() {
    for other in registry.all() {
      if target.output == other.output { assert target.arch == other.arch and target.patches == other.patches }
    }
  }
}

test a_symbol_build_differs_only_in_its_debug_information {
  for target in registry.all() {
    guard let twin = registry.find(f"{target.name}-symbols") else { fail f"{target.name} has no symbol build" }
    assert twin.output == f"{target.output}-symbols"
    assert "lean" in target.patches and "lean" not in twin.patches
    assert {...twin, name: target.name, output: target.output, patches: target.patches} == target
    assert layout.layout(twin.name) == layout.layout(target.name)
  }
}

test unknown_names_are_refused {
  assert registry.find("vince") == null
  assert registry.kernel("vince") == null
}

test a_target_runs_a_kernel_of_its_own_architecture {
  for target in registry.all() {
    if target.kernel != null {
      guard let kernel = registry.kernel(target.kernel) else { fail f"{target.name} has no kernel" }
      assert kernel.arch == target.arch
    }
  }
}

test armv7_workarounds_reach_only_armv7_targets {
  for target in registry.all() {
    let patched = "armv7" in target.patches
    assert patched == (target.arch == .Arm)
  }
  for kernel in registry.kernels() {
    let narrow = "android-arm" in kernel.fragments
    let wide = "android-arm64" in kernel.fragments
    assert narrow == (kernel.arch == .Arm)
    assert wide == (kernel.arch == .Arm64)
  }
}

test the_emulator_product_stays_unmodified {
  let unmodified = [target.name for target in registry.all() if target.patches == ["build", "lean"]]
  assert unmodified == ["virtual-x86_64"]
}
