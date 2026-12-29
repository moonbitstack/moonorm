///|
/// An index on a model's table: on one column or several, optional `unique`,
/// partial filter `where_`, expression `expr`, and access method `using_`
/// (e.g. `"hnsw"`, `"ivfflat"`, `"gin"`, `"gist"`).
#derive(Eq, Debug)
pub(all) struct Index {
  name : String?
  columns : Array[String]
  unique : Bool
  where_ : String?
  expr : String?
  using_ : String?
}

///|
pub extend Index with Eq::{equal, not_equal}

///|
pub extend Index with Debug::{to_repr}

///|
pub fn index(
  columns : Array[String],
  name? : String,
  unique~ : Bool = false,
  where_~ : String? = None,
  expr~ : String? = None,
  using_~ : String? = None,
) -> Index {
  { name, columns, unique, where_, expr, using_, }
}

///|
/// The `CREATE INDEX` statements for the model's indexes, in declaration order.
pub fn[T] Model::create_indexes_sql_for(
  self : Model[T],
  dialect : @query.DialectSpec,
  if_not_exists~ : Bool = false,
) -> Array[String] {
  self.indexes.map(ix => {
    create_index_sql(
      index_name(self.spec(), ix),
      self.table,
      ix.columns,
      unique=ix.unique,
      if_not_exists~,
      where_=ix.where_,
      expr=ix.expr,
      using_=ix.using_,
      dialect~,
    )
  })
}

///|
/// `create_indexes_sql_for` in the SQLite default dialect.
pub fn[T] Model::create_indexes_sql(
  self : Model[T],
  if_not_exists~ : Bool = false,
) -> Array[String] {
  self.create_indexes_sql_for(@query.sqlite_spec, if_not_exists~)
}
