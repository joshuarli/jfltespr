use scope

const SCOPE = scope.Scope(
  directories: ["device/car"],
  components: ["tests", "vts"],
  whole: ["art"],
  keep: ["system/apex/tests"],
)

test the_first_matching_component_hides_everything_below_it {
  assert scope.hidden(["a/tests/b/vts/Android.bp"], SCOPE) == ["a/tests", "device/car"]
}

test kept_and_whole_paths_stay_visible {
  assert scope.hidden(["art/tests/Android.bp", "system/apex/tests/Android.bp"], SCOPE) == ["device/car"]
}

test a_kept_directory_keeps_what_is_nested_in_it {
  assert scope.hidden(["system/apex/tests/vts/Android.bp"], SCOPE) == ["device/car"]
}

test names_match_whole_components_only {
  assert scope.hidden(["a/tests2/Android.bp", "artful/tests/Android.bp", "vts.bp"], SCOPE) == ["artful/tests", "device/car"]
}
