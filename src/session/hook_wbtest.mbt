// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct TraceInterceptor {
  events : Array[String]
}

///|
impl Interceptor for TraceInterceptor with fn before_flush(self, _ctx) {
  self.events.push("before_flush")
}

///|
impl Interceptor for TraceInterceptor with fn after_flush(self, _ctx) {
  self.events.push("after_flush")
}

///|
impl Interceptor for TraceInterceptor with fn before_execute(self, sql, _params) {
  self.events.push("exec:" + sql)
}

///|
test "Interceptor fires around flush and execute on Session" {
  let drv = SpyDriver::new([])
  let sess = Session::new(drv)
  let trace : TraceInterceptor = { events: [], }
  sess.add_interceptor(trace)
  sess.execute("SELECT 1", []) |> ignore
  sess.add_record(book_model(), { id: 1, title: "A", author_id: 1, })
  sess.flush()
  assert_eq(trace.events, ["exec:SELECT 1", "before_flush", "after_flush"])
}

///|
async test "Interceptor fires around flush and execute on AsyncSession" {
  let drv = AsyncSpyDriver::new([])
  let sess = AsyncSession::new(drv)
  let trace : TraceInterceptor = { events: [], }
  sess.add_interceptor(trace)
  sess.execute("SELECT 2", []) |> ignore
  sess.add_record(book_model(), { id: 2, title: "B", author_id: 1, })
  sess.flush()
  assert_eq(trace.events, ["exec:SELECT 2", "before_flush", "after_flush"])
}

///|
test "Session::begin_with restores read_only pragma when begin fails" {
  let drv = SpyDriver::new([])
  let sess = Session::new(drv)
  sess.begin_with({ isolation: None, read_only: true, })
  sess.rollback()
  assert_eq(drv.log.contains("PRAGMA query_only = 0"), true)
}

///|
async test "AsyncSession::begin_with restores read_only pragma on rollback and commit" {
  let drv = AsyncSpyDriver::new([])
  let sess = AsyncSession::new(drv)
  sess.begin_with({ isolation: None, read_only: true, })
  sess.rollback()
  assert_eq(drv.log, [
    "PRAGMA query_only = 1", "BEGIN", "ROLLBACK", "PRAGMA query_only = 0",
  ])
  let drv2 = AsyncSpyDriver::new([])
  let sess2 = AsyncSession::new(drv2)
  sess2.begin_with({ isolation: None, read_only: true, })
  sess2.commit()
  assert_eq(drv2.log, [
    "PRAGMA query_only = 1", "BEGIN", "COMMIT", "PRAGMA query_only = 0",
  ])
}

///|
struct FailingBeginDriver {
  log : Array[String]
}

///|
impl @moondb.Driver for FailingBeginDriver with fn execute(self, sql, _params) {
  self.log.push(sql)
  { rows_affected: 0L, last_insert_id: 0L, }
}

///|
impl @moondb.Driver for FailingBeginDriver with fn query(_self, _sql, _params) {
  []
}

///|
impl @moondb.Driver for FailingBeginDriver with fn begin(self) {
  self.log.push("BEGIN")
  raise @moondb.DbError::QueryError("begin failed")
}

///|
impl @moondb.Driver for FailingBeginDriver with fn commit(_self) {

}

///|
impl @moondb.Driver for FailingBeginDriver with fn rollback(_self) {

}

///|
impl @moondb.Driver for FailingBeginDriver with fn close(_self) {

}

///|
pub extend FailingBeginDriver with @moondb.Driver::{
  execute,
  begin,
  ping,
  close,
  query_stream,
  commit,
  query,
  rollback,
  prepare,
  dialect,
  capabilities,
}

///|
test "begin_with restores query_only pragma when driver begin raises" {
  let drv : FailingBeginDriver = { log: [], }
  let sess = Session::new(drv)
  let raised = try {
    sess.begin_with({ isolation: None, read_only: true, })
    false
  } catch {
    _ => true
  }
  assert_eq(raised, true)
  assert_eq(drv.log, ["PRAGMA query_only = 1", "BEGIN", "PRAGMA query_only = 0"])
}
