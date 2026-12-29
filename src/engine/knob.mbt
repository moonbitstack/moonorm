///|
/// Layered ORM runtime configuration merged via `@moonknob.Merge`
/// (`Preset < OrmConfig < Flat`) (`OR17`).
#derive(Eq, Debug)
pub(all) struct OrmConfig {
  default_page_size : Int32
  max_page_size : Int32
  in_batch_size : Int32
  echo_sql : Bool
  lock_timeout_ms : Int32
}

///|
pub extend OrmConfig with Eq::{not_equal, equal}

///|
pub extend OrmConfig with Debug::{to_repr}

///|
/// Balanced default preset.
pub fn OrmConfig::default() -> OrmConfig {
  {
    default_page_size: 20,
    max_page_size: 1000,
    in_batch_size: 500,
    echo_sql: false,
    lock_timeout_ms: 5000,
  }
}

///|
/// High-throughput production preset.
pub fn OrmConfig::production() -> OrmConfig {
  {
    default_page_size: 50,
    max_page_size: 500,
    in_batch_size: 500,
    echo_sql: false,
    lock_timeout_ms: 3000,
  }
}

///|
/// Merge a base `OrmConfig` with optional flat per-call overrides using
/// `@moonknob.Merge` (`Wins::Extra`).
pub fn OrmConfig::merge(
  base : OrmConfig,
  default_page_size~ : Int32? = None,
  max_page_size~ : Int32? = None,
  in_batch_size~ : Int32? = None,
  echo_sql~ : Bool? = None,
  lock_timeout_ms~ : Int32? = None,
) -> OrmConfig {
  let m = @moonknob.Merge::new(@moonknob.Wins::Extra)
  {
    default_page_size: m.pick(
      "default_page_size",
      base.default_page_size,
      default_page_size,
    ),
    max_page_size: m.pick("max_page_size", base.max_page_size, max_page_size),
    in_batch_size: m.pick("in_batch_size", base.in_batch_size, in_batch_size),
    echo_sql: m.pick("echo_sql", base.echo_sql, echo_sql),
    lock_timeout_ms: m.pick(
      "lock_timeout_ms",
      base.lock_timeout_ms,
      lock_timeout_ms,
    ),
  }
}
