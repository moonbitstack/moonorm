///|
/// SQL:2023 window frame unit.
#derive(Eq, Debug)
pub(all) enum FrameUnit {
  Rows
  Range
  Groups
}

///|
/// SQL:2023 window frame boundary.
#derive(Eq, Debug)
pub(all) enum FrameBound {
  UnboundedPreceding
  Preceding(Int32)
  CurrentRow
  Following(Int32)
  UnboundedFollowing
}

///|
/// SQL:2023 window frame exclusion clause.
#derive(Eq, Debug)
pub(all) enum FrameExclude {
  NoOthers
  CurrentRow
  Group
  Ties
}

///|
/// A full SQL:2023 window frame specification: `ROWS|RANGE|GROUPS BETWEEN start AND end [EXCLUDE ...]`.
#derive(Eq, Debug)
pub(all) struct WindowFrame {
  unit : FrameUnit
  start : FrameBound
  end : FrameBound
  exclude : FrameExclude?
}

///|
/// Construct a `WindowFrame`.
pub fn window_frame(
  unit : FrameUnit,
  start : FrameBound,
  end : FrameBound,
  exclude~ : FrameExclude? = None,
) -> WindowFrame {
  { unit, start, end, exclude, }
}

///|
fn render_bound(b : FrameBound) -> String {
  match b {
    UnboundedPreceding => "UNBOUNDED PRECEDING"
    Preceding(n) => n.to_string() + " PRECEDING"
    CurrentRow => "CURRENT ROW"
    Following(n) => n.to_string() + " FOLLOWING"
    UnboundedFollowing => "UNBOUNDED FOLLOWING"
  }
}

///|
fn render_frame(f : WindowFrame) -> String {
  let u = match f.unit {
    Rows => "ROWS"
    Range => "RANGE"
    Groups => "GROUPS"
  }
  let mut s = u +
    " BETWEEN " +
    render_bound(f.start) +
    " AND " +
    render_bound(f.end)
  match f.exclude {
    Some(CurrentRow) => s = s + " EXCLUDE CURRENT ROW"
    Some(Group) => s = s + " EXCLUDE GROUP"
    Some(Ties) => s = s + " EXCLUDE TIES"
    Some(NoOthers) => s = s + " EXCLUDE NO OTHERS"
    None => ()
  }
  s
}

///|
/// A reusable named window specification (`WINDOW name AS (...)`).
pub(all) struct WindowSpec {
  partition_by : Array[String]
  order_by : Array[(String, Order)]
  frame : WindowFrame?
  base : String?
}

///|
pub fn window_spec(
  partition_by~ : Array[String] = [],
  order_by~ : Array[(String, Order)] = [],
  frame~ : WindowFrame? = None,
  base~ : String? = None,
) -> WindowSpec {
  { partition_by, order_by, frame, base, }
}

///|
fn render_window_spec(ws : WindowSpec) -> String {
  let inner : Array[String] = []
  match ws.base {
    Some(b) => inner.push(b)
    None => ()
  }
  if ws.partition_by.length() > 0 {
    inner.push("PARTITION BY " + ws.partition_by.join(", "))
  }
  if ws.order_by.length() > 0 {
    let oparts : Array[String] = []
    for o in ws.order_by {
      oparts.push(o.0 + " " + order_sql(o.1))
    }
    inner.push("ORDER BY " + oparts.join(", "))
  }
  match ws.frame {
    Some(f) => inner.push(render_frame(f))
    None => ()
  }
  inner.join(" ")
}

///|
/// A named window declaration on a `SELECT`.
struct NamedWindow {
  name : String
  spec : WindowSpec
}

///|
/// Project a window function: `<expr> OVER (PARTITION BY ... ORDER BY ... [frame])`.
pub fn Select::window(
  self : Select,
  expr : String,
  partition_by~ : Array[String] = [],
  order_by~ : Array[(String, Order)] = [],
  frame~ : WindowFrame? = None,
  as_~ : String = "",
) -> Select {
  let ws = window_spec(partition_by~, order_by~, frame~)
  let over = expr + " OVER (" + render_window_spec(ws) + ")"
  self.raw(if as_ == "" { over } else { over + " AS " + as_ })
}

///|
/// Project a window function referencing a named window (`<expr> OVER w`).
pub fn Select::window_over(
  self : Select,
  expr : String,
  window_name : String,
  as_~ : String = "",
) -> Select {
  let over = expr + " OVER " + window_name
  self.raw(if as_ == "" { over } else { over + " AS " + as_ })
}

///|
/// Define a named window clause (`WINDOW name AS (...)`) on this `SELECT`.
pub fn Select::window_def(
  self : Select,
  name : String,
  spec : WindowSpec,
) -> Select {
  let s = self.dup()
  s.windows.push({ name, spec, })
  s
}

///|
/// Project an aggregate with a `FILTER (WHERE <pred>)` clause (SQL:2023).
pub fn Select::filter_agg(
  self : Select,
  agg_expr : String,
  pred : Predicate,
  as_~ : String = "",
) -> Select {
  let s = self.dup()
  let (ps, pp) = pred.build()
  let expr = agg_expr + " FILTER (WHERE " + ps + ")"
  s.cols.push(if as_ == "" { expr } else { expr + " AS " + as_ })
  for p in pp {
    s.col_params.push(p)
  }
  s
}

///|
pub extend FrameUnit with Eq::{not_equal, equal}

///|
pub extend FrameUnit with Debug::{to_repr}

///|
pub extend FrameBound with Eq::{not_equal, equal}

///|
pub extend FrameBound with Debug::{to_repr}

///|
pub extend FrameExclude with Eq::{not_equal, equal}

///|
pub extend FrameExclude with Debug::{to_repr}

///|
pub extend WindowFrame with Eq::{not_equal, equal}

///|
pub extend WindowFrame with Debug::{to_repr}
