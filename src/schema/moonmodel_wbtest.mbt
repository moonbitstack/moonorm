///|
priv struct PrefixNaming {
  prefix : String
}

///|
impl NamingStrategy for PrefixNaming with fn table_name(self, name) {
  self.prefix + "_" + NamingStrategy::table_name(snake_case, name)
}

///|
impl NamingStrategy for PrefixNaming with fn column_name(_self, name) {
  NamingStrategy::column_name(snake_case, name)
}

///|
test "TableSpec::of_model projects moonmodel types and constraints" {
  let model = @moonmodel.Model::new("OrderItem", [
    @moonmodel.Field::new("id", @moonmodel.Type::Big),
    @moonmodel.Field::new(
      "itemCode",
      @moonmodel.Type::Text,
      check=@moonmodel.Check::new(longest=32, unique=true),
    ),
    @moonmodel.Field::new(
      "externalId",
      @moonmodel.Type::Text,
      nullable=true,
      check=@moonmodel.Check::new(format="uuid"),
    ),
    @moonmodel.Field::new("meta", @moonmodel.Type::Dict(@moonmodel.Type::Any)),
  ])
  let spec = TableSpec::of_model(model)
  assert_eq(spec.name, "order_item")
  assert_eq(spec.columns.length(), 4)
  assert_eq(spec.columns[0].name, "id")
  assert_true(spec.columns[0].primary_key)
  assert_eq(spec.columns[1].name, "item_code")
  assert_true(spec.columns[1].col_type == VarcharType(32))
  assert_true(spec.columns[1].unique)
  assert_true(spec.columns[2].col_type == UuidType)
  assert_true(spec.columns[2].nullable)
  assert_true(spec.columns[3].col_type == JsonType)

  let prefixed = TableSpec::of_model(model, naming={ prefix: "app", })
  assert_eq(prefixed.name, "app_order_item")

  let via_fn = table_of_model(
    model,
    table_name="custom_orders",
    naming=identity_naming,
  )
  assert_eq(via_fn.name, "custom_orders")
  let ddl = create_table_sql(
    via_fn.name,
    via_fn.columns,
    @query.Dialect::Postgres,
  )
  assert_true(ddl.contains("custom_orders"))
  assert_true(ddl.contains("itemCode"))
}
