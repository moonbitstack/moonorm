///|
let sha256_k : FixedArray[UInt32] = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
  0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
  0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
  0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
  0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
  0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
  0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
  0xc67178f2,
]

///|
fn rotr32(x : UInt32, n : Int32) -> UInt32 {
  (x >> n) | (x << (32 - n))
}

///|
fn sha256_hex(input : String) -> String {
  let msg : Array[Byte] = []
  for ch in input {
    let cp = ch.to_int()
    if cp < 0x80 {
      msg.push(cp.to_byte())
    } else if cp < 0x800 {
      msg.push((0xc0 | (cp >> 6)).to_byte())
      msg.push((0x80 | (cp & 0x3f)).to_byte())
    } else if cp < 0x10000 {
      msg.push((0xe0 | (cp >> 12)).to_byte())
      msg.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
      msg.push((0x80 | (cp & 0x3f)).to_byte())
    } else {
      msg.push((0xf0 | (cp >> 18)).to_byte())
      msg.push((0x80 | ((cp >> 12) & 0x3f)).to_byte())
      msg.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
      msg.push((0x80 | (cp & 0x3f)).to_byte())
    }
  }
  let bit_len = msg.length().to_uint64() * 8UL
  msg.push((0x80).to_byte())
  while msg.length() % 64 != 56 {
    msg.push((0).to_byte())
  }
  for shift in [56, 48, 40, 32, 24, 16, 8, 0] {
    msg.push(((bit_len >> shift) & 0xffUL).to_byte())
  }
  let mut h0 : UInt32 = 0x6a09e667
  let mut h1 : UInt32 = 0xbb67ae85
  let mut h2 : UInt32 = 0x3c6ef372
  let mut h3 : UInt32 = 0xa54ff53a
  let mut h4 : UInt32 = 0x510e527f
  let mut h5 : UInt32 = 0x9b05688c
  let mut h6 : UInt32 = 0x1f83d9ab
  let mut h7 : UInt32 = 0x5be0cd19
  let w : FixedArray[UInt32] = FixedArray::make(64, 0)
  let mut off = 0
  while off < msg.length() {
    for i = 0; i < 16; i = i + 1 {
      let idx = off + i * 4
      w[i] = (msg[idx].to_uint() << 24) |
        (msg[idx + 1].to_uint() << 16) |
        (msg[idx + 2].to_uint() << 8) |
        msg[idx + 3].to_uint()
    }
    for i = 16; i < 64; i = i + 1 {
      let s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3)
      let s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    }
    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7
    for i = 0; i < 64; i = i + 1 {
      let s1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
      let ch = (e & f) ^ ((e ^ 0xffffffffU) & g)
      let temp1 = h + s1 + ch + sha256_k[i] + w[i]
      let s0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
      let maj = (a & b) ^ (a & c) ^ (b & c)
      let temp2 = s0 + maj
      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = b
      b = a
      a = temp1 + temp2
    }
    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
    off = off + 64
  }
  let hex = "0123456789abcdef"
  let buf = StringBuilder()
  for word in [h0, h1, h2, h3, h4, h5, h6, h7] {
    for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
      let nibble = ((word >> shift) & 0xfU).reinterpret_as_int()
      buf.write_char(hex[nibble].unsafe_to_char())
    }
  }
  buf.to_string()
}

///|
/// Compute the deterministic SHA-256 checksum of a `Revision`'s rendered SQL
/// operations for tamper detection (`OR16`).
pub fn revision_checksum(
  revision : Revision,
  dialect~ : @query.DialectSpec = @query.sqlite_spec,
) -> String {
  let parts : Array[String] = [revision.id, revision.name]
  for op in revision.up {
    let stmts = op.to_sql(dialect) catch { _ => [op.table()] }
    for s in stmts {
      parts.push(s)
    }
  }
  sha256_hex(parts.join("\n"))
}
