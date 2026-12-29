///|
/// Open composable query scope hook (`OR22`).
pub(open) trait QueryScope {
  fn apply(Self, String, @query.Select) -> @query.Select
}

///|
/// Soft-delete query scope filtering out rows where `<col> IS NOT NULL`.
pub(all) struct SoftDeleteScope {
  col : String
  only_trashed : Bool
}

///|
pub fn soft_delete_scope(
  col~ : String = "deleted_at",
  only_trashed~ : Bool = false,
) -> SoftDeleteScope {
  { col, only_trashed, }
}

///|
pub impl QueryScope for SoftDeleteScope with fn apply(
  self : SoftDeleteScope,
  _table : String,
  stmt : @query.Select,
) -> @query.Select {
  if self.only_trashed {
    stmt.where_(self.col, "!=", @moondb.Value::Null)
  } else {
    stmt.where_(self.col, "=", @moondb.Value::Null)
  }
}

///|
/// Multi-tenant row-level isolation scope injecting `<col> = <tenant_id>`.
pub(all) struct TenantScope {
  col : String
  tenant_id : String
}

///|
pub fn tenant_scope(
  tenant_id : String,
  col~ : String = "tenant_id",
) -> TenantScope {
  { col, tenant_id, }
}

///|
pub impl QueryScope for TenantScope with fn apply(
  self : TenantScope,
  _table : String,
  stmt : @query.Select,
) -> @query.Select {
  stmt.eq(self.col, @moondb.Value::Text(self.tenant_id))
}

///|
/// Attach a custom `QueryScope` to this session.
pub fn Session::with_scope(self : Session, scope : &QueryScope) -> Session {
  self.core.scopes.push(scope)
  self
}

///|
/// Bind this session to a tenant identifier for automatic row-level isolation.
pub fn Session::with_tenant(self : Session, tenant_id : String) -> Session {
  self.core.tenant = Some(tenant_id)
  self
}

///|
/// Bind this async session to a tenant identifier.
pub fn AsyncSession::with_tenant(
  self : AsyncSession,
  tenant_id : String,
) -> AsyncSession {
  self.core.tenant = Some(tenant_id)
  self
}

///|
/// Apply model soft-delete, session tenant, and custom scopes to a `Select`.
pub fn[T] Session::apply_scopes(
  self : Session,
  model : @schema.Model[T],
  stmt : @query.Select,
) -> @query.Select {
  let mut q = stmt
  if model.soft_delete_col is Some(sc) {
    q = q.where_(sc, "=", @moondb.Value::Null)
  }
  match (model.tenant_col, self.core.tenant) {
    (Some(tc), Some(tid)) => q = q.eq(tc, @moondb.Value::Text(tid))
    _ => ()
  }
  for scope in self.core.scopes {
    q = scope.apply(model.table, q)
  }
  q
}

///|
fn[T] Session::apply_update_tenant(
  self : Session,
  model : @schema.Model[T],
  stmt : @query.Update,
) -> @query.Update {
  match (model.tenant_col, self.core.tenant) {
    (Some(tc), Some(tid)) => stmt.where_(tc, "=", @moondb.Value::Text(tid))
    _ => stmt
  }
}

///|
fn[T] Session::stamp_tenant(
  self : Session,
  model : @schema.Model[T],
  columns : Array[(String, @moondb.Value)],
) -> Array[(String, @moondb.Value)] {
  match (model.tenant_col, self.core.tenant) {
    (Some(tc), Some(tid)) => {
      let out : Array[(String, @moondb.Value)] = []
      let mut found = false
      for pair in columns {
        if pair.0 == tc {
          out.push((tc, @moondb.Value::Text(tid)))
          found = true
        } else {
          out.push(pair)
        }
      }
      if !found {
        out.push((tc, @moondb.Value::Text(tid)))
      }
      out
    }
    _ => columns
  }
}

///|
/// Soft-delete `record` by setting its `soft_delete_col` to `timestamp`.
pub fn[T] Session::soft_delete_record(
  self : Session,
  model : @schema.Model[T],
  record : T,
  timestamp~ : String = "CURRENT_TIMESTAMP",
) -> @moondb.ExecResult raise @moondb.DbError {
  let col = match model.soft_delete_col {
    Some(c) => c
    None =>
      raise @moondb.DbError::QueryError(
        model.table +
        " has no soft_delete_col configured (use Model::with_soft_delete)",
      )
  }
  let pk_cols = model.pk_columns()
  let key = record_key(model, record)
  let mut stmt = @query.update(model.table).set(
    col,
    @moondb.Value::Text(timestamp),
  )
  for i = 0; i < pk_cols.length(); i = i + 1 {
    stmt = stmt.where_(pk_cols[i], "=", key[i])
  }
  let scoped = self.apply_update_tenant(model, stmt)
  let (sql, params) = scoped.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
/// Restore a soft-deleted `record` by setting its `soft_delete_col` back to `NULL`.
pub fn[T] Session::restore_record(
  self : Session,
  model : @schema.Model[T],
  record : T,
) -> @moondb.ExecResult raise @moondb.DbError {
  let col = match model.soft_delete_col {
    Some(c) => c
    None =>
      raise @moondb.DbError::QueryError(
        model.table +
        " has no soft_delete_col configured (use Model::with_soft_delete)",
      )
  }
  let pk_cols = model.pk_columns()
  let key = record_key(model, record)
  let mut stmt = @query.update(model.table).set(col, @moondb.Value::Null)
  for i = 0; i < pk_cols.length(); i = i + 1 {
    stmt = stmt.where_(pk_cols[i], "=", key[i])
  }
  let scoped = self.apply_update_tenant(model, stmt)
  let (sql, params) = scoped.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
/// Permanently delete `record` even when `soft_delete_col` is configured.
pub fn[T] Session::force_delete_record(
  self : Session,
  model : @schema.Model[T],
  record : T,
) -> @moondb.ExecResult raise @moondb.DbError {
  let pk_cols = model.pk_columns()
  let key = record_key(model, record)
  let mut stmt = @query.delete(model.table)
  for i = 0; i < pk_cols.length(); i = i + 1 {
    stmt = stmt.where_(pk_cols[i], "=", key[i])
  }
  match (model.tenant_col, self.core.tenant) {
    (Some(tc), Some(tid)) =>
      stmt = stmt.where_(tc, "=", @moondb.Value::Text(tid))
    _ => ()
  }
  let (sql, params) = stmt.build_for(self.dialect)
  self.driver.execute(sql, params)
}

///|
/// Fetch all rows of `model` including soft-deleted rows.
pub fn[T] Session::with_trashed(
  self : Session,
  model : @schema.Model[T],
  stmt~ : @query.Select? = None,
) -> Array[T] raise @moondb.DbError {
  let mut q = match stmt {
    Some(s) => s
    None => model.select()
  }
  match (model.tenant_col, self.core.tenant) {
    (Some(tc), Some(tid)) => q = q.eq(tc, @moondb.Value::Text(tid))
    _ => ()
  }
  let (sql, params) = q.build()
  model.map_rows(self.driver.query(sql, params))
}

///|
/// Fetch only soft-deleted rows of `model`.
pub fn[T] Session::only_trashed(
  self : Session,
  model : @schema.Model[T],
  stmt~ : @query.Select? = None,
) -> Array[T] raise @moondb.DbError {
  let col = match model.soft_delete_col {
    Some(c) => c
    None =>
      raise @moondb.DbError::QueryError(
        model.table +
        " has no soft_delete_col configured (use Model::with_soft_delete)",
      )
  }
  let base = match stmt {
    Some(s) => s
    None => model.select()
  }
  let mut q = base.where_(col, "!=", @moondb.Value::Null)
  match (model.tenant_col, self.core.tenant) {
    (Some(tc), Some(tid)) => q = q.eq(tc, @moondb.Value::Text(tid))
    _ => ()
  }
  let (sql, params) = q.build()
  model.map_rows(self.driver.query(sql, params))
}
