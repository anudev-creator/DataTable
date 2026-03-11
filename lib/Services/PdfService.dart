import 'package:datatable/Data/Data.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class PdfService {
  static Future<void> generateAndPrintReceipt({
    required CustomerModel customer,
    required String txnId,
    required String date,
    required String amount,
  }) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return [
            // Header
            pw.Header(
              level: 0,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Center(
                    child: pw.Text(
                      'Media Communication Villiappally',
                      style: pw.TextStyle(
                        fontSize: 24,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.blue900,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        'Payment Receipt',
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        'Date: $date',
                        style: const pw.TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Customer Details Container
            pw.Container(
              padding: const pw.EdgeInsets.all(15),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                border: pw.Border.all(color: PdfColors.blue900, width: 1),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Customer Information',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  _buildDetailRow('Customer Name', customer.name, true),
                  _buildDetailRow('Customer ID', customer.id, false),
                  _buildDetailRow('Location', customer.location, false),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Billing Summary Container
            pw.Container(
              padding: const pw.EdgeInsets.all(15),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Billing Summary (Current Cycle)',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  _buildDetailRow(
                    'Old Balance',
                    'INR ${double.tryParse(customer.balance)?.toStringAsFixed(0) ?? "0"}',
                    false,
                  ),
                  _buildDetailRow('Rent Amount', 'INR ${customer.rent}', false),
                  _buildDetailRow(
                    'Paid Amount (Total)',
                    'INR ${double.tryParse(customer.extraDetails['paidAmount']?.toString() ?? "0")?.toStringAsFixed(0) ?? "0"}',
                    false,
                  ),
                  pw.Divider(),
                  _buildDetailRow(
                    'Current Balance',
                    'INR ${double.tryParse(customer.extraDetails['totalAmount']?.toString() ?? "0")?.toStringAsFixed(0) ?? "0"}',
                    true,
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Current Payment Highlight
            pw.Container(
              padding: const pw.EdgeInsets.all(20),
              decoration: pw.BoxDecoration(
                color: PdfColors.green50,
                borderRadius: pw.BorderRadius.circular(10),
                border: pw.Border.all(color: PdfColors.green400),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Payment Processed',
                        style: pw.TextStyle(
                          fontSize: 16,
                          color: PdfColors.green800,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Txn ID: $txnId',
                        style: pw.TextStyle(
                          fontSize: 12,
                          color: PdfColors.grey700,
                        ),
                      ),
                    ],
                  ),
                  pw.Text(
                    'INR $amount',
                    style: pw.TextStyle(
                      fontSize: 24,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.green800,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 40),

            // Footer
            pw.Center(
              child: pw.Text(
                'Thank you for your Support!',
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.blueGrey600,
                ),
              ),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'Receipt_$txnId',
    );
  }

  static Future<void> generateCustomerHistory(CustomerModel customer) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return [
            // Header
            pw.Header(
              level: 0,
              child: pw.Column(
                children: [
                  pw.Center(
                    child: pw.Text(
                      'Media Communication Villiappally',
                      style: pw.TextStyle(
                        fontSize: 28,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.blue900,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        'Customer History Report',
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        'Generated: ${DateTime.now().toString().split('.')[0]}',
                        style: const pw.TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Customer Details
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _buildDetailRow('Name', customer.name, true),
                  _buildDetailRow('Customer ID', customer.id, false),
                  _buildDetailRow('Location', customer.location, false),
                  _buildDetailRow('Mobile', customer.phones.join(", "), false),
                  _buildDetailRow('Address', customer.address, false),
                  _buildDetailRow('Post No', customer.postNo, false),
                  _buildDetailRow('Signals', customer.signal, false),
                  _buildDetailRow('Mac Address', customer.macAddress, false),
                  _buildDetailRow(
                    'Connection Date',
                    customer.extraDetails['Connection Date']?.toString() ??
                        'N/A',
                    false,
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Billing Summary
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Billing Summary',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  _buildDetailRow(
                    'Old Balance',
                    'INR ${double.tryParse(customer.balance)?.toStringAsFixed(0) ?? "0"}',
                    false,
                  ),
                  _buildDetailRow('Rent Amount', 'INR ${customer.rent}', false),
                  _buildDetailRow(
                    'Paid Amount',
                    'INR ${double.tryParse(customer.extraDetails['paidAmount']?.toString() ?? "0")?.toStringAsFixed(0) ?? "0"}',
                    false,
                  ),
                  pw.Divider(),
                  _buildDetailRow(
                    'Current Balance',
                    'INR ${double.tryParse(customer.extraDetails['totalAmount']?.toString() ?? "0")?.toStringAsFixed(0) ?? "0"}',
                    true,
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            pw.Text(
              "Transaction History",
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 18),
            ),
            pw.SizedBox(height: 10),

            // History Table
            pw.Table.fromTextArray(
              headers: ['Date', 'PAID Date', 'Amount', 'Status', 'Txn ID'],
              data: customer.history.map((item) {
                String rawStatus = item['status']?.toString() ?? '-';
                String txnId = item['txnId']?.toString() ?? '-';
                String displayStatus = rawStatus;

                // Fix: If status contains 'TXN-', it's actually the Transaction ID.
                if (rawStatus.startsWith('TXN-')) {
                  displayStatus = 'Completed';
                  txnId = rawStatus;
                } else if (rawStatus == 'Completed') {
                  // If it's already 'Completed', check if we have a txnID elsewhere or leave as is
                }

                return [
                  item['date']?.toString() ?? '-',
                  item['paid_on']?.toString() ?? '-', // Show Paid Date
                  'INR ${item['amount']?.toString() ?? '0'}',
                  displayStatus, // Completed or Pending
                  txnId == '-' ? '' : txnId, // Show TxnID only if present
                ];
              }).toList(),
              border: pw.TableBorder.all(color: PdfColors.grey300),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey200,
              ),
              cellHeight: 30,
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerRight,
                3: pw.Alignment.center,
                4: pw.Alignment.centerLeft,
              },
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'History_${customer.name}_${customer.id}',
    );
  }

  static pw.Widget _buildDetailRow(String label, String value, bool isBold) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            '$label:',
            style: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.grey700,
            ),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> generateCustomerList(
    List<CustomerModel> customers,
  ) async {
    final pdf = pw.Document();
    final font = await PdfGoogleFonts.robotoRegular();
    final boldFont = await PdfGoogleFonts.robotoBold();

    // Calculate Totals
    double totalBalance = 0;
    for (var c in customers) {
      totalBalance += double.tryParse(c.balance) ?? 0;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        orientation: pw.PageOrientation.portrait,
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (pw.Context context) {
          return [
            // Header
            pw.Header(
              level: 0,
              child: pw.Column(
                children: [
                  pw.Center(
                    child: pw.Text(
                      'Media Communication Villiappally',
                      style: pw.TextStyle(
                        fontSize: 24,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.blue900,
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        'Customer List',
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        'Date: ${DateTime.now().toString().split(' ')[0]}',
                        style: const pw.TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Table
            pw.Table.fromTextArray(
              headers: ['No.', 'Name', 'Phone', 'Location', 'Balance'],
              data: List<List<dynamic>>.generate(customers.length, (index) {
                final c = customers[index];
                return [
                  (index + 1).toString(),
                  c.name,
                  c.primaryPhone,
                  c.location,
                  c.balance,
                ];
              }),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.blue900,
              ),
              rowDecoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                ),
              ),
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerLeft,
                3: pw.Alignment.centerLeft,
                4: pw.Alignment.centerRight,
              },
            ),

            pw.SizedBox(height: 20),
            pw.Divider(),

            // Footer Totals
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  "Total Customers: ${customers.length}",
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  "Total Pending: INR ${totalBalance.toStringAsFixed(0)}",
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 16,
                    color: PdfColors.red,
                  ),
                ),
              ],
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'Customer_List',
    );
  }
}
