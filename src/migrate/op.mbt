///|
/// One schema change operation as data.
pub(all) enum Op {
  CreateTable(
    name~ : String,
    columns~ : Array[@schema.Column],
    if_not_exists~ : Bool,
  )
  DropTable(name~ : String, if_exists~ : Bool)
  AddColumn(table~ : String, column~ : @schema.Column)
  DropColumn(table~ : String, name~ : String)
  RenameTable(from~ : String, to~ : String)
  RenameColumn(table~ : String, from~ : String, to~ : String)
  AlterColumn(
    table~ : String,
    name~ : String,
    new_name~ : String?,
    col_type~ : @schema.ColumnType?,
    nullable~ : Bool?,
    default~ : String?,
    drop_default~ : Bool,
  )
  AddForeignKey(
    table~ : String,
    name~ : String,
    columns~ : Array[String],
    ref_table~ : String,
    ref_columns~ : Array[String],
    on_delete~ : String?,
    on_update~ : String?,
  )
  DropForeignKey(table~ : String, name~ : String)
  CreateIndex(
    name~ : String,
    table~ : String,
    columns~ : Array[String],
    unique~ : Bool,
    if_not_exists~ : Bool,
  )
  DropIndex(name~ : String, table~ : String?, if_exists~ : Bool)
  RebuildTable(
    name~ : String,
    columns~ : Array[@schema.Column],
    copy~ : Array[String],
  )
  Execute(sql~ : String)
}

///|
pub fn create_table(
  name : String,
  columns : Array[@schema.Column],
  if_not_exists~ : Bool = false,
) -> Op {
  CreateTable(name~, columns~, if_not_exists~)
}

///|
pub fn drop_table(name : String, if_exists~ : Bool = false) -> Op {
  DropTable(name~, if_exists~)
}

///|
pub fn add_column(table : String, column : @schema.Column) -> Op {
  AddColumn(table~, column~)
}

///|
pub fn drop_column(table : String, name : String) -> Op {
  DropColumn(table~, name~)
}

///|
pub fn rename_table(from : String, to : String) -> Op {
  RenameTable(from~, to~)
}

///|
pub fn rename_column(table : String, from : String, to : String) -> Op {
  RenameColumn(table~, from~, to~)
}

///|
pub fn alter_column(
  table : String,
  name : String,
  new_name? : String,
  col_type? : @schema.ColumnType,
  nullable? : Bool,
  default? : String,
  drop_default~ : Bool = false,
) -> Op {
  AlterColumn(
    table~,
    name~,
    new_name~,
    col_type~,
    nullable~,
    default~,
    drop_default~,
  )
}

///|
pub fn add_foreign_key(
  table : String,
  name : String,
  columns : Array[String],
  ref_table : String,
  ref_columns : Array[String],
  on_delete? : String,
  on_update? : String,
) -> Op {
  AddForeignKey(
    table~,
    name~,
    columns~,
    ref_table~,
    ref_columns~,
    on_delete~,
    on_update~,
  )
}

///|
pub fn drop_foreign_key(table : String, name : String) -> Op {
  DropForeignKey(table~, name~)
}

///|
pub fn create_index(
  name : String,
  table : String,
  columns : Array[String],
  unique~ : Bool = false,
  if_not_exists~ : Bool = false,
) -> Op {
  CreateIndex(name~, table~, columns~, unique~, if_not_exists~)
}

///|
pub fn drop_index(
  name : String,
  table? : String,
  if_exists~ : Bool = false,
) -> Op {
  DropIndex(name~, table~, if_exists~)
}

///|
pub fn rebuild_table(
  name : String,
  columns : Array[@schema.Column],
  copy : Array[String],
) -> Op {
  RebuildTable(name~, columns~, copy~)
}

///|
pub fn execute(sql : String) -> Op {
  Execute(sql~)
}

///|
pub fn Op::table(self : Op) -> String {
  match self {
    CreateTable(name~, ..) => name
    DropTable(name~, ..) => name
    AddColumn(table~, ..) => table
    DropColumn(table~, ..) => table
    RenameTable(from~, ..) => from
    RenameColumn(table~, ..) => table
    AlterColumn(table~, ..) => table
    AddForeignKey(table~, ..) => table
    DropForeignKey(table~, ..) => table
    CreateIndex(table~, ..) => table
    DropIndex(..) => ""
    RebuildTable(name~, ..) => name
    Execute(..) => ""
  }
}
