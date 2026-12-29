///|
test "open DialectSpec presets and helpers" {
  assert_eq(sqlite_spec.name, "sqlite")
  assert_eq(postgres_spec.name, "postgres")
  assert_eq(mysql_spec.name, "mysql")
  assert_eq(tidb_spec.name, "tidb")
  assert_eq(cockroach_spec.name, "cockroachdb")
  assert_eq(duckdb_spec.name, "duckdb")
  assert_eq(clickhouse_spec.name, "clickhouse")
  assert_eq(sqlserver_spec.name, "sqlserver")
  assert_true(is_sqlite(sqlite_spec))
  assert_true(is_postgres(postgres_spec))
  assert_true(is_postgres(cockroach_spec))
  assert_true(is_mysql(mysql_spec))
  assert_true(is_mysql(tidb_spec))
  assert_true(is_sqlserver(sqlserver_spec))
  assert_eq(
    rewrite_placeholders(
      "SELECT '?' AS lit, a FROM t WHERE b = ? AND c = ?", postgres_spec,
    ),
    "SELECT '?' AS lit, a FROM t WHERE b = $1 AND c = $2",
  )
  assert_eq(
    rewrite_placeholders(
      "SELECT a FROM t WHERE b = ? AND c = ?", sqlserver_spec,
    ),
    "SELECT a FROM t WHERE b = @p1 AND c = @p2",
  )
  assert_eq(quote_ident(postgres_spec, "a\"b"), "\"a\"\"b\"")
}
