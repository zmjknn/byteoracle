///|
test "nested branches have independent default state and stable parent ends" {
  let rules =
    #|# Empty lines and comments are ignored
    #|
    #|0 string HI Header
    #|>&+0 byte =2 v%d
    #|>>0 byte 0 unreachable
    #|>>>0 string HI unreachable
    #|>>0 default x \b.0
    #|>&-1 byte 73 sibling
    #|>0 default x skipped
    #|>0 clear x
    #|>0 default x first
    #|>0 default x skipped
    #|>0 clear x
    #|>0 default x second
  assert_eq(describe(rules, b"HI\x02"), "Header v2.0 sibling first second")
  assert_eq(
    describe("0 byte 65 hi\n0 default x bad\n0 clear x\n0 default x ok", b"A"),
    "hi|ok",
  )
}

///|
test "direct octal, hex and end offsets" {
  let rules = "010 byte x %c\n0xA byte x %c\n-1 byte x %c"
  assert_eq(describe(rules, b"0123456789AB"), "8|A|B")
}

///|
test "indirect widths and endianness" {
  for
    (ptr, data) in [
      (".b", b"\x01!"),
      (".B", b"\x01!"),
      (".s", b"\x02\x00!"),
      (".S", b"\x00\x02!"),
      ("", b"\x04\x00\x00\x00!"),
      (".l", b"\x04\x00\x00\x00!"),
      (".L", b"\x00\x00\x00\x04!"),
      (".q", b"\x08\x00\x00\x00\x00\x00\x00\x00!"),
      (".Q", b"\x00\x00\x00\x00\x00\x00\x00\x08!"),
      (".m", b"\x00\x00\x04\x00!"),
      (".M", b"\x00\x00\x04\x00!"),
      (".i", b"\x04\x00\x00\x00!"),
      (".I", b"\x00\x00\x00\x04!"),
      (",b+2", b"\xff!"),
      (".b-2", b"\x03!"),
    ] {
    assert_eq(describe("(0\{ptr}) byte 33 found", data), "found")
  }
  assert_eq(
    describe("0 string AB start\n>&(2.b) byte 33 end", b"AB\x01!"),
    "start end",
  )
  assert_eq(
    describe("0 string AB start\n>(&0.b) byte 33 end", b"AB\x03!"),
    "start end",
  )
}

///|
test "forward calls, translated indirect and direct offsets, nested flip" {
  let src =
    #|2 use ^outer
    #|0 name outer
    #|>0 beshort 0x1234 first
    #|>>&0 use ^inner
    #|>(4.b) byte 33 indirect
    #|0 name inner
    #|>0 beshort 0x5678 second
  assert_eq(describe(src, b"--\x34\x12\x56\x78\x05!"), "first second indirect")
  assert_eq(describe(src, b"--\x12\x34\x56\x78\x05!"), "indirect")
}

///|
test "annotations, order, append and engine isolation" {
  let source =
    #|0 string AB first
    #|!:strength * 2
    #|!:apple ABCD1234
    #|!:mime application/a
    #|!:ext a/b
    #|>2 byte =67 plus
    #|!:mime application/abc
    #|0 string AB also
    #|!:strength + 50
    #|0 string A half
    #|!:strength / 2
    #|0 string ABC low
    #|!:strength - 55
  let db = @byteoracle.compile(source)
  let hits = db.all(b"ABC")
  assert_eq(hits.map(h => h.strength), [100, 100, 20, 5])
  assert_eq(hits.map(h => h.description), ["first plus", "also", "half", "low"])
  let first = hits[0]
  assert_eq(first.mime, Some("application/abc"))
  assert_eq(first.apple, Some("ABCD1234"))
  assert_eq(first.extensions, ["a", "b"])
  first.extensions[0] = "changed"
  assert_eq(db.identify(b"AB").unwrap().extensions, ["a", "b"])
  assert_eq(db.identify(b"AB").unwrap().mime, Some("application/a"))
  let extra = db.append("0 byte x new\n!:strength + 255")
  assert_eq(extra.identify(b"ABC").unwrap().description, "new")
  assert_eq(db.identify(b"ABC").unwrap().description, "first plus")
}

///|
test "bad grammar and references reject the whole source" {
  for
    bad in [
      "oops byte x", "0x byte x", "08 byte x", "2147483648 byte x", "(3.s byte x",
      "(1.z) byte x", "(1.b++) byte x", "0 mystery x", "0 byte x\n>>1 byte x", "0 byte",
      "0 byte /1", "0 byte/0 0", "0 byte%0 x", "0 string \\xZZ", "0 string foo\\",
      "0 string/z hi", "0 search/0 a", "0 pstring/Hh x", "0 use missing", "0 name self\n>1 use self",
      "0 name a\n>0 use b\n0 name b\n>0 use a", "0 name n\n0 name n", "!:mime text/plain",
      "0 byte x\n!:strength ^ 2", "0 byte x\n!:strength / 0", "0 byte x\n!:strength + 256",
      "0 byte x\n!:unknown xyz", "0 double &1", "0 long 18446744073709551616",
    ] {
    let line = try {
      ignore(@byteoracle.compile(bad))
      0
    } catch {
      Invalid(n, _) => n
    }
    assert_true(line > 0)
  }
  let n = try {
    ignore(@byteoracle.compile("# comment\n\n0 byte x\n>>1 byte x"))
    0
  } catch {
    Invalid(n, _) => n
  }
  assert_eq(n, 4)
}

///|
test "truncation, invalid addresses and oversized length fields fail closed" {
  for
    (src, data) in [
      ("0 byte x bad", b""),
      ("0 string x bad", b""),
      ("1 byte x bad", b"A"),
      ("1 string x bad", b"A"),
      ("0 short x bad", b"A"),
      ("0 quad x bad", b"1234567"),
      ("0 double x bad", b"1234567"),
      ("0 string ABC bad", b"AB"),
      ("-3 byte x bad", b"12"),
      ("(0.b-2) byte x bad", b"\x01"),
      ("(0.l) byte x bad", b"\xff\xff\xff\xff"),
      ("(0.q+1) byte x bad", b"\xff".repeat(8)),
      ("(0,q) byte x bad", b"\xff".repeat(8)),
      ("(0.Q) byte x bad", b"\x80".repeat(8)),
      ("0 pstring/L x bad", b"\xff".repeat(8)),
      ("0 pstring/HJ x bad", b"\x00\x01"),
      ("0 pstring/L abc bad", b"\xff\xff\xff\xffabc"),
      ("0 search/32 abc bad", b"ab"),
    ] {
    assert_eq(describe(src, data), "")
  }
}

///|
test "deep continuations use an explicit stack" {
  let s = StringBuilder()
  for n in 0..<1024 {
    s.write_string(">".repeat(n) + "0 byte x\n")
  }
  s.write_string(">".repeat(1024) + "0 byte x bottom")
  assert_eq(describe(s.to_string(), b"x"), "bottom")
}

///|
test "a silent leaf is a hit, a failed container discriminator is not" {
  assert_true(@byteoracle.compile("0 byte x").identify(b"A") is Some(_))
  assert_true(
    @byteoracle.compile("0 string RIFF\n>8 string WAVE audio").identify(b"RIFF")
    is None,
  )
  assert_true(@byteoracle.compile("0 byte x").identify(b"") is None)
}

///|
test "large literal window uses byte boundaries" {
  let payload = b"a".repeat(65536) + b"mark!"
  assert_eq(describe("0 search/65540 mark ok\n>&0 byte x %c", payload), "ok !")
  assert_eq(describe("0 search/65539 mark no", payload), "")
  assert_eq(describe("0 pstring/B a\\ b no", b"\x04a  b"), "")
}

///|
test "all one-byte pointer and length values on bounded input" {
  let rule = @byteoracle.compile("(0.b) byte x %u")
  let prefixed = @byteoracle.compile("0 pstring x %s")
  for n in 0..<256 {
    let sample = Bytes::from_array([n.to_byte(), 65, 66])
    assert_eq(rule.identify(sample) is Some(_), n < 3)
    assert_eq(prefixed.identify(sample) is Some(_), n <= 2)
  }
}

///|
test "bad annotations fail on the directive line without mutating the database" {
  let db = @byteoracle.compile("0 byte x ok")
  for
    directive in [
      "mime png", "mime image/", "mime a/b/c", "mime /b", "ext zip//gz", "ext jpg/",
      "apple ABC", "apple 123456789",
    ] {
    let line = try {
      ignore(db.append("0 string abc new\n!:\{directive}"))
      0
    } catch {
      Invalid(n, _) => n
    }
    assert_eq(line, 3)
  }
  assert_eq(db.identify(b"abc").unwrap().description, "ok")
}

///|
test "scale, mask and align indirect pointers before applying the base" {
  for
    (expr, addr) in [
      ("0.b*2", 2),
      ("0/2", 8),
      ("0.b%5", 9),
      ("0.b&15", 20),
      ("0.b|4", 0),
      ("0.b^5", 1),
    ] {
    let bytes = Bytes::from_array([addr.to_byte(), 0, 0, 0, 33])
    assert_eq(describe("(\{expr}) byte 33 ok", bytes), "ok")
  }
  assert_eq(
    describe("0 string X header\n>&(1.b*2) byte 33 ok", b"X\x01-!"),
    "header ok",
  )
  assert_eq(describe("(0.l*2147483647) byte x no", b"\xff".repeat(8)), "")
  for expr in ["0.l/0", "0.l%0", "0.b*-1", "0.b++2", "0.b&"] {
    let invalid = try {
      ignore(@byteoracle.compile("(\{expr}) byte x"))
      false
    } catch {
      Invalid(_, _) => true
    }
    assert_true(invalid)
  }
}

///|
test "one-pass best match agrees with sorted continuation results" {
  let source = StringBuilder()
  for i in 0..<200 {
    source.write_string("0 ubyte >\{i} rule\{i}\n!:strength + \{i%19}\n")
  }
  source.write_string("0 default x low\n0 clear x\n0 default x reset")
  let db = @byteoracle.compile(source.to_string())
  for n in [0, 1, 18, 19, 63, 128, 200, 255] {
    let input = Bytes::from_array([n.to_byte()])
    assert_eq(db.identify(input), db.all(input).get(0))
  }
  assert_eq(db.identify(b"\xff").unwrap().description, "rule18")
  let builtin_db = @byteoracle.builtin()
  for input in [b"", b"ascii", b"ID3", b"\x00\x01"] {
    assert_eq(builtin_db.identify(input), builtin_db.all(input).get(0))
  }
}

///|
test "explain records only the winning branch and resolved byte ranges" {
  let src =
    #|0 string A weaker
    #|0 string AB outer
    #|>2 use entry
    #|>0 byte 0 ignored
    #|0 name entry
    #|>0 search/6 CD located
    #|>>&0 byte x %d
  let db = @byteoracle.compile(src)
  let report = db.explain(b"AB--CD\x07").unwrap()
  assert_eq(report.hit.description, "outer located 7")
  assert_eq(report.evidence.map(e => (e.line, e.start, e.end)), [
    (2, 0, 2),
    (6, 4, 6),
    (7, 6, 7),
  ])
  assert_true(db.explain(b"") is None)
  let builtin_db = @byteoracle.builtin()
  assert_true(builtin_db.explain(b"hello").unwrap().evidence.is_empty())
  let pe = b"MZ" + b"\x00".repeat(58) + b"\x40\x00\x00\x00PE\x00\x00"
  assert_eq(
    builtin_db.explain(pe).unwrap().evidence.map(e => (e.start, e.end)),
    [(0, 2), (64, 68)],
  )
}

///|
test "ranked lookup agrees with source-order traversal across resets, ties and use" {
  let src =
    #|0 default x before
    #|0 string A first
    #|0 clear x
    #|0 byte =65 second
    #|0 default x between
    #|0 string AB
    #|>2 byte =33 specific
    #|0 clear x
    #|0 default x after
    #|1 use tag
    #|!:strength + 80
    #|0 name tag
    #|>0 string Z named
  let db = @byteoracle.compile(src)
  for data in [b"", b"A", b"AB", b"AB!", b"AZ", b"Z", b"ZZ"] {
    let hits = db.all(data)
    assert_eq(db.identify(data), hits.get(0))
    assert_eq(db.explain(data).unwrap().hit, hits[0])
  }
  assert_eq(db.identify(b"AB").unwrap().description, "first")
  assert_eq(db.identify(b"AZ").unwrap().description, "named")
  assert_eq(db.all(b"").map(h => h.description), ["before", "between", "after"])
}

///|
test "failed silent containers leave no evidence in the winning trace" {
  let db = @byteoracle.compile(
    "0 string RIFF\n>8 string WAVE wave\n0 string RI generic",
  )
  let report = db.explain(b"RIFF----WEBP").unwrap()
  assert_eq(report.evidence.map(e => (e.line, e.start, e.end)), [(3, 0, 2)])
  let text = @byteoracle.builtin().explain(b"RIFF----????").unwrap()
  assert_eq(text.hit.line, 0)
  assert_true(text.evidence.is_empty())
}

///|
test "ranked results equal the source-order path for all byte values" {
  let rules =
    #|0 byte x base %d
    #|0 ubyte >127 high %u
    #|!:strength + 100
    #|0 byte &1 odd
    #|0 byte ^2 bit
    #|0 string \xff \bhex
    #|!:ext ff
    #|0 string/c a char %s
    #|0 search/4 AB marker
    #|0 use group
    #|0 name group
    #|>0 byte&15 5 low
    #|>&0 byte 66 tail
  let db = @byteoracle.compile(rules)
  // Suppressed by the first wildcard, but forces default-aware source order.
  let sequential = db.append("0 default x unreachable")
  for n in 0..<256 {
    let sample = Bytes::from_array([n.to_byte(), 66, 65, 66])
    let expected = sequential.all(sample)
    assert_eq(db.all(sample), expected)
    assert_eq(db.identify(sample), expected.get(0))
    assert_eq(db.explain(sample).unwrap().hit, expected[0])
  }
}

///|
test "standalone and nested rules render the same fields" {
  for
    rule in [
      "0 string ABC \\b%s!", "0 string ABC \\bstatic", "0 byte x \\b%02X", "0 byte x %%",
    ] {
    let single = @byteoracle.compile(rule + "\n!:ext bin/raw")
    let nested = @byteoracle.compile("0 byte x\n>" + rule + "\n!:ext bin/raw")
    let h = single.identify(b"ABC").unwrap()
    assert_eq(h.description, nested.identify(b"ABC").unwrap().description)
    h.extensions[0] = "modified"
    assert_eq(single.identify(b"ABC").unwrap().extensions, ["bin", "raw"])
  }
}
