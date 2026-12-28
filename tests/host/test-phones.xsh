use identity
use layout
use registry

test another_phone_is_refused {
  for target in registry.all() {
    if target.model != null {
      let model = target.model ?? ""
      assert identity.expect(model, model) is Ok(_)
      for other in ["vince", "whyred_global", "tulip", "jflteatt", ""] { assert identity.expect(model, other) is Err(_) }
    }
  }
}

test a_phone_is_known_by_its_device_or_its_model_name {
  assert identity.expect("SPH-L720", identity.calls_itself("jfltespr\r\nSPH-L720\r\n", "SPH-L720")) is Ok(_)
  assert identity.expect("whyred", identity.calls_itself("whyred\nRedmi Note 5 Pro\n", "whyred")) is Ok(_)
  assert identity.expect("SPH-L720", identity.calls_itself("jfltetmo\nSPH-L720T\n", "SPH-L720")) is Err(_)
}

test the_bootloader_answer_is_read_by_name {
  let text = "product: whyred\nFinished. Total time: 0.001s\n"
  assert identity.answer(text, "product") == "whyred"
  assert identity.answer(text, "variant") == ""
}

test identifying_values_are_blanked {
  let text = identity.scrub("console=tty0 androidboot.serialno=a1b2c3 androidboot.cpuid=0x77 panel=td4310\n(bootloader) serialno: a1b2c3\n[ro.serialno]: [a1b2c3]\nMemTotal: 3 kB\n")
  assert "a1b2c3" not in text
  assert "0x77" not in text
  assert "panel=td4310" in text
  assert "MemTotal: 3 kB" in text
}

test every_phone_has_a_layout_and_only_phones_have_one {
  for target in registry.all() {
    let rules = layout.layout(target.name)
    if target.model == null { assert rules == null } else { assert rules != null }
  }
}

test every_panel_of_a_phone_has_a_device_tree {
  guard let rules = layout.layout("whyred") else { fail "whyred has no layout" }
  guard let kernel = registry.kernel("whyred") else { fail "whyred has no kernel" }
  for panel in rules.panels { assert f"qcom/sdm636-xiaomi-whyred-{panel}.dtb" in kernel.goals }
}

test packaged_firmware_is_locked_and_redistributable { |ctx|
  let root = ctx.file.parent().parent().parent()
  let manifest = layout.firmware(root, "whyred")?
  let product = fp"{root}/device/whyred/product.mk".read_text()?
  assert manifest.packaged.len() > 0
  for file in manifest.packaged {
    assert file.sha256.byte_len() == 64
    assert "/linux-firmware/-/raw/" in file.url
    assert file.license.starts_with("LicenseRef-LICENSE.")
    assert file.path in product
  }
}

test boards_agree_with_the_layouts { |ctx|
  let root = ctx.file.parent().parent().parent()
  for target in registry.all() {
    let rules = layout.layout(target.name)
    if rules != null {
      let place = fp"{root}/device/{target.kernel ?? ""}"
      let board = fp"{place}/BoardConfig.mk".read_text()?
      assert f"BOARD_BOOTIMAGE_PARTITION_SIZE := {rules.boot}\n" in board
      assert f"androidboot.hardware={rules.hardware} " in board
      for {key: name, value: size} in rules.partitions { assert f"BOARD_{name.upper()}IMAGE_PARTITION_SIZE := {size}\n" in board }
      if let shared = rules.shared { assert f"BOARD_ANDROID_SIZE := {shared}\n" in board }
      assert f"/dev/block/by-name/{rules.misc} /misc " in fp"{place}/fstab.{rules.hardware}".read_text()?
    }
  }
}
