///|
priv enum ConflictValue {
  Bound(Value)
  Excluded
}

///|
priv struct ConflictAssign {
  col : String
  value : ConflictValue
}

///|
struct Conflict {
  targets : Array[String]
  assigns : Array[ConflictAssign]
  mut do_nothing : Bool
  mut where_ : Predicate?
}

///|
fn Conflict::dup(self : Conflict) -> Conflict {
  {
    targets: self.targets.copy(),
    assigns: self.assigns.copy(),
    do_nothing: self.do_nothing,
    where_: self.where_,
  }
}

///|
/// An INSERT statement builder with optional upsert (`ON CONFLICT` / `ON DUPLICATE KEY` / `MERGE`),
/// partial unique index `WHERE`, and `RETURNING` / `[MS-TDS]` `OUTPUT INSERTED.*`.
pub struct Insert {
  table : String
  cols : Array[String]
  vals : Array[Value]
  extra_rows : Array[Array[Value]]
  mut conflict : Conflict?
  returning : Array[String]
}

///|
pub fn insert(table : String) -> Insert {
  { table, cols: [], vals: [], extra_rows: [], conflict: None, returning: [], }
}

///|
fn Insert::dup(self : Insert) -> Insert {
  {
    table: self.table,
    cols: self.cols.copy(),
    vals: self.vals.copy(),
    extra_rows: self.extra_rows.copy(),
    conflict: match self.conflict {
      Some(c) => Some(c.dup())
      None => None
    },
    returning: self.returning.copy(),
  }
}

///|
pub fn Insert::set(self : Insert, col : String, val : Value) -> Insert {
  let ins = self.dup()
  ins.cols.push(col)
  ins.vals.push(val)
  ins
}

///|
pub fn Insert::values(self : Insert, row : Array[Value]) -> Insert {
  let ins = self.dup()
  ins.extra_rows.push(row)
  ins
}

///|
fn Insert::ensure_conflict(self : Insert) -> Conflict {
  match self.conflict {
    Some(c) => c
    None => {
      let c = { targets: [], assigns: [], do_nothing: false, where_: None, }
      self.conflict = Some(c)
      c
    }
  }
}

///|
pub fn Insert::on_conflict(self : Insert, targets : Array[String]) -> Insert {
  let ins = self.dup()
  let c = ins.ensure_conflict()
  for t in targets {
    c.targets.push(t)
  }
  ins
}

///|
/// Attach a `WHERE` filter predicate to the `ON CONFLICT ... DO UPDATE` clause
/// (partial unique index upsert on PostgreSQL / SQLite / CockroachDB / DuckDB).
pub fn Insert::on_conflict_where(self : Insert, pred : Predicate) -> Insert {
  let ins = self.dup()
  ins.ensure_conflict().where_ = Some(pred)
  ins
}

///|
pub fn Insert::do_update(self : Insert, col : String, val : Value) -> Insert {
  let ins = self.dup()
  ins.ensure_conflict().assigns.push({ col, value: Bound(val), })
  ins
}

///|
pub fn Insert::do_update_excluded(self : Insert, col : String) -> Insert {
  let ins = self.dup()
  ins.ensure_conflict().assigns.push({ col, value: Excluded, })
  ins
}

///|
pub fn Insert::do_nothing(self : Insert) -> Insert {
  let ins = self.dup()
  ins.ensure_conflict().do_nothing = true
  ins
}

///|
pub fn Insert::returning(self : Insert, col : String) -> Insert {
  let ins = self.dup()
  ins.returning.push(col)
  ins
}

///|
pub fn Insert::returning_all(self : Insert) -> Insert {
  self.returning("*")
}

///|
pub fn Insert::build(self : Insert) -> (String, Array[Value]) {
  self.build_for(sqlite_spec)
}

///|
/// Render `(sql, params)` for an open `@moondb.DialectSpec`.
pub fn Insert::build_for(
  self : Insert,
  spec : DialectSpec,
) -> (String, Array[Value]) {
  let params : Array[Value] = []
  let tuples : Array[String] = []
  let emit_tuple = fn(row : Array[Value]) {
    let ph : Array[String] = []
    for v in row {
      ph.push("?")
      params.push(v)
    }
    tuples.push("(" + ph.join(", ") + ")")
  }
  if self.vals.length() > 0 {
    emit_tuple(self.vals)
  }
  for row in self.extra_rows {
    emit_tuple(row)
  }
  if is_sqlserver(spec) && self.conflict is Some(c) && self.cols.length() > 0 {
    let sql = render_sqlserver_merge(self, c, params)
    return (rewrite_placeholders(sql, spec), params)
  }
  let mut sql = "INSERT INTO " + self.table
  if self.cols.length() > 0 {
    sql = sql + " (" + self.cols.join(", ") + ")"
  }
  if is_sqlserver(spec) && self.returning.length() > 0 {
    let out_cols : Array[String] = []
    for col in self.returning {
      out_cols.push("INSERTED." + col)
    }
    sql = sql + " OUTPUT " + out_cols.join(", ")
  }
  if tuples.length() == 0 {
    sql = sql +
      (if is_mysql(spec) { " () VALUES ()" } else { " DEFAULT VALUES" })
  } else {
    sql = sql + " VALUES " + tuples.join(", ")
  }
  match self.conflict {
    Some(c) => sql = sql + render_conflict(c, spec, self.cols, params)
    None => ()
  }
  if self.returning.length() > 0 &&
    spec.supports_returning &&
    !is_sqlserver(spec) {
    sql = sql + " RETURNING " + self.returning.join(", ")
  }
  (rewrite_placeholders(sql, spec), params)
}

///|
fn render_sqlserver_merge(
  self : Insert,
  c : Conflict,
  params : Array[Value],
) -> String {
  let vals_rows : Array[String] = []
  let push_row = fn(row : Array[Value]) {
    let ph : Array[String] = []
    for v in row {
      ph.push("?")
      params.push(v)
    }
    vals_rows.push("(" + ph.join(", ") + ")")
  }
  if self.vals.length() > 0 {
    push_row(self.vals)
  }
  for row in self.extra_rows {
    push_row(row)
  }
  let on_parts : Array[String] = []
  for t in c.targets {
    on_parts.push("t." + t + " = s." + t)
  }
  let src_cols = self.cols.join(", ")
  let mut sql = "MERGE INTO " +
    self.table +
    " AS t USING (VALUES " +
    vals_rows.join(", ") +
    ") AS s (" +
    src_cols +
    ") ON " +
    on_parts.join(" AND ")
  if !(c.do_nothing && c.assigns.length() == 0) {
    let sets : Array[String] = []
    for a in c.assigns {
      match a.value {
        Bound(v) => {
          sets.push("t." + a.col + " = ?")
          params.push(v)
        }
        Excluded => sets.push("t." + a.col + " = s." + a.col)
      }
    }
    sql = sql + " WHEN MATCHED THEN UPDATE SET " + sets.join(", ")
  }
  let insert_vals : Array[String] = []
  for col in self.cols {
    insert_vals.push("s." + col)
  }
  sql = sql +
    " WHEN NOT MATCHED THEN INSERT (" +
    src_cols +
    ") VALUES (" +
    insert_vals.join(", ") +
    ")"
  if self.returning.length() > 0 {
    let out_cols : Array[String] = []
    for col in self.returning {
      out_cols.push("INSERTED." + col)
    }
    sql = sql + " OUTPUT " + out_cols.join(", ")
  }
  sql + ";"
}

///|
fn render_conflict(
  c : Conflict,
  spec : DialectSpec,
  insert_cols : Array[String],
  params : Array[Value],
) -> String {
  if is_mysql(spec) {
    let sets : Array[String] = []
    if c.do_nothing && c.assigns.length() == 0 {
      let key = if c.targets.length() > 0 {
        c.targets[0]
      } else if insert_cols.length() > 0 {
        insert_cols[0]
      } else {
        "1"
      }
      sets.push(key + " = " + key)
    } else {
      for a in c.assigns {
        match a.value {
          Bound(v) => {
            sets.push(a.col + " = ?")
            params.push(v)
          }
          Excluded => sets.push(a.col + " = VALUES(" + a.col + ")")
        }
      }
    }
    " ON DUPLICATE KEY UPDATE " + sets.join(", ")
  } else {
    let target = if c.targets.length() > 0 {
      " (" + c.targets.join(", ") + ")"
    } else {
      ""
    }
    if c.do_nothing && c.assigns.length() == 0 {
      " ON CONFLICT" + target + " DO NOTHING"
    } else {
      let sets : Array[String] = []
      for a in c.assigns {
        match a.value {
          Bound(v) => {
            sets.push(a.col + " = ?")
            params.push(v)
          }
          Excluded => sets.push(a.col + " = excluded." + a.col)
        }
      }
      let mut clause = " ON CONFLICT" +
        target +
        " DO UPDATE SET " +
        sets.join(", ")
      match c.where_ {
        Some(pred) => {
          let (ws, wp) = pred.build()
          clause = clause + " WHERE " + ws
          for p in wp {
            params.push(p)
          }
        }
        None => ()
      }
      clause
    }
  }
}
