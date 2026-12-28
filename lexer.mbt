///|
/// Split only unescaped columns. The message remains untouched.
fn field(input : StringView) -> (StringView, StringView) {
  let s = input.trim_start()
  let mut i = 0
  while i < s.length() {
    if s[i] == 32 || s[i] == 9 {
      break
    }
    if s[i] == 92 && i + 1 < s.length() {
      i += 1
    }
    i += 1
  }
  (s[:i], s[i:].trim_start())
}

///|
fn digit(c : Char) -> Int32 {
  match c {
    '0'..<='9' => c.to_int() - 48
    'A'..<='F' => c.to_int() - 55
    'a'..<='f' => c.to_int() - 87
    _ => 99
  }
}

///|
fn unescape(s : StringView, line : Int32) -> Bytes raise RuleError {
  let chars = s.to_array()
  let out = @buffer.Buffer()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    i += 1
    if c != '\\' {
      out.write_char_utf8(c)
      continue
    }
    guard i < chars.length() else { raise Invalid(line, "dangling escape") }
    let code = chars[i]
    i += 1
    match code {
      'x' | '0'..<='7' => {
        let hex = code == 'x'
        let radix = if hex { 16 } else { 8 }
        let mut v = if hex { 0 } else { digit(code) }
        let start = i
        while i < chars.length() && i - start < 2 && digit(chars[i]) < radix {
          v = v * radix + digit(chars[i])
          i += 1
        }
        if (hex && i == start) || v > 255 {
          raise Invalid(line, "invalid byte escape")
        }
        out.write_byte(v.to_byte())
      }
      'n' => out.write_byte(10)
      'r' => out.write_byte(13)
      't' => out.write_byte(9)
      'a' => out.write_byte(7)
      'b' => out.write_byte(8)
      'v' => out.write_byte(11)
      'f' => out.write_byte(12)
      _ => out.write_char_utf8(code)
    }
  }
  out.to_bytes()
}

///|
/// Preserve the complete 64-bit bit pattern, including unsigned literals.
fn integer(s : StringView, line : Int32) -> Int64 raise RuleError {
  let neg = s.has_prefix("-")
  let body = if neg || s.has_prefix("+") { s[1:] } else { s }
  let hex = body.has_prefix("0x") || body.has_prefix("0X")
  let radix = if hex { 16 } else if body.has_prefix("0") { 8 } else { 10 }
  let digits = if hex { body[2:] } else { body }
  if digits.is_empty() || digits.iter().any(c => digit(c) >= radix) {
    raise Invalid(line, "invalid integer \{s}")
  }
  let n = @string.parse_uint64(digits, radix~) catch {
    _ => raise Invalid(line, "integer out of range")
  }
  if neg && n > 0x8000000000000000UL {
    raise Invalid(line, "integer underflow")
  }
  if neg {
    -n.reinterpret_as_int64()
  } else {
    n.reinterpret_as_int64()
  }
}

///|
fn position(s : StringView, line : Int32) -> Int32 raise RuleError {
  let n = integer(s, line)
  if n < -2147483648L || n > 2147483647L || (n < 0 && !s.has_prefix("-")) {
    raise Invalid(line, "offset out of range")
  }
  n.to_int()
}

///|
fn parse_offset(token : StringView, line : Int32) -> Offset raise RuleError {
  let relative = token.has_prefix("&")
  let s = if relative { token[1:] } else { token }
  if !s.has_prefix("(") {
    return {
      relative,
      at: position(s, line),
      pointer: None,
      signed: false,
      inner_relative: false,
      operation: '+',
      delta: 0,
    }
  }
  guard s.has_suffix(")") else {
    raise Invalid(line, "missing closing parenthesis")
  }
  let body = s[1:s.length() - 1]
  let inner_relative = body.has_prefix("&")
  let from = if inner_relative { 1 } else { 0 }
  let mut i = from
  if body.get(i) == Some(45) || body.get(i) == Some(43) {
    i += 1
  }
  while i < body.length() && !".,+-*/%&|^".contains_code_unit(body[i]) {
    i += 1
  }
  let at = position(body[from:i], line)
  let signed = body.get(i) == Some(44)
  let mut code = 'l'
  if signed || body.get(i) == Some(46) {
    guard body.get_char(i + 1) is Some(c) && "bBsSlLqQmMiI".contains_char(c) else {
      raise Invalid(line, "invalid pointer type")
    }
    code = c
    i += 2
  }
  let operation = body.get_char(i).unwrap_or('+')
  if !"+-*/%&|^".contains_char(operation) {
    raise Invalid(line, "invalid pointer operation")
  }
  let delta = if i == body.length() {
    0
  } else if operation == '-' {
    position(body[i:], line)
  } else {
    let operand = body[i + 1:]
    if operand.has_prefix("+") || operand.has_prefix("-") {
      raise Invalid(line, "invalid pointer operand")
    }
    position(operand, line)
  }
  if (operation == '/' || operation == '%') && delta == 0 {
    raise Invalid(line, "zero pointer divisor")
  }
  {
    relative,
    at,
    pointer: Some(code),
    signed,
    inner_relative,
    operation,
    delta,
  }
}
