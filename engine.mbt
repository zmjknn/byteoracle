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
  let tight = rule.message.has_prefix("\\b")
  let msg = render(
    if tight {
      rule.message[2:].to_owned()
    } else {
      rule.message
    },
    v,
  )
  if msg.is_empty() {
    return
  }
  if !tight && !self.message.is_empty() {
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
/// Iterative depth-first traversal keeps deep continuation trees off the
/// host stack. A named group returns to the caller before its continuations.
fn Engine::evaluate(
  self : Engine,
  root : Int32,
  data : Bytes,
  trace~ : Array[Evidence]? = None,
) -> Hit? {
  let first = frame([root], 0, 0, false)
  let stack = [first]
  let out : Output = {
    message: StringBuilder(),
    leaf: false,
    mime: None,
    extensions: [],
    apple: None,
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
    let result = match r.kind {
      Name(_) => None
      Use(label, invert) => {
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
      Fallback | Clear => Some(value(pos))
      Numeric(n) => n.read(data, pos, f.flip, r.op)
      Text(p) => p.read(data, pos, f.flip, r.op)
    }
    if result is Some(v) {
      if trace is Some(steps) && r.kind is (Numeric(_) | Text(_)) {
        steps.push({
          line: r.line,
          start: v.located.unwrap_or(pos),
          end: v.finish,
        })
      }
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
  let rule = self.nodes[root]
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
/// Iterate in source order so clear/default retain their sibling semantics.
fn Engine::visit(self : Engine, data : Bytes, emit : (Hit) -> Unit) -> Unit {
  let mut reported = false
  let mut matched = false
  for root in self.roots {
    let r = self.nodes[root]
    if r.kind is Clear {
      matched = false
      continue
    }
    if r.kind is Fallback && matched {
      continue
    }
    if self.evaluate(root, data) is Some(hit) {
      matched = true
      reported = true
      emit(hit)
    }
  }
  if self.text_fallback && !reported && plain_text(data) {
    let ascii = data.iter().all(b => b < 128)
    emit({
      description: if ascii {
        "ASCII text"
      } else {
        "UTF-8 text"
      },
      mime: Some("text/plain"),
      extensions: ["txt"],
      apple: None,
      strength: 1,
      line: 0,
    })
  }
}

///|
/// All reported top-level matches, descending by strength, then source order.
pub fn Engine::all(self : Engine, data : Bytes) -> Array[Hit] {
  let hits = []
  self.visit(data, h => hits.push(h))
  hits.sort_by((a, b) => {
    if a.strength == b.strength {
      a.line.compare(b.line)
    } else {
      b.strength.compare(a.strength)
    }
  })
  hits
}

///|
/// The strongest reported match, or None when no rule applies.
pub fn Engine::identify(self : Engine, data : Bytes) -> Hit? {
  let mut best : Hit? = None
  self.visit(data, hit => {
    if best is Some(prev) && prev.strength >= hit.strength {
      return
    }
    best = Some(hit)
  })
  best
}

///|
/// Explain the best hit by replaying only the winning rule with tracing.
/// Text fallback and control instructions have no byte tests to report.
pub fn Engine::explain(self : Engine, data : Bytes) -> Explanation? {
  guard self.identify(data) is Some(hit) else { return None }
  let evidence = []
  if hit.line != 0 {
    for root in self.roots {
      if self.nodes[root].line == hit.line {
        ignore(self.evaluate(root, data, trace=Some(evidence)))
        break
      }
    }
  }
  Some({ hit, evidence, })
}
