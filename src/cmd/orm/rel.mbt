///|
/// What a model holds that another model's relation needs: its column names by
/// field, and the fields of its primary key.
priv struct Shape {
  columns : Map[String, String]
  keys : Array[String]
}

///|
fn shape_of(fields : Array[@gen.Field], file : String) -> Shape raise {
  let columns = Map([])
  let keys = []
  for field in fields {
    let attrs = orm_attrs(field.attrs, file)
    if attrs.iter().any(a => @attr.name_of(a) is Some("orm.skip")) {
      continue
    }
    let mut column_name = field.name
    for a in attrs {
      if @attr.name_of(a) is Some("orm.column") {
        let args = column_spec.bind(a)
        column_name = args.str("name").unwrap_or(field.name)
        if args.bool("primary_key") is Some(true) {
          keys.push(field.name)
        }
      }
    }
    columns[field.name] = column_name
  }
  { columns, keys, }
}

///|
fn emit_extra(
  extra : @attribute.Attribute,
  name : String,
  vis : String,
  file : String,
  names : Map[String, Unit],
  shape : Shape,
  shapes : Map[String, Shape],
  indexes : Array[String],
  relations : Array[String],
  hooks : Array[String],
) -> Unit raise {
  let here = at(extra, file)
  match @attr.name_of(extra) {
    Some("orm.index") => {
      let a = index_spec.bind(extra)
      let columns = a.strs("column")
      if columns.is_empty() {
        fail("\{here}: `#orm.index` names at least one `column`")
      }
      for c in columns {
        if !names.contains(c) {
          fail("\{here}: `\{name}` has no column `\{c}`")
        }
      }
      let parts = ["[\{columns.map(quoted).join(", ")}]"]
      if a.str("name") is Some(n) {
        parts.push("name=\{quoted(n)}")
      }
      if a.bool("unique") is Some(true) {
        parts.push("unique=true")
      }
      if a.str("where") is Some(w) {
        parts.push("where_=Some(\{quoted(w)})")
      }
      if a.str("using") is Some(u) {
        parts.push("using_=Some(\{quoted(u)})")
      }
      indexes.push("@moonorm.index(\{parts.join(", ")})")
    }
    Some("orm.has_many") => {
      let a = has_many_spec.bind(extra)
      let target = a.str("target").unwrap()
      let key = match a.str("key") {
        Some(k) => k
        None =>
          match shape.keys {
            [k] => k
            _ =>
              fail("\{here}: `\{name}` has no single primary key; give `key=`")
          }
      }
      if !shape.columns.contains(key) {
        fail("\{here}: `\{name}` has no mapped field `\{key}`")
      }
      relations.push(
        (
          $|\{vis}fn \{name}::\{a.str("name").unwrap()}() -> @moonorm.Relation[\{name}, \{target}] {
          $|  @moonorm.has_many(\{target}::model(), \{quoted(a.str("foreign_key").unwrap())}, h => h.\{key})
          $|}
        ),
      )
    }
    Some("orm.belongs_to") => {
      let a = belongs_to_spec.bind(extra)
      let target = a.str("target").unwrap()
      let field = a.str("foreign_key").unwrap()
      if !shape.columns.contains(field) {
        fail("\{here}: `\{name}` has no mapped field `\{field}`")
      }
      let key = match a.str("key") {
        Some(k) => k
        None =>
          match shapes.get(target) {
            Some({ keys: [k], columns, }) => columns.get(k).unwrap()
            Some(_) =>
              fail(
                "\{here}: `\{target}` has no single primary key; give `key=`",
              )
            None =>
              fail("\{here}: `\{target}` is not annotated here; give `key=`")
          }
      }
      relations.push(
        (
          $|\{vis}fn \{name}::\{a.str("name").unwrap()}() -> @moonorm.Relation[\{name}, \{target}] {
          $|  @moonorm.belongs_to(\{target}::model(), \{quoted(key)}, h => h.\{field})
          $|}
        ),
      )
    }
    Some("orm.rel") => {
      let a = rel_spec.bind(extra)
      let rel_name = a.str("name").unwrap()
      let kind = a.str("kind").unwrap()
      let target = a.str("target").unwrap()
      let fk = a.str("foreign_key")
      let key = match a.str("key") {
        Some(k) => k
        None =>
          match shape.keys {
            [k] => k
            _ =>
              fail("\{here}: `\{name}` has no single primary key; give `key=`")
          }
      }
      match kind {
        "has_many" | "one_to_one" => {
          let fk_col = fk.unwrap_or(snake(name) + "_id")
          relations.push(
            (
              $|\{vis}fn \{name}::\{rel_name}() -> @moonorm.Relation[\{name}, \{target}] {
              $|  @moonorm.has_many(\{target}::model(), \{quoted(fk_col)}, h => h.\{key})
              $|}
            ),
          )
        }
        "belongs_to" => {
          let fk_field = fk.unwrap_or(snake(target) + "_id")
          let target_key = match shapes.get(target) {
            Some({ keys: [k], columns, }) => columns.get(k).unwrap()
            _ => "id"
          }
          relations.push(
            (
              $|\{vis}fn \{name}::\{rel_name}() -> @moonorm.Relation[\{name}, \{target}] {
              $|  @moonorm.belongs_to(\{target}::model(), \{quoted(target_key)}, h => h.\{fk_field})
              $|}
            ),
          )
        }
        "many_to_many" => {
          let through = match a.str("through") {
            Some(t) => t
            None =>
              fail(
                "\{here}: `#orm.rel(kind=\"many_to_many\")` needs `through=`",
              )
          }
          let src_col = snake(name) + "_id"
          let dst_col = fk.unwrap_or(snake(target) + "_id")
          relations.push(
            (
              $|\{vis}fn \{name}::\{rel_name}() -> @moonorm.ManyToMany[\{name}, \{target}] {
              $|  @moonorm.many_to_many(\{target}::model(), \{quoted(through)}, \{quoted(src_col)}, \{quoted(dst_col)}, h => h.\{key})
              $|}
            ),
          )
        }
        _ =>
          fail(
            "\{here}: unknown `#orm.rel` kind `\{kind}`; use has_many, belongs_to, one_to_one, or many_to_many",
          )
      }
    }
    Some("orm.hook") => {
      let a = hook_spec.bind(extra)
      let event = a.str("event").unwrap()
      let handler = a.str("handler").unwrap()
      hooks.push("(\{quoted(event)}, \{handler})")
    }
    _ => ()
  }
}
