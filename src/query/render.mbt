///|
/// Render to `(sql, params)` with `?` placeholders (SQLite default).
pub fn Select::build(self : Select) -> (String, Array[Value]) {
  self.build_raw(sqlite_spec)
}

///|
/// Render to `(sql, params)` tailored to an open `@moondb.DialectSpec`.
pub fn Select::build_for(
  self : Select,
  spec : DialectSpec,
) -> (String, Array[Value]) {
  let (sql, params) = self.build_raw(spec)
  (rewrite_placeholders(sql, spec), params)
}

///|
fn Select::build_raw(
  self : Select,
  spec : DialectSpec,
) -> (String, Array[Value]) {
  let params : Array[Value] = []
  let mut sql = render_ctes(self.ctes, spec, params)
  let head = if self.distinct_on_.length() > 0 {
    "DISTINCT ON (" + self.distinct_on_.join(", ") + ") "
  } else if self.distinct_ {
    "DISTINCT "
  } else {
    ""
  }
  sql = sql +
    "SELECT " +
    head +
    (if self.cols.length() == 0 { "*" } else { self.cols.join(", ") })
  for p in self.col_params {
    params.push(p)
  }
  sql = sql + " FROM " + source_sql(self.from_, params)
  for j in self.joins {
    sql = sql + " " + j.kind + " " + source_sql(j.src, params)
    if j.using_.length() > 0 {
      sql = sql + " USING (" + j.using_.join(", ") + ")"
    } else if j.on != "" {
      sql = sql + " ON " + j.on
    }
  }
  let where_parts : Array[String] = []
  let where_sql = self.filter.sql(params)
  if where_sql != "" {
    where_parts.push(where_sql)
  }
  match self.nearest_ {
    Some(ns) =>
      match ns.max_distance {
        Some(max_d) => {
          let (dist_expr, dist_params) = vector_distance(
            ns.col,
            ns.query,
            metric=ns.metric,
            dialect=spec,
          )
          where_parts.push(dist_expr + " <= ?")
          for p in dist_params {
            params.push(p)
          }
          params.push(Double(max_d))
        }
        None => ()
      }
    None => ()
  }
  if where_parts.length() > 0 {
    sql = sql + " WHERE " + where_parts.join(" AND ")
  }
  let group_parts : Array[String] = self.groups.copy()
  for gc in self.group_clauses {
    group_parts.push(render_group_clause(gc))
  }
  if group_parts.length() > 0 {
    sql = sql + " GROUP BY " + group_parts.join(", ")
  }
  if self.havings.length() > 0 {
    let hparts : Array[String] = []
    for h in self.havings {
      hparts.push(cond_sql(h, params))
    }
    sql = sql + " HAVING " + hparts.join(" AND ")
  }
  if self.windows.length() > 0 {
    let wparts : Array[String] = []
    for w in self.windows {
      wparts.push(w.name + " AS (" + render_window_spec(w.spec) + ")")
    }
    sql = sql + " WINDOW " + wparts.join(", ")
  }
  let mut low = 99
  for so in self.set_ops {
    let (op, other) = so
    let prec = set_prec(op)
    if prec > low {
      sql = derived(sql)
      low = 99
    }
    let (sub_sql, sub_params) = other.build_raw(spec)
    sql = sql +
      " " +
      op +
      " " +
      (if other.is_atom() { sub_sql } else { derived(sub_sql) })
    for p in sub_params {
      params.push(p)
    }
    if prec < low {
      low = prec
    }
  }
  let oparts : Array[String] = []
  for o in self.orders {
    oparts.push(order_term_sql_for(o, spec))
  }
  match self.nearest_ {
    Some(ns) => {
      let (dist_expr, dist_params) = vector_distance(
        ns.col,
        ns.query,
        metric=ns.metric,
        dialect=spec,
      )
      oparts.push(dist_expr + " ASC")
      for p in dist_params {
        params.push(p)
      }
    }
    None => ()
  }
  if oparts.length() > 0 {
    sql = sql + " ORDER BY " + oparts.join(", ")
  }
  let effective_limit = match self.limit_ {
    Some(n) => Some(n)
    None =>
      match self.nearest_ {
        Some(ns) => ns.k
        None => None
      }
  }
  if is_sqlserver(spec) {
    match (self.offset_, effective_limit) {
      (Some(off), Some(lim)) =>
        sql = sql +
          " OFFSET " +
          off.to_string() +
          " ROWS FETCH NEXT " +
          lim.to_string() +
          " ROWS ONLY"
      (Some(off), None) => sql = sql + " OFFSET " + off.to_string() + " ROWS"
      (None, Some(lim)) =>
        sql = sql +
          " OFFSET 0 ROWS FETCH NEXT " +
          lim.to_string() +
          " ROWS ONLY"
      (None, None) => ()
    }
  } else {
    match effective_limit {
      Some(n) => sql = sql + " LIMIT " + n.to_string()
      None =>
        if self.offset_ is Some(_) {
          sql = sql + " LIMIT 9223372036854775807"
        }
    }
    match self.offset_ {
      Some(n) => sql = sql + " OFFSET " + n.to_string()
      None => ()
    }
  }
  match self.lock_ {
    Some(lock) => if !is_sqlserver(spec) { sql = sql + " " + lock_sql(lock) }
    None => ()
  }
  (sql, params)
}

///|
fn render_group_clause(gc : GroupClause) -> String {
  match gc {
    Cols(cols) => cols.join(", ")
    GroupingSets(sets) => {
      let parts : Array[String] = []
      for s in sets {
        parts.push("(" + s.join(", ") + ")")
      }
      "GROUPING SETS (" + parts.join(", ") + ")"
    }
    Rollup(cols) => "ROLLUP (" + cols.join(", ") + ")"
    Cube(cols) => "CUBE (" + cols.join(", ") + ")"
  }
}

///|
fn lock_sql(lock : LockClause) -> String {
  let mut s = match lock.mode {
    ForUpdate => "FOR UPDATE"
    ForShare => "FOR SHARE"
  }
  if lock.of.length() > 0 {
    s = s + " OF " + lock.of.join(", ")
  }
  if lock.nowait {
    s = s + " NOWAIT"
  } else if lock.skip_locked {
    s = s + " SKIP LOCKED"
  }
  s
}

///|
pub extend LockMode with Debug::{to_repr}

///|
pub extend LockMode with Eq::{not_equal, equal}

///|
pub extend LockClause with Debug::{to_repr}

///|
pub extend LockClause with Eq::{not_equal, equal}
