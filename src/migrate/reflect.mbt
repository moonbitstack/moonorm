// Reflecting a database schema across dialects (`OR16`).

///|
pub(all) struct ReflectedIndex {
  table : String
  name : String
  columns : Array[String]
  unique : Bool
}

///|
fn coltype_of(kw : String) -> @schema.ColumnType {
  match kw {
    "INTEGER" => IntType
    "TEXT" => TextType
    "REAL" => RealType
    "BLOB" => BlobType
    "NUMERIC" => NumericType
    "DATETIME" => DateTimeType
    "DATE" => DateType
    "TIME" => TimeType
    _ => TextType
  }
}

///|
fn coltype_of_pg(ty : String) -> @schema.ColumnType {
  match ty {
    "integer" | "smallint" => IntType
    "bigint" => BigIntType
    "boolean" => BoolType
    "double precision" | "real" => RealType
    "bytea" => BlobType
    "numeric" => NumericType
    "timestamp without time zone" | "timestamp with time zone" | "timestamp" =>
      DateTimeType
    "date" => DateType
    "time without time zone" | "time" => TimeType
    "uuid" => UuidType
    "jsonb" => JsonbType
    "json" => JsonType
    _ => TextType
  }
}

///|
fn coltype_of_mysql(ty : String) -> @schema.ColumnType {
  if ty.has_prefix("tinyint(1)") {
    BoolType
  } else if ty.has_prefix("bigint") {
    BigIntType
  } else if ty.has_prefix("int") ||
    ty.has_prefix("smallint") ||
    ty.has_prefix("tinyint") {
    IntType
  } else if ty.has_prefix("varchar") || ty.has_prefix("char") {
    TextType
  } else if ty.has_prefix("text") {
    TextType
  } else if ty.has_prefix("double") || ty.has_prefix("float") {
    RealType
  } else if ty.has_prefix("blob") {
    BlobType
  } else if ty.has_prefix("decimal") || ty.has_prefix("numeric") {
    NumericType
  } else if ty.has_prefix("datetime") || ty.has_prefix("timestamp") {
    DateTimeType
  } else if ty.has_prefix("date") {
    DateType
  } else if ty.has_prefix("time") {
    TimeType
  } else if ty.has_prefix("json") {
    JsonType
  } else {
    TextType
  }
}

///|
pub fn reflect_columns(
  rows : Array[@moondb.Row],
) -> Array[@schema.Column] raise @moondb.DbError {
  let cols = []
  for r in rows {
    cols.push(
      @schema.column(
        r.text(1),
        coltype_of(r.text(2)),
        primary_key=r.int(5) != 0,
        nullable=r.int(3) == 0,
      ),
    )
  }
  cols
}

///|
pub fn reflect_columns_pg(
  rows : Array[@moondb.Row],
) -> Array[@schema.Column] raise @moondb.DbError {
  let cols = []
  for r in rows {
    cols.push(
      @schema.column(
        r.text(0),
        coltype_of_pg(r.text(1)),
        nullable=r.text(2) == "YES",
      ),
    )
  }
  cols
}

///|
pub fn reflect_columns_mysql(
  rows : Array[@moondb.Row],
) -> Array[@schema.Column] raise @moondb.DbError {
  let cols = []
  for r in rows {
    cols.push(
      @schema.column(
        r.text(0),
        coltype_of_mysql(r.text(1)),
        nullable=r.text(2) == "YES",
        primary_key=r.text(3) == "PRI",
        autoincrement=r.text(5).contains("auto_increment"),
      ),
    )
  }
  cols
}

///|
pub fn reflect_table(
  driver : &@moondb.Driver,
  table : String,
) -> Array[@schema.Column] raise @moondb.DbError {
  guard @query.is_ident(table) else {
    raise @moondb.DbError::QueryError(
      "reflect_table: invalid table identifier '\{table}'",
    )
  }
  reflect_columns(driver.query("PRAGMA table_info(" + table + ")", []))
}

///|
pub fn reflect_table_for(
  driver : &@moondb.Driver,
  table : String,
  dialect : @query.DialectSpec,
) -> Array[@schema.Column] raise @moondb.DbError {
  if @query.is_sqlite(dialect) {
    reflect_table(driver, table)
  } else if @query.is_mysql(dialect) {
    guard @query.is_ident(table) else {
      raise @moondb.DbError::QueryError(
        "reflect: invalid table identifier '\{table}'",
      )
    }
    reflect_columns_mysql(driver.query("SHOW COLUMNS FROM " + table, []))
  } else {
    reflect_columns_pg(
      driver.query(
        @query.rewrite_placeholders(postgres_columns_query(), dialect),
        [Text(table)],
      ),
    )
  }
}

///|
pub fn sqlite_tables_query() -> String {
  "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
}

///|
pub fn sqlite_columns_query(table : String) -> String raise @moondb.DbError {
  guard @query.is_ident(table) else {
    raise @moondb.DbError::QueryError("invalid table identifier: " + table)
  }
  "PRAGMA table_info(" + table + ")"
}

///|
pub fn sqlite_index_list_query(table : String) -> String raise @moondb.DbError {
  guard @query.is_ident(table) else {
    raise @moondb.DbError::QueryError("invalid table identifier: " + table)
  }
  "PRAGMA index_list(" + table + ")"
}

///|
pub fn sqlite_index_info_query(index : String) -> String raise @moondb.DbError {
  guard @query.is_ident(index) else {
    raise @moondb.DbError::QueryError("invalid index name: " + index)
  }
  "PRAGMA index_info(" + index + ")"
}

///|
pub fn postgres_tables_query() -> String {
  "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() AND table_type = 'BASE TABLE' ORDER BY table_name"
}

///|
pub fn postgres_columns_query() -> String {
  "SELECT column_name, data_type, is_nullable FROM information_schema.columns WHERE table_name = ? ORDER BY ordinal_position"
}

///|
pub fn postgres_indexes_query() -> String {
  "SELECT t.relname, i.relname, ix.indisunique AS is_unique, a.attname FROM pg_index ix JOIN pg_class i ON i.oid = ix.indexrelid JOIN pg_class t ON t.oid = ix.indrelid JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = ANY (ix.indkey) WHERE t.relkind = 'r' AND t.relnamespace = current_schema::regnamespace AND NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = ix.indexrelid) ORDER BY t.relname, i.relname, array_position(ix.indkey, a.attnum)"
}

///|
pub fn mysql_tables_query() -> String {
  "SELECT table_name FROM information_schema.tables WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE' ORDER BY table_name"
}

///|
pub fn mysql_columns_query(table : String) -> String raise @moondb.DbError {
  guard @query.is_ident(table) else {
    raise @moondb.DbError::QueryError("invalid table identifier: " + table)
  }
  "SHOW COLUMNS FROM " + table
}

///|
pub fn mysql_indexes_query() -> String {
  "SELECT TABLE_NAME, INDEX_NAME, (NON_UNIQUE = 0) AS is_unique, COLUMN_NAME FROM information_schema.statistics WHERE table_schema = DATABASE() ORDER BY TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX"
}

///|
pub fn table_names_of(
  rows : Array[@moondb.Row],
) -> Array[String] raise @moondb.DbError {
  let out : Array[String] = []
  for row in rows {
    out.push(row.text(0))
  }
  out
}

///|
fn flag_of(row : @moondb.Row, name : String) -> Bool raise @moondb.DbError {
  match row.by_name(name) {
    Some(@moondb.Value::Bool(b)) => b
    Some(@moondb.Value::Int(n)) => n != 0
    Some(@moondb.Value::Int64(n)) => n != 0L
    Some(@moondb.Value::Text(s)) =>
      s == "1" || s == "t" || s == "true" || s == "YES"
    Some(_) => false
    None =>
      raise @moondb.DbError::QueryError(
        "reflection: the index rows have no column " + name,
      )
  }
}

///|
pub fn indexes_of_rows(
  rows : Array[@moondb.Row],
) -> Array[ReflectedIndex] raise @moondb.DbError {
  let out : Array[ReflectedIndex] = []
  for row in rows {
    let table = row.text(0)
    let name = row.text(1)
    let unique = flag_of(row, "is_unique")
    let column = row.text(3)
    let existing = out
      .iter()
      .find_first(ix => ix.table == table && ix.name == name)
    match existing {
      Some(ix) => ix.columns.push(column)
      None => out.push({ table, name, columns: [column], unique, })
    }
  }
  out
}

///|
fn sqlite_columns(
  driver : &@moondb.Driver,
  table : String,
) -> Array[@schema.Column] raise @moondb.DbError {
  reflect_columns(driver.query(sqlite_columns_query(table), []))
}

///|
fn sqlite_indexes(
  driver : &@moondb.Driver,
  table : String,
) -> Array[ReflectedIndex] raise @moondb.DbError {
  let out : Array[ReflectedIndex] = []
  for row in driver.query(sqlite_index_list_query(table), []) {
    let origin = match row.by_name("origin") {
      Some(@moondb.Value::Text(o)) => o
      _ => "c"
    }
    if origin != "c" {
      continue
    }
    let name = match row.by_name("name") {
      Some(@moondb.Value::Text(n)) => n
      _ => ""
    }
    if name == "" {
      continue
    }
    let unique = flag_of(row, "unique")
    let columns : Array[String] = []
    for info in driver.query(sqlite_index_info_query(name), []) {
      match info.by_name("name") {
        Some(@moondb.Value::Text(column)) => columns.push(column)
        _ => ()
      }
    }
    out.push({ table, name, columns, unique, })
  }
  out
}

///|
pub fn reflect_schema(
  driver : &@moondb.Driver,
  dialect : @query.DialectSpec,
) -> @schema.Schema raise @moondb.DbError {
  let tables : Array[@schema.TableSpec] = []
  if @query.is_sqlite(dialect) {
    for name in table_names_of(driver.query(sqlite_tables_query(), [])) {
      tables.push({
        name,
        columns: sqlite_columns(driver, name),
        indexes: sqlite_indexes(driver, name).map(ix => {
          @schema.index(ix.columns, name=ix.name, unique=ix.unique)
        }),
      })
    }
  } else if @query.is_mysql(dialect) {
    let indexes = indexes_of_rows(driver.query(mysql_indexes_query(), []))
    for name in table_names_of(driver.query(mysql_tables_query(), [])) {
      tables.push({
        name,
        columns: reflect_columns_mysql(
          driver.query(mysql_columns_query(name), []),
        ),
        indexes: indexes
        .filter(ix => ix.table == name)
        .map(ix => @schema.index(ix.columns, name=ix.name, unique=ix.unique)),
      })
    }
  } else {
    let indexes = indexes_of_rows(driver.query(postgres_indexes_query(), []))
    for name in table_names_of(driver.query(postgres_tables_query(), [])) {
      tables.push({
        name,
        columns: reflect_columns_pg(
          driver.query(
            @query.rewrite_placeholders(postgres_columns_query(), dialect),
            [@moondb.Value::Text(name)],
          ),
        ),
        indexes: indexes
        .filter(ix => ix.table == name)
        .map(ix => @schema.index(ix.columns, name=ix.name, unique=ix.unique)),
      })
    }
  }
  @schema.Schema::new(tables)
}
