///|
test "C escapes are decoded only after tokenization" {
  let src =
    #|0 string \x89PNG\0\012\377\r\t\\\ \=\< ok
  assert_eq(describe(src, b"\x89PNG\x00\n\xff\r\t\\ =<"), "ok")
  assert_eq(describe("0 string \\=foo yes", b"=foo"), "yes")
  assert_eq(describe("0 string \\<html yes", b"<html"), "yes")
  assert_eq(describe("0 string =x yes", b"x"), "yes")
  assert_eq(describe("0 string !z not-z", b"a"), "not-z")
  assert_eq(describe("0 string >a gt\n0 string <c lt", b"b"), "gt|lt")
}

///|
test "case folding, optional and compact whitespace and trim" {
  assert_eq(describe("0 string/c HeLLo %s", b"hEllO"), "hEllO")
  assert_eq(describe("0 string/C ABC yes", b"abc"), "yes")
  assert_eq(describe("0 string/C abc no", b"ABC"), "")
  for flag in ["b", "w"] {
    assert_eq(describe("0 string/\{flag} A\\ B yes", b"AB"), "yes")
  }
  for flag in ["W", "B"] {
    let rule = "0 string/\{flag} A\\ B yes\n>&0 byte x %c"
    assert_eq(describe(rule, b"A \t  B!"), "yes !")
    assert_eq(describe(rule, b"AB!"), "")
  }
  assert_eq(describe("0 string/T x [%s]", b" \tYes \r\n\x00"), "[Yes]")
  assert_eq(describe("0 string/t ok text", b"ok\x00"), "")
  assert_eq(describe("0 string/t ok text", b"ok\n"), "text")
}

///|
test "search has a byte window and updates parent end" {
  let rule = "1 search/5/c abc %s\n>&0 byte x %c"
  assert_eq(describe(rule, b"-12AbC!"), "AbC !")
  assert_eq(describe(rule, b"-123AbC!"), "")
  assert_eq(describe("0 search/2 abc no", b"abc"), "")
  assert_eq(describe("0 search !abc absent", b"xyz"), "absent")
  assert_eq(describe("0 search abc yes", b"xyzabc"), "yes")
  assert_eq(describe("0 string x %s\n>&0 byte x %d", b"hello\x00!"), "hello 0")
}

///|
test "bounded Pascal fields and prefixes including their own length" {
  for
    (suffix, prefix) in [
      ("", b"\x03"),
      ("/B", b"\x03"),
      ("/H", b"\x00\x03"),
      ("/h", b"\x03\x00"),
      ("/L", b"\x00\x00\x00\x03"),
      ("/l", b"\x03\x00\x00\x00"),
      ("/J", b"\x04"),
      ("/HJ", b"\x00\x05"),
      ("/l/J", b"\x07\x00\x00\x00"),
    ] {
    let rule = "0 pstring\{suffix} x %s\n>&0 byte x %c"
    assert_eq(describe(rule, prefix + b"ABC!"), "ABC !")
    assert_eq(describe(rule, prefix + b"AB"), "")
    assert_eq(
      describe("0 pstring\{suffix} ABC match", prefix + b"ABC"),
      "match",
    )
  }
}

///|
test "UTF-16 both orders, surrogate pair, aligned end" {
  let le = b"\x2d\x4e\x3d\xd8\x00\xde"
  let be = b"\x4e\x2d\xd8\x3d\xde\x00"
  for (typ, data) in [("lestring16", le), ("bestring16", be)] {
    assert_eq(
      describe("0 \{typ} 中😀 %s\n>&0 byte x %c", data + b"!"),
      "中😀 !",
    )
    assert_eq(describe("0 \{typ} x %s", data + b"\x00\x00"), "中😀")
    assert_eq(describe("0 \{typ} x no", b"\x00"), "")
  }
}

///|
test "string width limits wildcard reads while literal tests keep their full pattern" {
  assert_eq(describe("1 string/3 x %s\n>&0 byte x %c", b"-abcdef"), "abc d")
  assert_eq(describe("0 string/0 x %s", b"abcd\x00rest"), "abcd")
  assert_eq(describe("0 string/4T x [%s]", b" a  b"), "[a]")
  assert_eq(describe("0 string/2 abc ok", b"abd"), "")
  assert_eq(describe("0 search/08 abc ok", b"12345abc"), "ok")
  for t in ["string/8/3", "search/12/3", "string/2147483648"] {
    let bad = try {
      ignore(@byteoracle.compile("0 \{t} x"))
      false
    } catch {
      Invalid(_, _) => true
    }
    assert_true(bad)
  }
}

///|
/// file 5.48 accepts an exact token or whitespace after it, not punctuation.
test "full-word modifier checks the end without consuming the delimiter" {
  for suffix in [b"", b" ", b"\x00", b"\n"] {
    assert_eq(describe("0 string/f cat yes", b"cat" + suffix), "yes")
  }
  for suffix in [b"!", b"s", b"_", b"3", b"."] {
    assert_eq(describe("0 string/f cat yes", b"cat" + suffix), "")
  }
  assert_eq(
    describe("0 search/8/cf cat %s\n>&0 byte x %d", b"cats CAT\t"),
    "CAT 9",
  )
  assert_eq(describe("0 search/3/f cat no", b"cats"), "")
  assert_eq(describe("0 pstring/f cat yes", b"\x03cats"), "yes")
  assert_eq(describe("0 bestring16/f cat no", b"\x00c\x00a\x00t\x00s"), "")
}

///|
test "string precision clips the message at a UTF-8 boundary, not the cursor" {
  assert_eq(
    describe(
      "0 string x [%.2s][%.3s][%.6s][%.7s]\n>&0 byte x %d", b"\xe4\xb8\xad\xf0\x9f\x98\x80x\x00",
    ),
    "[][中][中][中😀] 0",
  )
}
