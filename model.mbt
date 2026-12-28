///|
/// A syntax error or unresolved reference. Lines are numbered from one.
#derive(Debug)
pub(all) suberror RuleError {
  Invalid(Int32, String)
}

///|
/// One top-level match, including annotations contributed by continuations.
#derive(Debug, Eq)
pub struct Hit {
  description : String
  mime : String?
  extensions : Array[String]
  apple : String?
  strength : Int32
  line : Int32
}

///|
/// Reusable compiled database. Each evaluation owns its cursor and output.
struct Engine {
  source : String
  nodes : Array[Rule]
  source_order : Array[Int32]?
  ranked : Array[Int32]
  names : Map[String, Int32]
  text_fallback : Bool
}

///|
priv struct Offset {
  relative : Bool
  at : Int32
  pointer : Char?
  signed : Bool
  inner_relative : Bool
  operation : Char
  delta : Int32
}

///|
#derive(Eq)
priv enum Scalar {
  Integer
  Real
  Date
  Synch
  Middle
  MiddleDate
}

///|
priv struct Number {
  kind : Scalar
  size : Int32
  big : Bool
  unsigned : Bool
  modifier : Char
  operand : Int64
  expected : Int64
  real : Double
}

///|
priv enum Encoding {
  Literal(Int32)
  Pascal(Int32, Bool, Bool)
  Wide(Bool)
  Search(Int32)
}

///|
priv struct Pattern {
  encoding : Encoding
  flags : String
  bytes : Bytes
}

///|
priv enum Test {
  Numeric(Number)
  Text(Pattern)
  Fallback
  Clear
  Name(String)
  Use(String, Bool)
}

///|
priv struct Rule {
  line : Int32
  offset : Offset
  kind : Test
  op : Char
  message : String
  formatted : Bool
  children : Array[Int32]
  mut mime : String?
  mut extensions : Array[String]
  mut apple : String?
  mut factor : (Char, Int32)?
}

///|
/// One successful data test. The byte interval is [start, end).
#derive(Debug, Eq)
pub struct Evidence {
  line : Int32
  start : Int32
  end : Int32
}

///|
/// A winning match and its supporting reads in evaluation order.
#derive(Debug, Eq)
pub struct Explanation {
  hit : Hit
  evidence : Array[Evidence]
}
