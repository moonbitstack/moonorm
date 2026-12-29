///|
/// Distance metric for vector similarity search (`OR19`).
#derive(Eq, Debug)
pub(all) enum DistanceMetric {
  Cosine
  L2
  InnerProduct
}

///|
struct NearestSpec {
  col : String
  query : FixedArray[Float]
  metric : DistanceMetric
  k : Int32?
  max_distance : Double?
}

///|
/// Format a float vector as a bracketed SQL vector literal string `[0.1, 0.2, ...]`.
pub fn vector_literal(v : FixedArray[Float]) -> String {
  let parts : Array[String] = []
  for i = 0; i < v.length(); i = i + 1 {
    parts.push(v[i].to_double().to_string())
  }
  "[" + parts.join(", ") + "]"
}

///|
/// Cross-dialect vector distance expression returning `(sql_expr, params)`.
/// Emits native operators for pgvector (`<=>`/`<->`/`<#>`), sqlite-vec
/// (`vec_distance_*`), TiDB (`VEC_*`), DuckDB (`array_*_distance`), and
/// ClickHouse (`cosineDistance`/`L2Distance`/`dotProduct`).
pub fn vector_distance(
  col : String,
  query : FixedArray[Float],
  metric~ : DistanceMetric = Cosine,
  dialect~ : DialectSpec = postgres_spec,
) -> (String, Array[Value]) {
  let lit = @moondb.Value::Text(vector_literal(query))
  if is_postgres(dialect) {
    let op = match metric {
      Cosine => "<=>"
      L2 => "<->"
      InnerProduct => "<#>"
    }
    ("(" + col + " " + op + " ?::vector)", [lit])
  } else if is_tidb(dialect) {
    let fn_name = match metric {
      Cosine => "VEC_COSINE_DISTANCE"
      L2 => "VEC_L2_DISTANCE"
      InnerProduct => "VEC_NEGATIVE_INNER_PRODUCT"
    }
    (fn_name + "(" + col + ", ?)", [lit])
  } else if is_duckdb(dialect) {
    let fn_name = match metric {
      Cosine => "array_cosine_distance"
      L2 => "array_distance"
      InnerProduct => "array_inner_product"
    }
    (fn_name + "(" + col + ", ?)", [lit])
  } else if is_clickhouse(dialect) {
    let fn_name = match metric {
      Cosine => "cosineDistance"
      L2 => "L2Distance"
      InnerProduct => "dotProduct"
    }
    (fn_name + "(" + col + ", ?)", [lit])
  } else {
    let fn_name = match metric {
      Cosine => "vec_distance_cosine"
      L2 => "vec_distance_l2"
      InnerProduct => "vec_distance_inner_product"
    }
    (fn_name + "(" + col + ", ?)", [lit])
  }
}

///|
/// Order a `SELECT` by vector nearest-neighbor distance (and optionally filter
/// by `max_distance` and cap rows to Top-`k`).
pub fn Select::nearest(
  self : Select,
  col : String,
  query : FixedArray[Float],
  metric~ : DistanceMetric = Cosine,
  k~ : Int32? = None,
  max_distance~ : Double? = None,
) -> Select {
  let s = self.dup()
  s.nearest_ = Some({ col, query, metric, k, max_distance, })
  s
}

///|
pub extend DistanceMetric with Eq::{not_equal, equal}

///|
pub extend DistanceMetric with Debug::{to_repr}
