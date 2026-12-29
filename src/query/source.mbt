///|
/// What a `FROM` or a `JOIN` names. A bare table is `Tbl`; `Sub` is a derived table;
/// `Alias` names either of those; `Lateral` lets a derived table reference the
/// columns of the sources to its left.
pub(all) enum Source {
  Tbl(String)
  Sub(Select)
  Alias(Source, String)
  Lateral(Source)
}

///|
/// What can stand where a table is expected.
pub(open) trait AsSource {
  fn to_source(Self) -> Source
}

///|
pub impl AsSource for String with fn to_source(self) {
  Tbl(self)
}

///|
pub impl AsSource for Source with fn to_source(self) {
  self
}

///|
/// Render a source, appending any bound values a derived table carries to `params`
/// so they stay in the SQL text's left-to-right order.
fn source_sql(src : Source, params : Array[Value]) -> String {
  match src {
    Tbl(name) => name
    Sub(q) => {
      let (sub_sql, sub_params) = q.build()
      for p in sub_params {
        params.push(p)
      }
      "(" + sub_sql + ")"
    }
    Alias(inner, name) => source_sql(inner, params) + " AS " + name
    Lateral(inner) => "LATERAL " + source_sql(inner, params)
  }
}

///|
pub extend Source with AsSource::{to_source}
