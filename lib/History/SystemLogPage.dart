import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:datatable/Data/LogModel.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/Data/Data.dart'; // For CustomerModel
import 'package:datatable/Services/BillingLogic.dart'; // For Logic

class SystemLogPage extends StatefulWidget {
  final String? expectedPassword;

  const SystemLogPage({super.key, this.expectedPassword});

  @override
  State<SystemLogPage> createState() => _SystemLogPageState();
}

class _SystemLogPageState extends State<SystemLogPage> {
  bool _isLoading = true;
  List<LogModel> _logs = [];

  // --- RECOVERY UI LOGIC ---
  void _showRecoveryDialog() {
    final idCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    bool recovering = false;
    // Capture parent context to ensure we don't use the dialog's context after it closes
    final parentContext = context;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setModalState) {
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.security, color: Colors.blue),
                SizedBox(width: 8),
                Text("Secure Recovery"),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Recover a deleted customer record. This matches the ID against the Backup and replays all actions.",
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
                SizedBox(height: 16),
                TextField(
                  controller: idCtrl,
                  decoration: InputDecoration(
                    labelText: "Customer ID",
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                  keyboardType: TextInputType.number,
                ),
                SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  decoration: InputDecoration(
                    labelText: "Admin Password",
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock),
                  ),
                  obscureText: true,
                ),
                if (recovering)
                  Padding(
                    padding: const EdgeInsets.only(top: 16.0),
                    child: LinearProgressIndicator(),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text("Cancel"),
              ),
              ElevatedButton.icon(
                icon: Icon(Icons.restore_from_trash),
                label: Text("START RECOVERY"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                ),
                onPressed: recovering
                    ? null
                    : () async {
                        if (idCtrl.text.isEmpty || passCtrl.text.isEmpty)
                          return;

                        // Client-Side Validation (Existing Admin Password)
                        if (widget.expectedPassword != null) {
                          if (passCtrl.text != widget.expectedPassword) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              const SnackBar(
                                content: Text("❌ Incorrect Admin Password"),
                                backgroundColor: Colors.red,
                              ),
                            );
                            return;
                          }
                        }

                        setModalState(() => recovering = true);

                        try {
                          await ApiService.recoverCustomer(
                            idCtrl.text.trim(),
                            passCtrl.text.trim(),
                          );

                          if (!parentContext.mounted) return;

                          Navigator.pop(ctx);

                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                "✅ Recovery Successful! Verifying Data...",
                              ),
                              backgroundColor: Colors.green,
                            ),
                          );
                          _fetchLogs(); // Refresh logs

                          // --- POST-RECOVERY FIXUP ---
                          // 0. Wait a moment for Google Sheets to consistency settle
                          await Future.delayed(Duration(seconds: 3));

                          // 1. Fetch Fresh Data (to get the recovered customer)
                          try {
                            List<CustomerModel> customers =
                                await ApiService.fetchCustomers();
                            // 2. Find the recovered customer
                            final recoveredCustomer = customers.firstWhere(
                              (c) => c.id == idCtrl.text.trim(),
                              orElse: () => CustomerModel(
                                id: "",
                                name: "",
                                balance: "0",
                                phones: [],
                                address: "",
                                location: "",
                                postNo: "",
                                signal: "",
                                macAddress: "",
                                status: "",
                              ),
                            );

                            if (recoveredCustomer.id.isNotEmpty) {
                              // 3. Recalculate Balance using App Logic
                              final oldBalance = recoveredCustomer.balance;
                              BillingLogic.updateBills(
                                recoveredCustomer,
                                DateTime.now(),
                              );

                              // 4. If Mismatch, Auto-Save Correction
                              if (recoveredCustomer.balance != oldBalance) {
                                if (parentContext.mounted) {
                                  ScaffoldMessenger.of(
                                    parentContext,
                                  ).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        "🔧 Auto-Correcting Balance...",
                                      ),
                                      duration: Duration(seconds: 1),
                                    ),
                                  );
                                }
                                await ApiService.saveCustomer(
                                  recoveredCustomer,
                                );
                              }
                            }
                          } catch (e) {
                            print("Post-Recovery Fixup Failed: $e");
                          }
                          // ---------------------------
                        } catch (e) {
                          setModalState(() => recovering = false);
                          if (parentContext.mounted) {
                            ScaffoldMessenger.of(parentContext).showSnackBar(
                              SnackBar(
                                content: Text("❌ Recovery Failed: $e"),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }
  // -------------------------

  @override
  void initState() {
    super.initState();
    _fetchLogs();
  }

  Future<void> _fetchLogs() async {
    setState(() => _isLoading = true);
    try {
      final logs = await ApiService.fetchLogs();
      if (mounted) {
        setState(() {
          _logs = logs;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Failed to load logs: $e")));
      }
    }
  }

  // Parse Action Content JSON to Rich Text
  Widget _buildContent(String content, String type) {
    if (content.isEmpty) return const SizedBox.shrink();

    try {
      if (type == 'EDIT') {
        // Expected Format: {"field": {"from": "x", "to": "y"}, ...}
        final Map<String, dynamic> changes = json.decode(content);
        if (changes.isEmpty) return const Text("No changes detected");

        List<Widget> changeWidgets = [];
        changes.forEach((key, value) {
          if (value is Map &&
              value.containsKey('from') &&
              value.containsKey('to')) {
            String from = value['from'].toString();
            String to = value['to'].toString();

            // Normalize empty strings
            if (from.trim().isEmpty) from = "(empty)";
            if (to.trim().isEmpty) to = "(empty)";

            changeWidgets.add(
              Padding(
                padding: const EdgeInsets.only(top: 4.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "$key: ",
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        "$from ➔ $to",
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.blueGrey,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
        });
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: changeWidgets,
        );
      } else if (type == 'INSERT') {
        return const Text(
          "New Customer Record Created",
          style: TextStyle(fontStyle: FontStyle.italic),
        );
      } else if (type == 'DELETE') {
        return const Text(
          "Customer Record Deleted",
          style: TextStyle(color: Colors.red),
        );
      } else if (type == 'RECOVER') {
        return const Text(
          "♻️ Customer Record Restored",
          style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
        );
      }

      return Text(content, style: const TextStyle(fontSize: 12));
    } catch (e) {
      return Text(content, style: const TextStyle(fontSize: 12));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const TranslatableText("System Action Logs"),
        centerTitle: true,
        backgroundColor: const Color(0xFF3F51B5),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.security),
            tooltip: "Recover Customer",
            onPressed: _showRecoveryDialog,
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchLogs),
        ],
      ),
      backgroundColor: const Color(0xFFF5F7FB),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _logs.isEmpty
          ? const Center(child: Text("No logs found."))
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _logs.length,
              itemBuilder: (context, index) {
                final log = _logs[index];

                // Basic Formatting
                // Timestamps are usually ISO 8601
                String timeDisplay = log.timestamp;
                try {
                  DateTime dt = DateTime.parse(log.timestamp);
                  timeDisplay =
                      "${dt.year}-${dt.month}-${dt.day} ${dt.hour}:${dt.minute}";
                } catch (_) {}

                Color iconColor = Colors.grey;
                IconData icon = Icons.info;

                if (log.actionType == 'EDIT') {
                  iconColor = Colors.orange;
                  icon = Icons.edit;
                } else if (log.actionType == 'INSERT') {
                  iconColor = Colors.green;
                  icon = Icons.add_circle;
                } else if (log.actionType == 'DELETE') {
                  iconColor = Colors.red;
                  icon = Icons.delete;
                }

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  elevation: 2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(icon, color: iconColor, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              log.actionType,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: iconColor,
                                fontSize: 14,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              timeDisplay,
                              style: TextStyle(
                                color: Colors.grey[600],
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const Divider(),
                        Text(
                          "Customer ID: ${log.customerId}",
                          style: const TextStyle(
                            fontWeight: FontWeight.w500,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.grey[50],
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: _buildContent(log.content, log.actionType),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
