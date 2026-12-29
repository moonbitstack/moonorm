///|
/// An explicit unit of work over an `@moondb.AsyncDriver`.
pub struct AsyncSession {
  driver : &@moondb.AsyncDriver
  dialect : @query.DialectSpec
  core : Core
}

///|
/// Wrap a connected async driver in a session. Defaults to `driver.dialect().spec()`.
pub fn AsyncSession::new(
  driver : &@moondb.AsyncDriver,
  dialect~ : @query.DialectSpec? = None,
) -> AsyncSession {
  let spec = match dialect {
    Some(d) => d
    None => driver.dialect().spec()
  }
  { driver, dialect: spec, core: Core::new(), }
}

///|
pub fn AsyncSession::dialect(self : AsyncSession) -> @query.DialectSpec {
  self.dialect
}

///|
pub fn AsyncSession::state(self : AsyncSession) -> SessionState {
  self.core.state
}

///|
pub fn AsyncSession::savepoint_depth(self : AsyncSession) -> Int32 {
  self.core.marks.length()
}

///|
pub async fn AsyncSession::execute(
  self : AsyncSession,
  sql : String,
  params : Array[@moondb.Value],
) -> @moondb.ExecResult raise @moondb.DbError {
  for interceptor in self.core.interceptors {
    interceptor.before_execute(sql, params)
  }
  self.driver.execute(sql, params)
}

///|
pub async fn AsyncSession::query(
  self : AsyncSession,
  sql : String,
  params : Array[@moondb.Value],
) -> Array[@moondb.Row] raise @moondb.DbError {
  for interceptor in self.core.interceptors {
    interceptor.before_execute(sql, params)
  }
  self.driver.query(sql, params)
}

///|
pub async fn AsyncSession::add(
  self : AsyncSession,
  stmt : @query.Insert,
) -> @moondb.ExecResult raise @moondb.DbError {
  let (sql, params) = stmt.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
pub async fn AsyncSession::fetch(
  self : AsyncSession,
  stmt : @query.Select,
) -> Array[@moondb.Row] raise @moondb.DbError {
  let (sql, params) = stmt.build()
  self.driver.query(sql, params)
}

///|
pub async fn AsyncSession::scalar(
  self : AsyncSession,
  stmt : @query.Select,
) -> @moondb.Value? raise @moondb.DbError {
  let rows = self.fetch(stmt)
  if rows.length() == 0 {
    return None
  }
  Some(rows[0].get(0))
}

///|
pub async fn AsyncSession::scalars(
  self : AsyncSession,
  stmt : @query.Select,
) -> Array[@moondb.Value] raise @moondb.DbError {
  let out : Array[@moondb.Value] = []
  for row in self.fetch(stmt) {
    out.push(row.get(0))
  }
  out
}

///|
pub async fn AsyncSession::query_stream(
  self : AsyncSession,
  sql : String,
  params : Array[@moondb.Value],
) -> &@moondb.AsyncCursor raise @moondb.DbError {
  self.driver.query_stream(sql, params)
}

///|
pub async fn AsyncSession::stream(
  self : AsyncSession,
  stmt : @query.Select,
) -> &@moondb.AsyncCursor raise @moondb.DbError {
  let (sql, params) = stmt.build()
  self.driver.query_stream(sql, params)
}

///|
pub async fn[T] AsyncSession::stream_as(
  self : AsyncSession,
  model : @schema.Model[T],
  stmt : @query.Select,
) -> AsyncRowStream[T] raise @moondb.DbError {
  let (sql, params) = stmt.build()
  { cursor: self.driver.query_stream(sql, params), model, }
}

///|
pub async fn AsyncSession::modify(
  self : AsyncSession,
  stmt : @query.Update,
) -> @moondb.ExecResult raise @moondb.DbError {
  let (sql, params) = stmt.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
pub async fn AsyncSession::remove(
  self : AsyncSession,
  stmt : @query.Delete,
) -> @moondb.ExecResult raise @moondb.DbError {
  let (sql, params) = stmt.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
pub async fn AsyncSession::modify_versioned(
  self : AsyncSession,
  stmt : @query.Update,
  what~ : String = "row",
) -> @moondb.ExecResult {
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
pub async fn AsyncSession::begin(
  self : AsyncSession,
) -> Unit raise @moondb.DbError {
  self.driver.begin()
}

///|
async fn AsyncSession::end_transaction(
  self : AsyncSession,
) -> Unit raise @moondb.DbError {
  let restore = self.core.restore
  self.core.restore = []
  for statement in restore {
    self.driver.execute(statement, []) |> ignore
  }
}

///|
pub async fn AsyncSession::commit(
  self : AsyncSession,
) -> Unit raise @moondb.DbError {
  self.core.fire(HookContext::new(BeforeCommit))
  self.flush()
  self.driver.commit()
  self.end_transaction()
  self.core.clear_poison()
  self.core.fire(HookContext::new(AfterCommit))
}

///|
pub async fn AsyncSession::transaction(
  self : AsyncSession,
  body : async () -> Unit raise @moondb.DbError,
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
pub async fn AsyncSession::rollback(
  self : AsyncSession,
) -> Unit raise @moondb.DbError {
  self.core.discard()
  self.driver.rollback()
  self.end_transaction()
  self.core.fire(HookContext::new(AfterRollback))
}

///|
pub async fn AsyncSession::begin_with(
  self : AsyncSession,
  opts : TxOptions,
) -> Unit raise @moondb.DbError {
  let stmts = opts.to_sql(self.dialect)
  self.core.restore = opts.restore_sql(self.dialect)
  let outcome : Result[Unit, @moondb.DbError] = try {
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
    Ok(())
  } catch {
    e => Err(e)
  }
  match outcome {
    Ok(_) => ()
    Err(e) => {
      self.end_transaction() catch {
        _ => ()
      }
      raise e
    }
  }
}

///|
pub async fn[T] AsyncSession::create_table(
  self : AsyncSession,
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
pub async fn[T] AsyncSession::insert_record(
  self : AsyncSession,
  model : @schema.Model[T],
  record : T,
) -> @moondb.ExecResult raise @moondb.DbError {
  let columns = (model.to_columns)(record)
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
pub async fn[T] AsyncSession::fetch_as(
  self : AsyncSession,
  model : @schema.Model[T],
  stmt : @query.Select,
) -> Array[T] raise @moondb.DbError {
  let (sql, params) = stmt.build()
  model.map_rows(self.driver.query(sql, params))
}

///|
pub async fn[T] AsyncSession::all(
  self : AsyncSession,
  model : @schema.Model[T],
) -> Array[T] raise @moondb.DbError {
  self.fetch_as(model, model.select())
}

///|
pub async fn AsyncSession::close(self : AsyncSession) -> Unit noraise {
  if !(self.core.state is Closed) {
    self.core.discard()
    self.core.state = Closed
    self.driver.close() catch {
      _ => ()
    }
  }
}

///|
pub impl @moonsync.AsyncClosable for AsyncSession with fn close_async(
  self : AsyncSession,
) -> Unit {
  self.close()
}

///|
pub async fn[D : @moondb.AsyncDriver, T] AsyncSession::with_pool(
  pool : @apool.AsyncPool[D],
  f : async (AsyncSession) -> T raise @moondb.DbError,
  dialect~ : @query.DialectSpec? = None,
) -> T raise @moondb.DbError {
  pool.with_conn(conn => f(AsyncSession::new(conn, dialect~)))
}
