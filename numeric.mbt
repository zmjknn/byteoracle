///|
/// A successful read records the exclusive end used by & offsets.
priv struct Value {
  located : Int32?
  finish : Int32
  signed : Int64
  bits : UInt64
  real : Double
  text : String
}

///|
fn value(
  finish : Int32,
  located~ : Int32? = None,
  text~ : String = "",
  signed~ : Int64 = 0L,
  bits~ : UInt64 = 0UL,
  real~ : Double = 0.0,
) -> Value {
  { finish, text, signed, bits, real, located, }
}

///|
/// Caller checks the complete width before reading.
fn read_word(
  data : Bytes,
  pos : Int32,
  size : Int32,
  big : Bool,
  synch~ : Bool = false,
) -> Int64 {
  let mut v = 0L
  for i in 0..<size {
    let b = data[pos + (if big { i } else { size - 1 - i })].to_int64()
    v = if synch { (v << 7) | (b & 127L) } else { (v << 8) | b }
  }
  v
}

///|
fn middle_endian(data : Bytes, pos : Int32) -> Int64 {
  (read_word(data, pos, 2, false) << 16) | read_word(data, pos + 2, 2, false)
}

///|
fn narrow(x : Int64, size : Int32, unsigned : Bool) -> Int64 {
  if size == 8 {
    return x
  }
  let shift = 64 - size * 8
  if unsigned {
    x & ((1L << (size * 8)) - 1L)
  } else {
    x << shift >> shift
  }
}

///|
fn Offset::resolve(
  self : Offset,
  data : Bytes,
  base : Int32,
  prev : Int32,
  flip : Bool,
) -> Int32? {
  let len = data.length()
  let anchor = if self.inner_relative || (self.pointer is None && self.relative) {
    prev
  } else if self.at < 0 {
    len
  } else {
    base
  }
  let at = anchor.to_int64() + self.at.to_int64()
  guard at >= 0 && at <= len.to_int64() else { return None }
  let pos = at.to_int()
  guard self.pointer is Some(code) else { return Some(pos) }
  let size = match code {
    'b' | 'B' => 1
    's' | 'S' => 2
    'q' | 'Q' => 8
    _ => 4
  }
  guard size <= len - pos else { return None }
  let middle = code == 'm' || code == 'M'
  let big = if middle { false } else { "BSLQI".contains_char(code) != flip }
  let synch = code == 'i' || code == 'I'
  let n = if middle {
    middle_endian(data, pos)
  } else {
    read_word(data, pos, size, big, synch~)
  }
  let ptr = narrow(n, size, !self.signed)
  // Exclude huge unsigned quads before adding any displacement.
  if size == 8 && !self.signed && ptr < 0 {
    return None
  }
  if ptr > 4294967295L || ptr < -4294967296L {
    return None
  }
  // ptr is limited to 32 magnitude bits. Combining with a nonnegative
  // 31-bit scale and a 31-bit base therefore fits in signed 64 bits.
  let operand = self.delta.to_int64()
  let adjusted = match self.operation {
    '*' => ptr * operand
    '/' => ptr / operand
    '%' => ptr % operand
    '&' => ptr & operand
    '|' => ptr | operand
    '^' => ptr ^ operand
    _ => ptr + operand
  }
  let target = adjusted + (if self.relative { prev } else { base }).to_int64()
  if target >= 0 && target < len.to_int64() {
    Some(target.to_int())
  } else {
    None
  }
}

///|
fn relation(cmp : Int32, op : Char) -> Bool {
  match op {
    'x' => true
    '!' => cmp != 0
    '>' => cmp > 0
    '<' => cmp < 0
    _ => cmp == 0
  }
}

///|
fn Number::transform(self : Number, x : Int64) -> Int64 {
  let y = self.operand
  match self.modifier {
    '&' => x & y
    '^' => x ^ y
    '+' => x + y
    '-' => x - y
    '*' => x * y
    '/' | '%' => {
      let div = self.modifier == '/'
      if self.unsigned {
        let a = x.reinterpret_as_uint64()
        let b = y.reinterpret_as_uint64()
        (if div { a / b } else { a % b }).reinterpret_as_int64()
      } else if y == -1L {
        if div {
          -x
        } else {
          0L
        }
      } else if div {
        x / y
      } else {
        x % y
      }
    }
    _ => x
  }
}

///|
fn Number::read(
  self : Number,
  data : Bytes,
  pos : Int32,
  flip : Bool,
  op : Char,
  formatted : Bool,
) -> Value? {
  let size = self.size
  guard size <= data.length() - pos else { return None }
  let finish = pos + size
  let raw = if self.kind is (Middle | MiddleDate) {
    middle_endian(data, pos)
  } else {
    read_word(data, pos, size, self.big != flip, synch=self.kind == Synch)
  }
  if self.kind == Real {
    let real = if size == 4 {
      @float.Float::reinterpret_from_int(raw.to_int()).to_double()
    } else {
      raw.reinterpret_as_double()
    }
    let ok = if real.is_nan() || self.real.is_nan() {
      op == 'x' || op == '!'
    } else {
      relation(real.compare(self.real), op)
    }
    return if ok {
      Some(
        value(finish, real~, text=if formatted { real.to_string() } else { "" }),
      )
    } else {
      None
    }
  }
  let x = narrow(
    self.transform(narrow(raw, size, self.unsigned)),
    size,
    self.unsigned,
  )
  let y = narrow(
    if op == '~' {
      self.expected.lnot()
    } else {
      self.expected
    },
    size,
    self.unsigned,
  )
  let bits = narrow(x, size, true).reinterpret_as_uint64()
  let ok = match op {
    '&' => (x & y) == y
    '^' => (x & y) != y
    _ =>
      relation(
        if self.unsigned {
          bits.compare(y.reinterpret_as_uint64())
        } else {
          x.compare(y)
        },
        op,
      )
  }
  guard ok else { return None }
  if !formatted {
    return Some(value(finish))
  }
  let text = if self.kind is (Date | MiddleDate) {
    utc(x)
  } else if self.unsigned {
    bits.to_string()
  } else {
    x.to_string()
  }
  Some(value(finish, bits~, signed=x, text~, real=x.to_double()))
}
