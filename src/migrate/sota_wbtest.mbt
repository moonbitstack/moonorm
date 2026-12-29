///|
test "OR16 SHA-256 checksum and OR23 advisory lock SQL" {
  let r1 = Revision::new(
    id="0001",
    name="init",
    up=[create_table("u", [@schema.column("id", IntType, primary_key=true)])],
    down=[drop_table("u")],
  )
  let r2 = Revision::new(
    id="0001",
    name="init",
    up=[create_table("u", [@schema.column("id", BigIntType, primary_key=true)])],
    down=[drop_table("u")],
  )
  let h1 = revision_checksum(r1, dialect=@query.postgres_spec)
  let h2 = revision_checksum(r2, dialect=@query.postgres_spec)
  assert_eq(h1.length(), 64)
  assert_true(h1 != h2)
  assert_eq(
    advisory_lock_sql(@query.postgres_spec, lock_id=123L),
    Some("SELECT pg_advisory_lock(123)"),
  )
  assert_eq(
    advisory_unlock_sql(@query.postgres_spec, lock_id=123L),
    Some("SELECT pg_advisory_unlock(123)"),
  )
  assert_true(advisory_lock_sql(@query.mysql_spec) is Some(_))
  assert_true(advisory_lock_sql(@query.sqlserver_spec) is Some(_))
  assert_eq(advisory_lock_sql(@query.sqlite_spec), None)
}
