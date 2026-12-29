///|
pub fn Session::savepoint(
  self : Session,
  name : String,
) -> @moondb.ExecResult raise @moondb.DbError {
  if !@query.is_ident(name) {
    raise @moondb.DbError::QueryError("invalid savepoint name: " + name)
  }
  let res = self.driver.execute("SAVEPOINT " + name, [])
  self.core.open_mark(name)
  res
}

///|
pub fn Session::rollback_to(
  self : Session,
  name : String,
) -> @moondb.ExecResult raise @moondb.DbError {
  if !@query.is_ident(name) {
    raise @moondb.DbError::QueryError("invalid savepoint name: " + name)
  }
  let res = self.driver.execute("ROLLBACK TO SAVEPOINT " + name, [])
  self.core.rewind_to(name) |> ignore
  res
}

///|
pub fn Session::release(
  self : Session,
  name : String,
) -> @moondb.ExecResult raise @moondb.DbError {
  if !@query.is_ident(name) {
    raise @moondb.DbError::QueryError("invalid savepoint name: " + name)
  }
  let res = self.driver.execute("RELEASE SAVEPOINT " + name, [])
  self.core.close_mark(name)
  res
}

///|
pub fn Session::begin_nested(self : Session) -> Savepoint raise @moondb.DbError {
  self.core.sp_seq = self.core.sp_seq + 1
  let name = "moonorm_sp_" + self.core.sp_seq.to_string()
  self.driver.execute("SAVEPOINT " + name, []) |> ignore
  self.core.open_mark(name)
  { sess: self, name, depth: self.core.marks.length(), finished: false, }
}

///|
pub async fn AsyncSession::savepoint(
  self : AsyncSession,
  name : String,
) -> @moondb.ExecResult raise @moondb.DbError {
  if !@query.is_ident(name) {
    raise @moondb.DbError::QueryError("invalid savepoint name: " + name)
  }
  let res = self.driver.execute("SAVEPOINT " + name, [])
  self.core.open_mark(name)
  res
}

///|
pub async fn AsyncSession::rollback_to(
  self : AsyncSession,
  name : String,
) -> @moondb.ExecResult raise @moondb.DbError {
  if !@query.is_ident(name) {
    raise @moondb.DbError::QueryError("invalid savepoint name: " + name)
  }
  let res = self.driver.execute("ROLLBACK TO SAVEPOINT " + name, [])
  self.core.rewind_to(name) |> ignore
  res
}

///|
pub async fn AsyncSession::release(
  self : AsyncSession,
  name : String,
) -> @moondb.ExecResult raise @moondb.DbError {
  if !@query.is_ident(name) {
    raise @moondb.DbError::QueryError("invalid savepoint name: " + name)
  }
  let res = self.driver.execute("RELEASE SAVEPOINT " + name, [])
  self.core.close_mark(name)
  res
}

///|
pub async fn AsyncSession::begin_nested(
  self : AsyncSession,
) -> AsyncSavepoint raise @moondb.DbError {
  self.core.sp_seq = self.core.sp_seq + 1
  let name = "moonorm_sp_" + self.core.sp_seq.to_string()
  self.driver.execute("SAVEPOINT " + name, []) |> ignore
  self.core.open_mark(name)
  { sess: self, name, depth: self.core.marks.length(), finished: false, }
}
