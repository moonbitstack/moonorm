///|
/// Strategy for mapping `@moonmodel` model/field identifiers into SQL table/column names.
pub(open) trait NamingStrategy {
  fn table_name(Self, String) -> String
  fn column_name(Self, String) -> String
}

///|
/// Default naming strategy converting CamelCase/PascalCase names into `snake_case`.
pub(all) struct SnakeCase {}

///|
pub let snake_case : SnakeCase = SnakeCase::{ }

///|
fn to_snake_case(s : String) -> String {
  let out = StringBuilder()
  let mut prev_lower = false
  for ch in s {
    if ch >= 'A' && ch <= 'Z' {
      if prev_lower {
        out.write_char('_')
      }
      out.write_char(Int32::unsafe_to_char(ch.to_int() + 32))
      prev_lower = false
    } else if ch == '-' || ch == ' ' {
      out.write_char('_')
      prev_lower = false
    } else {
      out.write_char(ch)
      prev_lower = (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')
    }
  }
  out.to_string()
}

///|
pub impl NamingStrategy for SnakeCase with fn table_name(_self, name) {
  to_snake_case(name)
}

///|
pub impl NamingStrategy for SnakeCase with fn column_name(_self, name) {
  to_snake_case(name)
}

///|
/// Naming strategy preserving model and field names verbatim.
pub(all) struct Identity {}

///|
pub let identity_naming : Identity = Identity::{ }

///|
pub impl NamingStrategy for Identity with fn table_name(_self, name) {
  name
}

///|
pub impl NamingStrategy for Identity with fn column_name(_self, name) {
  name
}

///|
fn column_type_of_model_field(f : @moonmodel.Field) -> ColumnType {
  match f.check.format {
    Some("uuid") => return UuidType
    Some("date") => return DateType
    Some("time") => return TimeType
    Some("date-time") => return DateTimeType
    Some("decimal") => return NumericType
    Some("jsonb") => return JsonbType
    _ => ()
  }
  match f.kind {
    Bool => BoolType
    Int => IntType
    Big => BigIntType
    Real => RealType
    Text =>
      match f.check.longest {
        Some(n) if n > 0 => VarcharType(n)
        _ => TextType
      }
    Bytes => BlobType
    Stamp => DateTimeType
    List(_) | Dict(_) | Nest(_) | Any | Raw(_) => JsonType
    Ref(_) => BigIntType
    Wire(_) => BlobType
  }
}

///|
fn sql_default_of_json(v : Json) -> String? {
  match v {
    String(s) => Some("'" + s.replace(old="'", new="''") + "'")
    Number(n, ..) => Some(n.to_string())
    True => Some("1")
    False => Some("0")
    Null => Some("NULL")
    _ => None
  }
}

///|
/// Project a `@moonmodel.Model` into `moonorm` `Column` definitions.
pub fn columns_of_model(
  model : @moonmodel.Model,
  naming~ : &NamingStrategy = snake_case,
) -> Array[Column] {
  let cols : Array[Column] = []
  for f in model.fields {
    let name = naming.column_name(f.name)
    let is_pk = name == "id" && !f.nullable
    let default = match f.default {
      Some(v) => sql_default_of_json(v)
      None => None
    }
    cols.push(
      column(
        name,
        column_type_of_model_field(f),
        primary_key=is_pk,
        nullable=f.nullable || !f.required,
        unique=f.check.unique,
        default?,
      ),
    )
  }
  cols
}

///|
/// Project a `@moonmodel.Model` into a `TableSpec` ready for DDL generation or schema diffing.
pub fn TableSpec::of_model(
  model : @moonmodel.Model,
  table_name? : String,
  naming~ : &NamingStrategy = snake_case,
) -> TableSpec {
  let tname = match table_name {
    Some(n) => n
    None => naming.table_name(model.name)
  }
  TableSpec::new(tname, columns_of_model(model, naming~))
}

///|
/// Function form of `TableSpec::of_model` projecting a `@moonmodel.Model` into a `TableSpec`.
pub fn table_of_model(
  model : @moonmodel.Model,
  table_name? : String,
  naming~ : &NamingStrategy = snake_case,
) -> TableSpec {
  TableSpec::of_model(model, table_name?, naming~)
}
