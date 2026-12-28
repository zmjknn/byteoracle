///|
/// Compile separately from each hot-path benchmark.
test "bench compile built-in signatures" (b : @bench.T) {
  b.bench(fn() { b.keep(@byteoracle.builtin()) })
}

///|
test "bench batch of four in-memory inputs" (b : @bench.T) {
  let db = @byteoracle.builtin()
  let samples = [
    b"\x89PNG\r\n\x1a\n", b"RIFF\x04\x00\x00\x00WEBP", b"SQLite format 3\x00", b"\x00\x01\x02",
  ]
  b.bench(fn() {
    for input in samples {
      b.keep(db.identify(input))
    }
  })
}

///|
test "bench literal scan ending at the 64 KiB boundary" (b : @bench.T) {
  let db = try! @byteoracle.compile("0 search/65536 MARK located")
  let input = b".".repeat(65532) + b"MARK"
  b.bench(fn() { b.keep(db.identify(input)) })
}

///|
/// All rules match, with ties and out-of-order scores.
test "bench 256 competing matches" (b : @bench.T) {
  let source = StringBuilder()
  for n in 0..<256 {
    source.write_string("0 byte 65 type\{n}\n!:strength + \{n*31%113}\n")
  }
  let db = try! @byteoracle.compile(source.to_string())
  b.bench(name="best", fn() { b.keep(db.identify(b"A")) })
  b.bench(name="sorted", fn() { b.keep(db.all(b"A")) })
}

///|
test "bench mixed misses in a large signature database" (b : @bench.T) {
  let source = StringBuilder()
  for i in 0..<1024 {
    source.write_string("0 string prefix-\{i}- format\{i}\n")
  }
  let db = try! @byteoracle.compile(source.to_string())
  let input = b"prefix-998-end"
  b.bench(fn() { b.keep(db.identify(input)) })
}

///|
test "bench plain text fallback at 64 KiB" (b : @bench.T) {
  let db = @byteoracle.builtin()
  let input = b"plain text line\n".repeat(4096)
  b.bench(fn() { b.keep(db.identify(input)) })
}
