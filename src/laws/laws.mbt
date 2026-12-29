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

///|
/// Placeholder count conservation for CTE + FROM/JOIN + WHERE + HAVING + SET-OP.
pub fn placeholder_count_conserved(
  cte : Int32,
  join_p : Int32,
  where_p : Int32,
  having_p : Int32,
  setop_p : Int32,
) -> Int32 where {
  proof_require: cte >= 0 &&
  cte <= 10000 &&
  join_p >= 0 &&
  join_p <= 10000 &&
  where_p >= 0 &&
  where_p <= 10000 &&
  having_p >= 0 &&
  having_p <= 10000 &&
  setop_p >= 0 &&
  setop_p <= 10000,
  proof_ensure: r => {
    r == cte + join_p + where_p + having_p + setop_p && non_negative(r)
  },
} {
  let sql_slots = cte + join_p + where_p + having_p + setop_p
  sql_slots
}

///|
/// Identifier escaping doubles every embedded delimiter, so quoted output length
/// is always `raw_len + embedded_quotes + 2` (never shorter, never unclosed).
pub fn quote_ident_escaped_len(
  raw_len : Int32,
  embedded_quotes : Int32,
) -> Int32 where {
  proof_require: raw_len >= 0 &&
  raw_len <= 10000 &&
  embedded_quotes >= 0 &&
  embedded_quotes <= raw_len,
  proof_ensure: r => r == raw_len + embedded_quotes + 2 && r >= 2,
} {
  1 + raw_len + embedded_quotes + 1
}

///|
/// `SelectInLoad` chunking: every chunk size is strictly within `[1, batch_size]`.
pub fn selectin_chunk_size(
  remaining : Int32,
  batch_size : Int32,
) -> Int32 where {
  proof_require: remaining >= 1 &&
  remaining <= 1000000 &&
  batch_size >= 1 &&
  batch_size <= 10000,
  proof_ensure: r => bounded_chunk(r, batch_size) && r <= remaining,
} {
  if remaining < batch_size {
    remaining
  } else {
    batch_size
  }
}

///|
/// `SelectInLoad` chunking conservation: chunk + leftover == remaining.
pub fn selectin_chunk_conserved(
  remaining : Int32,
  batch_size : Int32,
) -> Int32 where {
  proof_require: remaining >= 1 &&
  remaining <= 1000000 &&
  batch_size >= 1 &&
  batch_size <= 10000,
  proof_ensure: r => r == remaining,
} {
  let take = if remaining < batch_size { remaining } else { batch_size }
  let left = remaining - take
  take + left
}

///|
/// Keyset cursor monotonicity: advancing by a positive page step strictly moves
/// the cursor forward.
pub fn keyset_cursor_advances(
  prev_pk : Int32,
  step : Int32,
) -> Int32 where {
  proof_require: prev_pk >= 0 && prev_pk <= 1000000 && step >= 1 && step <= 1000,
  proof_ensure: r => strict_increase(prev_pk, r),
} {
  prev_pk + step
}

///|
/// Optimistic concurrency version bump strictly increments the version column.
pub fn version_bump_monotonic(
  current_ver : Int32,
) -> Int32 where {
  proof_require: current_ver >= 0 && current_ver <= 1000000,
  proof_ensure: r => strict_increase(current_ver, r) && r == current_ver + 1,
} {
  current_ver + 1
}

///|
/// Schema `Op` involution law for `AddColumn` followed by `DropColumn`.
pub fn schema_add_drop_involution(
  col_count : Int32,
) -> Int32 where {
  proof_require: col_count >= 0 && col_count <= 10000,
  proof_ensure: r => r == col_count,
} {
  let after_add = col_count + 1
  after_add - 1
}

///|
/// Schema `Op` involution law for `CreateTable` followed by `DropTable`.
pub fn schema_create_drop_involution(
  table_count : Int32,
) -> Int32 where {
  proof_require: table_count >= 0 && table_count <= 10000,
  proof_ensure: r => r == table_count,
} {
  let after_create = table_count + 1
  after_create - 1
}

///|
/// Dirty-column diff bound: changed column count never exceeds total column count.
pub fn dirty_col_count_bounded(
  total : Int32,
  unchanged : Int32,
) -> Int32 where {
  proof_require: total >= 0 &&
  total <= 10000 &&
  unchanged >= 0 &&
  unchanged <= total,
  proof_ensure: r => r >= 0 && r <= total,
} {
  total - unchanged
}

///|
/// Offset pagination formula: `(page - 1) * size` is always non-negative.
pub fn offset_non_negative(
  page : Int32,
  size : Int32,
) -> Int32 where {
  proof_require: page >= 1 && page <= 10000 && size >= 1 && size <= 1000,
  proof_ensure: r => non_negative(r),
} {
  (page - 1) * size
}
