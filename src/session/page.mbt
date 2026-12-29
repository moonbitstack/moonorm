///|
/// An opaque URL-safe cursor token for Keyset/Seek pagination (`OR20`).
#derive(Eq, Debug)
pub(all) struct PageCursor {
  token : String
}

///|
pub extend PageCursor with Eq::{not_equal, equal}

///|
pub extend PageCursor with Debug::{to_repr}

///|
/// Bounded offset page result (`OR20`).
pub(all) struct Page[T] {
  items : Array[T]
  total : Int64
  page : Int32
  size : Int32
}

///|
/// Keyset cursor page result (`OR20`).
pub(all) struct CursorPage[T] {
  items : Array[T]
  next_cursor : PageCursor?
  has_more : Bool
}

///|
const B64_ALPHABET : String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

///|
fn b64url_encode(raw : String) -> String {
  let bytes : Array[Int32] = []
  for i = 0; i < raw.length(); i = i + 1 {
    bytes.push(raw[i].to_int() & 0xff)
  }
  let buf = StringBuilder()
  let mut i = 0
  while i < bytes.length() {
    let b0 = bytes[i]
    let b1 = if i + 1 < bytes.length() { bytes[i + 1] } else { 0 }
    let b2 = if i + 2 < bytes.length() { bytes[i + 2] } else { 0 }
    buf.write_char(B64_ALPHABET[(b0 >> 2) & 63].unsafe_to_char())
    buf.write_char(B64_ALPHABET[((b0 << 4) | (b1 >> 4)) & 63].unsafe_to_char())
    if i + 1 < bytes.length() {
      buf.write_char(
        B64_ALPHABET[((b1 << 2) | (b2 >> 6)) & 63].unsafe_to_char(),
      )
    }
    if i + 2 < bytes.length() {
      buf.write_char(B64_ALPHABET[b2 & 63].unsafe_to_char())
    }
    i = i + 3
  }
  buf.to_string()
}

///|
fn b64_val(c : Int32) -> Int32? {
  if c >= 65 && c <= 90 {
    Some(c - 65)
  } else if c >= 97 && c <= 122 {
    Some(c - 97 + 26)
  } else if c >= 48 && c <= 57 {
    Some(c - 48 + 52)
  } else if c == 45 {
    Some(62)
  } else if c == 95 {
    Some(63)
  } else {
    None
  }
}

///|
fn b64url_decode(token : String) -> String? {
  let buf = StringBuilder()
  let mut i = 0
  let n = token.length()
  while i < n {
    let c0 = match b64_val(token[i].to_int()) {
      Some(v) => v
      None => return None
    }
    if i + 1 >= n {
      break
    }
    let c1 = match b64_val(token[i + 1].to_int()) {
      Some(v) => v
      None => return None
    }
    buf.write_char(((c0 << 2) | (c1 >> 4)).unsafe_to_char())
    if i + 2 < n {
      let c2 = match b64_val(token[i + 2].to_int()) {
        Some(v) => v
        None => return None
      }
      buf.write_char((((c1 << 4) | (c2 >> 2)) & 0xff).unsafe_to_char())
      if i + 3 < n {
        let c3 = match b64_val(token[i + 3].to_int()) {
          Some(v) => v
          None => return None
        }
        buf.write_char((((c2 << 6) | c3) & 0xff).unsafe_to_char())
      }
    }
    i = i + 4
  }
  Some(buf.to_string())
}

///|
/// Encode a `(sort_value, tie_pk)` pair into an opaque Base64URL `PageCursor`.
pub fn encode_cursor(
  sort_val : @moondb.Value,
  pk_val : @moondb.Value,
) -> PageCursor {
  let payload = key_part(sort_val) + "\n" + key_part(pk_val)
  { token: b64url_encode(payload), }
}

///|
fn decode_key_part(part : String) -> @moondb.Value? {
  if part.length() == 0 {
    return None
  }
  match part[0] {
    'z' => Some(@moondb.Value::Null)
    'i' => {
      let num_s = part.exact_view(start=1).to_owned()
      let n = @string.parse_int64(num_s) catch { _ => return None }
      Some(@moondb.Value::Int64(n))
    }
    'd' => {
      let num_s = part.exact_view(start=1).to_owned()
      let d = @string.parse_double(num_s) catch { _ => return None }
      Some(@moondb.Value::Double(d))
    }
    's' =>
      match part.find(":") {
        Some(idx) =>
          Some(@moondb.Value::Text(part.exact_view(start=idx + 1).to_owned()))
        None => None
      }
    _ => None
  }
}

///|
/// Decode a `PageCursor` back into `(sort_value, tie_pk)`.
pub fn decode_cursor(cursor : PageCursor) -> (@moondb.Value, @moondb.Value)? {
  let raw = match b64url_decode(cursor.token) {
    Some(s) => s
    None => return None
  }
  let idx = match raw.find("\n") {
    Some(i) => i
    None => return None
  }
  let left = raw.exact_view(end=idx).to_owned()
  let right = raw.exact_view(start=idx + 1).to_owned()
  match (decode_key_part(left), decode_key_part(right)) {
    (Some(a), Some(b)) => Some((a, b))
    _ => None
  }
}

///|
/// Apply a Keyset/Seek predicate `(sort_col, pk_col) > (?, ?)` (or `<` when `desc`)
/// to `stmt` with `ORDER BY sort_col, pk_col` and `LIMIT size + 1`.
pub fn seek_select(
  stmt : @query.Select,
  sort_col : String,
  pk_col : String,
  cursor~ : PageCursor? = None,
  desc~ : Bool = false,
  size~ : Int32 = 20,
) -> @query.Select {
  let ord : @query.Order = if desc { Desc } else { Asc }
  let op = if desc { "<" } else { ">" }
  let mut q = stmt
  match cursor {
    Some(c) =>
      match decode_cursor(c) {
        Some((s_val, pk_val)) =>
          q = q.where_pred(
            @query.Or([
              @query.Cmp(column=sort_col, op~, val=s_val),
              @query.And([
                @query.Cmp(column=sort_col, op="=", val=s_val),
                @query.Cmp(column=pk_col, op~, val=pk_val),
              ]),
            ]),
          )
        None => ()
      }
    None => ()
  }
  q.order_by(sort_col, ord).order_by(pk_col, ord).limit(size + 1)
}

///|
/// Execute a bounded offset page query (`LIMIT size OFFSET (page - 1) * size`).
pub fn[T] Session::paginate_offset(
  self : Session,
  model : @schema.Model[T],
  stmt : @query.Select,
  page~ : Int32 = 1,
  size~ : Int32 = 20,
  max_size~ : Int32 = 1000,
) -> Page[T] raise @moondb.DbError {
  let p = if page < 1 { 1 } else { page }
  let s = if size < 1 { 1 } else if size > max_size { max_size } else { size }
  let off = (p - 1) * s
  let scoped = self.apply_scopes(model, stmt)
  let count_q = @query.select(@query.Alias(@query.Sub(scoped), "_pg")).count()
  let total = match self.scalar(count_q) {
    Some(@moondb.Value::Int(n)) => n.to_int64()
    Some(@moondb.Value::Int64(n)) => n
    _ => 0L
  }
  let items = self.fetch_as(model, stmt.limit(s).offset(off))
  { items, total, page: p, size: s, }
}

///|
/// Execute a Keyset/Seek cursor page query (`OR20`).
pub fn[T] Session::paginate_cursor(
  self : Session,
  model : @schema.Model[T],
  stmt : @query.Select,
  sort_col : String,
  pk_col : String,
  sort_key : (T) -> @moondb.Value,
  pk_key : (T) -> @moondb.Value,
  cursor~ : PageCursor? = None,
  size~ : Int32 = 20,
  desc~ : Bool = false,
) -> CursorPage[T] raise @moondb.DbError {
  let s = if size < 1 { 1 } else { size }
  let q = seek_select(stmt, sort_col, pk_col, cursor~, desc~, size=s)
  let rows = self.fetch_as(model, q)
  let has_more = rows.length() > s
  let items = if has_more { rows[:s].to_owned() } else { rows }
  let next_cursor = if has_more && items.length() > 0 {
    let last = items[items.length() - 1]
    Some(encode_cursor(sort_key(last), pk_key(last)))
  } else {
    None
  }
  { items, next_cursor, has_more, }
}

///|
/// Async counterpart of `Session::paginate_offset`.
pub async fn[T] AsyncSession::paginate_offset(
  self : AsyncSession,
  model : @schema.Model[T],
  stmt : @query.Select,
  page~ : Int32 = 1,
  size~ : Int32 = 20,
  max_size~ : Int32 = 1000,
) -> Page[T] raise @moondb.DbError {
  let p = if page < 1 { 1 } else { page }
  let s = if size < 1 { 1 } else if size > max_size { max_size } else { size }
  let off = (p - 1) * s
  let count_q = @query.select(@query.Alias(@query.Sub(stmt), "_pg")).count()
  let total = match self.scalar(count_q) {
    Some(@moondb.Value::Int(n)) => n.to_int64()
    Some(@moondb.Value::Int64(n)) => n
    _ => 0L
  }
  let items = self.fetch_as(model, stmt.limit(s).offset(off))
  { items, total, page: p, size: s, }
}

///|
/// Async counterpart of `Session::paginate_cursor`.
pub async fn[T] AsyncSession::paginate_cursor(
  self : AsyncSession,
  model : @schema.Model[T],
  stmt : @query.Select,
  sort_col : String,
  pk_col : String,
  sort_key : (T) -> @moondb.Value,
  pk_key : (T) -> @moondb.Value,
  cursor~ : PageCursor? = None,
  size~ : Int32 = 20,
  desc~ : Bool = false,
) -> CursorPage[T] raise @moondb.DbError {
  let s = if size < 1 { 1 } else { size }
  let q = seek_select(stmt, sort_col, pk_col, cursor~, desc~, size=s)
  let rows = self.fetch_as(model, q)
  let has_more = rows.length() > s
  let items = if has_more { rows[:s].to_owned() } else { rows }
  let next_cursor = if has_more && items.length() > 0 {
    let last = items[items.length() - 1]
    Some(encode_cursor(sort_key(last), pk_key(last)))
  } else {
    None
  }
  { items, next_cursor, has_more, }
}
