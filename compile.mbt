///|
/// Compile a complete ruleset. Forward references are allowed.
pub fn compile(source : String) -> Engine raise RuleError {
  build(source, false)
}

///|
/// Return a new database. Errors leave the original database unchanged.
pub fn Engine::append(self : Engine, extra : String) -> Engine raise RuleError {
  build(self.source + "\n" + extra, self.text_fallback)
}

///|
fn build(source : String, text_fallback : Bool) -> Engine raise RuleError {
  let nodes : Array[Rule] = []
  let names : Map[String, Int32] = Map([])
  let roots = []
  let path : Array[Int32] = []
  let mut line = 0
  for raw in source.split("\n") {
    line += 1
    let s = raw.trim_start().trim_end(chars="\r")
    if s.is_empty() || s.has_prefix("#") {
      continue
    }
    let id = nodes.length()
    if s.has_prefix("!:") {
      if id == 0 {
        raise Invalid(line, "directive without rule")
      }
      let target = if s.has_prefix("!:strength") { path[0] } else { id - 1 }
      annotate(nodes[target], s, line)
      continue
    }
    let mut depth = 0
    while depth < s.length() && s[depth] == 62 {
      depth += 1
    }
    if depth > path.length() {
      raise Invalid(line, "missing parent")
    }
    while path.length() > depth {
      ignore(path.pop())
    }
    let rule = parse_rule(s[depth:], line)
    nodes.push(rule)
    if rule.kind is Name(label) {
      if depth != 0 || names.contains(label) {
        raise Invalid(line, "invalid or duplicate definition \{label}")
      }
      names[label] = id
    } else if depth == 0 {
      roots.push(id)
    } else {
      nodes[path[depth - 1]].children.push(id)
    }
    path.push(id)
  }
  // Resolve annotations first. The node ID is also the source order, so
  // ties do not depend on the sort implementation of a particular backend.
  let ranked = roots.filter(id => !(nodes[id].kind is Clear))
  ranked.sort_by((a, b) => {
    let order = nodes[b].score().compare(nodes[a].score())
    if order == 0 {
      a.compare(b)
    } else {
      order
    }
  })
  // Only top-level defaults observe sibling state. Other databases can
  // reuse the ranked list for both single and multiple results.
  let source_order = if roots.any(id => nodes[id].kind is Fallback) {
    Some(roots)
  } else {
    None
  }
  let engine = { source, nodes, names, source_order, ranked, text_fallback, }
  engine.validate()
  engine
}

///|
/// Remove leaves from the call/continuation graph. Cycles remain even when
/// unreachable from a public rule. No host recursion is needed.
fn Engine::validate(self : Engine) -> Unit raise RuleError {
  let parents : Array[Array[Int32]] = Array::makei(self.nodes.length(), _ => [])
  let pending = []
  let ready = []
  for i, rule in self.nodes {
    let mut count = rule.children.length()
    for child in rule.children {
      parents[child].push(i)
    }
    if rule.kind is Use(label, _) {
      guard self.names.get(label) is Some(idx) else {
        raise Invalid(rule.line, "undefined name \{label}")
      }
      parents[idx].push(i)
      count += 1
    }
    pending.push(count)
    if count == 0 {
      ready.push(i)
    }
  }
  while ready.pop() is Some(i) {
    for parent in parents[i] {
      pending[parent] -= 1
      if pending[parent] == 0 {
        ready.push(parent)
      }
    }
  }
  for i, n in pending {
    if n > 0 && self.nodes[i].kind is Use(label, _) {
      raise Invalid(self.nodes[i].line, "recursive use of \{label}")
    }
  }
}

///|
/// Scores calibrated against file -l. The test relation adjusts specificity.
fn Rule::score(self : Rule) -> Int32 {
  let width = match self.kind {
    Numeric(n) => n.size * 10
    Text(p) => {
      let len = p.bytes.length()
      match p.encoding {
        Literal(_) => len * 10
        Pascal(size, _, _) => (len + size) * 10
        Wide(_) => len * 5
        Search(_) => if len == 0 { 0 } else { len * (10 / len).max(1) }
      }
    }
    Fallback | Clear | Name(_) => return 0
    Use(_, _) => 0
  }
  let base = match self.op {
    'x' | '!' => 0
    '<' | '>' => width
    '&' | '^' => width + 10
    _ => width + 30
  }
  let adjusted = match self.factor {
    Some(('+', x)) => base + x
    Some(('-', x)) => base - x
    Some(('*', x)) => base * x
    Some(('/', x)) => base / x
    _ => base
  }
  adjusted.max(1) + (if self.message.is_empty() { 1 } else { 0 })
}
