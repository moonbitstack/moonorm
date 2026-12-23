///|
pub fn clamp_limit(
  limit : Int32,
) -> Int32 where {
  proof_ensure: r => valid_page_window(r, 0),
} {
  if limit < 1 {
    1
  } else if limit > 1000 {
    1000
  } else {
    limit
  }
}

///|
#proof_pure
pub fn clamp_offset(offset : Int32) -> Int32 {
  if offset < 0 {
    0
  } else {
    offset
  }
}

///|
pub fn page_end(
  offset : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: offset >= 0 && limit >= 1 && limit <= 1000,
  proof_ensure: r => r >= offset && r == offset + limit,
} {
  offset + limit
}

///|
pub fn savepoint_rollback_restores(
  saved : Int32,
  added : Int32,
) -> Int32 where {
  proof_require: saved >= 0 &&
  added >= 0 &&
  saved <= 1000000 &&
  added <= 1000000,
  proof_ensure: r => r == saved,
} {
  let after_push = saved + added
  after_push - added
}
