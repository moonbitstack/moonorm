///|
test "Predicate::regexp renders dialect-aware operators and evaluates via moonregex" {
  let (pg_sql, pg_params) = Predicate::regexp(
    "email",
    "^ada@",
    dialect=Postgres,
  ).build()
  assert_eq(pg_sql, "email ~ ?")
  assert_eq(pg_params, [@moondb.Value::Text("^ada@")])

  let (sq_sql, _) = Predicate::regexp("email", "^ada@", dialect=Sqlite).build()
  assert_eq(sq_sql, "email REGEXP ?")

  assert_true(regexp_matches("^ada@.*\\.org$", "ada@lovelace.org"))
  assert_false(regexp_matches("^ada@.*\\.org$", "grace@hopper.org"))
}
