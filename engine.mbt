///|
/// One sibling list. Each call creates its own offset base and default state.
priv struct Frame {
  ids : Array[Int32]
  base : Int32
  prev : Int32
  flip : Bool
  caller : Rule?
  mut next : Int32
  mut matched : Bool
  mut any : Bool
  mut finish : Int32
}

///|
fn frame(
  ids : Array[Int32],
  base : Int32,
  prev : Int32,
  flip : Bool,
  caller~ : Rule? = None,
) -> Frame {
  {
    ids,
    base,
    prev,
    flip,
    caller,
    next: 0,
    matched: false,
    any: false,
    finish: prev,
  }
}

///|
priv struct Output {
  message : StringBuilder
  mut leaf : Bool
  mut mime : String?
  mut extensions : Array[String]
  mut apple : String?
}

///|
fn Rule::description(self : Rule, v : Value) -> String {
  let msg = if self.message.has_prefix("\\b") {
    self.message[2:].to_owned()
  } else {
    self.message
  }
  if self.formatted {
    render(msg, v)
  } else {
    msg
  }
}

///|
fn Output::emit(self : Output, rule : Rule, v : Value) -> Unit {
  if rule.children.is_empty() && !(rule.kind is Clear) {
    self.leaf = true
  }
  if rule.mime is Some(_) {
    self.mime = rule.mime
  }
  if rule.apple is Some(_) {
    self.apple = rule.apple
  }
  if !rule.extensions.is_empty() {
    self.extensions = rule.extensions.copy()
  }
  if rule.message.is_empty() {
    return
  }
  let msg = rule.description(v)
  if msg.is_empty() {
    return
  }
  if !self.message.is_empty() && !rule.message.has_prefix("\\b") {
    self.message.write_char(' ')
  }
  self.message.write_string(msg)
}

///|
fn accept(
  stack : Array[Frame],
  f : Frame,
  out : Output,
  r : Rule,
  v : Value,
) -> Unit {
  if r.kind is Clear {
    f.matched = false
  } else {
    f.matched = true
    f.any = true
    f.finish = v.finish
  }
  out.emit(r, v)
  if !r.children.is_empty() {
    stack.push(frame(r.children, f.base, v.finish, f.flip))
  }
}

///|
/// Test one data field before allocating continuation or output state.
fn Rule::probe(
  self : Rule,
  data : Bytes,
  pos : Int32,
  flip : Bool,
  trace : Array[Evidence]?,
) -> Value? {
  let result = match self.kind {
    Numeric(n) => n.read(data, pos, flip, self.op, self.formatted)
    Text(p) => p.read(data, pos, flip, self.op, self.formatted)
    Fallback | Clear => return Some(value(pos))
    Name(_) | Use(_, _) => return None
  }
  if result is Some(v) && trace is Some(steps) {
    steps.push({
      line: self.line,
      start: v.located.unwrap_or(pos),
      end: v.finish,
    })
  }
  result
}

///|
/// Iterative depth-first traversal keeps deep continuation trees off the
/// host stack. A named group returns to the caller before its continuations.
fn Engine::evaluate(
  self : Engine,
  root : Int32,
  data : Bytes,
  trace~ : Array[Evidence]? = None,
) -> Hit? {
  let rule = self.nodes[root]
  // A top-level use needs the same return frame as a nested call.
  let initial = if rule.kind is Use(_, _) {
    None
  } else {
    guard rule.offset.resolve(data, 0, 0, false) is Some(pos) else {
      return None
    }
    guard rule.probe(data, pos, false, trace) is Some(v) else { return None }
    if rule.children.is_empty() {
      return Some({
        description: rule.description(v),
        mime: rule.mime,
        extensions: rule.extensions.copy(),
        apple: rule.apple,
        strength: rule.score(),
        line: rule.line,
      })
    }
    Some(v)
  }
  let first = frame([root], 0, 0, false)
  let stack = [first]
  let out : Output = {
    message: StringBuilder(),
    leaf: false,
    mime: None,
    extensions: [],
    apple: None,
  }
  if initial is Some(v) {
    first.next = 1
    accept(stack, first, out, rule, v)
  }
  while !stack.is_empty() {
    let f = stack[stack.length() - 1]
    if f.next == f.ids.length() {
      ignore(stack.pop())
      if f.caller is Some(call) && f.any {
        accept(stack, stack[stack.length() - 1], out, call, value(f.finish))
      }
      continue
    }
    let r = self.nodes[f.ids[f.next]]
    f.next += 1
    if r.kind is Fallback && f.matched {
      continue
    }
    guard r.offset.resolve(data, f.base, f.prev, f.flip) is Some(pos) else {
      continue
    }
    if r.kind is Use(label, invert) {
      let idx = self.names[label]
      stack.push(
        frame(
          self.nodes[idx].children,
          pos,
          pos,
          f.flip != invert,
          caller=Some(r),
        ),
      )
      continue
    }
    if r.probe(data, pos, f.flip, trace) is Some(v) {
      accept(stack, f, out, r, v)
    }
  }
  guard first.any &&
    (
      out.leaf ||
      !out.message.is_empty() ||
      out.mime is Some(_) ||
      out.apple is Some(_) ||
      !out.extensions.is_empty()
    ) else {
    return None
  }
  Some({
    description: out.message.to_string(),
    mime: out.mime,
    extensions: out.extensions,
    apple: out.apple,
    strength: rule.score(),
    line: rule.line,
  })
}

///|
/// The fallback is shared by all lookup modes and only runs after a miss.
fn Engine::fallback(self : Engine, data : Bytes) -> Hit? {
  guard self.text_fallback && text_description(data) is Some(description) else {
    return None
  }
  Some({
    description,
    mime: Some("text/plain"),
    extensions: ["txt"],
    apple: None,
    strength: 1,
    line: 0,
  })
}

///|
/// All reported top-level matches, descending by strength, then source order.
pub fn Engine::all(self : Engine, data : Bytes) -> Array[Hit] {
  let hits : Array[Hit] = []
  if self.source_order is Some(roots) {
    // A clear can enable another default, so more than one default can
    // be present in the complete result.
    let mut matched = false
    for root in roots {
      let rule = self.nodes[root]
      if rule.kind is Clear {
        matched = false
        continue
      }
      if rule.kind is Fallback && matched {
        continue
      }
      if self.evaluate(root, data) is Some(hit) {
        matched = true
        hits.push(hit)
      }
    }
    hits.sort_by((a, b) => {
      if a.strength == b.strength {
        a.line.compare(b.line)
      } else {
        b.strength.compare(a.strength)
      }
    })
  } else {
    for root in self.ranked {
      if self.evaluate(root, data) is Some(hit) {
        hits.push(hit)
      }
    }
  }
  if hits.is_empty() && self.fallback(data) is Some(hit) {
    hits.push(hit)
  }
  hits
}

///|
/// Ordinary roots have positive scores and never depend on previous roots.
/// A default scores zero, so it can only win if every ordinary root failed.
/// In that case the first successful default in source order is eligible.
/// Nested continuations always keep their original sibling order.
fn Engine::best(self : Engine, data : Bytes, trace : Array[Evidence]?) -> Hit? {
  for root in self.ranked {
    if self.evaluate(root, data, trace~) is Some(hit) {
      return Some(hit)
    }
    // A silent container may match but fail its inner discriminator.
    if trace is Some(steps) {
      steps.clear()
    }
  }
  self.fallback(data)
}

///|
/// The strongest reported match, or None when no rule applies.
pub fn Engine::identify(self : Engine, data : Bytes) -> Hit? {
  self.best(data, None)
}

///|
/// Explain the best hit, preserving only the successful branch's reads.
pub fn Engine::explain(self : Engine, data : Bytes) -> Explanation? {
  let evidence = []
  guard self.best(data, Some(evidence)) is Some(hit) else { return None }
  Some({ hit, evidence, })
}
