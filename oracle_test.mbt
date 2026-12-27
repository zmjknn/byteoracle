///|
/// Checked with file 5.48 -m and --mime-type -m, using the exact bytes below.
test "file 5.48 descriptions and MIME" {
  let rules =
    #|0 string AX Alpha
    #|!:mime application/x-alpha
    #|>&0 byte x \b.%d
    #|>>(3.b+1) string OK pointer
    #|>2 ubyte&0x0f =3 masked
    #|>0 default x wrong
    #|>0 clear x
    #|>0 default x fallback
    #|0 string BX Beta
    #|!:mime application/x-beta
    #|>2 search/12 MARK found
    #|>>&0 byte x \b:%d
    #|0 name item
    #|>0 beshort 0x1234 item
    #|0 string CX Gamma
    #|!:mime application/x-gamma
    #|>2 use item
    #|0 string EX Delta
    #|!:mime application/x-delta
    #|>2 use \^item
    #|0 string DX weak
    #|!:mime application/x-weak
    #|0 string D strong
    #|!:strength + 60
    #|!:mime application/x-strong
  let db = @byteoracle.compile(rules)
  for
    (data, description, mime) in [
      (
        b"AX\x03\x05\x00\x00OK\x00\x00\x00\x00", "Alpha.3 pointer masked fallback",
        "application/x-alpha",
      ),
      (
        b"BX--MARK\x07\x00\x00\x00\x00\x00\x00\x00", "Beta found:7", "application/x-beta",
      ),
      (
        b"CX\x12\x34\x34\x12\x00\x00\x00\x00", "Gamma item", "application/x-gamma",
      ),
      (b"DX\x00\x00\x00\x00\x00\x00", "strong", "application/x-strong"),
      (
        b"EX\x34\x12\x00\x00\x00\x00\x00\x00", "Delta item", "application/x-delta",
      ),
    ] {
    let hit = db.identify(data).unwrap()
    assert_eq(hit.description, description)
    assert_eq(hit.mime, Some(mime))
  }
  let hits = db.all(b"DX")
  assert_eq(hits.map(h => h.strength), [100, 50])
}
