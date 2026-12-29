///|
/// Batch-insert `records` using chunked multi-row `INSERT` statements
/// respecting `batch_size` (default `500`).
pub fn[T] Session::bulk_insert(
  self : Session,
  model : @schema.Model[T],
  records : Array[T],
  batch_size~ : Int32 = 500,
) -> Int64 raise @moondb.DbError {
  if records.length() == 0 {
    return 0L
  }
  let step = if batch_size < 1 { 1 } else { batch_size }
  let mut total = 0L
  let mut i = 0
  while i < records.length() {
    let end = if i + step < records.length() {
      i + step
    } else {
      records.length()
    }
    let first_pairs = (model.to_columns)(records[i])
    let mut stmt = @query.insert(model.table)
    for pair in first_pairs {
      stmt = stmt.set(pair.0, pair.1)
    }
    for j = i + 1; j < end; j = j + 1 {
      let pairs = (model.to_columns)(records[j])
      let row_vals : Array[@moondb.Value] = []
      for pair in pairs {
        row_vals.push(pair.1)
      }
      stmt = stmt.values(row_vals)
    }
    let (sql, params) = stmt.build_for(self.dialect)
    let res = self.driver.execute(sql, params)
    total = total + res.rows_affected
    i = end
  }
  total
}

///|
/// Async batch-insert `records` using chunked multi-row `INSERT` statements.
pub async fn[T] AsyncSession::bulk_insert(
  self : AsyncSession,
  model : @schema.Model[T],
  records : Array[T],
  batch_size~ : Int32 = 500,
) -> Int64 raise @moondb.DbError {
  if records.length() == 0 {
    return 0L
  }
  let step = if batch_size < 1 { 1 } else { batch_size }
  let mut total = 0L
  let mut i = 0
  while i < records.length() {
    let end = if i + step < records.length() {
      i + step
    } else {
      records.length()
    }
    let first_pairs = (model.to_columns)(records[i])
    let mut stmt = @query.insert(model.table)
    for pair in first_pairs {
      stmt = stmt.set(pair.0, pair.1)
    }
    for j = i + 1; j < end; j = j + 1 {
      let pairs = (model.to_columns)(records[j])
      let row_vals : Array[@moondb.Value] = []
      for pair in pairs {
        row_vals.push(pair.1)
      }
      stmt = stmt.values(row_vals)
    }
    let (sql, params) = stmt.build_for(self.dialect)
    let res = self.driver.execute(sql, params)
    total = total + res.rows_affected
    i = end
  }
  total
}
