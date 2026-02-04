import 'dart:convert';
import 'package:datatable/Table/Table.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:datatable/Data/TableslistData.dart';
import 'package:datatable/Services/LanguageProvider.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/History/SystemLogPage.dart'; // Added Import

void main() {
  runApp(const AdminApp());
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Admin App',
      theme: ThemeData(
        useMaterial3: true,
        primaryColor: const Color(0xFF3F51B5),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3F51B5),
          primary: const Color(0xFF3F51B5),
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _storage = const FlutterSecureStorage();

  List<AdminItem> _tables = [];
  List<AdminItem> _employees = [];
  bool _isLoading = true;
  bool _isSyncing = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      String? tableData = await _storage.read(key: 'tables_key');
      String? employeeData = await _storage.read(key: 'employees_key');

      setState(() {
        if (tableData != null) {
          Iterable l = json.decode(tableData);
          _tables = List<AdminItem>.from(
            l.map((model) => AdminItem.fromJson(model)),
          );
        }
        if (employeeData != null) {
          Iterable l = json.decode(employeeData);
          _employees = List<AdminItem>.from(
            l.map((model) => AdminItem.fromJson(model)),
          );
        }
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _saveData() async {
    await _storage.write(
      key: 'tables_key',
      value: json.encode(_tables.map((e) => e.toJson()).toList()),
    );
    await _storage.write(
      key: 'employees_key',
      value: json.encode(_employees.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _handleSync() async {
    setState(() => _isSyncing = true);
    await Future.delayed(const Duration(seconds: 2));
    await _loadData();
    setState(() => _isSyncing = false);
  }

  void _addItem(AdminItem item) {
    setState(() {
      if (_tabController.index == 0) {
        _tables.add(item);
      } else {
        _employees.add(item);
      }
    });
    _saveData();
  }

  void _deleteItem(String id) {
    setState(() {
      _tables.removeWhere((item) => item.id == id);
      _employees.removeWhere((item) => item.id == id);
    });
    _saveData();
  }

  @override
  Widget build(BuildContext context) {
    const Color primaryBlue = Color(0xFF3F51B5);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: primaryBlue,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: _isSyncing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Icon(Icons.sync, color: Colors.white),
          onPressed: _isSyncing ? null : _handleSync,
        ),
        title: const TranslatableText(
          'Admin App',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        actions: [
          AnimatedBuilder(
            animation: LanguageProvider(),
            builder: (context, _) {
              return Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.history_edu, color: Colors.white),
                    tooltip: "View Logs",
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SystemLogPage(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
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
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(
              icon: Icon(Icons.folder),
              text: "Tables",
            ), // Standard text, maybe translate manually or widget? Using standard Text here but Tab expects text string or child.
            Tab(icon: Icon(Icons.person), text: "Employees"),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildListSection(_tables, "tables", true),
                _buildListSection(_employees, "employees", false),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: primaryBlue,
        onPressed: () => _showCreateSheet(context),
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  Widget _buildListSection(
    List<AdminItem> items,
    String type,
    bool isTableTab,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          "No $type added.",
          style: const TextStyle(color: Colors.grey),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        bool isWide = constraints.maxWidth > 800;

        // Wrap content in Center -> ConstrainedBox for max width on huge screens
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: isWide
                ? GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 400,
                          mainAxisExtent: 100, // Fixed height for cards
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: items.length,
                    itemBuilder: (context, index) =>
                        _buildItemCard(items[index], isTableTab),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: items.length,
                    itemBuilder: (context, index) =>
                        _buildItemCard(items[index], isTableTab),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildItemCard(AdminItem item, bool isTableTab) {
    return Card(
      elevation: 4, // Increased elevation for a "strong" feel
      shadowColor: Colors.black.withOpacity(0.2), // Darker shadow
      margin: const EdgeInsets.only(bottom: 16), // More spacing
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: Colors.grey.shade300,
          width: 1,
        ), // Distinct border
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        onTap: isTableTab
            ? () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => TableDetailPage(table: item),
                  ),
                );
              }
            : null,
        leading: CircleAvatar(
          radius: 25,
          backgroundColor: const Color(0xFFE8EAF6),
          child: Icon(item.iconData, color: const Color(0xFF3F51B5), size: 28),
        ),
        title: Text(
          item.englishName,
          style: const TextStyle(
            fontWeight: FontWeight.w800, // Extra bold
            fontSize: 16,
            color: Color(0xFF2C3E50), // Darker text
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 4),
            Text(
              item.localName,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            if (item.phoneNumber != null)
              Padding(
                padding: const EdgeInsets.only(top: 6.0),
                child: Row(
                  children: [
                    Icon(Icons.phone, size: 14, color: Colors.grey.shade600),
                    const SizedBox(width: 4),
                    Text(
                      item.phoneNumber!,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade800,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            if (item.employeeId != null)
              Padding(
                padding: const EdgeInsets.only(top: 4.0),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    "ID: ${item.employeeId}",
                    style: const TextStyle(
                      color: Colors.blue,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
          onPressed: () => _confirmDeletion(context, item),
        ),
      ),
    );
  }

  void _confirmDeletion(BuildContext context, AdminItem item) {
    final TextEditingController passController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const TranslatableText("Confirm Delete"),
        content: TextField(
          controller: passController,
          obscureText: true,
          decoration: const InputDecoration(
            hintText: "Enter Admin Password (admin123)",
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const TranslatableText("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              if (passController.text == "1234") {
                _deleteItem(item.id);
                Navigator.pop(context);
              } else {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text("Wrong Password")));
              }
            },
            child: const TranslatableText(
              "Delete",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  void _showCreateSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CreateItemSheet(
        isTable: _tabController.index == 0,
        onCreated: _addItem,
      ),
    );
  }
}

/// ---------------------------------------------------------------------------
/// CREATE SHEET WIDGET
/// ---------------------------------------------------------------------------
class CreateItemSheet extends StatefulWidget {
  final bool isTable;
  final Function(AdminItem) onCreated;
  const CreateItemSheet({
    super.key,
    required this.isTable,
    required this.onCreated,
  });

  @override
  State<CreateItemSheet> createState() => _CreateItemSheetState();
}

class _CreateItemSheetState extends State<CreateItemSheet> {
  final TextEditingController _eng = TextEditingController(); // Name
  final TextEditingController _loc =
      TextEditingController(); // Local Name (Hidden for Employee)
  final TextEditingController _phone = TextEditingController(); // Phone (New)
  IconData _selectedIcon = Icons.article;

  final List<IconData> _icons = AdminItem.validIcons;

  String _generateEmployeeId() {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final shortId = timestamp.substring(timestamp.length - 5);
    return "EMP-$shortId";
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TranslatableText(
            widget.isTable ? "Create Table" : "Create Employee",
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          // --- NAME INPUT ---
          TextField(
            controller: _eng,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.person_outline),
              hintText: widget.isTable ? "Table Name (English)" : "Name",
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 15),

          // --- CONDITIONAL FIELDS ---
          if (widget.isTable) ...[
            // TABLE: Show Malayalam Name & Icon Picker
            TextField(
              controller: _loc,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.translate),
                hintText: "മലയാളം പേര്",
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 110,
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                ),
                itemCount: _icons.length,
                itemBuilder: (ctx, i) {
                  bool sel = _selectedIcon == _icons[i];
                  return GestureDetector(
                    onTap: () => setState(() => _selectedIcon = _icons[i]),
                    child: Container(
                      decoration: BoxDecoration(
                        color: sel
                            ? const Color(0xFF3F51B5)
                            : const Color(0xFFF0F0F0),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _icons[i],
                        color: sel ? Colors.white : Colors.grey,
                      ),
                    ),
                  );
                },
              ),
            ),
          ] else ...[
            // EMPLOYEE: Show Phone Number Only
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.phone),
                hintText: "Phone Number",
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const TranslatableText("Cancel"),
                ),
              ),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3F51B5),
                  ),
                  onPressed: () async {
                    if (_eng.text.isNotEmpty) {
                      // Logic for Name Translation/Fallback
                      String localNameVal = _loc.text;
                      if (!widget.isTable) {
                        // For employees, auto-set local name or leave empty (will be translated dynamically in UI)
                        // Or we can try to transliterate here?
                        // For now, let's keep it same as English to avoid empty issues,
                        // TranslationService in UI will handle it if it sees English text.
                        localNameVal = _eng.text;
                      }

                      widget.onCreated(
                        AdminItem(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          englishName: _eng.text,
                          localName: localNameVal,
                          phoneNumber: widget.isTable ? null : _phone.text,
                          // Use selected icon for Table, default Person for Employee
                          iconCode: widget.isTable
                              ? _selectedIcon.codePoint
                              : Icons.person.codePoint,
                          employeeId: widget.isTable
                              ? null
                              : _generateEmployeeId(),
                        ),
                      );
                      Navigator.pop(context);
                    }
                  },
                  child: const TranslatableText(
                    "Create",
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
