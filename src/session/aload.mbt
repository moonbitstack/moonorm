///|
pub async fn[S, T] AsyncSession::load(
  self : AsyncSession,
  source : S,
  rel : @schema.Relation[S, T],
  strategy~ : @schema.LoadStrategy = @schema.SubqueryLoad,
) -> Array[T] raise @moondb.DbError {
  let (sql, params) = relation_sql(rel, source, strategy~)
  rel.target.map_rows(self.driver.query(sql, params))
}

///|
pub async fn[S, T] AsyncSession::load_one(
  self : AsyncSession,
  source : S,
  rel : @schema.Relation[S, T],
  strategy~ : @schema.LoadStrategy = @schema.SubqueryLoad,
) -> T? raise @moondb.DbError {
  let (sql, params) = relation_one_sql(rel, source, strategy~)
  let rows = self.driver.query(sql, params)
  if rows.length() == 0 {
    None
  } else {
    Some(rel.target.map_row(rows[0]))
  }
}

///|
pub async fn[S, T] AsyncSession::load_batch(
  self : AsyncSession,
  sources : Array[S],
  rel : @schema.Relation[S, T],
  strategy~ : @schema.LoadStrategy = @schema.SubqueryLoad,
  in_batch_size~ : Int32 = 500,
) -> Array[Array[T]] raise @moondb.DbError {
  let result : Array[Array[T]] = []
  for _ in sources {
    result.push([])
  }
  if sources.length() == 0 {
    return result
  }
  match strategy {
    @schema.SelectInLoad => {
      let step = if in_batch_size < 1 { 1 } else { in_batch_size }
      let mut i = 0
      while i < sources.length() {
        let end = if i + step < sources.length() {
          i + step
        } else {
          sources.length()
        }
        let chunk : Array[S] = []
        let chunk_res : Array[Array[T]] = []
        for j = i; j < end; j = j + 1 {
          chunk.push(sources[j])
          chunk_res.push([])
        }
        let (sql, params) = rel.batch_query(chunk).build()
        let rows = self.driver.query(sql, params)
        bucket_children(chunk_res, rows, chunk, rel)
        for j = 0; j < chunk_res.length(); j = j + 1 {
          for rec in chunk_res[j] {
            self.core.remember(rel.target, rec)
            result[i + j].push(rec)
          }
        }
        i = end
      }
      result
    }
    _ => {
      let (sql, params) = relation_batch_sql(rel, sources, strategy~)
      let rows = self.driver.query(sql, params)
      bucket_children(result, rows, sources, rel)
      result
    }
  }
}

///|
pub async fn[S, T] AsyncSession::load_one_batch(
  self : AsyncSession,
  sources : Array[S],
  rel : @schema.Relation[S, T],
  strategy~ : @schema.LoadStrategy = @schema.SubqueryLoad,
  in_batch_size~ : Int32 = 500,
) -> Array[T?] raise @moondb.DbError {
  let result : Array[T?] = []
  for _ in sources {
    result.push(None)
  }
  if sources.length() == 0 {
    return result
  }
  match strategy {
    @schema.SelectInLoad => {
      let step = if in_batch_size < 1 { 1 } else { in_batch_size }
      let mut i = 0
      while i < sources.length() {
        let end = if i + step < sources.length() {
          i + step
        } else {
          sources.length()
        }
        let chunk : Array[S] = []
        for j = i; j < end; j = j + 1 {
          chunk.push(sources[j])
        }
        let (sql, params) = rel.batch_query(chunk).build()
        let rows = self.driver.query(sql, params)
        for row in rows {
          let parent_key = match row.by_name(rel.key_column) {
            Some(v) => v
            None =>
              raise @moondb.DbError::QueryError(
                "batch load: fetched row has no column " + rel.key_column,
              )
          }
          let record = rel.target.map_row(row)
          self.core.remember(rel.target, record)
          for j = 0; j < chunk.length(); j = j + 1 {
            if result[i + j] is None &&
              canonical_key(rel.source_value(chunk[j])) ==
              canonical_key(parent_key) {
              result[i + j] = Some(record)
            }
          }
        }
        i = end
      }
      result
    }
    _ => {
      let (sql, params) = relation_batch_sql(rel, sources, strategy~)
      let rows = self.driver.query(sql, params)
      for row in rows {
        let parent_key = match row.by_name(rel.key_column) {
          Some(v) => v
          None =>
            raise @moondb.DbError::QueryError(
              "batch load: fetched row has no column " + rel.key_column,
            )
        }
        let record = rel.target.map_row(row)
        for i = 0; i < sources.length(); i = i + 1 {
          if result[i] is None &&
            canonical_key(rel.source_value(sources[i])) ==
            canonical_key(parent_key) {
            result[i] = Some(record)
          }
        }
      }
      result
    }
  }
}

///|
pub async fn[S, T] AsyncSession::load_many(
  self : AsyncSession,
  source : S,
  rel : @schema.ManyToMany[S, T],
  strategy~ : @schema.LoadStrategy = @schema.SubqueryLoad,
) -> Array[T] raise @moondb.DbError {
  let (sql, params) = match strategy {
    @schema.RaiseLoad =>
      raise @moondb.DbError::QueryError(
        "raiseload: the relation was not loaded explicitly",
      )
    @schema.SubqueryLoad | @schema.SelectInLoad => rel.query(source).build()
    @schema.JoinedLoad => rel.joined_sql([source])
  }
  rel.target.map_rows(self.driver.query(sql, params))
}

///|
pub async fn[S, T] AsyncSession::load_many_batch(
  self : AsyncSession,
  sources : Array[S],
  rel : @schema.ManyToMany[S, T],
  strategy~ : @schema.LoadStrategy = @schema.SubqueryLoad,
) -> Array[Array[T]] raise @moondb.DbError {
  let result : Array[Array[T]] = []
  for _ in sources {
    result.push([])
  }
  if sources.length() == 0 {
    return result
  }
  let (sql, params) = match strategy {
    @schema.RaiseLoad =>
      raise @moondb.DbError::QueryError(
        "raiseload: the relation was not loaded explicitly",
      )
    @schema.SubqueryLoad | @schema.SelectInLoad => rel.batch_sql(sources)
    @schema.JoinedLoad => rel.joined_sql(sources)
  }
  for row in self.driver.query(sql, params) {
    bucket_many(result, row, sources, rel)
  }
  result
}
