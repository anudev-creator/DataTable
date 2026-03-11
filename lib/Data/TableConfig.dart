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
    TableColumn(label: 'Phones', key: 'phone'),
    TableColumn(label: 'Location', key: 'location'),
    TableColumn(label: 'Address', key: 'address'),
    TableColumn(label: 'Post No', key: 'postNo'),
    TableColumn(label: 'Mac Address', key: 'macAddress'),
    TableColumn(label: 'Signal', key: 'signal'),
    TableColumn(label: 'Old Balance', key: 'balance'),
    TableColumn(label: 'Rent', key: 'rent'),
    TableColumn(label: 'Balance', key: 'total'),
    TableColumn(label: 'Status', key: 'status'),
  ];
}
