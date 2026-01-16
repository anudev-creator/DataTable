class TableColumn {
  final String label;
  final String
  key; // Key to lookup data in CustomerModel (property or extraDetails)
  final bool isExtraDetail; // True if data is in extraDetails map

  const TableColumn({
    required this.label,
    required this.key,
    this.isExtraDetail = false,
  });
}

class TableConfig {
  static const List<TableColumn> columns = [
    TableColumn(label: 'ID', key: 'id'),
    TableColumn(label: 'Name', key: 'name'),
    TableColumn(label: 'Post No', key: 'Post No', isExtraDetail: true),
    TableColumn(label: 'Mobile No', key: 'phone'),
    TableColumn(label: 'Work Phone', key: 'Work Phone', isExtraDetail: true),
    TableColumn(label: 'Mac Address', key: 'Mac Address', isExtraDetail: true),
    TableColumn(label: 'Signal', key: 'Signal', isExtraDetail: true),
    TableColumn(label: 'Balance', key: 'balance'),
    TableColumn(label: 'Status', key: 'status'),
  ];
}
