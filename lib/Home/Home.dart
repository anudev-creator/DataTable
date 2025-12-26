import 'dart:convert';
import 'dart:math'; // Added for random/ID generation
import 'package:datatable/Table/Table.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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

/// ---------------------------------------------------------------------------
/// MODEL
/// ---------------------------------------------------------------------------
class AdminItem {
  final String id;
  final String englishName;
  final String localName;
  final int iconCode;
  final String? employeeId; // New field specifically for Employee IDs

  AdminItem({
    required this.id,
    required this.englishName,
    required this.localName,
    required this.iconCode,
    this.employeeId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'englishName': englishName,
    'localName': localName,
    'iconCode': iconCode,
    'employeeId': employeeId,
  };

  factory AdminItem.fromJson(Map<String, dynamic> json) => AdminItem(
    id: json['id'],
    englishName: json['englishName'],
    localName: json['localName'],
    iconCode: json['iconCode'],
    employeeId: json['employeeId'],
  );

  IconData get iconData => IconData(iconCode, fontFamily: 'MaterialIcons');
}

/// ---------------------------------------------------------------------------
/// MAIN SCREEN
/// ---------------------------------------------------------------------------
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
        title: const Text(
          'Admin App',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        actions: [
          const Center(
            child: Text(
              "ENG",
              style: TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          Switch(value: false, onChanged: (v) {}, activeColor: Colors.white),
          const SizedBox(width: 8),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.folder), text: "Tables"),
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
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: ListTile(
            onTap: isTableTab
                ? () {
                    // Navigate to Detail Page if it's a Table
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => TableDetailPage(table: item),
                      ),
                    );
                  }
                : null,
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFE8EAF6),
              child: Icon(item.iconData, color: const Color(0xFF3F51B5)),
            ),
            title: Text(
              item.englishName,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.localName),
                if (item.employeeId != null) // Show Employee ID if it exists
                  Text(
                    "ID: ${item.employeeId}",
                    style: const TextStyle(
                      color: Colors.blue,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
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
      },
    );
  }

  void _confirmDeletion(BuildContext context, AdminItem item) {
    final TextEditingController passController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Confirm Delete"),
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
            child: const Text("Cancel"),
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
            child: const Text("Delete", style: TextStyle(color: Colors.white)),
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
  final TextEditingController _eng = TextEditingController();
  final TextEditingController _loc = TextEditingController();
  IconData _selectedIcon = Icons.article;

  final List<IconData> _icons = [
    Icons.article,
    Icons.school,
    Icons.work,
    Icons.home,
    Icons.person,
    Icons.settings,
    Icons.star,
    Icons.map,
  ];

  // Logic to generate a custom Employee ID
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
          Text(
            widget.isTable ? "Create Table" : "Create Employee",
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _eng,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.language),
              hintText: "English Name",
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 15),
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
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Cancel"),
                ),
              ),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3F51B5),
                  ),
                  onPressed: () {
                    if (_eng.text.isNotEmpty) {
                      widget.onCreated(
                        AdminItem(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          englishName: _eng.text,
                          localName: _loc.text,
                          iconCode: _selectedIcon.codePoint,
                          // Generate Employee ID only if we are in the Employee Tab
                          employeeId: widget.isTable
                              ? null
                              : _generateEmployeeId(),
                        ),
                      );
                      Navigator.pop(context);
                    }
                  },
                  child: const Text(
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
