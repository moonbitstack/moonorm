///|
/// Emit the generated `Model[T]`, `T::model()`, typed column descriptors
/// `T::cols()`, relation functions, and optional hook registration helper.
fn emit_model(
  table : @attribute.Attribute,
  extras : Array[@attribute.Attribute],
  name : String,
  fields : Array[@gen.Field],
  public : Bool,
  file : String,
  shapes : Map[String, Shape],
) -> String raise {
  let where_ = at(table, file)
  let args = table_spec.bind(table)
  let table_name = args.str("name").unwrap_or(snake(name))
  let calls = []
  let reads = []
  let indexes = []
  let col_fields = []
  let col_inits = []
  let names : Map[String, Unit] = Map([])
  let mut version_col : String? = None
  let mut soft_delete_col : String? = None
  let mut tenant_col : String? = None
  for field in fields {
    match parse_column(field, where_, file) {
      Some(pc) => {
        if names.contains(pc.col_name) {
          fail("\{where_}: `\{name}` declares column `\{pc.col_name}` twice")
        }
        names.set(pc.col_name, ())
        reads.push("\{pc.field_name}: r.read(\{calls.length()})")
        calls.push(pc.call)
        col_fields.push("  \{pc.field_name} : String")
        col_inits.push("  \{pc.field_name}: \{quoted(pc.col_name)},")
        if pc.indexed {
          indexes.push("@moonorm.index([\{quoted(pc.col_name)}])")
        }
        if pc.is_version {
          version_col = Some(pc.col_name)
        }
        if pc.is_soft_delete {
          soft_delete_col = Some(pc.col_name)
        }
        if pc.is_tenant {
          tenant_col = Some(pc.col_name)
        }
      }
      None => reads.push("\{field.name}: Default::default()")
    }
  }
  if calls.is_empty() {
    fail("\{where_}: `\{name}` declares no column")
  }
  let shape = shapes.get(name).unwrap()
  let vis = if public { "pub " } else { "" }
  let relations = []
  let hooks = []
  for extra in extras {
    emit_extra(
      extra, name, vis, file, names, shape, shapes, indexes, relations, hooks,
    )
  }
  let holder = snake(name) + "_model"
  let mut extra_args = ""
  if !indexes.is_empty() {
    extra_args = extra_args + "\n  indexes=[\{indexes.join(", ")}],"
  }
  if version_col is Some(vc) {
    extra_args = extra_args + "\n  version_col=\{quoted(vc)},"
  }
  if soft_delete_col is Some(sc) {
    extra_args = extra_args + "\n  soft_delete_col=\{quoted(sc)},"
  }
  if tenant_col is Some(tc) {
    extra_args = extra_args + "\n  tenant_col=\{quoted(tc)},"
  }
  let model_code =
    $|let \{holder} : @moonorm.Model[\{name}] = @moonorm.Model::from_fields(
    $|  \{quoted(table_name)},
    $|  [\{calls.join(", ")}],
    $|  r => { \{reads.join(", ")} },\{extra_args}
    $|)
    $|
    $|\{vis}fn \{name}::model() -> @moonorm.Model[\{name}] {
    $|  \{holder}
    $|}
  let cols_type = name + "Cols"
  let cols_code =
    $|\{vis}struct \{cols_type} {
    $|\{col_fields.join("\n")}
    $|}
    $|
    $|\{vis}fn \{name}::cols() -> \{cols_type} {
    $|  {
    $|\{col_inits.join("\n")}
    $|  }
    $|}
  let blocks = [model_code, cols_code] + relations
  if !hooks.is_empty() {
    blocks.push(
      (
        $|\{vis}fn \{name}::hooks() -> Array[(String, String)] {
        $|  [\{hooks.join(", ")}]
        $|}
      ),
    )
  }
  blocks.join("\n\n")
}
