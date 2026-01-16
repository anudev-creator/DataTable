import 'package:datatable/Data/Data.dart';
import 'package:datatable/Services/ExcelService.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:flutter/material.dart';

class ImportWizard extends StatefulWidget {
  const ImportWizard({super.key});

  @override
  State<ImportWizard> createState() => _ImportWizardState();
}

class _ImportWizardState extends State<ImportWizard> {
  String? _filePath;
  List<String> _excelHeaders = [];

  // App Keys -> Excel Header
  final Map<String, String?> _mapping = {
    'name': null,
    'phone': null,
    'address': null, // Keeping generic address just in case
    'post_no': null,
    'work_phone': null,
    'mac_address': null,
    'signal': null,
  };

  bool _isLoading = false;

  Future<void> _pickFile() async {
    try {
      String? path = await ExcelService.pickExcelFile();
      if (path != null) {
        setState(() => _isLoading = true);
        List<String> headers = await ExcelService.readHeaders(path);
        setState(() {
          _filePath = path;
          _excelHeaders = headers;
          _isLoading = false;

          // Auto-map logic
          for (var header in headers) {
            String lower = header.toLowerCase();
            // Name
            if (_mapping['name'] == null &&
                lower.contains('name') &&
                !lower.contains('mac')) {
              _mapping['name'] = header;
            }
            // Phone - ambiguous, prefer "Mobile" for main phone, "Work" for work
            if (_mapping['phone'] == null &&
                (lower.contains('mobile') ||
                    (lower.contains('phone') && !lower.contains('work')))) {
              _mapping['phone'] = header;
            }
            // Address
            if (_mapping['address'] == null &&
                lower.contains('address') &&
                !lower.contains('mac')) {
              _mapping['address'] = header;
            }
            // Post No
            if (_mapping['post_no'] == null &&
                (lower.contains('post') || lower.contains('pn'))) {
              _mapping['post_no'] = header;
            }
            // Work Phone
            if (_mapping['work_phone'] == null &&
                (lower.contains('work') && lower.contains('phone'))) {
              _mapping['work_phone'] = header;
            }
            // Mac Address
            if (_mapping['mac_address'] == null && lower.contains('mac')) {
              _mapping['mac_address'] = header;
            }
            // Signal
            if (_mapping['signal'] == null && lower.contains('signal')) {
              _mapping['signal'] = header;
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    }
  }

  Future<void> _processImport() async {
    if (_filePath == null) return;

    // Validate mapping (Name is required)
    if (_mapping['name'] == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: TranslatableText("Please map the 'Name' column"),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Create reverse mapping (AppKey -> Header) filtering out nulls
      Map<String, String> finalMapping = {};
      _mapping.forEach((key, value) {
        if (value != null) finalMapping[key] = value;
      });

      List<Map<String, String>> data = await ExcelService.readData(
        _filePath!,
        finalMapping,
      );

      // Convert to Customer Models
      List<CustomerModel> newCustomers = [];
      for (var row in data) {
        String id =
            "IMP-${DateTime.now().millisecondsSinceEpoch}-${newCustomers.length}";

        newCustomers.add(
          CustomerModel(
            id: id,
            name: row['name'] ?? "Unknown",
            phone: row['phone'] ?? "",
            address: row['address'] ?? "", // Generic address
            balance: "0",
            status: "Completed",
            history: [],
            extraDetails: {
              "Post No": row['post_no'] ?? "",
              "Work Phone": row['work_phone'] ?? "",
              "Mac Address": row['mac_address'] ?? "",
              "Signal": row['signal'] ?? "",
            },
          ),
        );
      }

      if (mounted) {
        Navigator.pop(context, newCustomers);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Import Error: $e")));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const TranslatableText("Import Customers")),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Step 1: File Pick
            if (_filePath == null)
              Expanded(
                child: Center(
                  child: ElevatedButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.upload_file),
                    label: const TranslatableText("Select Excel File"),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 16,
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              // Step 2: Mapping
              const Text(
                "Map Columns",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView(
                  children: [
                    _buildMappingRow("Name", "name"),
                    _buildMappingRow("Post No", "post_no"),
                    _buildMappingRow("Mobile No", "phone"),
                    _buildMappingRow("Work Phone", "work_phone"),
                    _buildMappingRow("Mac Address", "mac_address"),
                    _buildMappingRow("Signal", "signal"),
                    _buildMappingRow("Address (Generic)", "address"),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setState(() => _filePath = null),
                      child: const TranslatableText("Change File"),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _processImport,
                      child: _isLoading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const TranslatableText("Import & Save"),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMappingRow(String label, String mapKey) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Row(
        children: [
          Expanded(flex: 2, child: TranslatableText(label)),
          const Icon(Icons.arrow_forward, color: Colors.grey),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              value: _mapping[mapKey],
              items: _excelHeaders
                  .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                  .toList(),
              onChanged: (val) => setState(() => _mapping[mapKey] = val),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                hintText: "Select Column",
              ),
            ),
          ),
        ],
      ),
    );
  }
}
