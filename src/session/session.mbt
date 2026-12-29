///|
/// An explicit unit-of-work over a `@moondb.Driver`.
pub struct Session {
  driver : &@moondb.Driver
  dialect : @query.DialectSpec
  core : Core
}

///|
/// Wrap a connected driver in a session. Defaults to `driver.dialect().spec()`.
pub fn Session::new(
  driver : &@moondb.Driver,
  dialect~ : @query.DialectSpec? = None,
) -> Session {
  let spec = match dialect {
    Some(d) => d
    None => driver.dialect().spec()
  }
  { driver, dialect: spec, core: Core::new(), }
}

///|
pub fn Session::dialect(self : Session) -> @query.DialectSpec {
  self.dialect
}

///|
pub fn Session::state(self : Session) -> SessionState {
  self.core.state
}

///|
pub fn Session::savepoint_depth(self : Session) -> Int32 {
  self.core.marks.length()
}

///|
pub fn Session::execute(
  self : Session,
  sql : String,
  params : Array[@moondb.Value],
) -> @moondb.ExecResult raise @moondb.DbError {
  for interceptor in self.core.interceptors {
    interceptor.before_execute(sql, params)
  }
  self.driver.execute(sql, params)
}

///|
pub fn Session::query(
  self : Session,
  sql : String,
  params : Array[@moondb.Value],
) -> Array[@moondb.Row] raise @moondb.DbError {
  for interceptor in self.core.interceptors {
    interceptor.before_execute(sql, params)
  }
  self.driver.query(sql, params)
}

///|
pub fn Session::add(
  self : Session,
  stmt : @query.Insert,
) -> @moondb.ExecResult raise @moondb.DbError {
  let (sql, params) = stmt.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
pub fn Session::fetch(
  self : Session,
  stmt : @query.Select,
) -> Array[@moondb.Row] raise @moondb.DbError {
  let (sql, params) = stmt.build()
  self.driver.query(sql, params)
}

///|
pub fn Session::scalar(
  self : Session,
  stmt : @query.Select,
) -> @moondb.Value? raise @moondb.DbError {
  let rows = self.fetch(stmt)
  if rows.length() == 0 {
    return None
  }
  Some(rows[0].get(0))
}

///|
pub fn Session::scalars(
  self : Session,
  stmt : @query.Select,
) -> Array[@moondb.Value] raise @moondb.DbError {
  let out : Array[@moondb.Value] = []
  for row in self.fetch(stmt) {
    out.push(row.get(0))
  }
  out
}

///|
pub fn Session::query_stream(
  self : Session,
  sql : String,
  params : Array[@moondb.Value],
) -> &@moondb.Cursor raise @moondb.DbError {
  self.driver.query_stream(sql, params)
}

///|
pub fn Session::stream(
  self : Session,
  stmt : @query.Select,
) -> &@moondb.Cursor raise @moondb.DbError {
  let (sql, params) = stmt.build()
  self.driver.query_stream(sql, params)
}

///|
pub fn[T] Session::stream_as(
  self : Session,
  model : @schema.Model[T],
  stmt : @query.Select,
) -> RowStream[T] raise @moondb.DbError {
  let (sql, params) = stmt.build()
  { cursor: self.driver.query_stream(sql, params), model, }
}

///|
pub fn Session::modify(
  self : Session,
  stmt : @query.Update,
) -> @moondb.ExecResult raise @moondb.DbError {
  let (sql, params) = stmt.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
pub fn Session::remove(
  self : Session,
  stmt : @query.Delete,
) -> @moondb.ExecResult raise @moondb.DbError {
  let (sql, params) = stmt.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
/// A conflict or invariant violation refused by the ORM (`OR13`, `OR21`).
pub(all) suberror Refused {
  Conflict(String)
  StaleData(String)
  NeedsRollback(String)
  ChecksumMismatch(String)
}

///|
pub impl Show for Refused with fn output(self : Refused, logger : &Logger) -> Unit {
  match self {
    Conflict(m) => logger.write_string("Refused(Conflict): " + m)
    StaleData(m) => logger.write_string("Refused(StaleData): " + m)
    NeedsRollback(m) => logger.write_string("Refused(NeedsRollback): " + m)
    ChecksumMismatch(m) =>
      logger.write_string("Refused(ChecksumMismatch): " + m)
  }
}

///|
pub fn Session::modify_versioned(
  self : Session,
  stmt : @query.Update,
  what~ : String = "row",
) -> @moondb.ExecResult raise {
  let (sql, params) = stmt.build()
  let res = self.driver.execute(sql, params)
  if res.rows_affected == 0L {
    raise Conflict(
      what + " was modified concurrently: no row matched the expected version",
    )
  }
  res
}

///|
pub fn Session::begin(self : Session) -> Unit raise @moondb.DbError {
  self.driver.begin()
}

///|
fn Session::end_transaction(self : Session) -> Unit raise @moondb.DbError {
  let restore = self.core.restore
  self.core.restore = []
  for statement in restore {
    self.driver.execute(statement, []) |> ignore
  }
}

///|
pub fn Session::commit(self : Session) -> Unit raise @moondb.DbError {
  self.core.fire(HookContext::new(BeforeCommit))
  self.flush()
  self.driver.commit()
  self.end_transaction()
  self.core.clear_poison()
  self.core.fire(HookContext::new(AfterCommit))
}

///|
pub fn Session::transaction(
  self : Session,
  body : () -> Unit raise @moondb.DbError,
) -> Unit raise @moondb.DbError {
  self.driver.begin()
  let outcome = try {
    body()
    Ok(())
  } catch {
    e => Err(e)
  }
  match outcome {
    Ok(_) => {
      self.driver.commit()
      self.end_transaction()
      self.core.clear_poison()
    }
    Err(e) => {
      let undone = try {
        self.driver.rollback()
        Ok(())
      } catch {
        _ => Err(())
      }
      ignore(undone)
      let restored = try {
        self.end_transaction()
        Ok(())
      } catch {
        _ => Err(())
      }
      ignore(restored)
      self.core.clear_poison()
      raise e
    }
  }
}

///|
pub fn Session::rollback(self : Session) -> Unit raise @moondb.DbError {
  self.core.discard()
  self.driver.rollback()
  self.end_transaction()
  self.core.fire(HookContext::new(AfterRollback))
}

///|
fn tx_opts_before_begin(dialect : @query.DialectSpec) -> Bool {
  !@query.is_postgres(dialect)
}

///|
pub fn Session::begin_with(
  self : Session,
  opts : TxOptions,
) -> Unit raise @moondb.DbError {
  let stmts = opts.to_sql(self.dialect)
  self.core.restore = opts.restore_sql(self.dialect)
  errdefer (self.end_transaction() catch { _ => () })
  if tx_opts_before_begin(self.dialect) {
    for s in stmts {
      self.driver.execute(s, []) |> ignore
    }
    self.driver.begin()
  } else {
    self.driver.begin()
    for s in stmts {
      self.driver.execute(s, []) |> ignore
    }
  }
}

///|
pub fn[T] Session::create_table(
  self : Session,
  model : @schema.Model[T],
  if_not_exists~ : Bool = false,
) -> @moondb.ExecResult raise @moondb.DbError {
  let made = self.driver.execute(
    model.create_table_sql_for(self.dialect, if_not_exists~),
    [],
  )
  for statement in model.create_indexes_sql_for(self.dialect, if_not_exists~) {
    self.driver.execute(statement, []) |> ignore
  }
  made
}

///|
pub fn[T] Session::insert_record(
  self : Session,
  model : @schema.Model[T],
  record : T,
) -> @moondb.ExecResult raise @moondb.DbError {
  let mut columns = (model.to_columns)(record)
  columns = self.stamp_tenant(model, columns)
  let ctx = HookContext::new(BeforeInsert, table=model.table, columns~)
  self.core.fire(ctx)
  let statements = insert_statements(
    model.split_columns(ctx.columns),
    self.dialect,
  )
  let mut result : @moondb.ExecResult = {
    rows_affected: 0L,
    last_insert_id: 0L,
  }
  let mut last_sql = ""
  let mut last_params : Array[@moondb.Value] = []
  for statement in statements {
    let (sql, params) = statement
    result = self.driver.execute(sql, params)
    last_sql = sql
    last_params = params
  }
  let done = HookContext::new(
    AfterInsert,
    table=model.table,
    columns=ctx.columns,
  )
  done.sql = last_sql
  done.params = last_params
  self.core.fire(done)
  result
}

///|
pub fn[T] Session::fetch_as(
  self : Session,
  model : @schema.Model[T],
  stmt : @query.Select,
) -> Array[T] raise @moondb.DbError {
  let scoped = self.apply_scopes(model, stmt)
  let (sql, params) = scoped.build()
  model.map_rows(self.driver.query(sql, params))
}

///|
pub fn[T] Session::all(
  self : Session,
  model : @schema.Model[T],
) -> Array[T] raise @moondb.DbError {
  self.fetch_as(model, model.select())
}

///|
pub fn Session::close(self : Session) -> Unit {
  if !(self.core.state is Closed) {
    self.core.discard()
    self.core.state = Closed
    self.driver.close()
  }
}

///|
pub impl @moonsync.Closable for Session with fn close_sync(self : Session) -> Unit {
  self.close()
}

///|
pub extend Refused with Show::{to_string, output}
