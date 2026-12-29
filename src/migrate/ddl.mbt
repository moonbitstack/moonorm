///|
fn batch_table(name : String) -> String {
  "moonorm_batch_" + name
}

///|
/// Render an `Op` to SQL statements for an open `@query.DialectSpec`.
pub fn Op::to_sql(
  self : Op,
  dialect : @query.DialectSpec,
) -> Array[String] raise @moondb.DbError {
  match self {
    CreateTable(name~, columns~, if_not_exists~) =>
      [@schema.create_table_sql(name, columns, dialect, if_not_exists~)]
    DropTable(name~, if_exists~) => [@schema.drop_table_sql(name, if_exists~)]
    AddColumn(table~, column~) =>
      [@schema.add_column_sql(table, column, dialect)]
    DropColumn(table~, name~) => [@schema.drop_column_sql(table, name)]
    RenameTable(from~, to~) => [@schema.rename_table_sql(from, to)]
    RenameColumn(table~, from~, to~) =>
      [@schema.rename_column_sql(table, from, to)]
    AlterColumn(
      table~,
      name~,
      new_name~,
      col_type~,
      nullable~,
      default~,
      drop_default~,
    ) =>
      alter_column_sql(
        table, name, new_name, col_type, nullable, default, drop_default, dialect,
      )
    AddForeignKey(
      table~,
      name~,
      columns~,
      ref_table~,
      ref_columns~,
      on_delete~,
      on_update~,
    ) => {
      if @query.is_sqlite(dialect) {
        raise @moondb.DbError::QueryError(
          "SQLite cannot add a foreign key to an existing table: rebuild " +
          table +
          " with the constraint declared on the column",
        )
      }
      let mut s = "ALTER TABLE " +
        table +
        " ADD CONSTRAINT " +
        name +
        " FOREIGN KEY (" +
        columns.join(", ") +
        ") REFERENCES " +
        ref_table +
        " (" +
        ref_columns.join(", ") +
        ")"
      match on_delete {
        Some(act) => s = s + " ON DELETE " + act
        None => ()
      }
      match on_update {
        Some(act) => s = s + " ON UPDATE " + act
        None => ()
      }
      [s]
    }
    DropForeignKey(table~, name~) =>
      if @query.is_sqlite(dialect) {
        raise @moondb.DbError::QueryError(
          "SQLite cannot drop a foreign key in place: rebuild " + table,
        )
      } else if @query.is_mysql(dialect) {
        ["ALTER TABLE " + table + " DROP FOREIGN KEY " + name]
      } else {
        ["ALTER TABLE " + table + " DROP CONSTRAINT " + name]
      }
    CreateIndex(name~, table~, columns~, unique~, if_not_exists~) =>
      [
        @schema.create_index_sql(
          name,
          table,
          columns,
          unique~,
          if_not_exists~,
          dialect~,
        ),
      ]
    DropIndex(name~, table~, if_exists~) =>
      [@schema.drop_index_sql(name, table, if_exists~, dialect~)]
    RebuildTable(name~, columns~, copy~) => {
      if !@query.is_sqlite(dialect) {
        raise @moondb.DbError::QueryError(
          "rebuild_table is SQLite's batch alter; " +
          name +
          " can be altered in place on " +
          dialect.name,
        )
      }
      let tmp = batch_table(name)
      let out : Array[String] = [
        @schema.create_table_sql(tmp, columns, dialect),
      ]
      if copy.length() > 0 {
        let list = copy.join(", ")
        out.push(
          "INSERT INTO " +
          tmp +
          " (" +
          list +
          ") SELECT " +
          list +
          " FROM " +
          name,
        )
      }
      out.push(@schema.drop_table_sql(name))
      out.push(@schema.rename_table_sql(tmp, name))
      out
    }
    Execute(sql~) => [sql]
  }
}

///|
fn alter_column_sql(
  table : String,
  name : String,
  new_name : String?,
  col_type : @schema.ColumnType?,
  nullable : Bool?,
  default : String?,
  drop_default : Bool,
  dialect : @query.DialectSpec,
) -> Array[String] raise @moondb.DbError {
  let column = new_name.unwrap_or(name)
  let out : Array[String] = []
  if new_name is Some(_) {
    out.push(@schema.rename_column_sql(table, name, column))
  }
  if @query.is_sqlite(dialect) {
    if col_type is Some(_) ||
      nullable is Some(_) ||
      default is Some(_) ||
      drop_default {
      raise @moondb.DbError::QueryError(
        "SQLite cannot change a column's type, nullability or default in place: rebuild " +
        table +
        " with rebuild_table",
      )
    }
  } else if @query.is_mysql(dialect) {
    if col_type is Some(t) {
      let mut s = "ALTER TABLE " +
        table +
        " MODIFY COLUMN " +
        column +
        " " +
        t.sql_for(dialect)
      if nullable is Some(allow) {
        s = s + (if allow { " NULL" } else { " NOT NULL" })
      }
      if default is Some(expr) {
        s = s + " DEFAULT " + expr
      }
      out.push(s)
    } else if nullable is Some(_) || default is Some(_) {
      raise @moondb.DbError::QueryError(
        "MySQL restates a column to change its nullability or default; give alter_column a col_type for " +
        table +
        "." +
        column,
      )
    }
    if drop_default {
      out.push(
        "ALTER TABLE " + table + " ALTER COLUMN " + column + " DROP DEFAULT",
      )
    }
  } else {
    if col_type is Some(t) {
      out.push(
        "ALTER TABLE " +
        table +
        " ALTER COLUMN " +
        column +
        " TYPE " +
        t.sql_for(dialect),
      )
    }
    if nullable is Some(allow) {
      out.push(
        "ALTER TABLE " +
        table +
        " ALTER COLUMN " +
        column +
        (if allow { " DROP NOT NULL" } else { " SET NOT NULL" }),
      )
    }
    if drop_default {
      out.push(
        "ALTER TABLE " + table + " ALTER COLUMN " + column + " DROP DEFAULT",
      )
    } else if default is Some(expr) {
      out.push(
        "ALTER TABLE " +
        table +
        " ALTER COLUMN " +
        column +
        " SET DEFAULT " +
        expr,
      )
    }
  }
  out
}
