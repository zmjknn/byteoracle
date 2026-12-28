///|
fn space(n : Int32) -> Bool {
  n == 32 || (n >= 9 && n <= 13)
}

///|
/// ASCII needs just one pass and no decoded string. Non-ASCII input must
/// still pass the standard UTF-8 decoder before it can be labelled text.
fn text_description(data : Bytes) -> String? {
  if data.is_empty() {
    return None
  }
  let mut ascii = true
  for b in data {
    if (b < 32 && !space(b.to_int())) || b == 127 {
      return None
    }
    if b >= 128 {
      ascii = false
    }
  }
  if ascii {
    return Some("ASCII text")
  }
  ignore(@utf8.decode(data)) catch {
    _ => return None
  }
  Some("UTF-8 text")
}

///|
fn unit_at(data : Bytes, pos : Int32, stride : Int32, big : Bool) -> Int32 {
  if stride == 1 {
    data[pos].to_int()
  } else {
    read_word(data, pos, 2, big).to_int()
  }
}

///|
/// Compare without allocating substrings at each proposed search position.
/// Both cursors advance in code units. The returned position is in bytes.
fn compare_at(
  data : Bytes,
  pos : Int32,
  limit : Int32,
  needle : Bytes,
  stride : Int32,
  big : Bool,
  flags : String,
) -> (Int32, Int32)? {
  let optional = flags.contains_any(chars="bw")
  let compact = flags.contains_any(chars="WB")
  let lower = flags.contains("c")
  let upper = flags.contains("C")
  let mut p = pos
  let mut i = 0
  let mut cmp = 0
  while i < needle.length() {
    let expected = unit_at(needle, i, stride, big)
    if space(expected) && (optional || compact) {
      let start = i
      while i < needle.length() && space(unit_at(needle, i, stride, big)) {
        i += stride
      }
      let from = p
      while limit - p >= stride && space(unit_at(data, p, stride, big)) {
        p += stride
      }
      if !optional && p - from < i - start {
        return None
      }
      continue
    }
    guard limit - p >= stride else { return None }
    let actual = unit_at(data, p, stride, big)
    let folded = (
        (lower || upper) &&
        expected >= 65 &&
        expected <= 90 &&
        actual == expected + 32
      ) ||
      (lower && expected >= 97 && expected <= 122 && actual == expected - 32)
    if cmp == 0 && !folded {
      cmp = actual - expected
    }
    i += stride
    p += stride
  }
  if cmp == 0 && flags.contains("f") {
    if limit - p < stride && p < limit {
      return None
    }
    if p < limit {
      let next = unit_at(data, p, stride, big)
      if next != 0 && !space(next) {
        cmp = 1
      }
    }
  }
  Some((cmp, p))
}

///|
fn Pattern::read(
  self : Pattern,
  data : Bytes,
  pos : Int32,
  flip : Bool,
  op : Char,
  formatted : Bool,
) -> Value? {
  guard pos < data.length() else { return None }
  if op == '=' && self.encoding is Literal(_) && self.flags.is_empty() {
    guard data[pos:].has_prefix(self.bytes) else { return None }
    let finish = pos + self.bytes.length()
    return Some(
      value(
        finish,
        text=if formatted { @utf8.decode_lossy(self.bytes) } else { "" },
      ),
    )
  }
  if self.flags.contains("t") && text_description(data) is None {
    return None
  }
  let mut start = pos
  let mut limit = data.length()
  let mut stride = 1
  let mut big = false
  let mut needle = self.bytes
  match self.encoding {
    Pascal(size, be, includes) => {
      guard limit - start >= size else { return None }
      let n = read_word(data, start, size, be != flip) -
        (if includes { size.to_int64() } else { 0L })
      start += size
      if n < 0 || n > (limit - start).to_int64() {
        return None
      }
      limit = start + n.to_int()
    }
    Wide(be) => {
      stride = 2
      big = be != flip
      needle = @utf16.encode(
        @utf8.decode_lossy(needle),
        endianness=if big { Big } else { Little },
      )
    }
    Search(n) => limit = start + n.min(limit - start)
    Literal(width) => if op == 'x' { limit = start + width.min(limit - start) }
  }
  let mut end = start
  let mut finish = start
  if op == 'x' {
    if self.encoding is Pascal(_, _, _) {
      end = limit
    } else {
      if limit - start < stride {
        return None
      }
      while limit - end >= stride && unit_at(data, end, stride, big) != 0 {
        end += stride
      }
    }
    finish = end
  } else if self.encoding is Search(_) {
    match self.search(data, start, limit, op) {
      Some((at, next)) => {
        if op == '!' {
          return None
        }
        start = at
        end = next
        finish = next
      }
      None => {
        if op != '!' {
          return None
        }
        finish = limit
      }
    }
  } else {
    guard compare_at(data, start, limit, needle, stride, big, self.flags)
      is Some((cmp, next)) &&
      relation(cmp, op) else {
      return None
    }
    end = next
    finish = if self.encoding is Pascal(_, _, _) { limit } else { end }
  }
  let located = if self.encoding is Search(_) { Some(start) } else { None }
  if !formatted {
    return Some(value(finish, located~))
  }
  let raw = if stride == 2 {
    @utf16.decode_lossy(
      data[start:end],
      endianness=if big { Big } else { Little },
    )
  } else {
    @utf8.decode_lossy(data[start:end])
  }
  Some(
    value(
      finish,
      located~,
      text=if self.flags.contains("T") { raw.trim().to_owned() } else { raw },
    ),
  )
}

///|
/// Keep the byte window on a view, even for an unbounded literal search.
fn Pattern::search(
  self : Pattern,
  data : Bytes,
  start : Int32,
  limit : Int32,
  op : Char,
) -> (Int32, Int32)? {
  let relation_op = if op == '!' { '=' } else { op }
  if relation_op == '=' && !self.flags.contains_any(chars="cCbBwWf") {
    return data[start:limit]
      .find(self.bytes)
      .map(i => (start + i, start + i + self.bytes.length()))
  }
  for cursor in start..<limit {
    if compare_at(data, cursor, limit, self.bytes, 1, false, self.flags)
      is Some((cmp, next)) &&
      relation(cmp, relation_op) &&
      !(self.flags.contains("f") &&
      next == limit &&
      limit < data.length() &&
      data[limit] != 0 &&
      !space(data[limit].to_int())) {
      return Some((cursor, next))
    }
  }
  None
}
