///|
test "autoincrement primary key renders AUTOINCREMENT" {
  assert_eq(
    column("id", IntType, primary_key=true, autoincrement=true).ddl(),
    "id INTEGER PRIMARY KEY AUTOINCREMENT",
  )
  // Not emitted without a primary key.
  assert_eq(column("n", IntType, autoincrement=true).ddl(), "n INTEGER")
}

///|
test "Column::ddl emits CHECK constraints" {
  assert_eq(
    column("age", IntType, checks=["age >= 0"]).ddl(),
    "age INTEGER CHECK (age >= 0)",
  )
  assert_eq(
    column("state", TextType, checks=["state IN ('on','off')"]).ddl(),
    "state TEXT CHECK (state IN ('on','off'))",
  )
}

///|
test "Column::ddl emits foreign-key referential actions" {
  assert_eq(
    column(
      "team_id",
      IntType,
      references=("team", "id"),
      on_delete="CASCADE",
      on_update="RESTRICT",
    ).ddl(),
    "team_id INTEGER REFERENCES team(id) ON DELETE CASCADE ON UPDATE RESTRICT",
  )
  // Actions only render when a reference is present.
  assert_eq(column("x", IntType, on_delete="CASCADE").ddl(), "x INTEGER")
}

///|
test "Column::ddl emits UNIQUE for a unique non-key column" {
  assert_eq(
    column("email", TextType, nullable=false, unique=true).ddl(),
    "email TEXT NOT NULL UNIQUE",
  )
  // A primary key is already unique, so UNIQUE is not re-emitted.
  assert_eq(
    column("id", IntType, primary_key=true, unique=true).ddl(),
    "id INTEGER PRIMARY KEY",
  )
  // Plain nullable unique column.
  assert_eq(column("slug", TextType, unique=true).ddl(), "slug TEXT UNIQUE")
}

///|
test "Column::ddl emits a DEFAULT expression (server_default)" {
  assert_eq(
    column("status", TextType, nullable=false, default="'active'").ddl(),
    "status TEXT NOT NULL DEFAULT 'active'",
  )
  assert_eq(
    column("count", IntType, default="0").ddl(),
    "count INTEGER DEFAULT 0",
  )
  // No default -> no clause.
  assert_eq(column("x", TextType).ddl(), "x TEXT")
}

///|
test "extended column types render their declared SQL type" {
  assert_eq(column("name", VarcharType(255)).ddl(), "name VARCHAR(255)")
  assert_eq(column("price", NumericType).ddl(), "price NUMERIC")
  assert_eq(column("created", DateTimeType).ddl(), "created DATETIME")
  assert_eq(column("d", DateType).ddl(), "d DATE")
  assert_eq(column("t", TimeType).ddl(), "t TIME")
  // UUID / JSON store as TEXT on @query.sqlite_spec.
  assert_eq(column("uid", UuidType).ddl(), "uid TEXT")
  assert_eq(column("doc", JsonType).ddl(), "doc TEXT")
}

///|
test "BigIntType renders BIGINT except on @query.sqlite_spec" {
  assert_eq(BigIntType.sql_for(@query.postgres_spec), "BIGINT")
  assert_eq(BigIntType.sql_for(@query.mysql_spec), "BIGINT")
  assert_eq(BigIntType.sql_for(@query.sqlite_spec), "INTEGER")
  assert_eq(IntType.sql_for(@query.postgres_spec), "INTEGER")
  assert_eq(column("n", BigIntType).ddl(), "n INTEGER")
  assert_eq(column("n", BigIntType).ddl_for(@query.postgres_spec), "n BIGINT")
}

///|
test "BigIntType autoincrement takes each engine's 64-bit idiom" {
  let id = column("id", BigIntType, primary_key=true, autoincrement=true)
  assert_eq(id.ddl_for(@query.postgres_spec), "id BIGSERIAL PRIMARY KEY")
  assert_eq(
    id.ddl_for(@query.mysql_spec),
    "id BIGINT AUTO_INCREMENT PRIMARY KEY",
  )
  assert_eq(
    id.ddl_for(@query.sqlite_spec),
    "id INTEGER PRIMARY KEY AUTOINCREMENT",
  )
  let small = column("id", IntType, primary_key=true, autoincrement=true)
  assert_eq(small.ddl_for(@query.postgres_spec), "id SERIAL PRIMARY KEY")
  assert_eq(
    small.ddl_for(@query.mysql_spec),
    "id INT AUTO_INCREMENT PRIMARY KEY",
  )
}

///|
test "user_type renders each dialect's own spelling" {
  let citext = user_type(sqlite="TEXT", postgres="CITEXT", mysql="VARCHAR(255)")
  assert_eq(citext.sql_for(@query.sqlite_spec), "TEXT")
  assert_eq(citext.sql_for(@query.postgres_spec), "CITEXT")
  assert_eq(citext.sql_for(@query.mysql_spec), "VARCHAR(255)")
  // The DDL path goes through the same per-dialect spelling.
  assert_eq(column("handle", citext).ddl_for(@query.sqlite_spec), "handle TEXT")
  assert_eq(
    column("handle", citext).ddl_for(@query.postgres_spec),
    "handle CITEXT",
  )
  assert_eq(
    column("handle", citext).ddl_for(@query.mysql_spec),
    "handle VARCHAR(255)",
  )
}

///|
test "user_type compares by spelling, and is distinct from built-in variants" {
  let a = user_type(sqlite="INTEGER", postgres="BIGINT", mysql="INT")
  let b = user_type(sqlite="INTEGER", postgres="BIGINT", mysql="INT")
  let c = user_type(sqlite="INTEGER", postgres="BIGINT", mysql="BIGINT")
  assert_eq(a == b, true)
  assert_eq(a == c, false)
  // Even the same storage spelling is a different type from the built-in one.
  assert_eq(a == IntType, false)
  assert_eq(
    user_type(sqlite="TEXT", postgres="TEXT", mysql="TEXT") == TextType,
    false,
  )
}
