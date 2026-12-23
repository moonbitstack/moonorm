///|
test "moonorm formal laws" {
  assert_eq(@laws.clamp_limit(0), 1)
  assert_eq(@laws.clamp_limit(5000), 1000)
  assert_eq(@laws.clamp_limit(50), 50)
  assert_eq(@laws.clamp_offset(-3), 0)
  assert_eq(@laws.clamp_offset(20), 20)
  assert_eq(@laws.page_end(20, 50), 70)
  assert_eq(@laws.savepoint_rollback_restores(10, 5), 10)
  assert_eq(@laws.savepoint_rollback_restores(0, 42), 0)
}
