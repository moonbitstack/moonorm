///|
test "OR17 OrmConfig @moonknob merge and 8-dialect DSN parsing" {
  let base = OrmConfig::production()
  let merged = base.merge(default_page_size=Some(10), echo_sql=Some(true))
  assert_eq(merged.default_page_size, 10)
  assert_eq(merged.max_page_size, 500)
  assert_eq(merged.in_batch_size, 500)
  assert_eq(merged.echo_sql, true)
  assert_eq(parse_dsn("tidb://root@localhost:4000/test").dialect.name, "tidb")
  assert_eq(
    parse_dsn("cockroachdb://root@localhost:26257/db").dialect.name,
    "cockroachdb",
  )
  assert_eq(parse_dsn("duckdb:///local.db").dialect.name, "duckdb")
  assert_eq(
    parse_dsn("clickhouse://localhost:8123/default").dialect.name,
    "clickhouse",
  )
  assert_eq(
    parse_dsn("mssql://sa:pw@localhost:1433/app").dialect.name,
    "sqlserver",
  )
}
