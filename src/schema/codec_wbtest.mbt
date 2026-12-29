// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct Tag {
  raw : String
}

///|
impl TypeCodec for Tag with fn encode(self) {
  @moondb.Value::Text("tag:" + self.raw)
}

///|
impl TypeCodec for Tag with fn decode(value) {
  match value {
    @moondb.Value::Text(s) =>
      match s.strip_prefix("tag:") {
        Some(rest) => { raw: rest.to_owned(), }
        None => raise @moondb.DbError::QueryError("missing tag prefix")
      }
    _ => raise @moondb.DbError::QueryError("expected text")
  }
}

///|
test "TypeCodec and codec_field encode and decode custom column values" {
  let f : Field[Tag] = codec_field("tag", TextType, t => t)
  assert_eq(f.name(), "tag")
  assert_eq((f.encode)({ raw: "orm", }), @moondb.Value::Text("tag:orm"))
  let back : Tag = decode_value(@moondb.Value::Text("tag:orm"))
  assert_eq(back.raw, "orm")
}
