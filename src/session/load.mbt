///|
/// Eagerly load the related records of a 1:N relationship.
pub fn[S, T] Session::load(
  self : Session,
  source : S,
  rel : @schema.Relation[S, T],
  strategy~ : @schema.LoadStrategy = @schema.SubqueryLoad,
) -> Array[T] raise @moondb.DbError {
  let (sql, params) = relation_sql(rel, source, strategy~)
  rel.target.map_rows(self.driver.query(sql, params))
}

///|
/// Eagerly load the single related record of an N:1 relationship.
pub fn[S, T] Session::load_one(
  self : Session,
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
fn[S, T] relation_sql(
  rel : @schema.Relation[S, T],
  source : S,
  strategy~ : @schema.LoadStrategy,
) -> (String, Array[@moondb.Value]) raise @moondb.DbError {
  match strategy {
    @schema.RaiseLoad =>
      raise @moondb.DbError::QueryError(
        "raiseload: the relation was not loaded explicitly",
      )
    @schema.SubqueryLoad | @schema.SelectInLoad => rel.query(source).build()
    @schema.JoinedLoad => rel.joined_sql([source])
  }
}

///|
fn[S, T] relation_one_sql(
  rel : @schema.Relation[S, T],
  source : S,
  strategy~ : @schema.LoadStrategy,
) -> (String, Array[@moondb.Value]) raise @moondb.DbError {
  match strategy {
    @schema.RaiseLoad =>
      raise @moondb.DbError::QueryError(
        "raiseload: the relation was not loaded explicitly",
      )
    @schema.SubqueryLoad | @schema.SelectInLoad =>
      rel.query(source).limit(1).build()
    @schema.JoinedLoad => {
      let (sql, params) = rel.joined_sql([source])
      (sql + " LIMIT 1", params)
    }
  }
}

///|
/// Eagerly load a 1:N relationship for many sources. Under `SelectInLoad`, keys
/// are automatically chunked by `in_batch_size` (default `500`) to stay below
/// SQLite `999` / `[MS-TDS]` `2100` parameter limits (`OR15`).
pub fn[S, T] Session::load_batch(
  self : Session,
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
fn[S, T] relation_batch_sql(
  rel : @schema.Relation[S, T],
  sources : Array[S],
  strategy~ : @schema.LoadStrategy,
) -> (String, Array[@moondb.Value]) raise @moondb.DbError {
  match strategy {
    @schema.RaiseLoad =>
      raise @moondb.DbError::QueryError(
        "raiseload: the relation was not loaded explicitly",
      )
    @schema.SubqueryLoad | @schema.SelectInLoad =>
      rel.batch_query(sources).build()
    @schema.JoinedLoad => rel.joined_sql(sources)
  }
}

///|
fn[S, T] bucket_children(
  result : Array[Array[T]],
  rows : Array[@moondb.Row],
  sources : Array[S],
  rel : @schema.Relation[S, T],
) -> Unit raise @moondb.DbError {
  for row in rows {
    let child_key = match row.by_name(rel.key_column) {
      Some(v) => v
      None =>
        raise @moondb.DbError::QueryError(
          "batch load: fetched row has no column " + rel.key_column,
        )
    }
    let record = rel.target.map_row(row)
    for i = 0; i < sources.length(); i = i + 1 {
      if canonical_key(rel.source_value(sources[i])) == canonical_key(child_key) {
        result[i].push(record)
      }
    }
  }
}

///|
pub fn[S, T] Session::load_one_batch(
  self : Session,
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
pub fn[S, T] Session::load_many(
  self : Session,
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
pub fn[S, T] Session::load_many_batch(
  self : Session,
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

///|
fn[S, T] bucket_many(
  result : Array[Array[T]],
  row : @moondb.Row,
  sources : Array[S],
  rel : @schema.ManyToMany[S, T],
) -> Unit raise @moondb.DbError {
  let src = match row.by_name("moonorm_src") {
    Some(v) => v
    None =>
      raise @moondb.DbError::QueryError(
        "load_many_batch: fetched row has no moonorm_src",
      )
  }
  let record = rel.target.map_row(row)
  for i = 0; i < sources.length(); i = i + 1 {
    if canonical_key(rel.source_value(sources[i])) == canonical_key(src) {
      result[i].push(record)
    }
  }
}
