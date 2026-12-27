##! Fetches the firmware that may be put in a phone's images, as `device/BOARD/firmware.json` pins it. Files that exist only on the phone are listed there too and are never fetched.

use host
use layout

let root = host.repository()?
let cache = host.cache()?

cli main(board: Str) {
  let manifest = layout.firmware(root, board)?
  let place = fp"{cache}/firmware/{board}"
  for file in manifest.packaged { host.downloaded(file.url, file.sha256, fp"{place}/{file.path}")? }
  print f"{manifest.packaged.len()} files in {place}; {manifest.on_the_phone.len()} more come from the phone"
}
