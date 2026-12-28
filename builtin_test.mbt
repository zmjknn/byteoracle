///|
test "signature corpus and every truncated prefix" {
  let db = @byteoracle.builtin()
  let pe = b"MZ" + b"\x00".repeat(58) + b"\x40\x00\x00\x00PE\x00\x00"
  let tar = b"\x00".repeat(257) + b"ustar"
  for
    (sample, mime) in [
      (b"\x89PNG\r\n\x1a\n", "image/png"),
      (b"\xff\xd8\xff", "image/jpeg"),
      (b"GIF87a", "image/gif"),
      (b"GIF89a", "image/gif"),
      (b"RIFF1234WEBP", "image/webp"),
      (b"RIFF1234WAVE", "audio/wav"),
      (b"RIFF1234AVI ", "video/x-msvideo"),
      (b"%PDF-1.7", "application/pdf"),
      (b"PK\x03\x04", "application/zip"),
      (b"PK\x05\x06", "application/zip"),
      (b"\x1f\x8b\x08", "application/gzip"),
      (b"\x28\xb5\x2f\xfd", "application/zstd"),
      (tar, "application/x-tar"),
      (b"Rar!\x1a\x07\x00", "application/vnd.rar"),
      (b"Rar!\x1a\x07\x01\x00", "application/vnd.rar"),
      (b"BZh9", "application/x-bzip2"),
      (b"\x04\x22\x4d\x18", "application/x-lz4"),
      (b"\xfd7zXZ\x00", "application/x-xz"),
      (b"7z\xbc\xaf\x27\x1c", "application/x-7z-compressed"),
      (b"\x7fELF\x02", "application/x-elf"),
      (b"\xfe\xed\xfa\xcf", "application/x-mach-binary"),
      (b"\xce\xfa\xed\xfe", "application/x-mach-binary"),
      (pe, "application/vnd.microsoft.portable-executable"),
      (b"\x00asm", "application/wasm"),
      (b"SQLite format 3\x00", "application/vnd.sqlite3"),
      (b"ID3\x03", "audio/mpeg"),
      (b"\xff\xfb\x90\x64", "audio/mpeg"),
      (b"OggS", "application/ogg"),
      (b"fLaC", "audio/flac"),
      (b"\x00\x00\x00\x18ftypisom", "video/mp4"),
      (b"1234ftypavif", "image/avif"),
      (b"1234ftypheic", "image/heic"),
      (b"1234ftypM4A ", "audio/mp4"),
      (b"1234ftypqt  ", "video/quicktime"),
      (b"hello\n", "text/plain"),
      (b"\xe4\xb8\xad", "text/plain"),
      (b"\xef\xbb\xbf", "text/plain"),
      (b"\xff\xfe", "text/plain"),
      (b"\xfe\xff", "text/plain"),
      (b"\xff\xfe\x00\x00", "text/plain"),
    ] {
    let hit = db.identify(sample).unwrap()
    assert_eq(hit.mime, Some(mime))
    assert_false(hit.extensions.is_empty())
    for length in 0..<sample.length() {
      ignore(db.all(sample[:length].to_owned()))
    }
  }
}

///|
test "fallback is limited to the built-in database" {
  let db = @byteoracle.builtin()
  for
    input in [
      b"", b"\x89PNG", b"RIFF\x00\x00", b"MZ\x00", b"\x00\x01", b"\xc0\x80",
    ] {
    assert_true(db.identify(input) is None)
  }
  let png = b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x10\x00\x00\x00\x20"
  assert_eq(db.identify(png).unwrap().description, "PNG image 16x32")
  assert_eq(db.identify(b"plain").unwrap().description, "ASCII text")
  assert_true(@byteoracle.compile("").identify(b"plain") is None)
  let plus = db.append("0 string note custom")
  assert_eq(plus.identify(b"note").unwrap().description, "custom")
  assert_eq(plus.identify(b"plain").unwrap().description, "ASCII text")
}

///|
test "Layer III headers reject reserved codes, partial sync and other layers" {
  let db = @byteoracle.builtin()
  for sample in [b"\xff\xfb\x90\x64", b"\xff\xf3\x80\x00", b"\xff\xe2\x00\x01"] {
    assert_eq(db.identify(sample).unwrap().mime, Some("audio/mpeg"))
    for n in 1..<4 {
      assert_true(db.identify(sample[:n].to_owned()) is None)
    }
  }
  for
    sample in [
      b"\xff\xeb\x90\x64", b"\xff\xfb\xf0\x64", b"\xff\xfb\x9c\x64", b"\xff\xfb\x90\x66",
      b"\xff\xfd\x90\x64",
    ] {
    assert_true(db.identify(sample) is None)
  }
}

///|
test "archive version and block size discriminators" {
  let db = @byteoracle.builtin()
  assert_eq(
    db.identify(b"BZh1").unwrap().description,
    "bzip2 stream (block size 100 kB)",
  )
  for bytes in [b"BZh0", b"BZh:", b"BZh", b"BZhA"] {
    assert_eq(db.identify(bytes).unwrap().mime, Some("text/plain"))
  }
  for bytes in [b"Rar!\x1a\x07", b"Rar!\x1a\x07\x01", b"Rar!\x1a\x07\x02\x00"] {
    assert_true(db.identify(bytes) is None)
  }
}

///|
test "text classification scans beyond a long ASCII prefix" {
  let db = @byteoracle.builtin()
  let prefix = b"plain text line\n".repeat(4096)
  assert_eq(db.identify(prefix).unwrap().description, "ASCII text")
  assert_eq(
    db.identify(prefix + b"\xe4\xb8\xad").unwrap().description,
    "UTF-8 text",
  )
  for suffix in [b"\xff", b"\x7f", b"\x00", b"\xf0\x9f"] {
    assert_true(db.identify(prefix + suffix) is None)
  }
}
