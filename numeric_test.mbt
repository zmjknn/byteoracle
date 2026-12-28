///|
fn describe(rules : String, input : Bytes) -> String raise {
  @byteoracle.compile(rules).all(input).map(h => h.description).join("|")
}

///|
test "32-bit long ends at byte four with consistent default little endian" {
  for
    (typ, n) in [
      ("long", "0x04030201"),
      ("lelong", "0x04030201"),
      ("belong", "0x01020304"),
    ] {
    let rule = "0 \{typ} \{n} ok\n>&+0 byte x %d"
    assert_eq(describe(rule, b"\x01\x02\x03\x04\x05"), "ok 5")
    assert_eq(describe(rule, b"\x01\x02\x03"), "")
  }
  assert_eq(describe("0 short -1 ok", b"\xff\xff"), "ok")
  assert_eq(
    describe(
      "0 bequad 0x0102030405060708 ok", b"\x01\x02\x03\x04\x05\x06\x07\x08",
    ),
    "ok",
  )
  assert_eq(
    describe("0 lequad 1 ok", b"\x01\x00\x00\x00\x00\x00\x00\x00"),
    "ok",
  )
}

///|
test "signed and unsigned boundaries including 64 bits" {
  assert_eq(describe("0 byte > 0 yes", b"\x80"), "")
  assert_eq(describe("0 byte <0 %d/%u", b"\x80"), "-128/128")
  assert_eq(describe("0 ubyte > 127 %d", b"\xff"), "255")
  assert_eq(describe("0 ubyte >127 bad", b"\x7f"), "")
  assert_eq(
    describe("0 ubelong >0x7fffffff %u", b"\xff\xff\xff\xff"),
    "4294967295",
  )
  let max = b"\xff".repeat(8)
  assert_eq(
    describe("0 uquad >0x7fffffffffffffff %u", max),
    "18446744073709551615",
  )
  assert_eq(describe("0 uquad 0xffffffffffffffff %x", max), "ffffffffffffffff")
  assert_eq(describe("0 quad <0 %d", max), "-1")
  assert_eq(
    describe("0 bequad/-1 x %d", b"\x80\x00\x00\x00\x00\x00\x00\x00"),
    "-9223372036854775808",
  )
}

///|
test "mask before comparison, arithmetic, bit tests and complement" {
  assert_eq(
    describe("0 belong&0xffffff00 =0xdeadbe00 %X", b"\xde\xad\xbe\xef"),
    "DEADBE00",
  )
  for
    (modifier, result) in [
      ("&0x0f", 2),
      ("+2", 20),
      ("-3", 15),
      ("*2", 36),
      ("/4", 4),
      ("%5", 3),
      ("^3", 17),
    ] {
    assert_eq(
      describe("0 byte\{modifier} =\{result} %d", b"\x12"),
      result.to_string(),
    )
  }
  for op in ["&0x12", "^0x03", "~0xed", "!17"] {
    assert_eq(describe("0 byte \{op} match", b"\x12"), "match")
  }
  assert_eq(describe("0 byte ^0x12 no\n0 byte &3 no", b"\x12"), "")
  assert_eq(
    describe("0 byte x %c %d %u %x %X %o %% %04x", b"Z"),
    "Z 90 90 5a 5A 132 % 005a",
  )
}

///|
test "IEEE values in either order and precision formatting" {
  for
    (typ, data) in [
      ("float", b"\x00\x00\xc0\x3f"),
      ("lefloat", b"\x00\x00\xc0\x3f"),
      ("befloat", b"\x3f\xc0\x00\x00"),
      ("double", b"\x00\x00\x00\x00\x00\x00\xf8\x3f"),
      ("ledouble", b"\x00\x00\x00\x00\x00\x00\xf8\x3f"),
      ("bedouble", b"\x3f\xf8\x00\x00\x00\x00\x00\x00"),
    ] {
    assert_eq(describe("0 \{typ} 1.5 %g %f %.2f", data), "1.5 1.500000 1.50")
  }
  assert_eq(describe("0 befloat >2 %.2g", b"\x44\x7a\x00\x00"), "1e+03")
  assert_eq(describe("0 befloat x %.3f %g", b"\x3d\xcc\xcc\xcd"), "0.100 0.1")
}

///|
test "ID3 synchsafe with high bits ignored" {
  assert_eq(describe("0 id3 =130 %u", b"\x00\x00\x81\x02"), "130")
  assert_eq(describe("0 leid3 =130 %u", b"\x02\x01\x00\x00"), "130")
}

///|
test "Unix seconds as UTC including negative time and leap day" {
  for typ in ["date", "bedate", "ledate", "qdate", "leqdate", "beqdate"] {
    assert_eq(
      describe("0 \{typ} x %s", b"\x00".repeat(8)),
      "1970-01-01T00:00:00Z",
    )
    assert_eq(
      describe("0 \{typ} x %s", b"\xff".repeat(8)),
      "1969-12-31T23:59:59Z",
    )
  }
  assert_eq(
    describe("0 bedate x %s", b"\x38\xbb\x0c\x00"),
    "2000-02-29T00:00:00Z",
  )
}

///|
test "PDP-11 high word first, little-endian bytes within each word" {
  assert_eq(
    describe("0 melong 0x12345678 %x\n>&0 byte x %c", b"\x34\x12\x78\x56!"),
    "12345678 !",
  )
  assert_eq(
    describe("0 umelong >0x7fffffff %u", b"\x00\x80\x00\x00"),
    "2147483648",
  )
  assert_eq(
    describe("0 medate x %s", b"\x00\x00\x01\x00"),
    "1970-01-01T00:00:01Z",
  )
  assert_eq(describe("0 melong x truncated", b"abc"), "")
}

///|
test "integer precision excludes sign and overrides zero field padding" {
  assert_eq(describe("0 byte x [%06.3d]", b"\xfe"), "[  -002]")
  assert_eq(
    describe("0 byte x %.3u %.4x %.4X %.4o", b"\x0f"),
    "015 000f 000F 0017",
  )
  assert_eq(describe("0 byte x [%.0d][%.0x]", b"\x00"), "[][]")
}
