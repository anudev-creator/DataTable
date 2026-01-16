import 'dart:io';

import 'package:datatable/Data/Data.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';

class ExcelService {
  /// Picks an Excel file and returns the path (or null if canceled)
  static Future<String?> pickExcelFile() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
    );
    return result?.files.single.path;
  }

  /// Reads the headers (first row) from the first sheet
  static Future<List<String>> readHeaders(String path) async {
    var bytes = File(path).readAsBytesSync();
    var excel = Excel.decodeBytes(bytes);

    if (excel.tables.isEmpty) return [];

    // Get first table
    String table = excel.tables.keys.first;
    var sheet = excel.tables[table];

    if (sheet == null || sheet.rows.isEmpty) return [];

    // headers are the first row
    return sheet.rows.first.map((e) => e?.value?.toString() ?? "").toList();
  }

  /// Reads all rows as a list of Maps keyed by header name
  /// Returns a List of Maps: [{'Name': 'John', 'Phone': '123'}, ...]
  static Future<List<Map<String, String>>> readData(
    String path,
    Map<String, String> columnMapping,
  ) async {
    var bytes = File(path).readAsBytesSync();
    var excel = Excel.decodeBytes(bytes);

    if (excel.tables.isEmpty) return [];

    String table = excel.tables.keys.first;
    var sheet = excel.tables[table];

    if (sheet == null || sheet.rows.isEmpty) return [];

    List<String> headers = sheet.rows.first
        .map((e) => e?.value?.toString() ?? "")
        .toList();

    List<Map<String, String>> result = [];

    // Valid App Keys: 'name', 'phone', 'address', 'balance'
    // columnMapping maps 'AppKey' -> 'ExcelHeader'

    // Skip first row (headers)
    for (int i = 1; i < sheet.rows.length; i++) {
      var row = sheet.rows[i];
      Map<String, String> rowData = {};

      bool hasData = false;

      columnMapping.forEach((appKey, excelHeader) {
        int headerIndex = headers.indexOf(excelHeader);
        if (headerIndex != -1 && headerIndex < row.length) {
          String val = row[headerIndex]?.value?.toString() ?? "";
          rowData[appKey] = val;
          if (val.isNotEmpty) hasData = true;
        } else {
          rowData[appKey] = "";
        }
      });

      if (hasData) {
        result.add(rowData);
      }
    }

    return result;
  }

  /// Exports customers and their history to an Excel file
  static Future<String?> exportCustomers(List<CustomerModel> customers) async {
    // 1. Ask where to save
    String? outputFile = await FilePicker.platform.saveFile(
      dialogTitle: 'Save Customer Data',
      // fix: ensure filename is unique and has extension
      fileName:
          'customers_export_${DateTime.now().millisecondsSinceEpoch}.xlsx',
      allowedExtensions: ['xlsx'],
      type: FileType.custom,
    );

    if (outputFile == null) return null; // Cancelled

    // 2. Create Excel
    var excel = Excel.createExcel();

    // Rename default sheet to 'Customers' to ensure data is visible immediately
    String defaultSheet = excel.tables.keys.first;
    excel.rename(defaultSheet, 'Customers');

    // SHEET 1: CUSTOMERS
    Sheet sheetCust = excel['Customers'];
    sheetCust.appendRow([
      TextCellValue('ID'),
      TextCellValue('Name'),
      TextCellValue('Mobile'),
      TextCellValue('Address'),
      TextCellValue('Post No'),
      TextCellValue('Work Phone'),
      TextCellValue('Mac Address'),
      TextCellValue('Signal'),
      TextCellValue('Balance'),
      TextCellValue('Status'),
    ]);

    // SHEET 2: HISTORY
    Sheet sheetHist = excel['History'];
    sheetHist.appendRow([
      TextCellValue('Customer ID'),
      TextCellValue('Customer Name'),
      TextCellValue('Date'),
      TextCellValue('Particulars'),
      TextCellValue('Amount'),
      TextCellValue('Type'),
      TextCellValue('Paid On'),
    ]);

    for (var c in customers) {
      // Add Customer Row
      sheetCust.appendRow([
        TextCellValue(c.id),
        TextCellValue(c.name),
        TextCellValue(c.phone),
        TextCellValue(c.address),
        TextCellValue(c.extraDetails['Post No'] ?? ""),
        TextCellValue(c.extraDetails['Work Phone'] ?? ""),
        TextCellValue(c.extraDetails['Mac Address'] ?? ""),
        TextCellValue(c.extraDetails['Signal'] ?? ""),
        DoubleCellValue(double.tryParse(c.balance) ?? 0.0), // Clean number
        TextCellValue(c.status),
      ]);

      // Add History Rows
      for (var h in c.history) {
        sheetHist.appendRow([
          TextCellValue(c.id),
          TextCellValue(c.name),
          TextCellValue(h['date'] ?? ""),
          TextCellValue(h['particulars'] ?? ""),
          DoubleCellValue(double.tryParse(h['amount'].toString()) ?? 0.0),
          TextCellValue(h['type'] ?? ""),
          TextCellValue(h['paid_on'] ?? ""),
        ]);
      }
    }

    // 3. Save
    // FilePicker saveFile returns a path.
    // Ensure extension
    if (!outputFile.endsWith('.xlsx')) {
      outputFile += '.xlsx';
    }

    var fileBytes = excel.save();
    if (fileBytes != null) {
      File(outputFile)
        ..createSync(recursive: true)
        ..writeAsBytesSync(fileBytes);
    }

    return outputFile;
  }
}
