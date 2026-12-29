// The revision runner with SHA-256 checksum verification (`OR16`).

///|
pub(all) struct Statement {
  sql : String
  params : Array[@moondb.Value]
}

///|
pub(all) struct Step {
  id : String
  name : String
  statements : Array[Statement]
}

///|
fn step_of(
  migrator : Migrator,
  revision : Revision,
  ops : Array[Op],
  dialect : @query.DialectSpec,
  record : Bool,
) -> Step raise @moondb.DbError {
  let statements : Array[Statement] = []
  for op in ops {
    for sql in op.to_sql(dialect) {
      statements.push({ sql, params: [], })
    }
  }
  if record {
    let checksum = revision_checksum(revision, dialect~)
    statements.push({
      sql: "INSERT INTO " +
      migrator.revisions_table +
      " (id, name, checksum) VALUES (?, ?, ?)",
      params: [
        @moondb.Value::Text(revision.id),
        @moondb.Value::Text(revision.name),
        @moondb.Value::Text(checksum),
      ],
    })
  }
  { id: revision.id, name: revision.name, statements, }
}

///|
pub fn Migrator::ensure_revisions_table(
  self : Migrator,
  sess : @session.Session,
) -> Unit raise @moondb.DbError {
  sess.execute(revisions_table_sql(self.revisions_table), []) |> ignore
}

///|
pub fn revisions_table_sql(table : String) -> String raise @moondb.DbError {
  guard @query.is_ident(table) else {
    raise @moondb.DbError::QueryError("invalid revisions table name: " + table)
  }
  "CREATE TABLE IF NOT EXISTS " +
  table +
  " (id VARCHAR(255) PRIMARY KEY, name TEXT NOT NULL, checksum VARCHAR(64) NOT NULL DEFAULT '')"
}

///|
pub fn Migrator::applied_revisions(
  self : Migrator,
  sess : @session.Session,
  revisions : Array[Revision],
) -> Array[String] raise @moondb.DbError {
  self.ensure_revisions_table(sess)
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
/// Verify SHA-256 checksums for every already-applied revision.
/// Raises `@session.ChecksumMismatch` if an applied revision's ops changed.
pub fn Migrator::verify_checksums(
  self : Migrator,
  sess : @session.Session,
  revisions : Array[Revision],
) -> Unit raise {
  self.ensure_revisions_table(sess)
  let rows = sess.query("SELECT id, checksum FROM " + self.revisions_table, [])
  for row in rows {
    let id = row.text(0)
    let stored = if row.width() > 1 { row.text(1) } else { "" }
    if stored == "" {
      continue
    }
    match Revision::find(revisions, id) {
      Some(rev) => {
        let actual = revision_checksum(rev, dialect=sess.dialect())
        if actual != stored {
          raise @session.ChecksumMismatch(
            "revision " +
            id +
            " checksum mismatch: stored " +
            stored +
            ", computed " +
            actual,
          )
        }
      }
      None => ()
    }
  }
}

///|
pub fn Migrator::upgrade_sql(
  self : Migrator,
  revisions : Array[Revision],
  applied : Array[String],
  target~ : String = "head",
  dialect~ : @query.DialectSpec = @query.sqlite_spec,
) -> Array[Step] raise @moondb.DbError {
  let pending = Revision::pending(revisions, applied, target)
  let out : Array[Step] = []
  for id in pending {
    let revision = Revision::find(revisions, id).unwrap()
    out.push(step_of(self, revision, revision.up, dialect, true))
  }
  out
}

///|
pub fn Migrator::downgrade_sql(
  self : Migrator,
  revisions : Array[Revision],
  applied : Array[String],
  target~ : String = "base",
  dialect~ : @query.DialectSpec = @query.sqlite_spec,
) -> Array[Step] raise @moondb.DbError {
  let doomed = Revision::doomed(revisions, applied, target)
  let out : Array[Step] = []
  for id in doomed {
    let revision = Revision::find(revisions, id).unwrap()
    let statements : Array[Statement] = []
    for op in revision.down {
      for sql in op.to_sql(dialect) {
        statements.push({ sql, params: [], })
      }
    }
    statements.push({
      sql: "DELETE FROM " + self.revisions_table + " WHERE id = ?",
      params: [@moondb.Value::Text(revision.id)],
    })
    out.push({ id: revision.id, name: revision.name, statements, })
  }
  out
}

///|
fn run_step(sess : @session.Session, step : Step) -> Unit raise @moondb.DbError {
  sess.transaction(() => {
    for statement in step.statements {
      sess.execute(statement.sql, statement.params) |> ignore
    }
  })
}

///|
pub fn Migrator::upgrade(
  self : Migrator,
  sess : @session.Session,
  revisions : Array[Revision],
  target~ : String = "head",
) -> Array[String] raise @moondb.DbError {
  Revision::order(revisions) |> ignore
  Revision::resolve(revisions, target) |> ignore
  self.ensure_revisions_table(sess)
  let applied = self.applied_revisions(sess, revisions)
  let steps = self.upgrade_sql(
    revisions,
    applied,
    target~,
    dialect=sess.dialect(),
  )
  let done : Array[String] = []
  for step in steps {
    run_step(sess, step)
    done.push(step.id)
  }
  done
}

///|
pub fn Migrator::downgrade(
  self : Migrator,
  sess : @session.Session,
  revisions : Array[Revision],
  target~ : String = "base",
) -> Array[String] raise @moondb.DbError {
  Revision::order(revisions) |> ignore
  Revision::resolve(revisions, target) |> ignore
  self.ensure_revisions_table(sess)
  let applied = self.applied_revisions(sess, revisions)
  let steps = self.downgrade_sql(
    revisions,
    applied,
    target~,
    dialect=sess.dialect(),
  )
  let undone : Array[String] = []
  for step in steps {
    run_step(sess, step)
    undone.push(step.id)
  }
  undone
}

///|
pub fn Migrator::stamp(
  self : Migrator,
  sess : @session.Session,
  revisions : Array[Revision],
  target~ : String = "head",
) -> Unit raise @moondb.DbError {
  Revision::order(revisions) |> ignore
  Revision::resolve(revisions, target) |> ignore
  self.ensure_revisions_table(sess)
  let applied = self.applied_revisions(sess, revisions)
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
pub fn Migrator::heads(
  self : Migrator,
  sess : @session.Session,
  revisions : Array[Revision],
) -> Array[String] raise @moondb.DbError {
  let applied = self.applied_revisions(sess, revisions)
  let out : Array[String] = []
  for id in applied {
    let mut child = false
    for other in applied {
      if other != id {
        let r = Revision::find(revisions, other).unwrap()
        if r.parents.contains(id) {
          child = true
        }
      }
    }
    if !child {
      out.push(id)
    }
  }
  out
}

///|
pub fn Migrator::history(
  self : Migrator,
  sess : @session.Session,
  revisions : Array[Revision],
) -> Array[HistoryEntry] raise @moondb.DbError {
  let applied = self.applied_revisions(sess, revisions)
  Revision::history(revisions, applied)
}
