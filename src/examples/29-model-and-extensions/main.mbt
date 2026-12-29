///|
priv struct TenantPrefixNaming {
  tenant : String
}

///|
impl @schema.NamingStrategy for TenantPrefixNaming with fn table_name(
  self,
  name,
) {
  self.tenant +
  "_" +
  @schema.NamingStrategy::table_name(@schema.snake_case, name)
}

///|
impl @schema.NamingStrategy for TenantPrefixNaming with fn column_name(
  _self,
  name,
) {
  @schema.NamingStrategy::column_name(@schema.snake_case, name)
}

///|
fn main {
  let model = @moonmodel.Model::new("AuditLog", [
    @moonmodel.Field::new("id", @moonmodel.Type::Big),
    @moonmodel.Field::new(
      "actorEmail",
      @moonmodel.Type::Text,
      check=@moonmodel.Check::new(longest=120, unique=true),
    ),
    @moonmodel.Field::new(
      "payload",
      @moonmodel.Type::Dict(@moonmodel.Type::Any),
    ),
  ])
  let spec = @schema.TableSpec::of_model(model, naming={ tenant: "t1", })
  let custom_col = @moonorm.user_type(
    sqlite="TEXT",
    postgres="CITEXT",
    mysql="VARCHAR(120)",
  )
  let (sql, _) = @query.select(spec.name)
    .where_pred(
      @query.Predicate::regexp(
        "actor_email",
        "^ada@",
        dialect=@moonorm.postgres_spec,
      ),
    )
    .build()
  let matched = try! @moonorm.regexp_matches("^ada@", "ada@moonbit.org")
  println(
    "moonorm 29-model-and-extensions: table=\{spec.name} cols=\{spec.columns.length()} pg_custom=\{custom_col.sql_for(@moonorm.postgres_spec)} sql=\{sql} regex=\{matched}",
  )
}
