// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Select::where_regexp renders dialect-specific regex operator" {
  let (pg_sql, pg_params) = select("users")
    .where_regexp("email", "^ada@", dialect=postgres_spec)
    .build()
  assert_true(pg_sql.contains("email ~ ?"))
  assert_eq(pg_params, [@moondb.Value::Text("^ada@")])

  let (sq_sql, sq_params) = select("users")
    .where_regexp("email", "^ada@", dialect=sqlite_spec)
    .build()
  assert_true(sq_sql.contains("email REGEXP ?"))
  assert_eq(sq_params, [@moondb.Value::Text("^ada@")])
  assert_eq(try! regexp_matches("^ada@", "ada@moonbit.org"), true)
  assert_eq(try! regexp_matches("^ada@", "bob@moonbit.org"), false)
}
