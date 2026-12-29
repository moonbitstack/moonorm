///|
/// Build an optimistic-concurrency `UPDATE ... SET ..., ver = ver + 1 WHERE pk = ? AND ver = ?`
/// statement for `model` and `record` (`OR21`).
fn[T] build_versioned_update(
  model : @schema.Model[T],
  record : T,
  spec : @query.DialectSpec,
) -> (@query.Update, String, @moondb.Value) raise {
  let ver_col = match model.version_col {
    Some(c) => c
    None =>
      raise @moondb.DbError::QueryError(
        model.table + " has no version_col configured (use Model::with_version)",
      )
  }
  let pk_cols = model.pk_columns()
  let pairs = (model.to_columns)(record)
  let mut expected_ver : @moondb.Value? = None
  let mut stmt = @query.update(model.table)
  for pair in pairs {
    if pair.0 == ver_col {
      expected_ver = Some(pair.1)
    } else if !pk_cols.contains(pair.0) {
      stmt = stmt.set(pair.0, pair.1)
    }
  }
  let ver_val = match expected_ver {
    Some(v) => v
    None =>
      raise @moondb.DbError::QueryError(
        model.table + ": record missing version column " + ver_col,
      )
  }
  stmt = stmt.set_expr(ver_col, ver_col + " + 1")
  for pk in pk_cols {
    for pair in pairs {
      if pair.0 == pk {
        stmt = stmt.where_(pk, "=", pair.1)
      }
    }
  }
  stmt = stmt.where_(ver_col, "=", ver_val)
  ignore(spec)
  (stmt, ver_col, ver_val)
}

///|
/// Execute an optimistic-concurrency update for `record`, checking `rows_affected == 1`.
/// Raises `Refused::StaleData` if another writer modified the row first (`OR21`).
pub fn[T] Session::update_versioned(
  self : Session,
  model : @schema.Model[T],
  record : T,
) -> @moondb.ExecResult raise {
  let (stmt, ver_col, ver_val) = build_versioned_update(
    model,
    record,
    self.dialect,
  )
  let scoped = self.apply_update_tenant(model, stmt)
  let (sql, params) = scoped.build_for(self.dialect)
  let res = self.driver.execute(sql, params)
  if res.rows_affected != 1L {
    raise StaleData(
      model.table +
      ": concurrent modification detected on " +
      ver_col +
      "=" +
      ver_val.to_string(),
    )
  }
  res
}

///|
/// Async counterpart of `Session::update_versioned`.
pub async fn[T] AsyncSession::update_versioned(
  self : AsyncSession,
  model : @schema.Model[T],
  record : T,
) -> @moondb.ExecResult {
  let (stmt, ver_col, ver_val) = build_versioned_update(
    model,
    record,
    self.dialect,
  )
  let (sql, params) = stmt.build_for(self.dialect)
  let res = self.driver.execute(sql, params)
  if res.rows_affected != 1L {
    raise StaleData(
      model.table +
      ": concurrent modification detected on " +
      ver_col +
      "=" +
      ver_val.to_string(),
    )
  }
  res
}
