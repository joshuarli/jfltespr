##! Which phone is connected, and what of its answers may be kept.

# Words that announce a value which belongs to one phone or its owner.
const PRIVATE = ["serial", "cpuid", "token", "imei", "meid", "mac", "iccid", "psn"]

## Fails unless the connected phone calls itself EXPECTED. Its siblings have other partitions and firmware.
export pure expect(expected: Str, found: Str) -> Result[Unit, Error] {
  guard found == expected else { fail f"the connected phone is '{found}', not '{expected}'; nothing was read from it" }
  Ok(())
}

## The name to check against EXPECTED, from the lines in which a phone gives its device and model names. Samsung sells the SPH-L720 under its model name, Xiaomi whyred under a market name.
export pure calls_itself(names: Str, expected: Str) -> Str {
  let lines = [line.trim() for line in names.lines()]
  if expected in lines { expected } else { lines.join(" ") }
}

## The value that `fastboot getvar` printed for NAME, or an empty string.
export pure answer(text: Str, name: Str) -> Str {
  let lines = [line for line in text.lines() if line.starts_with(f"{name}: ")]
  if lines.is_empty() { "" } else { lines[0].split(": ")[1].trim() }
}

pure private(text: Str) -> Bool {
  ! [word for word in PRIVATE if word in text.lower()].is_empty()
}

## TEXT without the values that identify one phone. A `name=value` word loses its value, and any other line that announces one is dropped.
export pure scrub(text: Str) -> Str {
  var kept = ""
  for line in text.lines() {
    let words = [if "=" in word and private(word) { f"{word.split("=")[0]}=blanked" } else { word } for word in line.split(" ")]
    let rest = [word for word in words if "=" not in word]
    kept += if private(rest.join(" ")) { "(a line that identifies the phone)\n" } else { f"{words.join(" ")}\n" }
  }
  kept
}
