///|
/// One field of a declarative model: a declared `Column` paired with the
/// projection that reads the field's value out of a record `T`.
pub struct Field[T] {
  column : Column
  encode : (T) -> @moondb.Value
}

///|
pub fn[T, V : @moondb.ToValue] field(
  name : String,
  col_type : ColumnType,
  encode : (T) -> V,
  primary_key~ : Bool = false,
  autoincrement~ : Bool = false,
  nullable~ : Bool = true,
  unique~ : Bool = false,
  default? : String,
  checks~ : Array[String] = [],
  references? : (String, String),
  on_delete? : String,
  on_update? : String,
) -> Field[T] {
  {
    column: {
      name,
      col_type,
      primary_key,
      autoincrement,
      nullable,
      unique,
      default,
      checks,
      references,
      on_delete,
      on_update,
    },
    encode: x => encode(x).to_value(),
  }
}

///|
pub fn[T] Field::name(self : Field[T]) -> String {
  self.column.name
}

///|
/// A declarative model: the mapping between a database table and a MoonBit record
/// type `T`.
pub struct Model[T] {
  table : String
  columns : Array[Column]
  from_row : (@moondb.Row) -> T raise @moondb.DbError
  to_columns : (T) -> Array[(String, @moondb.Value)]
  indexes : Array[Index]
  filter : Array[(String, @moondb.Value)]
  joins : Array[(String, String)]
  projection : Array[String]
  parent : (String, Array[String], String)?
  version_col : String?
  soft_delete_col : String?
  tenant_col : String?
  ident : Map[Int32, Map[String, T]]
}

///|
pub fn[T] Model::new(
  table : String,
  columns : Array[Column],
  from_row : (@moondb.Row) -> T raise @moondb.DbError,
  to_columns : (T) -> Array[(String, @moondb.Value)],
  indexes? : Array[Index],
  version_col? : String,
  soft_delete_col? : String,
  tenant_col? : String,
) -> Model[T] {
  {
    table,
    columns,
    from_row,
    to_columns,
    indexes: indexes.unwrap_or([]),
    filter: [],
    joins: [],
    projection: [],
    parent: None,
    version_col,
    soft_delete_col,
    tenant_col,
    ident: Map([]),
  }
}

///|
pub fn[T] Model::from_fields(
  table : String,
  fields : Array[Field[T]],
  from_row : (@moondb.Row) -> T raise @moondb.DbError,
  indexes? : Array[Index],
  version_col? : String,
  soft_delete_col? : String,
  tenant_col? : String,
) -> Model[T] {
  let columns : Array[Column] = []
  for f in fields {
    columns.push(f.column)
  }
  let to_columns = fn(record : T) -> Array[(String, @moondb.Value)] {
    let out : Array[(String, @moondb.Value)] = []
    for f in fields {
      let v = (f.encode)(record)
      if !(f.column.autoincrement && v is Null) {
        out.push((f.column.name, v))
      }
    }
    out
  }
  {
    table,
    columns,
    from_row,
    to_columns,
    indexes: indexes.unwrap_or([]),
    filter: [],
    joins: [],
    projection: [],
    parent: None,
    version_col,
    soft_delete_col,
    tenant_col,
    ident: Map([]),
  }
}

///|
/// Configure optimistic concurrency control on `col` (`OR21`).
pub fn[T] Model::with_version(self : Model[T], col : String) -> Model[T] {
  { ..self, version_col: Some(col), }
}

///|
/// Configure soft delete filtering on timestamp column `col` (`OR22`).
pub fn[T] Model::with_soft_delete(self : Model[T], col : String) -> Model[T] {
  { ..self, soft_delete_col: Some(col), }
}

///|
/// Configure multi-tenant row-level isolation on `col` (`OR22`).
pub fn[T] Model::with_tenant(self : Model[T], col : String) -> Model[T] {
  { ..self, tenant_col: Some(col), }
}

///|
pub fn[T] Model::column_names(self : Model[T]) -> Array[String] {
  let names : Array[String] = []
  for c in self.columns {
    names.push(c.name)
  }
  names
}

///|
pub fn[T] Model::pk_columns(self : Model[T]) -> Array[String] {
  let names : Array[String] = []
  for c in self.columns {
    if c.primary_key && !names.contains(c.name) {
      names.push(c.name)
    }
  }
  names
}

///|
pub fn[T] Model::pk_of(self : Model[T], record : T) -> Array[@moondb.Value] {
  let bound = (self.to_columns)(record)
  let out : Array[@moondb.Value] = []
  for name in self.pk_columns() {
    let mut found = false
    for pair in bound {
      if pair.0 == name {
        out.push(pair.1)
        found = true
        break
      }
    }
    if !found {
      break
    }
  }
  out
}

///|
pub fn[T] Model::parent_tables(self : Model[T]) -> Array[String] {
  let out : Array[String] = []
  for c in self.columns {
    if c.references is Some((t, _)) && t != self.table && !out.contains(t) {
      out.push(t)
    }
  }
  out
}

///|
pub fn[T] Model::select(self : Model[T]) -> @query.Select {
  let mut s = @query.select(self.table)
  if self.projection.length() > 0 {
    for c in self.projection {
      s.cols.push(c)
    }
  } else {
    for c in self.columns {
      s.cols.push(c.name)
    }
  }
  for (table, on) in self.joins {
    s = s.join(table, on)
  }
  for (col, value) in self.filter {
    s = s.where_(col, "=", value)
  }
  s
}

///|
pub fn[T] Model::table_descriptor(self : Model[T]) -> @query.Table {
  { name: self.table, columns: self.column_names(), }
}

///|
pub fn[T] Model::create_table_sql(
  self : Model[T],
  if_not_exists~ : Bool = false,
) -> String {
  create_table_sql(self.table, self.columns, @query.sqlite_spec, if_not_exists~)
}

///|
pub fn[T] Model::insert_of(self : Model[T], record : T) -> @query.Insert {
  let groups = self.split_columns((self.to_columns)(record))
  let mut own = @query.insert(self.table)
  for group in groups {
    if group.0 == self.table {
      for pair in group.1 {
        own = own.set(pair.0, pair.1)
      }
    }
  }
  own
}

///|
pub fn[T] Model::map_row(
  self : Model[T],
  row : @moondb.Row,
) -> T raise @moondb.DbError {
  (self.from_row)(row)
}

///|
pub fn[T] Model::map_rows(
  self : Model[T],
  rows : Array[@moondb.Row],
) -> Array[T] raise @moondb.DbError {
  let out : Array[T] = []
  for r in rows {
    out.push((self.from_row)(r))
  }
  out
}

///|
pub fn[T] Model::create_table_sql_for(
  self : Model[T],
  dialect : @query.DialectSpec,
  if_not_exists~ : Bool = false,
) -> String {
  create_table_sql(self.table, self.columns, dialect, if_not_exists~)
}
