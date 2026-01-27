import 'package:datatable/Data/TableslistData.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:datatable/Services/LanguageProvider.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // For Clipboard

class EmployeesPage extends StatefulWidget {
  const EmployeesPage({super.key});

  @override
  State<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends State<EmployeesPage> {
  List<AdminItem> _employees = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final list = await ApiService.fetchEmployees();
      if (mounted) {
        setState(() {
          _employees = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Error fetching employees: $e")));
      }
    }
  }

  Future<void> _deleteItem(String id) async {
    setState(() => _isLoading = true);
    try {
      await ApiService.deleteEmployee(id);
      await _loadData(); // Reload to confirm removal
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Error deleting employee: $e")));
      }
    }
  }

  // --- ID GENERATION LOGIC ---
  String _generateNextId() {
    // Format: EM + Year + 3-digit Sequence (e.g., EM2025001)
    final year = DateTime.now().year.toString();
    final prefix = "EM$year";

    // Filter existing IDs to find max sequence for current year
    int maxSeq = 0;
    for (var emp in _employees) {
      if (emp.employeeId != null && emp.employeeId!.startsWith(prefix)) {
        try {
          String seqStr = emp.employeeId!.substring(prefix.length);
          int seq = int.tryParse(seqStr) ?? 0;
          if (seq > maxSeq) maxSeq = seq;
        } catch (_) {}
      }
    }

    // Increment and Pad
    return "$prefix${(maxSeq + 1).toString().padLeft(3, '0')}";
  }

  void _showAddEmployeeDialog() {
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final nameCtrl = TextEditingController(); // Name Controller
    final formKey = GlobalKey<FormState>();
    String selectedRole = 'employee'; // Default

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          // Needed for Dropdown state update
          builder: (sbContext, setState) {
            // Renamed context to sbContext
            return AlertDialog(
              title: const TranslatableText("Create Employee"),
              content: SizedBox(
                width: 400,
                child: Form(
                  key: formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Auto-Generatable ID (Display Only)
                        ListTile(
                          leading: const Icon(Icons.badge, color: Colors.blue),
                          title: const Text(
                            "Employee ID:",
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          subtitle: Text(
                            _generateNextId(),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Role Selection
                        DropdownButtonFormField<String>(
                          value: selectedRole,
                          decoration: const InputDecoration(
                            labelText: "Role",
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.admin_panel_settings),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'employee',
                              child: Text("User"),
                            ),
                            DropdownMenuItem(
                              value: 'admin',
                              child: Text("Admin"),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => selectedRole = val);
                            }
                          },
                        ),
                        const SizedBox(height: 10),

                        // Name Field (Restored)
                        TextFormField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: "Name",
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.person),
                          ),
                          validator: (v) =>
                              v == null || v.isEmpty ? "Required" : null,
                        ),
                        const SizedBox(height: 10),

                        // Phone
                        TextFormField(
                          controller: phoneCtrl,
                          decoration: const InputDecoration(
                            labelText: "Phone Number",
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.phone),
                          ),
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          validator: (v) =>
                              v == null || v.isEmpty ? "Required" : null,
                        ),
                        const SizedBox(height: 10),

                        // Password
                        TextFormField(
                          controller: passCtrl,
                          decoration: const InputDecoration(
                            labelText: "Password",
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.lock),
                          ),
                          obscureText: true, // Hide password
                          validator: (v) =>
                              v == null || v.length < 4 ? "Min 4 chars" : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const TranslatableText("Cancel"),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (formKey.currentState!.validate()) {
                      Navigator.pop(ctx);
                      // Use the parent context's setState to show loading
                      this.setState(() => _isLoading = true);

                      try {
                        final nextId = _generateNextId();
                        final newEmp = AdminItem(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          englishName: nameCtrl.text, // Use entered Name
                          localName: nameCtrl.text, // Use entered Name
                          iconCode: Icons.person.codePoint,
                          employeeId: nextId,
                          phoneNumber: phoneCtrl.text,
                          password: passCtrl.text,
                          role: selectedRole,
                        );

                        await ApiService.saveEmployee(newEmp);
                        await _loadData();

                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            // Uses parent context
                            const SnackBar(
                              content: Text("Employee Created Successfully!"),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          this.setState(() => _isLoading = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                            // Uses parent context
                            SnackBar(content: Text("Failed to create: $e")),
                          );
                        }
                      }
                    }
                  },
                  child: const TranslatableText("Create"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF3F51B5),
        title: const TranslatableText(
          "Employees",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: "Refresh",
            onPressed: () => setState(() {
              _isLoading = true;
              _loadData();
            }),
          ),
          const SizedBox(width: 8),
          AnimatedBuilder(
            animation: LanguageProvider(),
            builder: (context, _) {
              return Row(
                children: [
                  Text(
                    LanguageProvider().isMalayalam ? "MAL" : "ENG",
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  Switch(
                    value: LanguageProvider().isMalayalam,
                    onChanged: (val) => LanguageProvider().toggleLanguage(),
                    activeThumbColor: Colors.white,
                  ),
                ],
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _employees.isEmpty
          ? const Center(child: TranslatableText("No employees found"))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _employees.length,
                  itemBuilder: (context, index) {
                    final item = _employees[index];
                    final isAdmin = item.role == 'admin';
                    return Card(
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                        side: isAdmin
                            ? const BorderSide(color: Colors.orange, width: 2)
                            : BorderSide.none,
                      ),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isAdmin
                              ? Colors.orange.withOpacity(0.2)
                              : const Color(0xFFE8EAF6),
                          child: Icon(
                            item.iconData,
                            color: isAdmin
                                ? Colors.deepOrange
                                : const Color(0xFF3F51B5),
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: TranslatableText(
                                item.englishName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (isAdmin)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.orange,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  "ADMIN",
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TranslatableText(item.localName),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                if (item.employeeId != null)
                                  InkWell(
                                    // Make ID tappable to copy
                                    onTap: () {
                                      Clipboard.setData(
                                        ClipboardData(text: item.employeeId!),
                                      );
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            "ID copied to clipboard!",
                                          ),
                                          duration: Duration(seconds: 1),
                                        ),
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.blue.withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            item.employeeId!,
                                            style: const TextStyle(
                                              color: Colors.blue,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          const Icon(
                                            Icons.copy,
                                            size: 12,
                                            color: Colors.blue,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 8),
                                if (item.phoneNumber != null)
                                  Text(
                                    "📞 ${item.phoneNumber}",
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () {
                            showDialog(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text("Delete Employee?"),
                                content: Text(
                                  "Are you sure you want to delete ${item.englishName}?",
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text("Cancel"),
                                  ),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red,
                                    ),
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      _deleteItem(item.id);
                                    },
                                    child: const Text("Delete"),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF3F51B5),
        onPressed: _showAddEmployeeDialog,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const TranslatableText(
          "Create Employee",
          style: TextStyle(color: Colors.white),
        ),
      ),
    );
  }
}
