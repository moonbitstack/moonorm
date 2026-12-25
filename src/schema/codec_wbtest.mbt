// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct Tag {
  raw : String
}

///|
impl TypeCodec for Tag with fn encode(self) {
  @moondb.Text("tag:" + self.raw)
}

///|
impl TypeCodec for Tag with fn decode(value) {
  match value {
    @moondb.Text(s) =>
      match s.strip_prefix("tag:") {
        Some(rest) => { raw: rest.to_owned(), }
        None => raise @moondb.QueryError("missing tag prefix")
      }
    _ => raise @moondb.QueryError("expected text")
  }
}

///|
test "TypeCodec and codec_field encode and decode custom column values" {
  let f : Field[Tag] = codec_field("tag", TextType, t => t)
  assert_eq(f.name(), "tag")
  assert_eq((f.encode)({ raw: "orm", }), @moondb.Text("tag:orm"))
  let back : Tag = decode_value(@moondb.Text("tag:orm"))
  assert_eq(back.raw, "orm")
}
