///|
/// Grouping extensions supported by SQL:2023 (`GROUPING SETS`, `ROLLUP`, `CUBE`).
#derive(Eq, Debug)
pub(all) enum GroupClause {
  Cols(Array[String])
  GroupingSets(Array[Array[String]])
  Rollup(Array[String])
  Cube(Array[String])
}

///|
/// The kind of row lock a `FOR UPDATE` / `FOR SHARE` clause takes.
#derive(Eq, Debug)
pub(all) enum LockMode {
  ForUpdate
  ForShare
}

///|
/// A row-locking clause on a `SELECT` (`with_for_update`).
#derive(Eq, Debug)
pub(all) struct LockClause {
  mode : LockMode
  of : Array[String]
  nowait : Bool
  skip_locked : Bool
}

///|
/// A generative SELECT statement builder.
pub struct Select {
  from_ : Source
  ctes : Array[Cte]
  cols : Array[String]
  col_params : Array[Value]
  joins : Array[JoinClause]
  filter : Where
  groups : Array[String]
  group_clauses : Array[GroupClause]
  havings : Array[Cond]
  windows : Array[NamedWindow]
  orders : Array[OrderTerm]
  set_ops : Array[(String, Select)]
  distinct_on_ : Array[String]
  mut distinct_ : Bool
  mut limit_ : Int32?
  mut offset_ : Int32?
  mut lock_ : LockClause?
  mut nearest_ : NearestSpec?
}

///|
/// Start a SELECT over `src`.
pub fn[S : AsSource] select(src : S) -> Select {
  {
    from_: src.to_source(),
    ctes: [],
    cols: [],
    col_params: [],
    joins: [],
    filter: Where::new(),
    groups: [],
    group_clauses: [],
    havings: [],
    windows: [],
    orders: [],
    set_ops: [],
    distinct_on_: [],
    distinct_: false,
    limit_: None,
    offset_: None,
    lock_: None,
    nearest_: None,
  }
}

///|
fn Select::dup(self : Select) -> Select {
  {
    from_: self.from_,
    ctes: self.ctes.copy(),
    cols: self.cols.copy(),
    col_params: self.col_params.copy(),
    joins: self.joins.copy(),
    filter: self.filter.dup(),
    groups: self.groups.copy(),
    group_clauses: self.group_clauses.copy(),
    havings: self.havings.copy(),
    windows: self.windows.copy(),
    orders: self.orders.copy(),
    set_ops: self.set_ops.copy(),
    distinct_on_: self.distinct_on_.copy(),
    distinct_: self.distinct_,
    limit_: self.limit_,
    offset_: self.offset_,
    lock_: self.lock_,
    nearest_: self.nearest_,
  }
}

///|
pub fn Select::for_update(
  self : Select,
  read~ : Bool = false,
  of~ : Array[String] = [],
  nowait~ : Bool = false,
  skip_locked~ : Bool = false,
) -> Select {
  let s = self.dup()
  s.lock_ = Some({
    mode: if read {
      ForShare
    } else {
      ForUpdate
    },
    of,
    nowait,
    skip_locked,
  })
  s
}

///|
pub fn Select::distinct(self : Select) -> Select {
  let s = self.dup()
  s.distinct_ = true
  s
}

///|
pub fn Select::distinct_on(self : Select, cols : Array[String]) -> Select {
  let s = self.dup()
  for c in cols {
    s.distinct_on_.push(c)
  }
  s
}

///|
pub fn Select::column(self : Select, col : String) -> Select {
  let s = self.dup()
  s.cols.push(col)
  s
}

///|
pub fn Select::raw(self : Select, expr : String) -> Select {
  let s = self.dup()
  s.cols.push(expr)
  s
}

///|
pub fn Select::label(self : Select, expr : String, name : String) -> Select {
  self.raw(expr + " AS " + name)
}

///|
pub fn Select::count(self : Select) -> Select {
  self.raw("COUNT(*)")
}

///|
pub fn Select::group_by(self : Select, col : String) -> Select {
  let s = self.dup()
  s.groups.push(col)
  s
}

///|
pub fn Select::grouping_sets(
  self : Select,
  sets : Array[Array[String]],
) -> Select {
  let s = self.dup()
  s.group_clauses.push(GroupingSets(sets))
  s
}

///|
pub fn Select::rollup(self : Select, cols : Array[String]) -> Select {
  let s = self.dup()
  s.group_clauses.push(Rollup(cols))
  s
}

///|
pub fn Select::cube(self : Select, cols : Array[String]) -> Select {
  let s = self.dup()
  s.group_clauses.push(Cube(cols))
  s
}

///|
pub fn Select::having(
  self : Select,
  col : String,
  op : String,
  val : Value,
) -> Select {
  let s = self.dup()
  s.havings.push({ col, op, val, })
  s
}

///|
pub fn Select::where_(
  self : Select,
  col : String,
  op : String,
  val : Value,
) -> Select {
  let s = self.dup()
  s.filter.conds.push({ col, op, val, })
  s
}

///|
pub fn Select::eq(self : Select, col : String, val : Value) -> Select {
  self.where_(col, "=", val)
}

///|
pub fn Select::where_pred(self : Select, pred : Predicate) -> Select {
  let s = self.dup()
  s.filter.preds.push(pred)
  s
}

///|
pub fn Select::where_regexp(
  self : Select,
  col : String,
  pattern : String,
  dialect~ : DialectSpec = sqlite_spec,
) -> Select {
  self.where_pred(Predicate::regexp(col, pattern, dialect~))
}

///|
pub fn Select::where_in(self : Select, col : String, sub : Select) -> Select {
  let s = self.dup()
  s.filter.sub_conds.push({ col, op: "IN", sub, })
  s
}

///|
pub fn Select::where_not_in(
  self : Select,
  col : String,
  sub : Select,
) -> Select {
  let s = self.dup()
  s.filter.sub_conds.push({ col, op: "NOT IN", sub, })
  s
}

///|
pub fn Select::where_exists(self : Select, sub : Select) -> Select {
  self.where_pred(Exists(sub~, negated=false))
}

///|
pub fn Select::where_not_exists(self : Select, sub : Select) -> Select {
  self.where_pred(Exists(sub~, negated=true))
}

///|
pub fn Select::where_in_values(
  self : Select,
  col : String,
  vals : Array[Value],
) -> Select {
  let s = self.dup()
  s.filter.in_conds.push({ col, negated: false, vals, })
  s
}

///|
pub fn Select::where_not_in_values(
  self : Select,
  col : String,
  vals : Array[Value],
) -> Select {
  let s = self.dup()
  s.filter.in_conds.push({ col, negated: true, vals, })
  s
}

///|
pub fn Select::order_by(
  self : Select,
  col : String,
  ord : Order,
  nulls~ : Nulls = Auto,
) -> Select {
  let s = self.dup()
  s.orders.push({ col, ord, nulls, })
  s
}

///|
pub fn Select::limit(self : Select, n : Int32) -> Select {
  let s = self.dup()
  s.limit_ = Some(n)
  s
}

///|
pub fn Select::offset(self : Select, n : Int32) -> Select {
  let s = self.dup()
  s.offset_ = Some(n)
  s
}

///|
fn Select::is_atom(self : Select) -> Bool {
  self.set_ops.length() == 0 &&
  self.ctes.length() == 0 &&
  self.orders.length() == 0 &&
  self.limit_ is None &&
  self.offset_ is None &&
  self.lock_ is None
}
