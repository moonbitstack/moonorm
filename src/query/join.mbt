///|
/// A single JOIN clause: its keyword (`JOIN` / `LEFT JOIN` / ...), the joined source,
/// and either a raw `ON` predicate or a `USING` column list.
struct JoinClause {
  kind : String
  src : Source
  on : String
  using_ : Array[String]
}

///|
fn Select::add_join(
  self : Select,
  kind : String,
  src : Source,
  on : String,
  using_ : Array[String],
) -> Select {
  let s = self.dup()
  s.joins.push({ kind, src, on, using_, })
  s
}

///|
/// Add an inner `JOIN src ON <on>`.
pub fn[S : AsSource] Select::join(
  self : Select,
  src : S,
  on : String,
) -> Select {
  self.add_join("JOIN", src.to_source(), on, [])
}

///|
/// Add a `LEFT JOIN src ON <on>`.
pub fn[S : AsSource] Select::left_join(
  self : Select,
  src : S,
  on : String,
) -> Select {
  self.add_join("LEFT JOIN", src.to_source(), on, [])
}

///|
/// Add a `RIGHT JOIN src ON <on>`.
pub fn[S : AsSource] Select::right_join(
  self : Select,
  src : S,
  on : String,
) -> Select {
  self.add_join("RIGHT JOIN", src.to_source(), on, [])
}

///|
/// Add a `FULL JOIN src ON <on>`.
pub fn[S : AsSource] Select::full_join(
  self : Select,
  src : S,
  on : String,
) -> Select {
  self.add_join("FULL JOIN", src.to_source(), on, [])
}

///|
/// Add a `CROSS JOIN src`.
pub fn[S : AsSource] Select::cross_join(self : Select, src : S) -> Select {
  self.add_join("CROSS JOIN", src.to_source(), "", [])
}

///|
/// Add a `JOIN src USING (a, b)`.
pub fn[S : AsSource] Select::join_using(
  self : Select,
  src : S,
  cols : Array[String],
) -> Select {
  self.add_join("JOIN", src.to_source(), "", cols)
}

///|
/// Add an inner `JOIN LATERAL (sub) AS alias ON <on>`.
pub fn Select::join_lateral(
  self : Select,
  sub : Select,
  alias_name : String,
  on~ : String = "TRUE",
) -> Select {
  self.add_join("JOIN", Alias(Lateral(Sub(sub)), alias_name), on, [])
}

///|
/// Add a `LEFT JOIN LATERAL (sub) AS alias ON <on>`.
pub fn Select::left_join_lateral(
  self : Select,
  sub : Select,
  alias_name : String,
  on~ : String = "TRUE",
) -> Select {
  self.add_join("LEFT JOIN", Alias(Lateral(Sub(sub)), alias_name), on, [])
}
