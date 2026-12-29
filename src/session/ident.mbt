///|
/// One primary-key value rendered into an identity-map key.
fn key_part(v : @moondb.Value) -> String {
  match v {
    Null => "z"
    Bool(b) => "i" + (if b { "1" } else { "0" })
    Int(n) => "i" + n.to_string()
    Int64(n) => "i" + n.to_string()
    Float(f) => "f" + f.to_double().to_string()
    Double(d) => "d" + d.to_string()
    Vector(items) => {
      let mut s = "v" + items.length().to_string() + ":"
      for i = 0; i < items.length(); i = i + 1 {
        s = s + items[i].to_double().to_string() + ","
      }
      s
    }
    Text(s) => sized_part("s", s)
    Time(s) => sized_part("t", s)
    Numeric(s) => sized_part("n", s)
    Json(s) => sized_part("j", s)
    Blob(b) => bytes_part("b", b)
    Uuid(b) => bytes_part("u", b)
    Array(items) => {
      let mut s = "a" + items.length().to_string() + ":"
      for item in items {
        s = s + key_part(item) + ";"
      }
      s
    }
  }
}

///|
fn sized_part(tag : String, s : String) -> String {
  tag + s.length().to_string() + ":" + s
}

///|
fn bytes_part(tag : String, b : Bytes) -> String {
  let mut s = tag + b.length().to_string() + ":"
  for i in 0..<b.length() {
    s = s + b[i].to_int().to_string() + "."
  }
  s
}

///|
fn identity_key(key : Array[@moondb.Value]) -> String {
  let parts : Array[String] = []
  for v in key {
    parts.push(key_part(v))
  }
  parts.join("|")
}

///|
fn[T] record_key(
  model : @schema.Model[T],
  record : T,
) -> Array[@moondb.Value] raise @moondb.DbError {
  let cols = model.pk_columns()
  if cols.length() == 0 {
    raise @moondb.DbError::QueryError(model.table + " declares no primary key")
  }
  let key = model.pk_of(record)
  if key.length() != cols.length() {
    raise @moondb.DbError::QueryError(
      model.table +
      ": record carries no value for primary key " +
      cols.join(", "),
    )
  }
  key
}

///|
fn[T] key_columns_of(model : @schema.Model[T], table : String) -> Array[String] {
  if !model.is_joined() {
    model.pk_columns()
  } else if table == model.parent_table() {
    [model.parent_key()]
  } else {
    [model.parent_fk()]
  }
}

///|
/// Diff current column pairs against a loaded baseline snapshot, returning only
/// changed columns (keeping primary keys so `UPDATE ... WHERE pk = ?` can address the row).
pub fn dirty_columns(
  baseline : Array[(String, @moondb.Value)],
  current : Array[(String, @moondb.Value)],
  pk_cols : Array[String],
) -> Array[(String, @moondb.Value)] {
  let out : Array[(String, @moondb.Value)] = []
  for pair in current {
    if pk_cols.contains(pair.0) {
      out.push(pair)
      continue
    }
    let mut matched = false
    let mut unchanged = false
    for base in baseline {
      if base.0 == pair.0 {
        matched = true
        if canonical_key(base.1) == canonical_key(pair.1) {
          unchanged = true
        }
        break
      }
    }
    if !matched || !unchanged {
      out.push(pair)
    }
  }
  out
}

///|
fn insert_statements(
  rows : Array[(String, Array[(String, @moondb.Value)])],
  dialect : @query.DialectSpec,
) -> Array[(String, Array[@moondb.Value])] {
  let out : Array[(String, Array[@moondb.Value])] = []
  for row in rows {
    let (table, pairs) = row
    if pairs.length() == 0 {
      continue
    }
    let mut ins = @query.insert(table)
    for pair in pairs {
      ins = ins.set(pair.0, pair.1)
    }
    out.push(ins.build_for(dialect))
  }
  out
}

///|
fn[T] update_statements(
  model : @schema.Model[T],
  columns : Array[(String, @moondb.Value)],
  dialect : @query.DialectSpec,
) -> Array[(String, Array[@moondb.Value])] {
  let out : Array[(String, Array[@moondb.Value])] = []
  for group in model.split_columns(columns) {
    let (table, pairs) = group
    let keys = key_columns_of(model, table)
    let mut stmt = @query.update(table)
    let mut sets = 0
    for pair in pairs {
      if !keys.contains(pair.0) {
        stmt = stmt.set(pair.0, pair.1)
        sets = sets + 1
      }
    }
    if sets == 0 {
      continue
    }
    for key in keys {
      for pair in pairs {
        if pair.0 == key {
          stmt = stmt.where_(pair.0, "=", pair.1)
        }
      }
    }
    out.push(stmt.build_for(dialect))
  }
  out
}

///|
fn[T] delete_statements(
  model : @schema.Model[T],
  columns : Array[(String, @moondb.Value)],
  dialect : @query.DialectSpec,
) -> Array[(String, Array[@moondb.Value])] {
  let groups = model.split_columns(columns)
  let out : Array[(String, Array[@moondb.Value])] = []
  for i = groups.length() - 1; i >= 0; i = i - 1 {
    let (table, pairs) = groups[i]
    let keys = key_columns_of(model, table)
    let mut stmt = @query.delete(table)
    let mut matched = 0
    for key in keys {
      for pair in pairs {
        if pair.0 == key {
          stmt = stmt.where_(pair.0, "=", pair.1)
          matched = matched + 1
        }
      }
    }
    if matched > 0 {
      out.push(stmt.build_for(dialect))
    }
  }
  out
}

///|
fn plan(work : Array[Work]) -> Array[Work] {
  let out : Array[Work] = []
  let left = work.copy()
  while left.length() > 0 {
    let mut pick = 0
    for i = 0; i < left.length(); i = i + 1 {
      if ready(left[i], left, i) {
        pick = i
        break
      }
    }
    out.push(left.remove(pick))
  }
  out
}

///|
fn ready(w : Work, left : Array[Work], at : Int32) -> Bool {
  for i = 0; i < left.length(); i = i + 1 {
    if i == at {
      continue
    }
    for p in w.parents {
      if left[i].table == p {
        return false
      }
    }
  }
  true
}

///|
fn canonical_key(v : @moondb.Value) -> @moondb.Value {
  match v {
    @moondb.Value::Int(n) => @moondb.Value::Int64(n.to_int64())
    @moondb.Value::Bool(b) => @moondb.Value::Int64(if b { 1L } else { 0L })
    other => other
  }
}
