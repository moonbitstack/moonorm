///|
/// Cross-dialect SQL:2023 JSON / JSONB path extraction, containment and update
/// helpers. Every path and value binds out-of-band as a `?` parameter (rewritten
/// to `$n` / `@pn` by `build_for(spec)`).
pub fn json_get(
  col : String,
  key : String,
  dialect~ : DialectSpec = sqlite_spec,
) -> (String, Array[Value]) {
  if is_postgres(dialect) {
    (col + " -> ?", [@moondb.Value::Text(key)])
  } else if is_mysql(dialect) || is_sqlite(dialect) {
    (
      "JSON_EXTRACT(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else if is_duckdb(dialect) {
    (
      "json_extract(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else if is_sqlserver(dialect) {
    (
      "JSON_QUERY(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else {
    (
      "JSON_EXTRACT(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  }
}

///|
/// Extract a JSON field as text (`->>` on Postgres, `JSON_UNQUOTE(JSON_EXTRACT(...))`
/// on MySQL, `json_extract` on SQLite, `JSON_VALUE` on SQL Server).
pub fn json_text(
  col : String,
  key : String,
  dialect~ : DialectSpec = sqlite_spec,
) -> (String, Array[Value]) {
  if is_postgres(dialect) {
    (col + " ->> ?", [@moondb.Value::Text(key)])
  } else if is_mysql(dialect) {
    (
      "JSON_UNQUOTE(JSON_EXTRACT(" + col + ", ?))",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else if is_sqlserver(dialect) {
    (
      "JSON_VALUE(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else if is_duckdb(dialect) {
    (
      "json_extract_string(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else {
    (
      "JSON_EXTRACT(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  }
}

///|
/// Extract a nested JSON value by path segments (`["a", "b"]`).
pub fn json_path(
  col : String,
  segments : Array[String],
  dialect~ : DialectSpec = sqlite_spec,
) -> (String, Array[Value]) {
  if is_postgres(dialect) {
    let pg_path = "{" + segments.join(",") + "}"
    (col + " #> ?::text[]", [@moondb.Value::Text(pg_path)])
  } else {
    let path = if segments.length() == 0 {
      "$"
    } else {
      "$." + segments.join(".")
    }
    if is_sqlserver(dialect) {
      ("JSON_QUERY(" + col + ", ?)", [@moondb.Value::Text(path)])
    } else {
      ("JSON_EXTRACT(" + col + ", ?)", [@moondb.Value::Text(path)])
    }
  }
}

///|
/// Check whether JSON column `col` contains `needle` (`@>` on Postgres,
/// `JSON_CONTAINS` on MySQL/TiDB, `json_contains` on DuckDB).
pub fn json_contains(
  col : String,
  needle_json : String,
  dialect~ : DialectSpec = sqlite_spec,
) -> (String, Array[Value]) {
  if is_postgres(dialect) {
    (col + " @> ?::jsonb", [@moondb.Value::Json(needle_json)])
  } else if is_mysql(dialect) {
    ("JSON_CONTAINS(" + col + ", ?)", [@moondb.Value::Json(needle_json)])
  } else if is_duckdb(dialect) {
    ("json_contains(" + col + ", ?)", [@moondb.Value::Json(needle_json)])
  } else {
    ("instr(" + col + ", ?) > 0", [@moondb.Value::Text(needle_json)])
  }
}

///|
/// Check whether JSON object column `col` contains top-level key `key`.
pub fn json_has_key(
  col : String,
  key : String,
  dialect~ : DialectSpec = sqlite_spec,
) -> (String, Array[Value]) {
  if is_postgres(dialect) {
    (col + " ? ?", [@moondb.Value::Text(key)])
  } else if is_mysql(dialect) {
    (
      "JSON_CONTAINS_PATH(" + col + ", 'one', ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else if is_duckdb(dialect) {
    (
      "json_exists(" + col + ", ?)",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  } else {
    (
      "JSON_TYPE(" + col + ", ?) IS NOT NULL",
      [@moondb.Value::Text(normalize_json_path(key))],
    )
  }
}

///|
/// Update a JSON field at `path` to `val_json`.
pub fn json_set(
  col : String,
  segments : Array[String],
  val_json : String,
  dialect~ : DialectSpec = sqlite_spec,
) -> (String, Array[Value]) {
  if is_postgres(dialect) {
    let pg_path = "{" + segments.join(",") + "}"
    (
      "jsonb_set(" + col + ", ?::text[], ?::jsonb)",
      [@moondb.Value::Text(pg_path), @moondb.Value::Json(val_json)],
    )
  } else {
    let path = if segments.length() == 0 {
      "$"
    } else {
      "$." + segments.join(".")
    }
    (
      "JSON_SET(" + col + ", ?, ?)",
      [@moondb.Value::Text(path), @moondb.Value::Json(val_json)],
    )
  }
}

///|
fn normalize_json_path(key : String) -> String {
  if key.has_prefix("$") {
    key
  } else {
    "$." + key
  }
}
