///|
/// Materialization hint for a common table expression.
#derive(Eq, Debug)
pub(all) enum CteHint {
  Default
  Materialized
  NotMaterialized
}

///|
/// A common table expression: `name AS [MATERIALIZED | NOT MATERIALIZED] (subquery)`.
struct Cte {
  name : String
  sub : Select
  recursive : Bool
  hint : CteHint
}

///|
/// Attach a common table expression: `WITH name AS (sub)`.
pub fn Select::with_cte(self : Select, name : String, sub : Select) -> Select {
  let s = self.dup()
  s.ctes.push({ name, sub, recursive: false, hint: Default, })
  s
}

///|
/// Attach a CTE with an explicit `MATERIALIZED` optimization hint.
pub fn Select::with_materialized(
  self : Select,
  name : String,
  sub : Select,
) -> Select {
  let s = self.dup()
  s.ctes.push({ name, sub, recursive: false, hint: Materialized, })
  s
}

///|
/// Attach a CTE with an explicit `NOT MATERIALIZED` optimization hint.
pub fn Select::with_not_materialized(
  self : Select,
  name : String,
  sub : Select,
) -> Select {
  let s = self.dup()
  s.ctes.push({ name, sub, recursive: false, hint: NotMaterialized, })
  s
}

///|
/// Attach a recursive CTE: `WITH RECURSIVE name AS (anchor UNION [ALL] step)`.
pub fn Select::with_recursive(
  self : Select,
  name : String,
  anchor : Select,
  step : Select,
  all~ : Bool = false,
) -> Select {
  let sub = if all { anchor.union_all(step) } else { anchor.union(step) }
  let s = self.dup()
  s.ctes.push({ name, sub, recursive: true, hint: Default, })
  s
}

///|
/// `UNION` this query with `other` (duplicates removed).
pub fn Select::union(self : Select, other : Select) -> Select {
  self.set_op("UNION", other)
}

///|
/// `UNION ALL` (duplicates kept).
pub fn Select::union_all(self : Select, other : Select) -> Select {
  self.set_op("UNION ALL", other)
}

///|
/// `INTERSECT` (rows present in both queries).
pub fn Select::intersect(self : Select, other : Select) -> Select {
  self.set_op("INTERSECT", other)
}

///|
/// `EXCEPT` (rows in this query but not in `other`).
pub fn Select::except_(self : Select, other : Select) -> Select {
  self.set_op("EXCEPT", other)
}

///|
fn Select::set_op(self : Select, op : String, other : Select) -> Select {
  let s = self.dup()
  s.set_ops.push((op, other))
  s
}

///|
const COMPOUND_ALIAS : String = "_c"

///|
fn derived(sql : String) -> String {
  "SELECT * FROM (" + sql + ") AS " + COMPOUND_ALIAS
}

///|
fn set_prec(op : String) -> Int32 {
  if op == "INTERSECT" {
    2
  } else {
    1
  }
}

///|
fn render_ctes(
  ctes : Array[Cte],
  spec : DialectSpec,
  params : Array[Value],
) -> String {
  if ctes.length() == 0 {
    return ""
  }
  let cte_parts : Array[String] = []
  let mut recursive = false
  let emit_hint = is_sqlite(spec) || is_postgres(spec) || is_duckdb(spec)
  for cte in ctes {
    recursive = recursive || cte.recursive
    let (sub_sql, sub_params) = cte.sub.build_raw(spec)
    let hint_sql = if emit_hint {
      match cte.hint {
        Default => ""
        Materialized => "MATERIALIZED "
        NotMaterialized => "NOT MATERIALIZED "
      }
    } else {
      ""
    }
    cte_parts.push(cte.name + " AS " + hint_sql + "(" + sub_sql + ")")
    for p in sub_params {
      params.push(p)
    }
  }
  "WITH " +
  (if recursive { "RECURSIVE " } else { "" }) +
  cte_parts.join(", ") +
  " "
}

///|
pub extend CteHint with Eq::{not_equal, equal}

///|
pub extend CteHint with Debug::{to_repr}
