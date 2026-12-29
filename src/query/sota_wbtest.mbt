///|
test "OR10 window frame, named window, filter_agg, grouping sets, materialized CTE, sqlserver OFFSET FETCH" {
  let frame = window_frame(
    Rows,
    Preceding(6),
    CurrentRow,
    exclude=Some(NoOthers),
  )
  let q = select("events")
    .with_materialized(
      "active",
      select("users").eq("active", @moondb.Value::Bool(true)),
    )
    .column("tenant_id")
    .filter_agg(
      "COUNT(*)",
      Cmp(column="status", op="=", val=@moondb.Value::Text("ok")),
      as_="ok_cnt",
    )
    .window(
      "AVG(latency)",
      partition_by=["tenant_id"],
      order_by=[("ts", Asc)],
      frame=Some(frame),
      as_="avg7",
    )
    .window_def("w", window_spec(partition_by=["tenant_id"]))
    .window_over("ROW_NUMBER()", "w", as_="rn")
    .grouping_sets([["tenant_id"], []])
    .order_by("tenant_id", Asc, nulls=Last)
    .offset(10)
    .limit(20)
  let (pg_sql, pg_params) = q.build_for(postgres_spec)
  assert_true(pg_sql.contains("WITH active AS MATERIALIZED"))
  assert_true(pg_sql.contains("FILTER (WHERE status = $2)"))
  assert_true(
    pg_sql.contains(
      "ROWS BETWEEN 6 PRECEDING AND CURRENT ROW EXCLUDE NO OTHERS",
    ),
  )
  assert_true(pg_sql.contains("WINDOW w AS (PARTITION BY tenant_id)"))
  assert_true(pg_sql.contains("ROW_NUMBER() OVER w AS rn"))
  assert_true(pg_sql.contains("GROUPING SETS ((tenant_id), ())"))
  assert_true(pg_sql.contains("LIMIT 20 OFFSET 10"))
  assert_eq(pg_params.length(), 2)
  let (ms_sql, _) = q.build_for(sqlserver_spec)
  assert_true(ms_sql.contains("OFFSET 10 ROWS FETCH NEXT 20 ROWS ONLY"))
  assert_true(ms_sql.contains("@p1"))
  let (my_sql, _) = select("t")
    .order_by("x", Asc, nulls=Last)
    .build_for(mysql_spec)
  assert_true(my_sql.contains("(x IS NULL) ASC, x ASC"))
}

///|
test "OR09 upsert with WHERE and MS-TDS MERGE + OUTPUT" {
  let ins = insert("items")
    .set("id", @moondb.Value::Int(1))
    .set("name", @moondb.Value::Text("a"))
    .on_conflict(["id"])
    .do_update_excluded("name")
    .on_conflict_where(
      Cmp(column="locked", op="=", val=@moondb.Value::Bool(false)),
    )
    .returning("id")
  let (pg_sql, pg_params) = ins.build_for(postgres_spec)
  assert_true(
    pg_sql.contains(
      "ON CONFLICT (id) DO UPDATE SET name = excluded.name WHERE locked = $3",
    ),
  )
  assert_true(pg_sql.contains("RETURNING id"))
  assert_eq(pg_params.length(), 3)
  let (ms_sql, _) = ins.build_for(sqlserver_spec)
  assert_true(ms_sql.contains("MERGE INTO items AS t USING"))
  assert_true(ms_sql.contains("OUTPUT INSERTED.id"))
}

///|
test "OR18 json cross-dialect helpers" {
  let (pg_get, _) = json_get("doc", "name", dialect=postgres_spec)
  assert_eq(pg_get, "doc -> ?")
  let (pg_txt, _) = json_text("doc", "name", dialect=postgres_spec)
  assert_eq(pg_txt, "doc ->> ?")
  let (pg_path, _) = json_path("doc", ["a", "b"], dialect=postgres_spec)
  assert_eq(pg_path, "doc #> ?::text[]")
  let (pg_contains, _) = json_contains(
    "doc",
    "{\"k\":1}",
    dialect=postgres_spec,
  )
  assert_eq(pg_contains, "doc @> ?::jsonb")
  let (pg_has, _) = json_has_key("doc", "k", dialect=postgres_spec)
  assert_eq(pg_has, "doc ? ?")
  let (pg_set, _) = json_set("doc", ["a", "b"], "42", dialect=postgres_spec)
  assert_eq(pg_set, "jsonb_set(doc, ?::text[], ?::jsonb)")
  let (my_txt, _) = json_text("doc", "name", dialect=mysql_spec)
  assert_eq(my_txt, "JSON_UNQUOTE(JSON_EXTRACT(doc, ?))")
  let (sq_path, _) = json_path("doc", ["a", "b"], dialect=sqlite_spec)
  assert_eq(sq_path, "JSON_EXTRACT(doc, ?)")
}

///|
test "OR19 vector distance and Select::nearest across dialects" {
  let q : FixedArray[Float] = [1.0, 0.0, 0.0]
  assert_eq(vector_literal(q), "[1, 0, 0]")
  let (pg_d, pg_p) = vector_distance(
    "emb",
    q,
    metric=Cosine,
    dialect=postgres_spec,
  )
  assert_eq(pg_d, "(emb <=> ?::vector)")
  assert_eq(pg_p.length(), 1)
  let (sq_d, _) = vector_distance("emb", q, metric=L2, dialect=sqlite_spec)
  assert_eq(sq_d, "vec_distance_l2(emb, ?)")
  let (ti_d, _) = vector_distance("emb", q, metric=Cosine, dialect=tidb_spec)
  assert_eq(ti_d, "VEC_COSINE_DISTANCE(emb, ?)")
  let (dk_d, _) = vector_distance(
    "emb",
    q,
    metric=InnerProduct,
    dialect=duckdb_spec,
  )
  assert_eq(dk_d, "array_inner_product(emb, ?)")
  let (ch_d, _) = vector_distance(
    "emb",
    q,
    metric=Cosine,
    dialect=clickhouse_spec,
  )
  assert_eq(ch_d, "cosineDistance(emb, ?)")
  let (sql, params) = select("docs")
    .eq("tenant_id", @moondb.Value::Text("t1"))
    .nearest("emb", q, metric=Cosine, k=Some(5), max_distance=Some(0.3))
    .build_for(postgres_spec)
  assert_true(sql.contains("tenant_id = $1"))
  assert_true(sql.contains("(emb <=> $2::vector) <= $3"))
  assert_true(sql.contains("ORDER BY (emb <=> $4::vector) ASC LIMIT 5"))
  assert_eq(params.length(), 4)
}
