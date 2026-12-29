///|
test "OR13 dirty_columns minimal diff" {
  let base = [
    ("id", @moondb.Value::Int(1)),
    ("name", @moondb.Value::Text("ada")),
    ("age", @moondb.Value::Int(36)),
  ]
  let cur = [
    ("id", @moondb.Value::Int(1)),
    ("name", @moondb.Value::Text("ada")),
    ("age", @moondb.Value::Int(37)),
  ]
  let diff = dirty_columns(base, cur, ["id"])
  assert_eq(diff.length(), 2)
  assert_eq(diff[0].0, "id")
  assert_eq(diff[1].0, "age")
}

///|
test "OR20 PageCursor round-trip and seek_select" {
  let cur = encode_cursor(@moondb.Value::Int64(42L), @moondb.Value::Int64(99L))
  let decoded = decode_cursor(cur)
  assert_eq(
    decoded,
    Some((@moondb.Value::Int64(42L), @moondb.Value::Int64(99L))),
  )
  let q = seek_select(
    @query.select("posts"),
    "created_at",
    "id",
    cursor=Some(cur),
    size=10,
  )
  let (sql, params) = q.build()
  assert_true(sql.contains("ORDER BY created_at ASC, id ASC LIMIT 11"))
  assert_eq(params.length(), 3)
}

///|
test "OR22 SoftDeleteScope and TenantScope" {
  let sd = soft_delete_scope(col="deleted_at")
  let (s1, _) = QueryScope::apply(sd, "users", @query.select("users")).build()
  assert_true(s1.contains("deleted_at IS NULL"))
  let ts = tenant_scope("acme", col="tenant_id")
  let (s2, p2) = QueryScope::apply(ts, "users", @query.select("users")).build()
  assert_true(s2.contains("tenant_id = ?"))
  assert_eq(p2, [@moondb.Value::Text("acme")])
}
