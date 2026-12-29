// Async revision runner with dialect-native distributed advisory locks (`OR23`).

///|
/// Return the dialect-native SQL statement to acquire a migration advisory lock.
pub fn advisory_lock_sql(
  dialect : @query.DialectSpec,
  lock_name~ : String = "moonorm_migrate",
  lock_id~ : Int64 = 74619023L,
) -> String? {
  if @query.is_postgres(dialect) {
    Some("SELECT pg_advisory_lock(" + lock_id.to_string() + ")")
  } else if @query.is_mysql(dialect) {
    Some("SELECT GET_LOCK('" + lock_name.replace(old="'", new="''") + "', 10)")
  } else if @query.is_sqlserver(dialect) {
    Some(
      "EXEC sp_getapplock @Resource = '" +
      lock_name.replace(old="'", new="''") +
      "', @LockMode = 'Exclusive', @LockOwner = 'Session'",
    )
  } else {
    None
  }
}

///|
/// Return the dialect-native SQL statement to release a migration advisory lock.
pub fn advisory_unlock_sql(
  dialect : @query.DialectSpec,
  lock_name~ : String = "moonorm_migrate",
  lock_id~ : Int64 = 74619023L,
) -> String? {
  if @query.is_postgres(dialect) {
    Some("SELECT pg_advisory_unlock(" + lock_id.to_string() + ")")
  } else if @query.is_mysql(dialect) {
    Some("SELECT RELEASE_LOCK('" + lock_name.replace(old="'", new="''") + "')")
  } else if @query.is_sqlserver(dialect) {
    Some(
      "EXEC sp_releaseapplock @Resource = '" +
      lock_name.replace(old="'", new="''") +
      "', @LockOwner = 'Session'",
    )
  } else {
    None
  }
}

///|
pub async fn Migrator::ensure_revisions_table_async(
  self : Migrator,
  sess : @session.AsyncSession,
) -> Unit raise @moondb.DbError {
  sess.execute(revisions_table_sql(self.revisions_table), []) |> ignore
}

///|
pub async fn Migrator::applied_revisions_async(
  self : Migrator,
  sess : @session.AsyncSession,
  revisions : Array[Revision],
) -> Array[String] raise @moondb.DbError {
  self.ensure_revisions_table_async(sess)
  let rows = sess.query(
    "SELECT id FROM " + self.revisions_table + " ORDER BY id ASC",
    [],
  )
  let recorded : Array[String] = []
  for row in rows {
    recorded.push(row.text(0))
  }
  let order = Revision::order(revisions)
  let out : Array[String] = []
  for id in order {
    if recorded.contains(id) {
      out.push(id)
    }
  }
  out
}

///|
async fn run_step_async(
  sess : @session.AsyncSession,
  step : Step,
) -> Unit raise @moondb.DbError {
  sess.transaction(() => {
    for statement in step.statements {
      sess.execute(statement.sql, statement.params) |> ignore
    }
  })
}

///|
/// Apply pending revisions asynchronously, bracketed by a dialect-native
/// advisory lock when the backend supports one.
pub async fn Migrator::upgrade_async(
  self : Migrator,
  sess : @session.AsyncSession,
  revisions : Array[Revision],
  target~ : String = "head",
  lock_name~ : String = "moonorm_migrate",
) -> Array[String] raise @moondb.DbError {
  Revision::order(revisions) |> ignore
  Revision::resolve(revisions, target) |> ignore
  let dialect = sess.dialect()
  match advisory_lock_sql(dialect, lock_name~) {
    Some(lock_sql) => sess.execute(lock_sql, []) |> ignore
    None => ()
  }
  let outcome : Result[Array[String], @moondb.DbError] = try {
    self.ensure_revisions_table_async(sess)
    let applied = self.applied_revisions_async(sess, revisions)
    let steps = self.upgrade_sql(revisions, applied, target~, dialect~)
    let done : Array[String] = []
    for step in steps {
      run_step_async(sess, step)
      done.push(step.id)
    }
    Ok(done)
  } catch {
    e => Err(e)
  }
  match advisory_unlock_sql(dialect, lock_name~) {
    Some(unlock_sql) => ignore(sess.execute(unlock_sql, [])) catch { _ => () }
    None => ()
  }
  match outcome {
    Ok(done) => done
    Err(e) => raise e
  }
}

///|
/// Roll back applied revisions asynchronously, bracketed by an advisory lock.
pub async fn Migrator::downgrade_async(
  self : Migrator,
  sess : @session.AsyncSession,
  revisions : Array[Revision],
  target~ : String = "base",
  lock_name~ : String = "moonorm_migrate",
) -> Array[String] raise @moondb.DbError {
  Revision::order(revisions) |> ignore
  Revision::resolve(revisions, target) |> ignore
  let dialect = sess.dialect()
  match advisory_lock_sql(dialect, lock_name~) {
    Some(lock_sql) => sess.execute(lock_sql, []) |> ignore
    None => ()
  }
  let outcome : Result[Array[String], @moondb.DbError] = try {
    self.ensure_revisions_table_async(sess)
    let applied = self.applied_revisions_async(sess, revisions)
    let steps = self.downgrade_sql(revisions, applied, target~, dialect~)
    let undone : Array[String] = []
    for step in steps {
      run_step_async(sess, step)
      undone.push(step.id)
    }
    Ok(undone)
  } catch {
    e => Err(e)
  }
  match advisory_unlock_sql(dialect, lock_name~) {
    Some(unlock_sql) => ignore(sess.execute(unlock_sql, [])) catch { _ => () }
    None => ()
  }
  match outcome {
    Ok(undone) => undone
    Err(e) => raise e
  }
}

///|
pub async fn Migrator::stamp_async(
  self : Migrator,
  sess : @session.AsyncSession,
  revisions : Array[Revision],
  target~ : String = "head",
) -> Unit raise @moondb.DbError {
  Revision::order(revisions) |> ignore
  Revision::resolve(revisions, target) |> ignore
  self.ensure_revisions_table_async(sess)
  let applied = self.applied_revisions_async(sess, revisions)
  let keep = Revision::resolve(revisions, target)
  sess.transaction(() => {
    for id in applied {
      if !keep.contains(id) {
        sess.execute("DELETE FROM " + self.revisions_table + " WHERE id = ?", [
          @moondb.Value::Text(id),
        ])
        |> ignore
      }
    }
    for id in keep {
      if !applied.contains(id) {
        let revision = Revision::find(revisions, id).unwrap()
        let checksum = revision_checksum(revision, dialect=sess.dialect())
        sess.execute(
          "INSERT INTO " +
          self.revisions_table +
          " (id, name, checksum) VALUES (?, ?, ?)",
          [
            @moondb.Value::Text(revision.id),
            @moondb.Value::Text(revision.name),
            @moondb.Value::Text(checksum),
          ],
        )
        |> ignore
      }
    }
  })
}

///|
pub async fn Migrator::history_async(
  self : Migrator,
  sess : @session.AsyncSession,
  revisions : Array[Revision],
) -> Array[HistoryEntry] raise @moondb.DbError {
  let applied = self.applied_revisions_async(sess, revisions)
  Revision::history(revisions, applied)
}

///|
/// Reflect a database schema asynchronously over an `&@moondb.AsyncDriver`.
pub async fn reflect_schema_async(
  driver : &@moondb.AsyncDriver,
  dialect : @query.DialectSpec,
) -> @schema.Schema raise @moondb.DbError {
  let tables : Array[@schema.TableSpec] = []
  if @query.is_sqlite(dialect) {
    for name in table_names_of(driver.query(sqlite_tables_query(), [])) {
      let cols = reflect_columns(driver.query(sqlite_columns_query(name), []))
      let ixs : Array[@schema.Index] = []
      for row in driver.query(sqlite_index_list_query(name), []) {
        let origin = match row.by_name("origin") {
          Some(@moondb.Value::Text(o)) => o
          _ => "c"
        }
        if origin != "c" {
          continue
        }
        let ix_name = match row.by_name("name") {
          Some(@moondb.Value::Text(n)) => n
          _ => ""
        }
        if ix_name == "" {
          continue
        }
        let unique = flag_of(row, "unique")
        let columns : Array[String] = []
        for info in driver.query(sqlite_index_info_query(ix_name), []) {
          match info.by_name("name") {
            Some(@moondb.Value::Text(col)) => columns.push(col)
            _ => ()
          }
        }
        ixs.push(@schema.index(columns, name=ix_name, unique~))
      }
      tables.push({ name, columns: cols, indexes: ixs, })
    }
  } else if @query.is_mysql(dialect) {
    let indexes = indexes_of_rows(driver.query(mysql_indexes_query(), []))
    for name in table_names_of(driver.query(mysql_tables_query(), [])) {
      tables.push({
        name,
        columns: reflect_columns_mysql(
          driver.query(mysql_columns_query(name), []),
        ),
        indexes: indexes
        .filter(ix => ix.table == name)
        .map(ix => @schema.index(ix.columns, name=ix.name, unique=ix.unique)),
      })
    }
  } else {
    let indexes = indexes_of_rows(driver.query(postgres_indexes_query(), []))
    for name in table_names_of(driver.query(postgres_tables_query(), [])) {
      tables.push({
        name,
        columns: reflect_columns_pg(
          driver.query(
            @query.rewrite_placeholders(postgres_columns_query(), dialect),
            [@moondb.Value::Text(name)],
          ),
        ),
        indexes: indexes
        .filter(ix => ix.table == name)
        .map(ix => @schema.index(ix.columns, name=ix.name, unique=ix.unique)),
      })
    }
  }
  @schema.Schema::new(tables)
}
