// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Bidirectional custom column codec translating a domain value `T` to and from
/// `@moondb.Value` without requiring orphan trait implementations.
pub(open) trait TypeCodec {
  fn encode(Self) -> @moondb.Value
  fn decode(@moondb.Value) -> Self raise @moondb.DbError
}

///|
/// Declare a model field backed by an explicit pair of `encode`/`decode` closures
/// or any `@moondb.Value` codec helper.
pub fn[T, V : TypeCodec] codec_field(
  name : String,
  col_type : ColumnType,
  get : (T) -> V,
  primary_key~ : Bool = false,
  autoincrement~ : Bool = false,
  nullable~ : Bool = true,
  unique~ : Bool = false,
  default? : String,
  checks~ : Array[String] = [],
  references? : (String, String),
  on_delete? : String,
  on_update? : String,
) -> Field[T] {
  {
    column: {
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
    },
    encode: x => get(x).encode(),
  }
}

///|
/// Decode a column value through its [`TypeCodec`] implementation.
pub fn[V : TypeCodec] decode_value(
  value : @moondb.Value,
) -> V raise @moondb.DbError {
  TypeCodec::decode(value)
}
