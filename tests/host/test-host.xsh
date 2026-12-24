use host

pure box(network: Bool) -> host.Container {
  host.Container(
    rootfs: p"/images/root",
    binds: [host.Bind(source: p"/data", path: "/work")],
    environment: {HOME: "/work/home"},
    cwd: "/work",
    network:,
  )
}

test a_container_has_no_network_and_no_inherited_environment {
  let argv = host.container_argv(box(false), ["true"])
  assert "--unshare-net" in argv
  assert "--clearenv" in argv
  assert ! ("/etc/resolv.conf" in argv)
  assert argv[argv.len() - 4..] == ["--chdir", "/work", "--", "true"]
}

test a_networked_container_gets_only_the_resolver_file {
  let argv = host.container_argv(box(true), ["true"])
  assert ! ("--unshare-net" in argv)
  assert "/etc/resolv.conf" in argv
}

test the_budget_wraps_the_command_only_where_the_host_has_one {
  assert host.budgeted(false, "leaf", "1G", "1m", ["true"]) == ["true"]
  let argv = host.budgeted(true, "leaf", "1G", "1m", ["true"])
  assert argv[0] == "agent-admit"
  assert argv[argv.len() - 2..] == ["--", "true"]
}

test the_committed_lock_is_valid { |ctx|
  let lock = host.lock(ctx.file.parent().parent().parent())?
  assert lock.android.commit.byte_len() == 40
  assert lock.kernel.sha256.byte_len() == 64
}

test a_failing_command_reports_the_end_of_its_log { |ctx|
  let log = test.temp_dir(ctx)? / "out.log"
  match host.logged(["sh", "-c", "echo reason; exit 3"], log) {
    Ok(_) => assert false
    Err(failure) => assert "reason" in failure.message
  }
}
