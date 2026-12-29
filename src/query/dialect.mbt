///|
/// The bound-value type is moondb's dialect-neutral [`@moondb.Value`], re-exported
/// here so the builder's public surface reads as `Value` while the actual type is
/// the one every moondb driver speaks. Values are always carried out-of-band as
/// parameters, never interpolated into the SQL string.
pub using @moondb {
  type DialectSpec,
  type PlaceholderStyle,
  type Value,
  clickhouse_spec,
  duckdb_spec,
  mysql_spec,
  postgres_spec,
  sqlite_spec,
  sqlserver_spec,
}

///|
/// DialectSpec for TiDB (MySQL-compatible wire protocol with native vector functions).
pub let tidb_spec : DialectSpec = @moondb.DialectSpec::custom(
  "tidb",
  placeholder_style=@moondb.PlaceholderStyle::Question,
  ident_quote_open="`",
  ident_quote_close="`",
  supports_returning=false,
  supports_upsert=true,
  supports_transactions=true,
  supports_savepoints=true,
)

///|
/// DialectSpec for CockroachDB (PostgreSQL-compatible wire protocol and `$n` placeholders).
pub let cockroach_spec : DialectSpec = @moondb.DialectSpec::custom(
  "cockroachdb",
  placeholder_style=@moondb.PlaceholderStyle::Dollar,
  ident_quote_open="\"",
  ident_quote_close="\"",
  supports_returning=true,
  supports_upsert=true,
  supports_transactions=true,
  supports_savepoints=true,
)

///|
pub fn is_sqlite(spec : DialectSpec) -> Bool {
  spec.name == "sqlite"
}

///|
pub fn is_postgres(spec : DialectSpec) -> Bool {
  spec.name == "postgres" || spec.name == "cockroachdb"
}

///|
pub fn is_mysql(spec : DialectSpec) -> Bool {
  spec.name == "mysql" || spec.name == "tidb"
}

///|
pub fn is_tidb(spec : DialectSpec) -> Bool {
  spec.name == "tidb"
}

///|
pub fn is_cockroach(spec : DialectSpec) -> Bool {
  spec.name == "cockroachdb"
}

///|
pub fn is_duckdb(spec : DialectSpec) -> Bool {
  spec.name == "duckdb"
}

///|
pub fn is_clickhouse(spec : DialectSpec) -> Bool {
  spec.name == "clickhouse"
}

///|
pub fn is_sqlserver(spec : DialectSpec) -> Bool {
  spec.name == "sqlserver"
}

///|
/// Quote an identifier using the dialect's configured delimiter pair, doubling
/// any embedded closing delimiter so it cannot break out of the identifier.
pub fn quote_ident(spec : DialectSpec, name : String) -> String {
  spec.quote_ident(name)
}

///|
/// Rewrite unquoted `?` placeholders to the target `DialectSpec`'s placeholder
/// style (`$1, $2, ...`, `@p1, @p2, ...`, `:1, :2, ...`, or custom prefix).
/// Skips single-quoted string literals and quoted identifiers (`"`, `` ` ``, `[...]`).
pub fn rewrite_placeholders(sql : String, spec : DialectSpec) -> String {
  match spec.placeholder_style {
    @moondb.PlaceholderStyle::Question => return sql
    _ => ()
  }
  let buf = StringBuilder()
  let mut idx : Int32 = 1
  let mut i = 0
  let n = sql.length()
  let mut in_single = false
  let mut in_double = false
  let mut in_backtick = false
  let mut in_bracket = false
  while i < n {
    let ch = sql[i]
    if in_single {
      buf.write_char(ch.unsafe_to_char())
      if ch == '\'' {
        if i + 1 < n && sql[i + 1] == '\'' {
          buf.write_char('\'')
          i = i + 2
          continue
        }
        in_single = false
      }
      i = i + 1
      continue
    }
    if in_double {
      buf.write_char(ch.unsafe_to_char())
      if ch == '"' {
        if i + 1 < n && sql[i + 1] == '"' {
          buf.write_char('"')
          i = i + 2
          continue
        }
        in_double = false
      }
      i = i + 1
      continue
    }
    if in_backtick {
      buf.write_char(ch.unsafe_to_char())
      if ch == '`' {
        if i + 1 < n && sql[i + 1] == '`' {
          buf.write_char('`')
          i = i + 2
          continue
        }
        in_backtick = false
      }
      i = i + 1
      continue
    }
    if in_bracket {
      buf.write_char(ch.unsafe_to_char())
      if ch == ']' {
        if i + 1 < n && sql[i + 1] == ']' {
          buf.write_char(']')
          i = i + 2
          continue
        }
        in_bracket = false
      }
      i = i + 1
      continue
    }
    match ch {
      '\'' => {
        in_single = true
        buf.write_char('\'')
      }
      '"' => {
        in_double = true
        buf.write_char('"')
      }
      '`' => {
        in_backtick = true
        buf.write_char('`')
      }
      '[' => {
        in_bracket = true
        buf.write_char('[')
      }
      '?' => {
        buf.write_string(spec.placeholder(idx))
        idx = idx + 1
      }
      _ => buf.write_char(ch.unsafe_to_char())
    }
    i = i + 1
  }
  buf.to_string()
}

///|
/// Whether `s` is a bare SQL identifier: a letter or `_`, then letters, digits or `_`.
pub fn is_ident(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i].to_int()
    let alpha = (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95
    let digit = c >= 48 && c <= 57
    if !(alpha || (i > 0 && digit)) {
      return false
    }
  }
  true
}
