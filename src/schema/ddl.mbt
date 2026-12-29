// Table and index DDL, rendered once for every caller against `@query.DialectSpec`.

///|
pub fn create_table_sql(
  name : String,
  columns : Array[Column],
  spec : @query.DialectSpec,
  if_not_exists~ : Bool = false,
) -> String {
  let head = if if_not_exists && !@query.is_sqlserver(spec) {
    "CREATE TABLE IF NOT EXISTS "
  } else {
    "CREATE TABLE "
  }
  let pks = columns.filter(fn(c) { c.primary_key })
  let composite = pks.length() > 1
  let defs : Array[String] = []
  for c in columns {
    defs.push(c.ddl_for(spec, inline_pk=!composite))
  }
  if composite {
    defs.push("PRIMARY KEY (" + pks.map(fn(c) { c.name }).join(", ") + ")")
  }
  let tail = if @query.is_mysql(spec) { " ENGINE=InnoDB" } else { "" }
  head + name + " (" + defs.join(", ") + ")" + tail
}

///|
pub fn drop_table_sql(name : String, if_exists~ : Bool = false) -> String {
  "DROP TABLE " + (if if_exists { "IF EXISTS " } else { "" }) + name
}

///|
pub fn add_column_sql(
  table : String,
  column : Column,
  spec : @query.DialectSpec,
) -> String {
  "ALTER TABLE " +
  table +
  " ADD COLUMN " +
  column.ddl_for(spec, inline_pk=false)
}

///|
pub fn drop_column_sql(table : String, name : String) -> String {
  "ALTER TABLE " + table + " DROP COLUMN " + name
}

///|
/// `CREATE [UNIQUE] INDEX [IF NOT EXISTS] name ON table [USING method] (cols/expr) [WHERE pred]`.
pub fn create_index_sql(
  name : String,
  table : String,
  columns : Array[String],
  unique~ : Bool = false,
  if_not_exists~ : Bool = false,
  where_~ : String? = None,
  expr~ : String? = None,
  using_~ : String? = None,
  dialect~ : @query.DialectSpec = @query.sqlite_spec,
) -> String {
  let using_clause = match using_ {
    Some(m) if @query.is_postgres(dialect) => " USING " + m
    _ => ""
  }
  let body = match expr {
    Some(e) => e
    None => columns.join(", ")
  }
  let where_clause = match where_ {
    Some(w) if !@query.is_mysql(dialect) => " WHERE " + w
    _ => ""
  }
  "CREATE " +
  (if unique { "UNIQUE " } else { "" }) +
  "INDEX " +
  (if if_not_exists &&
    !@query.is_mysql(dialect) &&
    !@query.is_sqlserver(dialect) {
    "IF NOT EXISTS "
  } else {
    ""
  }) +
  name +
  " ON " +
  table +
  using_clause +
  " (" +
  body +
  ")" +
  where_clause
}

///|
pub fn drop_index_sql(
  name : String,
  table : String?,
  if_exists~ : Bool = false,
  dialect~ : @query.DialectSpec = @query.sqlite_spec,
) -> String raise @moondb.DbError {
  let head = if if_exists { "DROP INDEX IF EXISTS " } else { "DROP INDEX " }
  if @query.is_mysql(dialect) || @query.is_sqlserver(dialect) {
    match table {
      Some(t) =>
        "DROP INDEX " +
        (if if_exists { "IF EXISTS " } else { "" }) +
        name +
        " ON " +
        t
      None =>
        raise @moondb.DbError::QueryError(
          "dialect " +
          dialect.name +
          " drops an index with DROP INDEX name ON table: name the table " +
          name +
          " sits on",
        )
    }
  } else {
    head + name
  }
}

///|
pub fn rename_table_sql(from : String, to : String) -> String {
  "ALTER TABLE " + from + " RENAME TO " + to
}

///|
pub fn rename_column_sql(table : String, from : String, to : String) -> String {
  "ALTER TABLE " + table + " RENAME COLUMN " + from + " TO " + to
}
