///|
/// A user-defined SQL storage type: the declared type keyword for each dialect.
#derive(Eq)
pub(all) struct CustomColumnType {
  sqlite : String
  postgres : String
  mysql : String
}

///|
pub fn custom_column_type(
  sqlite~ : String,
  postgres~ : String,
  mysql~ : String,
) -> CustomColumnType {
  { sqlite, postgres, mysql, }
}

///|
pub fn user_type(
  sqlite~ : String,
  postgres~ : String,
  mysql~ : String,
) -> ColumnType {
  UserType({ sqlite, postgres, mysql, })
}

///|
/// A column's SQL storage type, including modern `VectorType(dim)`, `JsonbType`,
/// and `ArrayType(elem)`.
#derive(Eq)
pub(all) enum ColumnType {
  IntType
  BigIntType
  TextType
  RealType
  BlobType
  BoolType
  VarcharType(Int32)
  NumericType
  DateTimeType
  DateType
  TimeType
  UuidType
  JsonType
  JsonbType
  VectorType(Int32)
  ArrayType(ColumnType)
  UserType(CustomColumnType)
}

///|
/// One declared column of a `Model`.
pub(all) struct Column {
  name : String
  col_type : ColumnType
  primary_key : Bool
  autoincrement : Bool
  nullable : Bool
  unique : Bool
  default : String?
  checks : Array[String]
  references : (String, String)?
  on_delete : String?
  on_update : String?
}

///|
pub fn column(
  name : String,
  col_type : ColumnType,
  primary_key~ : Bool = false,
  autoincrement~ : Bool = false,
  nullable~ : Bool = true,
  unique~ : Bool = false,
  default? : String,
  checks~ : Array[String] = [],
  references? : (String, String),
  on_delete? : String,
  on_update? : String,
) -> Column {
  {
    name,
    col_type,
    primary_key,
    autoincrement,
    nullable,
    unique,
    default,
    checks,
    references,
    on_delete,
    on_update,
  }
}

///|
pub fn Column::ddl(self : Column, inline_pk~ : Bool = true) -> String {
  self.ddl_for(@query.sqlite_spec, inline_pk~)
}

///|
/// The declared type keyword for a `ColumnType` in an open `@query.DialectSpec`.
pub fn ColumnType::sql_for(
  self : ColumnType,
  spec : @query.DialectSpec,
) -> String {
  match self {
    IntType =>
      if @query.is_mysql(spec) || @query.is_sqlserver(spec) {
        "INT"
      } else if @query.is_clickhouse(spec) {
        "Int32"
      } else {
        "INTEGER"
      }
    BigIntType =>
      if @query.is_sqlite(spec) {
        "INTEGER"
      } else if @query.is_clickhouse(spec) {
        "Int64"
      } else {
        "BIGINT"
      }
    BoolType =>
      if @query.is_postgres(spec) || @query.is_duckdb(spec) {
        "BOOLEAN"
      } else if @query.is_mysql(spec) {
        "TINYINT(1)"
      } else if @query.is_sqlserver(spec) {
        "BIT"
      } else if @query.is_clickhouse(spec) {
        "Bool"
      } else {
        "INTEGER"
      }
    RealType =>
      if @query.is_postgres(spec) || @query.is_duckdb(spec) {
        "DOUBLE PRECISION"
      } else if @query.is_mysql(spec) {
        "DOUBLE"
      } else if @query.is_sqlserver(spec) {
        "FLOAT"
      } else if @query.is_clickhouse(spec) {
        "Float64"
      } else {
        "REAL"
      }
    BlobType =>
      if @query.is_postgres(spec) {
        "BYTEA"
      } else if @query.is_sqlserver(spec) {
        "VARBINARY(MAX)"
      } else {
        "BLOB"
      }
    VarcharType(n) =>
      if @query.is_sqlserver(spec) {
        "NVARCHAR(" + n.to_string() + ")"
      } else {
        "VARCHAR(" + n.to_string() + ")"
      }
    NumericType =>
      if @query.is_sqlserver(spec) {
        "DECIMAL(18, 6)"
      } else {
        "NUMERIC"
      }
    DateTimeType =>
      if @query.is_postgres(spec) || @query.is_duckdb(spec) {
        "TIMESTAMP"
      } else if @query.is_sqlserver(spec) {
        "DATETIME2"
      } else {
        "DATETIME"
      }
    DateType => "DATE"
    TimeType => "TIME"
    UuidType =>
      if @query.is_postgres(spec) || @query.is_duckdb(spec) {
        "UUID"
      } else if @query.is_mysql(spec) {
        "CHAR(36)"
      } else if @query.is_sqlserver(spec) {
        "UNIQUEIDENTIFIER"
      } else {
        "TEXT"
      }
    JsonType =>
      if @query.is_postgres(spec) {
        "JSONB"
      } else if @query.is_mysql(spec) || @query.is_duckdb(spec) {
        "JSON"
      } else if @query.is_sqlserver(spec) {
        "NVARCHAR(MAX)"
      } else {
        "TEXT"
      }
    JsonbType =>
      if @query.is_postgres(spec) {
        "JSONB"
      } else if @query.is_mysql(spec) || @query.is_duckdb(spec) {
        "JSON"
      } else if @query.is_sqlserver(spec) {
        "NVARCHAR(MAX)"
      } else {
        "TEXT"
      }
    VectorType(dim) =>
      if @query.is_postgres(spec) || @query.is_tidb(spec) {
        "VECTOR(" + dim.to_string() + ")"
      } else if @query.is_duckdb(spec) {
        "FLOAT[" + dim.to_string() + "]"
      } else if @query.is_clickhouse(spec) {
        "Array(Float32)"
      } else {
        "BLOB"
      }
    ArrayType(elem) =>
      if @query.is_postgres(spec) || @query.is_duckdb(spec) {
        elem.sql_for(spec) + "[]"
      } else if @query.is_clickhouse(spec) {
        "Array(" + elem.sql_for(spec) + ")"
      } else if @query.is_mysql(spec) {
        "JSON"
      } else {
        "TEXT"
      }
    UserType(c) =>
      if @query.is_postgres(spec) {
        c.postgres
      } else if @query.is_mysql(spec) {
        c.mysql
      } else {
        c.sqlite
      }
    TextType =>
      if @query.is_sqlserver(spec) {
        "NVARCHAR(MAX)"
      } else if @query.is_clickhouse(spec) {
        "String"
      } else {
        "TEXT"
      }
  }
}

///|
/// A column definition rendered for an open `@query.DialectSpec`.
pub fn Column::ddl_for(
  self : Column,
  spec : @query.DialectSpec,
  inline_pk~ : Bool = true,
) -> String {
  let mut s = if self.primary_key && inline_pk && self.autoincrement {
    let big = self.col_type is BigIntType
    if @query.is_postgres(spec) {
      if big {
        self.name + " BIGSERIAL PRIMARY KEY"
      } else {
        self.name + " SERIAL PRIMARY KEY"
      }
    } else if @query.is_mysql(spec) {
      if big {
        self.name + " BIGINT AUTO_INCREMENT PRIMARY KEY"
      } else {
        self.name + " INT AUTO_INCREMENT PRIMARY KEY"
      }
    } else if @query.is_sqlserver(spec) {
      if big {
        self.name + " BIGINT IDENTITY(1,1) PRIMARY KEY"
      } else {
        self.name + " INT IDENTITY(1,1) PRIMARY KEY"
      }
    } else {
      self.name + " INTEGER PRIMARY KEY AUTOINCREMENT"
    }
  } else {
    let mut d = self.name + " " + self.col_type.sql_for(spec)
    if self.primary_key && inline_pk {
      d = d + " PRIMARY KEY"
    } else if self.primary_key || !self.nullable {
      d = d + " NOT NULL"
    }
    d
  }
  if self.unique && !self.primary_key {
    s = s + " UNIQUE"
  }
  if self.default is Some(expr) {
    s = s + " DEFAULT " + expr
  }
  for chk in self.checks {
    s = s + " CHECK (" + chk + ")"
  }
  match self.references {
    Some((t, c)) => {
      s = s + " REFERENCES " + t + "(" + c + ")"
      if self.on_delete is Some(act) {
        s = s + " ON DELETE " + act
      }
      if self.on_update is Some(act) {
        s = s + " ON UPDATE " + act
      }
    }
    None => ()
  }
  s
}

///|
pub extend ColumnType with Eq::{not_equal, equal}

///|
pub extend CustomColumnType with Eq::{not_equal, equal}
