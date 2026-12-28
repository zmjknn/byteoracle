///|
fn pad(s : String, width : Int32, zero : Bool) -> String {
  let missing = width - s.length()
  if missing <= 0 {
    return s
  }
  if !zero {
    return " ".repeat(missing) + s
  }
  let zeros = "0".repeat(missing)
  if s.has_prefix("-") {
    "-" + zeros + s[1:].to_owned()
  } else {
    zeros + s
  }
}

///|
/// Split Unix days into Gregorian 400-year cycles starting in March.
/// This avoids host time zones, OS date limits and negative remainders.
fn utc(seconds : Int64) -> String {
  let rem = ((seconds % 86400L + 86400L) % 86400L).to_int()
  let days = seconds / 86400L +
    (if seconds % 86400L < 0 { -1L } else { 0L }) +
    719468L
  let d = ((days % 146097L + 146097L) % 146097L).to_int()
  let era = (days - d.to_int64()) / 146097L
  let y = (d - d / 1460 + d / 36524 - d / 146096) / 365
  let day = d - (365 * y + y / 4 - y / 100)
  let m = (5 * day + 2) / 153
  let year = era * 400L + y.to_int64() + (if m >= 10 { 1L } else { 0L })
  let two = (n : Int32) => pad(n.to_string(), 2, true)
  let month = two(if m >= 10 { m - 9 } else { m + 3 })
  let date = two(day - (153 * m + 2) / 5 + 1)
  let yr = pad(year.to_string(), if year < 0 { 5 } else { 4 }, true)
  "\{yr}-\{month}-\{date}T\{two(rem/3600)}:\{two(rem/60%60)}:\{two(rem%60)}Z"
}

///|
/// Place a decimal point in the shortest round-trip representation. Round
/// before choosing fixed vs scientific notation for %g.
fn decimal(v : Double, general : Bool, precision : Int32) -> String {
  if !v.is_finite() {
    return v.to_string().to_lower()
  }
  let sign = if v.reinterpret_as_int64() < 0 { "-" } else { "" }
  let repr = v.abs().to_string().to_lower()
  let (body, exponent) = match repr.split_once("e") {
    Some((a, b)) => (a.to_owned(), @string.parse_int(b) catch { _ => 0 })
    None => (repr, 0)
  }
  let mut point = (match body.split_once(".") {
      Some((a, _)) => a.length()
      None => body.length()
    }) +
    exponent
  let raw = body.replace_all(old=".", new="")
  let mut first = 0
  while first < raw.length() && raw[first] == 48 {
    first += 1
  }
  point -= first
  let p = if general { precision.max(1) } else { precision }
  let keep = if general { p } else { point + p }
  let mut digits = raw[first:].to_owned()
  if digits.is_empty() || keep < 0 {
    digits = "0"
    point = 1
  } else if keep < digits.length() {
    let round = digits[keep] > 53 ||
      (
        digits[keep] == 53 &&
        (
          (keep > 0 && digits[keep - 1].to_int() % 2 == 1) ||
          !digits[keep + 1:].trim(chars="0").is_empty()
        )
      )
    digits = digits[:keep].to_owned()
    if round {
      let mut j = keep
      while j > 0 && digits[j - 1] == 57 {
        j -= 1
      }
      if j == 0 {
        digits = "1"
        point += 1
      } else {
        digits = digits[:j - 1].to_owned() +
          (digits[j - 1].to_int() - 47).to_string()
      }
    } else if keep == 0 {
      digits = "0"
      point = 1
    }
  }
  let mut suffix = ""
  if general && (point - 1 < -4 || point - 1 >= p) {
    let e = point - 1
    suffix = (if e < 0 { "e-" } else { "e+" }) +
      pad(e.abs().to_string(), 2, true)
    point = 1
  }
  if point <= 0 {
    digits = "0".repeat(1 - point) + digits
    point = 1
  }
  let need = point + (if general { 0 } else { p })
  if digits.length() < need {
    digits += "0".repeat(need - digits.length())
  }
  let fraction = if general {
    digits[point:].trim_end(chars="0")
  } else {
    digits[point:]
  }
  sign +
  digits[:point].to_owned() +
  (if fraction.is_empty() { "" } else { "." + fraction.to_owned() }) +
  suffix
}

///|
// Limit %s by UTF-8 byte count without returning a partial code point.
fn text_prefix(s : String, limit : Int32) -> String {
  let out = StringBuilder()
  let mut left = limit
  for c in s {
    let n = c.to_int()
    left -= if n < 128 {
      1
    } else if n < 2048 {
      2
    } else if n < 65536 {
      3
    } else {
      4
    }
    if left < 0 {
      break
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
fn render(message : String, v : Value) -> String {
  if !message.contains("%") {
    return message
  }
  let out = StringBuilder()
  let a = message.to_array()
  let mut i = 0
  while i < a.length() {
    let c = a[i]
    i += 1
    if c != '%' {
      out.write_char(c)
      continue
    }
    let start = i
    let zero = i < a.length() && a[i] == '0'
    let mut width = 0
    while i < a.length() && digit(a[i]) < 10 {
      width = (width * 10 + digit(a[i])).min(4096)
      i += 1
    }
    let mut precision = 6
    let precise = i < a.length() && a[i] == '.'
    if precise {
      i += 1
      precision = 0
      while i < a.length() && digit(a[i]) < 10 {
        precision = (precision * 10 + digit(a[i])).min(128)
        i += 1
      }
    }
    while i < a.length() && "hlz".contains_char(a[i]) {
      i += 1
    }
    if i >= a.length() || !"%sdiuxXocfg".contains_char(a[i]) {
      out.write_char('%')
      i = start
      continue
    }
    let s = match a[i] {
      '%' => "%"
      's' => if precise { text_prefix(v.text, precision) } else { v.text }
      'd' | 'i' => v.signed.to_string()
      'u' => v.bits.to_string()
      'o' => v.bits.to_string(radix=8)
      'x' => v.bits.to_string(radix=16)
      'X' => v.bits.to_string(radix=16).to_upper()
      'c' => String::from_array([v.bits.to_byte().to_char()])
      _ => decimal(v.real, a[i] == 'g', precision)
    }
    if precise && "diuxXo".contains_char(a[i]) {
      let digits = if precision == 0 && s == "0" {
        ""
      } else {
        pad(s, precision + (if s.has_prefix("-") { 1 } else { 0 }), true)
      }
      out.write_string(pad(digits, width, false))
    } else {
      out.write_string(pad(s, width, zero))
    }
    i += 1
  }
  out.to_string()
}
