///|
fn pattern(
  typ : StringView,
  raw : StringView,
  line : Int32,
) -> Pattern raise RuleError {
  let parts = typ.split("/").to_array()
  let base = parts[0]
  let mut flags = ""
  let mut limit = 2147483647
  let mut bounded = false
  for i in 1..<parts.length() {
    let part = parts[i]
    if part.is_empty() {
      raise Invalid(line, "empty string modifier")
    }
    if (base == "search" || base == "string") && part[0] >= 48 && part[0] <= 57 {
      let mut end = 0
      while end < part.length() && part[end] >= 48 && part[end] <= 57 {
        end += 1
      }
      if bounded {
        raise Invalid(line, "multiple string bounds")
      }
      bounded = true
      let n = @string.parse_int(part[:end], radix=10) catch {
        _ => raise Invalid(line, "invalid string bound")
      }
      if n < 0 || (base == "search" && n == 0) {
        raise Invalid(line, "invalid search range")
      }
      if n > 0 {
        limit = n
      }
      flags += part[end:].to_owned()
    } else {
      flags += part.to_owned()
    }
  }
  let mut prefix : Char? = None
  for c in flags {
    if base == "pstring" && "BHhLl".contains_char(c) {
      if prefix is Some(_) {
        raise Invalid(line, "conflicting length prefixes")
      }
      prefix = Some(c)
    } else if !"bBcCtTwWf".contains_char(c) && !(base == "pstring" && c == 'J') {
      raise Invalid(line, "invalid string modifier \{c}")
    }
  }
  let encoding : Encoding = match base {
    "search" => Search(limit)
    "pstring" => {
      let size = match prefix {
        Some('H' | 'h') => 2
        Some('L' | 'l') => 4
        _ => 1
      }
      Pascal(
        size,
        prefix == Some('H') || prefix == Some('L'),
        flags.contains("J"),
      )
    }
    "bestring16" => Wide(true)
    "lestring16" => Wide(false)
    _ => Literal(limit)
  }
  // B is the prefix width for Pascal strings, not a whitespace flag.
  if base == "pstring" {
    flags = flags.replace_all(old="B", new="")
  }
  { encoding, flags, bytes: unescape(raw, line), }
}

///|
fn number(
  typ : StringView,
  op : Char,
  raw : StringView,
  line : Int32,
) -> Number raise RuleError {
  let unsigned = typ.has_prefix("u")
  let t = if unsigned { typ[1:] } else { typ }
  let mut i = 0
  while i < t.length() && !"&+-*/%^".contains_code_unit(t[i]) {
    i += 1
  }
  let head = t[:i]
  let be = head.has_prefix("be")
  let le = head.has_prefix("le")
  let base = if be || le { head[2:] } else { head }
  let (kind, size) : (Scalar, Int32) = match base {
    "melong" if !be && !le => (Middle, 4)
    "medate" if !be && !le => (MiddleDate, 4)
    "byte" => (Integer, 1)
    "short" => (Integer, 2)
    "long" => (Integer, 4)
    "quad" => (Integer, 8)
    "id3" => (Synch, 4)
    "float" => (Real, 4)
    "double" => (Real, 8)
    "date" => (Date, 4)
    "qdate" => (Date, 8)
    _ => raise Invalid(line, "unknown type \{typ}")
  }
  let big = be || (kind == Synch && !le)
  let modifier = t.get_char(i).unwrap_or(' ')
  let operand = if i == t.length() { 0L } else { integer(t[i + 1:], line) }
  if (modifier == '/' || modifier == '%') && operand == 0 {
    raise Invalid(line, "division by zero")
  }
  if kind == Real && (modifier != ' ' || "&^~".contains_char(op)) {
    raise Invalid(line, "invalid float operation")
  }
  let expected = if op == 'x' || kind == Real { 0L } else { integer(raw, line) }
  let real = if op != 'x' && kind == Real {
    let v = @string.parse_double(raw) catch {
      _ => raise Invalid(line, "bad floating point literal")
    }
    if size == 4 {
      @float.Float::from_double(v).to_double()
    } else {
      v
    }
  } else {
    0.0
  }
  { kind, size, big, unsigned, modifier, operand, expected, real, }
}

///|
fn parse_rule(s : StringView, line : Int32) -> Rule raise RuleError {
  let (off, tail) = field(s)
  let (typ, rest) = field(tail)
  let (token, msg) = field(rest)
  if token.is_empty() {
    raise Invalid(line, "missing test")
  }
  let offset = parse_offset(off, line)
  let mut op = '='
  let mut message = msg
  let kind : Test = match typ {
    "clear" | "default" => {
      if token != "x" {
        raise Invalid(line, "expected x")
      }
      if typ == "clear" {
        Clear
      } else {
        Fallback
      }
    }
    "name" | "use" => {
      let flip = token.has_prefix("^") || token.has_prefix("\\^")
      let name = if token.has_prefix("\\^") {
        token[2:]
      } else if flip {
        token[1:]
      } else {
        token
      }
      if name.is_empty() || (typ == "name" && flip) {
        raise Invalid(line, "invalid name")
      }
      if typ == "name" {
        Name(name.to_owned())
      } else {
        Use(name.to_owned(), flip)
      }
    }
    _ => {
      let base = field_type(typ)
      let text = base
        is ("string" | "pstring" | "search" | "bestring16" | "lestring16")
      let operators = if text { "=!<>" } else { "=!<>&^~" }
      let mut raw = token
      if token == "x" {
        op = 'x'
        raw = ""
      } else if token.get_char(0) is Some(c) && operators.contains_char(c) {
        op = c
        raw = token[1:]
        if raw.is_empty() {
          let (value, tail) = field(msg)
          raw = value
          message = tail
        }
        if raw.is_empty() {
          raise Invalid(line, "missing operand")
        }
      }
      if text {
        Text(pattern(typ, raw, line))
      } else {
        Numeric(number(typ, op, raw, line))
      }
    }
  }
  {
    offset,
    kind,
    op,
    message: message.to_owned(),
    formatted: message.contains("%"),
    line,
    children: [],
    mime: None,
    extensions: [],
    apple: None,
    factor: None,
  }
}

///|
fn field_type(typ : StringView) -> StringView {
  match typ.split_once("/") {
    Some((base, _)) => base
    _ => typ
  }
}

///|
fn annotate(rule : Rule, s : StringView, line : Int32) -> Unit raise RuleError {
  let (key, arg) = field(s)
  let arg = arg.trim_end()
  if arg.is_empty() {
    raise Invalid(line, "missing metadata")
  }
  match key {
    "!:mime" => {
      guard arg.split_once("/") is Some((major, minor)) &&
        !major.is_empty() &&
        !minor.is_empty() &&
        !minor.contains("/") &&
        !arg.contains_any(chars=" \t") else {
        raise Invalid(line, "expected a MIME type/subtype")
      }
      rule.mime = Some(arg.to_owned())
    }
    "!:ext" => {
      let extensions = arg.split("/").map(x => x.to_owned()).to_array()
      if extensions.any(x => x.is_empty() || x.contains_any(chars=" \t")) {
        raise Invalid(line, "invalid extension list")
      }
      rule.extensions = extensions
    }
    "!:apple" => {
      if @utf8.encode(arg).length() != 8 {
        raise Invalid(line, "expected eight Apple creator/type bytes")
      }
      rule.apple = Some(arg.to_owned())
    }
    "!:strength" => {
      guard arg.get_char(0) is Some(c) && "+-*/".contains_char(c) else {
        raise Invalid(line, "invalid strength operator")
      }
      let n = position(arg[1:].trim_start(), line)
      if n < 0 || n > 255 || (c == '/' && n == 0) {
        raise Invalid(line, "invalid strength value")
      }
      rule.factor = Some((c, n))
    }
    _ => raise Invalid(line, "unknown directive \{key}")
  }
}
