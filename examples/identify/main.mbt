///|
fn display(db : @byteoracle.Engine, data : Bytes) -> Unit {
  for hit in db.all(data) {
    let mime = hit.mime.unwrap_or("unknown")
    let ext = hit.extensions.join("/")
    println("\{hit.description} | \{mime} | \{ext} | strength \{hit.strength}")
  }
}

///|
fn main {
  let db = @byteoracle.builtin()
  display(db, b"\x89PNG\r\n\x1a\n")
  display(db, b"RIFF\x04\x00\x00\x00WEBP")
  let rules =
    #|0 string LOG Archive
    #|!:mime application/x-log
    #|!:ext log
    #|>&0 ubyte x v%u
    #|>>&0 ubyte x \b.%u
    #|0 string LOG\002 Version two archive
    #|!:mime application/x-log-v2
    #|!:ext log2
    #|!:strength + 10
  let custom = @byteoracle.compile(rules) catch {
    Invalid(line, reason) => {
      println("Rule \{line} failed: \{reason}")
      return
    }
  }
  display(custom, b"LOG\x02\x07")
}
