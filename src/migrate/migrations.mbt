///|
/// One numeric schema change.
pub(all) struct Migration {
  version : Int32
  name : String
  up : Array[String]
  down : Array[String]
}

///|
/// Tracks and applies numeric and revision migrations.
pub struct Migrator {
  table : String
  revisions_table : String
}

///|
pub fn Migrator::new(
  table~ : String = "schema_migrations",
  revisions_table~ : String = "moonorm_revisions",
) -> Migrator raise @moondb.DbError {
  if !@query.is_ident(table) {
    raise @moondb.DbError::QueryError("invalid migrations table name: " + table)
  }
  if !@query.is_ident(revisions_table) {
    raise @moondb.DbError::QueryError(
      "invalid revisions table name: " + revisions_table,
    )
  }
  { table, revisions_table, }
}

///|
pub fn Migrator::ensure_table(
  self : Migrator,
  sess : @session.Session,
) -> Unit raise @moondb.DbError {
  sess.execute(
    "CREATE TABLE IF NOT EXISTS " +
    self.table +
    " (version INTEGER PRIMARY KEY, name TEXT NOT NULL)",
    [],
  )
  |> ignore
}

///|
pub fn Migrator::applied_versions(
  self : Migrator,
  sess : @session.Session,
) -> Array[Int32] raise @moondb.DbError {
  self.ensure_table(sess)
  let rows = sess.query(
    "SELECT version FROM " + self.table + " ORDER BY version ASC",
    [],
  )
  let out : Array[Int32] = []
  for r in rows {
    out.push(r.int(0))
  }
  out
}

///|
pub fn Migrator::current_version(
  self : Migrator,
  sess : @session.Session,
) -> Int32 raise @moondb.DbError {
  let vs = self.applied_versions(sess)
  if vs.length() == 0 {
    0
  } else {
    vs[vs.length() - 1]
  }
}

///|
fn Migrator::is_applied(
  self : Migrator,
  sess : @session.Session,
  version : Int32,
) -> Bool raise @moondb.DbError {
  let rows = sess.query(
    "SELECT version FROM " + self.table + " WHERE version = ?",
    [Int(version)],
  )
  rows.length() > 0
}

///|
pub fn Migrator::up(
  self : Migrator,
  sess : @session.Session,
  migrations : Array[Migration],
) -> Int32 raise @moondb.DbError {
  self.ensure_table(sess)
  let ordered = sort_by_version(migrations, ascending=true)
  let mut applied = 0
  for m in ordered {
    if self.is_applied(sess, m.version) {
      continue
    }
    for stmt in m.up {
      sess.execute(stmt, []) |> ignore
    }
    sess.execute(
      "INSERT INTO " + self.table + " (version, name) VALUES (?, ?)",
      [Int(m.version), Text(m.name)],
    )
    |> ignore
    applied = applied + 1
  }
  applied
}

///|
pub fn Migrator::down_to(
  self : Migrator,
  sess : @session.Session,
  migrations : Array[Migration],
  target : Int32,
) -> Int32 raise @moondb.DbError {
  self.ensure_table(sess)
  let ordered = sort_by_version(migrations, ascending=false)
  let mut rolled = 0
  for m in ordered {
    if m.version <= target {
      continue
    }
    if !self.is_applied(sess, m.version) {
      continue
    }
    for stmt in m.down {
      sess.execute(stmt, []) |> ignore
    }
    sess.execute("DELETE FROM " + self.table + " WHERE version = ?", [
      Int(m.version),
    ])
    |> ignore
    rolled = rolled + 1
  }
  rolled
}

///|
fn sort_by_version(
  migrations : Array[Migration],
  ascending~ : Bool,
) -> Array[Migration] {
  let out : Array[Migration] = []
  for m in migrations {
    out.push(m)
  }
  for i in 1..<out.length() {
    let key = out[i]
    let mut j = i - 1
    while j >= 0 {
      let greater = out[j].version > key.version
      let move_it = if ascending { greater } else { !greater }
      if move_it {
        out[j + 1] = out[j]
        j = j - 1
      } else {
        break
      }
    }
    out[j + 1] = key
  }
  out
}

///|
/// One difference between a declared schema and a reflected one.
#derive(Eq)
pub(all) enum ColumnDiff {
  Added(name~ : String, col_type~ : @schema.ColumnType)
  Removed(String)
  TypeChanged(
    name~ : String,
    from~ : @schema.ColumnType,
    to~ : @schema.ColumnType,
  )
}

///|
fn find_col(cols : Array[@schema.Column], name : String) -> @schema.Column? {
  cols.iter().find_first(fn(c) { c.name == name })
}

///|
pub fn diff_schema(
  declared : Array[@schema.Column],
  reflected : Array[@schema.Column],
  dialect? : @query.DialectSpec,
) -> Array[ColumnDiff] {
  let out : Array[ColumnDiff] = []
  let differ = (a : @schema.ColumnType, b : @schema.ColumnType) => {
    match dialect {
      Some(d) => a.sql_for(d) != b.sql_for(d)
      None => a != b
    }
  }
  for d in declared {
    match find_col(reflected, d.name) {
      Some(r) =>
        if differ(d.col_type, r.col_type) {
          out.push(TypeChanged(name=d.name, from=r.col_type, to=d.col_type))
        }
      None => out.push(Added(name=d.name, col_type=d.col_type))
    }
  }
  for r in reflected {
    if find_col(declared, r.name) is None {
      out.push(Removed(r.name))
    }
  }
  out
}

///|
pub fn index_ddl(
  name : String,
  table : String,
  columns : Array[String],
  unique~ : Bool = false,
) -> String {
  let kw = if unique { "CREATE UNIQUE INDEX " } else { "CREATE INDEX " }
  kw + name + " ON " + table + " (" + columns.join(", ") + ")"
}

///|
pub extend ColumnDiff with Eq::{not_equal, equal}
