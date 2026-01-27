import 'package:datatable/Data/Data.dart';
import 'package:datatable/Services/ExcelService.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:flutter/material.dart';

class ImportWizard extends StatefulWidget {
  final int startingId;
  const ImportWizard({super.key, required this.startingId});

  @override
  State<ImportWizard> createState() => _ImportWizardState();
}

class _ImportWizardState extends State<ImportWizard> {
  // ... (existing params) ...
  String? _filePath;
  List<String> _excelHeaders = [];

  // App Keys -> Excel Header
  final Map<String, String?> _mapping = {
    'name': null,
    // 'phone': null, // REMOVED: Using _selectedPhoneHeaders instead
    'address': null,
    'location': null,
    'post_no': null,
    'mac_address': null,
    'signal': null,
  };

  List<String> _selectedPhoneHeaders = [];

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
          _selectedPhoneHeaders.clear();

          // Auto-map logic
          for (var header in headers) {
            String lower = header.toLowerCase();
            // Name
            if (_mapping['name'] == null &&
                lower.contains('name') &&
                !lower.contains('mac')) {
              _mapping['name'] = header;
            }
            // Phone (Multiple)
            if (lower.contains('mobile') ||
                (lower.contains('phone') && !lower.contains('work'))) {
              if (!_selectedPhoneHeaders.contains(header)) {
                _selectedPhoneHeaders.add(header);
              }
            }
            // Address
            if (_mapping['address'] == null &&
                lower.contains('address') &&
                !lower.contains('mac')) {
              _mapping['address'] = header;
            }
            // Location
            if (_mapping['location'] == null && lower.contains('location')) {
              _mapping['location'] = header;
            }
            // Post No
            if (_mapping['post_no'] == null &&
                (lower.contains('post') || lower.contains('pn'))) {
              _mapping['post_no'] = header;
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
      // Note: Phones are handled separately in logic below

      List<Map<String, String>> data = await ExcelService.readData(
        _filePath!,
        finalMapping, // This gets standard fields
        // We probably need to pass ALL headers or at least phone headers to readData if it strictly filters?
        // Let's assume ExcelService.readData returns the mapped columns.
        // Wait, if ExcelService uses the map to filter, we might miss phone columns if not in map.
        // Let's check ExcelService. For now, let's assume we might need to add phone headers to the map TEMPORARILY with unique keys?
        // actually, a better way: pass the phone headers as extra keys to the map with a unique prefix?
      );

      // FIX: Ensure phone headers are read.
      // If ExcelService only reads columns present in finalMapping's values, we must add phone columns.
      // But we can't add multiple values for one key in a Map.
      // So we have to rely on ExcelService reading ALL columns or we modify ExcelService.
      // Alternatively, we use `readData` differently?
      // Let's look at ExcelService later. For now, let's assume we can re-read or read properly.
      //
      // HACK: To support the existing `readData` signature which takes Map<String, String> (AppKey -> Header),
      // we will map 'phone_0' -> Header1, 'phone_1' -> Header2, etc.
      Map<String, String> extendedMapping = Map.from(finalMapping);
      for (int i = 0; i < _selectedPhoneHeaders.length; i++) {
        extendedMapping['__phone_$i'] = _selectedPhoneHeaders[i];
      }

      data = await ExcelService.readData(_filePath!, extendedMapping);

      // Convert to Customer Models
      List<CustomerModel> newCustomers = [];
      int nextId = widget.startingId;

      for (var row in data) {
        String id = (nextId++).toString();

        // Aggregate Phones
        List<String> phones = [];
        for (int i = 0; i < _selectedPhoneHeaders.length; i++) {
          String? val = row['__phone_$i'];
          if (val != null && val.isNotEmpty) {
            // Determine if it's comma separated or single
            // Some users might put "123, 456" in one cell
            val.split(',').forEach((p) {
              String clean = p.trim();
              if (clean.isNotEmpty) phones.add(clean);
            });
          }
        }

        newCustomers.add(
          CustomerModel(
            id: id,
            name: row['name'] ?? "Unknown",
            phones: phones,
            address: row['address'] ?? "",
            location: row['location']?.toString() ?? "",
            postNo: row['post_no']?.toString() ?? "",
            signal: row['signal']?.toString() ?? "",
            macAddress: row['mac_address']?.toString() ?? "",
            balance: "0",
            status: "Completed",
            history: [],
            extraDetails: {
              "Connection Date": DateTime.now()
                  .toIso8601String()
                  .split('T')
                  .first,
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

                    // Custom Multiple Phone Selection Row
                    _buildPhoneSelectionRow(),

                    _buildMappingRow("Address", "address"),
                    _buildMappingRow("Location", "location"),
                    _buildMappingRow("Post No", "post_no"),
                    _buildMappingRow("Signal", "signal"),
                    _buildMappingRow("Mac Address", "mac_address"),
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

  Widget _buildPhoneSelectionRow() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Expanded(
            flex: 2,
            child: Padding(
              padding: EdgeInsets.only(top: 15),
              child: TranslatableText("Mobile No (Multiple)"),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 15),
            child: Icon(Icons.arrow_forward, color: Colors.grey),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: InkWell(
              onTap: _showPhoneSelectionDialog,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Colors.grey.shade400),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _selectedPhoneHeaders.isEmpty
                            ? "Select Columns"
                            : _selectedPhoneHeaders.join(", "),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _selectedPhoneHeaders.isEmpty
                              ? Colors.grey.shade600
                              : Colors.black87,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const Icon(Icons.arrow_drop_down, color: Colors.grey),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showPhoneSelectionDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const TranslatableText("Select Phone Columns"),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    children: _excelHeaders.map((header) {
                      final isChecked = _selectedPhoneHeaders.contains(header);
                      return CheckboxListTile(
                        title: Text(header),
                        value: isChecked,
                        onChanged: (bool? val) {
                          setDialogState(() {
                            if (val == true) {
                              _selectedPhoneHeaders.add(header);
                            } else {
                              _selectedPhoneHeaders.remove(header);
                            }
                          });
                          setState(() {}); // Update parent UI too
                        },
                      );
                    }).toList(),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const TranslatableText("Done"),
                ),
              ],
            );
          },
        );
      },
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
