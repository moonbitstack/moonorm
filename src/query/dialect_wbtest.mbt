///|
test "Dialect::spec and Dialect::from_spec round-trip known dialects" {
  assert_eq(Dialect::Sqlite.spec().name, "sqlite")
  assert_eq(Dialect::Postgres.spec().name, "postgres")
  assert_eq(Dialect::Mysql.spec().name, "mysql")
  assert_true(
    Dialect::from_spec(Dialect::Sqlite.spec()) == Some(Dialect::Sqlite),
  )
  assert_true(
    Dialect::from_spec(Dialect::Postgres.spec()) == Some(Dialect::Postgres),
  )
  assert_true(Dialect::from_spec(Dialect::Mysql.spec()) == Some(Dialect::Mysql))
  let custom = @moondb.DialectSpec::custom("duckdb")
  assert_true(Dialect::from_spec(custom) is None)
}
