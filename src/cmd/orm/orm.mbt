///|
/// `#orm.table` on a struct, with `#orm.index`, `#orm.rel`, `#orm.has_many`,
/// `#orm.belongs_to`, `#orm.hook`, `#orm.version`, `#orm.soft_delete`,
/// `#orm.tenant`, and `#orm.column`/`#orm.skip` on its fields.
priv struct Orm {}

///|
impl @gen.Generator for Orm with fn name(_) {
  "moonorm"
}

///|
let table_spec : @attr.Spec = @attr.Spec::new("orm.table").positional(
  "name",
  Str,
  optional=true,
)

///|
let column_spec : @attr.Spec = @attr.Spec::new("orm.column")
  .optional("name", Str)
  .optional("kind", Str)
  .optional("sqlite", Str)
  .optional("postgres", Str)
  .optional("mysql", Str)
  .optional("primary_key", Bool)
  .optional("autoincrement", Bool)
  .optional("unique", Bool)
  .optional("default", Str)
  .many("check", Str)
  .optional("references", Str)
  .optional("on_delete", Str)
  .optional("on_update", Str)
  .optional("index", Bool)

///|
let index_spec : @attr.Spec = @attr.Spec::new("orm.index")
  .many("column", Str)
  .optional("name", Str)
  .optional("unique", Bool)
  .optional("where", Str)
  .optional("using", Str)

///|
let has_many_spec : @attr.Spec = @attr.Spec::new("orm.has_many")
  .required("name", Str)
  .required("target", Str)
  .required("foreign_key", Str)
  .optional("key", Str)

///|
let belongs_to_spec : @attr.Spec = @attr.Spec::new("orm.belongs_to")
  .required("name", Str)
  .required("target", Str)
  .required("foreign_key", Str)
  .optional("key", Str)

///|
let rel_spec : @attr.Spec = @attr.Spec::new("orm.rel")
  .required("name", Str)
  .required("kind", Str)
  .required("target", Str)
  .optional("foreign_key", Str)
  .optional("key", Str)
  .optional("through", Str)
  .optional("cascade", Str)
  .optional("load", Str)

///|
let hook_spec : @attr.Spec = @attr.Spec::new("orm.hook")
  .required("event", Str)
  .required("handler", Str)

///|
let skip_spec : @attr.Spec = @attr.Spec::new("orm.skip")

///|
let version_spec : @attr.Spec = @attr.Spec::new("orm.version")

///|
let soft_delete_spec : @attr.Spec = @attr.Spec::new("orm.soft_delete")

///|
let tenant_spec : @attr.Spec = @attr.Spec::new("orm.tenant")

///|
fn at(attr : @attribute.Attribute, file : String) -> String {
  "\{file}:\{attr.loc.start.lnum}:\{attr.loc.start.column()}"
}

///|
fn orm_attrs(
  attrs : @list.List[@attribute.Attribute],
  file : String,
) -> Array[@attribute.Attribute] raise {
  for attr in @attr.malformed(attrs, "orm") {
    fail("\{at(attr, file)}: `\{attr.raw}` does not parse as an annotation")
  }
  @attr.under(attrs, "orm")
}

///|
fn quoted(text : String) -> String {
  @quote.string(text).to_string()
}

///|
fn args_str(args : @attr.Args?, key : String) -> String? {
  match args {
    Some(a) => a.str(key)
    None => None
  }
}

///|
fn args_flag(args : @attr.Args?, key : String) -> Bool {
  match args {
    Some(a) => a.bool(key) is Some(true)
    None => false
  }
}

///|
priv struct ParsedCol {
  field_name : String
  col_name : String
  call : String
  indexed : Bool
  is_version : Bool
  is_soft_delete : Bool
  is_tenant : Bool
}

///|
fn parse_column(
  field : @gen.Field,
  where_ : String,
  file : String,
) -> ParsedCol? raise {
  let mut col = None
  let mut skip = None
  let mut is_version = false
  let mut is_soft_delete = false
  let mut is_tenant = false
  for attr in orm_attrs(field.attrs, file) {
    match @attr.name_of(attr) {
      Some("orm.column") if col is None => col = Some(attr)
      Some("orm.skip") if skip is None => skip = Some(attr)
      Some("orm.version") => {
        ignore(version_spec.bind(attr))
        is_version = true
      }
      Some("orm.soft_delete") => {
        ignore(soft_delete_spec.bind(attr))
        is_soft_delete = true
      }
      Some("orm.tenant") => {
        ignore(tenant_spec.bind(attr))
        is_tenant = true
      }
      Some("orm.column" | "orm.skip" as name) =>
        fail("\{at(attr, file)}: `#\{name}` is written twice")
      Some(name) =>
        fail("\{at(attr, file)}: `#\{name}` is not a moonorm field annotation")
      None => fail("\{at(attr, file)}: unnamed")
    }
  }
  if skip is Some(s) {
    ignore(skip_spec.bind(s))
    if col is Some(c) {
      fail("\{at(c, file)}: a skipped field takes no `#orm.column`")
    }
    return None
  }
  let where_ = match col {
    Some(c) => at(c, file)
    None => where_
  }
  let what = "field `\{field.name}`"
  let args = match col {
    Some(c) => Some(column_spec.bind(c))
    None => None
  }
  let (base, optional) = match inner_option(field.ty) {
    Some(inner) => (inner, true)
    None => (field.ty, false)
  }
  let storage = [
    args_str(args, "sqlite"),
    args_str(args, "postgres"),
    args_str(args, "mysql"),
  ]
  if storage.iter().any(s => s is Some(_)) && args_str(args, "kind") is Some(_) {
    fail(
      "\{where_}: \{what}: give `kind`, or `sqlite`, `postgres` and `mysql`, not both",
    )
  }
  let col_type = match args_str(args, "kind") {
    Some(call) if call.has_suffix("()") => call
    Some(name) =>
      match column_named(name) {
        Some(c) => c
        None =>
          fail(
            "\{where_}: \{what}: `kind=\{quoted(name)}` is not a column type; a type of the program's own is `kind=\"its_function()\"`",
          )
      }
    None if storage is [Some(sqlite), Some(postgres), Some(mysql)] =>
      "@moonorm.user_type(sqlite=\{quoted(sqlite)}, postgres=\{quoted(postgres)}, mysql=\{quoted(mysql)})"
    None if storage.iter().any(s => s is Some(_)) =>
      fail(
        "\{where_}: \{what}: a storage type of the program's own names all of `sqlite`, `postgres` and `mysql`",
      )
    None =>
      match column_of(base) {
        Some(c) => c
        None =>
          fail(
            "\{where_}: \{what}: `\{field.ty}` has no default column type; give `#orm.column(kind=...)`",
          )
      }
  }
  let name = args_str(args, "name").unwrap_or(field.name)
  let primary_key = args_flag(args, "primary_key")
  let autoincrement = args_flag(args, "autoincrement")
  if autoincrement {
    if !primary_key {
      fail("\{where_}: \{what}: `autoincrement` needs `primary_key=true`")
    }
    if !optional {
      fail(
        "\{where_}: \{what}: an autoincrement key is `\{field.ty}?`, `None` until the database assigns it",
      )
    }
    guard col_type is ("IntType" | "BigIntType") else {
      fail("\{where_}: \{what}: an autoincrement key is an integer")
    }
  }
  let parts = [quoted(name), col_type, "h => h.\{field.name}"]
  if primary_key {
    parts.push("primary_key=true")
  }
  if autoincrement {
    parts.push("autoincrement=true")
  }
  if !optional {
    parts.push("nullable=false")
  }
  if args_flag(args, "unique") {
    parts.push("unique=true")
  }
  if args_str(args, "default") is Some(d) {
    parts.push("default=\{quoted(d)}")
  }
  let checks = match args {
    Some(a) => a.strs("check")
    None => []
  }
  if !checks.is_empty() {
    parts.push("checks=[\{checks.map(quoted).join(", ")}]")
  }
  match args_str(args, "references") {
    Some(target) => {
      guard target.split(".").map(s => s.to_owned()).collect() is [t, c] &&
        !t.is_empty() &&
        !c.is_empty() else {
        fail("\{where_}: \{what}: `references` is `table.column`")
      }
      parts.push("references=(\{quoted(t)}, \{quoted(c)})")
    }
    None =>
      for key in ["on_delete", "on_update"] {
        if args_str(args, key) is Some(_) {
          fail("\{where_}: \{what}: `\{key}` needs `references`")
        }
      }
  }
  for key in ["on_delete", "on_update"] {
    if args_str(args, key) is Some(action) {
      parts.push("\{key}=\{quoted(action)}")
    }
  }
  let indexed = args_flag(args, "index")
  if indexed && (args_flag(args, "unique") || primary_key) {
    fail(
      "\{where_}: \{what}: a unique or primary key column is indexed already",
    )
  }
  Some({
    field_name: field.name,
    col_name: name,
    call: "@moonorm.field(\{parts.join(", ")})",
    indexed,
    is_version,
    is_soft_delete,
    is_tenant,
  })
}

///|
impl @gen.Generator for Orm with fn generate(_, decls) {
  let shapes = Map([])
  for decl in decls {
    if decl is Struct(name~, fields~, attrs~, file~, ..) &&
      orm_attrs(attrs, file)
      .iter()
      .any(a => @attr.name_of(a) is Some("orm.table")) {
      shapes[name] = shape_of(fields, file)
    }
  }
  let models = []
  for decl in decls {
    match decl {
      Struct(name~, fields~, attrs~, public~, file~, ..) => {
        let all = orm_attrs(attrs, file)
        let extras = []
        let found = []
        for attr in all {
          match @attr.name_of(attr) {
            Some("orm.table") => found.push(attr)
            Some(
              "orm.index"
              | "orm.has_many"
              | "orm.belongs_to"
              | "orm.rel"
              | "orm.hook",
            ) => extras.push(attr)
            Some(n) =>
              fail(
                "\{at(attr, file)}: `#\{n}` is not a moonorm struct annotation",
              )
            None => ()
          }
        }
        if found.is_empty() && extras is [first, ..] {
          fail("\{at(first, file)}: `\{name}` has no `#orm.table`")
        }
        match found {
          [table] =>
            models.push(
              emit_model(table, extras, name, fields, public, file, shapes),
            )
          [_, second, ..] =>
            fail("\{at(second, file)}: `#orm.table` is written twice")
          [] =>
            for field in fields {
              if orm_attrs(field.attrs, file) is [first, ..] {
                fail(
                  "\{at(first, file)}: `\{name}` has no `#orm.table`, so its fields take no `#orm.*`",
                )
              }
            }
        }
      }
      Enum(attrs~, file~, ..) | Func(attrs~, file~, ..) =>
        if orm_attrs(attrs, file) is [first, ..] {
          fail("\{at(first, file)}: `#orm.table` goes on a struct")
        }
      Other(..) => ()
    }
  }
  @quote.items(models.join("\n\n")).render()
}
