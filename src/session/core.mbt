// The state a unit of work carries: queues, identity-map slots, baseline column
// snapshots for minimal dirty-column UPDATEs, SessionState (Active/Aborted/Closed),
// savepoint marks, and connection-level restore statements.

///|
/// Lifecycle state of a `Session` or `AsyncSession` (`OR13`).
#derive(Eq, Debug)
pub(all) enum SessionState {
  Active
  Aborted
  Closed
}

///|
pub extend SessionState with Eq::{not_equal, equal}

///|
pub extend SessionState with Debug::{to_repr}

///|
priv struct Work {
  table : String
  parents : Array[String]
  seq : Int32
  columns : () -> Array[(String, @moondb.Value)]
  emit : (Array[(String, @moondb.Value)]) -> Array[
    (String, Array[@moondb.Value]),
  ]
  settle : () -> Unit
  mut done : Bool
}

///|
priv struct Mark {
  name : String
  seq : Int32
  restore : Array[() -> Unit]
  slots : Int32
}

///|
priv struct SlotReset {
  snapshot : () -> () -> Unit
  drop : () -> Unit
}

///|
struct Core {
  mut sp_seq : Int32
  mut work_seq : Int32
  mut state : SessionState
  id : Int32
  pending : Array[Work]
  dirty : Array[Work]
  deleted : Array[Work]
  baselines : Map[String, Array[(String, @moondb.Value)]]
  detach : Array[() -> Unit]
  snapshots : Array[SlotReset]
  marks : Array[Mark]
  mut restore : Array[String]
  hooks : Array[(HookEvent, (HookContext) -> Unit raise @moondb.DbError)]
  interceptors : Array[&Interceptor]
  scopes : Array[&QueryScope]
  mut tenant : String?
}

///|
let session_seq : Ref[Int32] = Ref(0)

///|
fn Core::new() -> Core {
  session_seq.val = session_seq.val + 1
  {
    sp_seq: 0,
    work_seq: 0,
    state: Active,
    id: session_seq.val,
    pending: [],
    dirty: [],
    deleted: [],
    baselines: Map([]),
    detach: [],
    snapshots: [],
    marks: [],
    restore: [],
    hooks: [],
    interceptors: [],
    scopes: [],
    tenant: None,
  }
}

///|
fn Core::next_seq(self : Core) -> Int32 {
  self.work_seq = self.work_seq + 1
  self.work_seq
}

///|
pub fn Core::poison(self : Core) -> Unit {
  if self.state is Active {
    self.state = Aborted
  }
}

///|
pub fn Core::clear_poison(self : Core) -> Unit {
  if self.state is Aborted {
    self.state = Active
  }
}

///|
pub fn Core::ensure_usable(self : Core) -> Unit raise Refused {
  match self.state {
    Aborted =>
      raise NeedsRollback(
        "transaction is aborted (25P02); call rollback() or rollback_to() before issuing further statements",
      )
    Closed => raise Conflict("session is closed")
    Active => ()
  }
}

///|
fn Core::baseline_key(table : String, key : Array[@moondb.Value]) -> String {
  table + "::" + identity_key(key)
}

///|
fn[T] Core::save_baseline(
  self : Core,
  model : @schema.Model[T],
  record : T,
) -> Unit {
  let key = model.pk_of(record)
  if key.length() > 0 && key.length() == model.pk_columns().length() {
    self.baselines.set(
      Core::baseline_key(model.table, key),
      (model.to_columns)(record),
    )
  }
}

///|
fn Core::open_mark(self : Core, name : String) -> Unit {
  let restore : Array[() -> Unit] = []
  for slot in self.snapshots {
    restore.push((slot.snapshot)())
  }
  self.marks.push({
    name,
    seq: self.work_seq,
    restore,
    slots: self.snapshots.length(),
  })
}

///|
fn Core::rewind_to(self : Core, name : String) -> Bool {
  let mut found : Int32? = None
  for i = self.marks.length() - 1; i >= 0; i = i - 1 {
    if self.marks[i].name == name {
      found = Some(i)
      break
    }
  }
  let at = match found {
    Some(i) => i
    None => return false
  }
  let mark = self.marks[at]
  while self.marks.length() > at + 1 {
    self.marks.pop() |> ignore
  }
  self.pending.retain(w => w.seq <= mark.seq)
  self.dirty.retain(w => w.seq <= mark.seq)
  self.deleted.retain(w => w.seq <= mark.seq)
  for undo in mark.restore {
    undo()
  }
  for i = mark.slots; i < self.snapshots.length(); i = i + 1 {
    (self.snapshots[i].drop)()
  }
  self.clear_poison()
  true
}

///|
fn Core::close_mark(self : Core, name : String) -> Unit {
  let mut at : Int32? = None
  for i = self.marks.length() - 1; i >= 0; i = i - 1 {
    if self.marks[i].name == name {
      at = Some(i)
      break
    }
  }
  match at {
    Some(i) => self.marks.remove(i) |> ignore
    None => ()
  }
}

///|
fn Core::clear_marks(self : Core) -> Unit {
  self.marks.clear()
}

///|
fn Core::discard(self : Core) -> Unit {
  self.pending.clear()
  self.dirty.clear()
  self.deleted.clear()
  self.baselines.clear()
  self.clear_marks()
  self.expunge_all()
  self.clear_poison()
}

///|
fn Core::sweep(self : Core) -> Unit {
  self.pending.retain(w => !w.done)
  self.dirty.retain(w => !w.done)
  self.deleted.retain(w => !w.done)
}

///|
fn Core::fire(self : Core, ctx : HookContext) -> Unit raise @moondb.DbError {
  for hook in self.hooks {
    if hook.0 == ctx.event {
      (hook.1)(ctx)
    }
  }
}

///|
fn[T] Core::slot(self : Core, model : @schema.Model[T]) -> Map[String, T] {
  match model.ident.get(self.id) {
    Some(m) => m
    None => {
      let m : Map[String, T] = Map([])
      model.ident.set(self.id, m)
      self.detach.push(() => model.ident.remove(self.id))
      self.snapshots.push({
        snapshot: () => {
          let copy = model.ident.get(self.id).unwrap_or(Map([])).copy()
          () => model.ident.set(self.id, copy)
        },
        drop: () => model.ident.remove(self.id),
      })
      m
    }
  }
}

///|
fn[T] Core::remember(self : Core, model : @schema.Model[T], record : T) -> Unit {
  let key = model.pk_of(record)
  if key.length() > 0 && key.length() == model.pk_columns().length() {
    self.slot(model).set(identity_key(key), record)
    self.save_baseline(model, record)
  }
}

///|
fn[T] Core::lookup(
  self : Core,
  model : @schema.Model[T],
  key : Array[@moondb.Value],
) -> T? {
  self.slot(model).get(identity_key(key))
}

///|
fn[T] Core::adopt(
  self : Core,
  model : @schema.Model[T],
  key : Array[@moondb.Value],
  rows : Array[@moondb.Row],
) -> T? raise @moondb.DbError {
  if rows.length() == 0 {
    return None
  }
  let record = model.map_row(rows[0])
  self.slot(model).set(identity_key(key), record)
  self.save_baseline(model, record)
  Some(record)
}

///|
fn[T] Core::enqueue_insert(
  self : Core,
  dialect : @query.DialectSpec,
  model : @schema.Model[T],
  record : T,
) -> Unit {
  self.pending.push({
    table: model.table,
    parents: model.parent_tables(),
    seq: self.next_seq(),
    columns: () => (model.to_columns)(record),
    emit: columns => insert_statements(model.split_columns(columns), dialect),
    settle: () => self.remember(model, record),
    done: false,
  })
}

///|
fn[T] Core::enqueue_update(
  self : Core,
  dialect : @query.DialectSpec,
  model : @schema.Model[T],
  record : T,
) -> Unit raise @moondb.DbError {
  let key = record_key(model, record)
  let cols = model.pk_columns()
  let current = (model.to_columns)(record)
  let mut sets = 0
  for pair in current {
    if !cols.contains(pair.0) {
      sets = sets + 1
    }
  }
  if sets == 0 {
    raise @moondb.DbError::QueryError(
      model.table +
      ": every column belongs to the primary key, nothing to update",
    )
  }
  let bkey = Core::baseline_key(model.table, key)
  self.dirty.push({
    table: model.table,
    parents: model.parent_tables(),
    seq: self.next_seq(),
    columns: () => {
      match self.baselines.get(bkey) {
        Some(base) => dirty_columns(base, (model.to_columns)(record), cols)
        None => (model.to_columns)(record)
      }
    },
    emit: columns => update_statements(model, columns, dialect),
    settle: () => self.remember(model, record),
    done: false,
  })
}

///|
fn[T] Core::enqueue_delete(
  self : Core,
  dialect : @query.DialectSpec,
  model : @schema.Model[T],
  record : T,
) -> Unit raise @moondb.DbError {
  let key = record_key(model, record)
  let identity = identity_key(key)
  let bkey = Core::baseline_key(model.table, key)
  self.deleted.push({
    table: model.table,
    parents: model.parent_tables(),
    seq: self.next_seq(),
    columns: () => (model.to_columns)(record),
    emit: columns => delete_statements(model, columns, dialect),
    settle: () => {
      self.slot(model).remove(identity)
      self.baselines.remove(bkey)
    },
    done: false,
  })
}

///|
fn Core::expunge_all(self : Core) -> Unit {
  for drop in self.detach {
    drop()
  }
  self.detach.clear()
}

///|
fn[T] Core::forget(self : Core, model : @schema.Model[T], record : T) -> Unit {
  let key = model.pk_of(record)
  if key.length() > 0 && key.length() == model.pk_columns().length() {
    self.slot(model).remove(identity_key(key))
    self.baselines.remove(Core::baseline_key(model.table, key))
  }
}
