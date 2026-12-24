use actions

pure stamp(command: Str, inputs: Map[Str], outputs: Map[Str]) -> actions.Stamp {
  actions.Stamp(command:, inputs:, outputs:)
}

test an_unchanged_action_is_current {
  let same = stamp("c", {a: "1"}, {o: "2"})
  assert actions.stale(same, same) == null
}

test each_kind_of_change_reruns_the_action_with_its_reason {
  let before = stamp("c", {a: "1", b: "1"}, {o: "2"})
  assert actions.stale(null, before) == "never ran"
  assert actions.stale(before, stamp("d", {a: "1", b: "1"}, {o: "2"})) == "command changed"
  assert actions.stale(before, stamp("c", {a: "9", b: "1"}, {o: "2"})) == "input changed: a"
  assert actions.stale(before, stamp("c", {a: "1", b: "1", n: "1"}, {o: "2"})) == "input changed: n"
  assert actions.stale(before, stamp("c", {a: "1"}, {o: "2"})) == "input removed: b"
  assert actions.stale(before, stamp("c", {a: "1", b: "1"}, {o: "9"})) == "output changed: o"
  assert actions.stale(before, stamp("c", {a: "1", b: "1"}, {})) == "output changed: o"
}

test digests_cover_hidden_files_in_directories { |ctx|
  let root = test.temp_dir(ctx)?
  (root / "a").write("x")
  let before = actions.digests([root])?
  (root / ".hidden").write("y")
  assert actions.digests([root])? != before
}
