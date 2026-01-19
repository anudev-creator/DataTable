import 'dart:convert';
import 'package:datatable/Data/Data.dart';
import 'package:datatable/Data/TableslistData.dart';
import 'package:datatable/Profile/profile.dart';
import 'package:datatable/Services/BillingLogic.dart';
import 'package:flutter/material.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/Services/LanguageProvider.dart';
import 'package:datatable/Data/TableConfig.dart';
import 'package:datatable/Employee/Employees.dart';
import 'package:datatable/Import/ImportWizard.dart';
import 'package:datatable/Services/ExcelService.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:datatable/Services/FileStorageService.dart';
import 'package:flutter/foundation.dart';

const Color primaryBlue = Color(0xFF3F51B5);

class TableDetailPage extends StatefulWidget {
  final AdminItem table;
  const TableDetailPage({super.key, required this.table});

  @override
  State<TableDetailPage> createState() => _TableDetailPageState();
}

class _TableDetailPageState extends State<TableDetailPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  // Data State
  List<CustomerModel> _customers = [];
  bool _isLoading = true;

  // Filter & Sort State
  String _searchQuery = "";
  String _searchColumnKey = "name";
  String _statusFilter = "All";
  String _pendingDurationFilter = "All"; // New Filter State

  bool? _sortBalanceHighToLow;

  // Column Visibility State
  Set<String> _visibleColumnKeys = {};
  bool _columnsLoaded = false;

  // Selection & Bulk Delete State
  bool _isSelectionMode = false;
  Set<String> _selectedIds = {};

  // Animation Controller
  late AnimationController _animController;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _animController.forward();

    _loadVisibleColumns();
    _loadData();
  }

  @override
  void dispose() {
    _animController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadData();
    }
  }

  // --- DATA LOADING & SAVING ---

  Future<void> _loadVisibleColumns() async {
    String? data = await FileStorageService.read(
      "${widget.table.id}_visible_columns",
    );
    if (data != null && data.isNotEmpty) {
      try {
        final List<dynamic> decoded = json.decode(data);
        setState(() {
          _visibleColumnKeys = decoded.map((e) => e.toString()).toSet();
          _columnsLoaded = true;
        });
      } catch (e) {
        _setDefaultColumns();
      }
    } else {
      _setDefaultColumns();
    }
  }

  void _setDefaultColumns() {
    setState(() {
      _visibleColumnKeys = TableConfig.columns.map((c) => c.key).toSet();
      _columnsLoaded = true;
    });
  }

  Future<void> _loadData() async {
    // 1. Local Load - REMOVED TO PREVENT BUGS
    // We now rely solely on Cloud Fetch.

    // 2. Cloud Fetch
    try {
      final cloudList = await ApiService.fetchCustomers();
      final now = DateTime.now();
      for (var c in cloudList) {
        BillingLogic.updateBills(c, now);
      }

      if (mounted) {
        setState(() {
          _customers = cloudList;
          _isLoading = false;
        });
      }
    } catch (e) {
      print("Cloud Fetch Error: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        _showSnack("Offline Mode: Could not fetch latest data. ($e)");
      }
    }
  }

  void _recalculateAllStatuses() {
    final now = DateTime.now();
    for (var customer in _customers) {
      BillingLogic.updateBills(customer, now);
    }
  }

  // --- ACTIONS ---

  void _addCustomer({
    required String name,
    required String phone,
    required String address,
    required String postNo,
    required String workPhone,
    required String macAddress,
    required String signal,
  }) {
    setState(() {
      final newCustomer = CustomerModel(
        id: _generateNextId(),
        name: name,
        balance: "0",
        phone: phone,
        address: address,
        status: "Completed",
        extraDetails: {
          "Connection Date": "2025-12-26",
          "Post No": postNo,
          "Work Phone": workPhone,
          "Mac Address": macAddress,
          "Signal": signal,
        },
      );
      _customers.add(newCustomer);
      ApiService.saveCustomer(newCustomer, isNew: true).catchError((e) {
        _showSnack("Warning: Saved locally, but cloud sync failed.");
      });
    });
  }

  String _generateNextId() {
    if (_customers.isEmpty) return "1001";
    int maxId = 1000;
    for (var c in _customers) {
      int? idVal = int.tryParse(c.id);
      if (idVal != null && idVal > maxId) maxId = idVal;
    }
    return (maxId + 1).toString();
  }

  void _handleDelete(String id) {
    setState(() => _customers.removeWhere((c) => c.id == id));
    ApiService.deleteCustomer(id).catchError((e) {
      _showSnack("Details: Delete failed on server ($e)");
    });
  }

  // --- BULK DELETE LOGIC ---

  void _toggleSelectionMode() {
    setState(() {
      _isSelectionMode = !_isSelectionMode;
      _selectedIds.clear();
    });
  }

  Future<void> _initiateBulkDelete() async {
    if (_selectedIds.isEmpty) return;
    bool authorized = await _showAdminPasswordDialog();
    if (authorized && mounted) {
      _showBulkDeleteConfirmation();
    }
  }

  Future<bool> _showAdminPasswordDialog() async {
    final passCtrl = TextEditingController();
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const TranslatableText("Admin Verification"),
            content: TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: "Password",
                border: OutlineInputBorder(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const TranslatableText("Cancel"),
              ),
              ElevatedButton(
                onPressed: () {
                  if (passCtrl.text == widget.table.password) {
                    Navigator.pop(ctx, true);
                  } else {
                    _showSnack("Incorrect Password");
                  }
                },
                child: const TranslatableText("Verify"),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showBulkDeleteConfirmation() {
    final selectedCustomers = _customers
        .where((c) => _selectedIds.contains(c.id))
        .toList();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TranslatableText(
          "Delete ${selectedCustomers.length} Customers?",
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TranslatableText(
                "This action cannot be undone.",
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: selectedCustomers
                        .map((c) => Text("• ${c.name}"))
                        .toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const TranslatableText("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _isLoading = true);
              _showSnack("Processing deletion...");

              int deletedCount = 0;
              int failCount = 0;
              final idsToDelete = List<String>.from(_selectedIds);

              for (var id in idsToDelete) {
                try {
                  await ApiService.deleteCustomer(id);
                  setState(() => _customers.removeWhere((c) => c.id == id));
                  deletedCount++;
                } catch (e) {
                  failCount++;
                }
              }

              setState(() {
                _isSelectionMode = false;
                _selectedIds.clear();
                _isLoading = false;
              });

              String msg = "Deleted $deletedCount customers.";
              if (failCount > 0) msg += " ($failCount failed)";
              _showSnack(msg);
            },
            child: const TranslatableText("Delete"),
          ),
        ],
      ),
    );
  }

  // --- UI HELPERS ---

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _showAddModal() {
    // Controllers
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final postCtrl = TextEditingController();
    final workPhoneCtrl = TextEditingController();
    final macCtrl = TextEditingController();
    final signalCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TranslatableText("Add New Customer"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: "Name"),
              ),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: "Phone"),
                keyboardType: TextInputType.phone,
              ),
              TextField(
                controller: addressCtrl,
                decoration: const InputDecoration(labelText: "Address"),
              ),
              TextField(
                controller: postCtrl,
                decoration: const InputDecoration(labelText: "Post No"),
              ),
              TextField(
                controller: workPhoneCtrl,
                decoration: const InputDecoration(labelText: "Work Phone"),
              ),
              TextField(
                controller: macCtrl,
                decoration: const InputDecoration(labelText: "Mac Address"),
              ),
              TextField(
                controller: signalCtrl,
                decoration: const InputDecoration(labelText: "Signal Strength"),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const TranslatableText("Cancel"),
          ),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.isEmpty || phoneCtrl.text.isEmpty) return;
              _addCustomer(
                name: nameCtrl.text,
                phone: phoneCtrl.text,
                address: addressCtrl.text,
                postNo: postCtrl.text,
                workPhone: workPhoneCtrl.text,
                macAddress: macCtrl.text,
                signal: signalCtrl.text,
              );
              Navigator.pop(ctx);
            },
            child: const TranslatableText("Add"),
          ),
        ],
      ),
    );
  }

  Future<void> _handleImport() async {
    final newCustomers = await Navigator.push<List<CustomerModel>>(
      context,
      MaterialPageRoute(builder: (_) => const ImportWizard()),
    );
    if (newCustomers != null && newCustomers.isNotEmpty) {
      setState(() => _isLoading = true);
      _showSnack("Syncing imported customers...");

      for (var customer in newCustomers) {
        try {
          await ApiService.saveCustomer(customer, isNew: true);
        } catch (e) {
          /* ignore */
        }
      }

      setState(() {
        _customers.addAll(newCustomers);
        _recalculateAllStatuses();
        _isLoading = false;
      });
      _showSnack("Imported ${newCustomers.length} customers.");
    }
  }

  Future<void> _handleExport() async {
    setState(() => _isLoading = true);
    try {
      String? path = await ExcelService.exportCustomers(_customers);
      if (path != null) _showSnack("Exported to $path");
    } catch (e) {
      _showSnack("Export Error: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  List<CustomerModel> get _filteredCustomers {
    List<CustomerModel> result = List.from(_customers);

    // 1. Status Filter
    if (_statusFilter != "All") {
      result = result.where((c) => c.status == _statusFilter).toList();
    }

    // 2. Pending Duration Filter (New)
    if (_pendingDurationFilter != "All") {
      final now = DateTime.now();
      int minDays = 0;

      switch (_pendingDurationFilter) {
        case "1 Month+":
          minDays = 30;
          break;
        case "2 Months+":
          minDays = 60;
          break;
        case "3 Months+":
          minDays = 90;
          break;
        case "6 Months+":
          minDays = 180;
          break;
        case "1 Year+":
          minDays = 365;
          break;
        case "2 Years+":
          minDays = 730;
          break;
      }

      result = result.where((c) {
        // Find all pending bills
        var pendingBills = c.history.where((h) => h['isDue'] == true).toList();
        if (pendingBills.isEmpty) return false;

        // Find the oldest pending bill
        // Sort ascending by date (oldest first)
        pendingBills.sort(
          (a, b) =>
              DateTime.parse(a['date']).compareTo(DateTime.parse(b['date'])),
        );
        var oldestBill = pendingBills.first;

        try {
          final billDate = DateTime.parse(oldestBill['date']);
          final difference = now.difference(billDate).inDays;
          return difference >= minDays;
        } catch (e) {
          return false;
        }
      }).toList();
    }

    // 3. Search
    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      result = result.where((c) {
        String value = "";
        switch (_searchColumnKey) {
          case 'id':
            value = c.id;
            break;
          case 'name':
            value = c.name;
            break;
          case 'phone':
            value = c.phone;
            break;
          case 'balance':
            value = c.balance;
            break;
          case 'status':
            value = c.status;
            break;
          default:
            value = c.extraDetails[_searchColumnKey]?.toString() ?? "";
        }
        return value.toLowerCase().contains(query);
      }).toList();
    }

    // 4. Sort
    if (_sortBalanceHighToLow != null) {
      result.sort((a, b) {
        double balA = double.tryParse(a.balance) ?? 0.0;
        double balB = double.tryParse(b.balance) ?? 0.0;
        return _sortBalanceHighToLow!
            ? balB.compareTo(balA)
            : balA.compareTo(balB);
      });
    }
    return result;
  }

  // --- BUILD METHOD ---

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F2F5),
      body: Stack(
        children: [
          // Background Gradient Header
          Container(
            height: 250,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF3F51B5), Color(0xFF5C6BC0)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(40),
                bottomRight: Radius.circular(40),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // Custom AppBar
                _buildCustomAppBar(),

                // Content
                Expanded(
                  child: FadeTransition(
                    opacity: _fadeAnim,
                    child: Column(
                      children: [
                        _buildSearchHeader(),
                        const SizedBox(height: 10),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Card(
                              elevation: 5,
                              shadowColor: Colors.black12,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: _isLoading
                                  ? const Center(
                                      child: CircularProgressIndicator(),
                                    )
                                  : ClipRRect(
                                      borderRadius: BorderRadius.circular(20),
                                      child: _buildTable(),
                                    ),
                            ),
                          ),
                        ),
                        // Bottom spacer for FAB
                        const SizedBox(height: 80),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: widget.table.role == 'admin'
          ? ScaleTransition(
              scale: _fadeAnim,
              child: FloatingActionButton.extended(
                backgroundColor: const Color(0xFF3F51B5),
                elevation: 4,
                onPressed: _showAddModal,
                label: const TranslatableText(
                  "Add Customer",
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                icon: const Icon(Icons.add, color: Colors.white),
              ),
            )
          : null,
    );
  }

  Widget _buildCustomAppBar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isMobile = constraints.maxWidth < 600;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Title Section
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.table.englishName,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isMobile ? 20 : 24, // Smaller font on mobile
                        fontWeight: FontWeight.bold,
                        shadows: const [
                          Shadow(color: Colors.black26, blurRadius: 4),
                        ],
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      "System Date: ${DateTime.now().toString().split(' ')[0]}",
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),

              // Actions Section
              Row(
                children: [
                  // Language Switch (Simplified on Mobile)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: AnimatedBuilder(
                      animation: LanguageProvider(),
                      builder: (context, _) => Row(
                        children: [
                          if (!isMobile) ...[
                            Text(
                              LanguageProvider().isMalayalam ? "MAL" : "ENG",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          SizedBox(
                            height: 24,
                            width: 40,
                            child: Switch(
                              value: LanguageProvider().isMalayalam,
                              onChanged: (_) =>
                                  LanguageProvider().toggleLanguage(),
                              activeColor: Colors.white,
                              activeTrackColor: Colors.white30,
                              inactiveThumbColor: Colors.white,
                              inactiveTrackColor: Colors.white10,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Actions
                  if (widget.table.role == 'admin') ...[
                    // On Mobile: Only show checkboxes if selection mode is active, or if adequate space?
                    // We'll keep delete/check visible as they are context-specific interactions
                    if (_isSelectionMode)
                      _appBarIcon(
                        Icons.delete,
                        "Delete Selected",
                        _initiateBulkDelete,
                      ),
                    _appBarIcon(
                      _isSelectionMode ? Icons.close : Icons.check_box_outlined,
                      _isSelectionMode ? "Cancel Selection" : "Select Rows",
                      _toggleSelectionMode,
                    ),
                  ],

                  _appBarIcon(Icons.refresh, "Refresh Data", () async {
                    setState(() => _isLoading = true);
                    await _loadData();
                    _showSnack("Data Refreshed");
                  }),

                  // Group Secondary Actions on Mobile
                  if (widget.table.role == 'admin') ...[
                    if (isMobile)
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert, color: Colors.white),
                        onSelected: (val) {
                          if (val == 'import') _handleImport();
                          if (val == 'export') _handleExport();
                          if (val == 'employees') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const EmployeesPage(),
                              ),
                            );
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'import',
                            child: ListTile(
                              leading: Icon(Icons.upload_file),
                              title: Text("Import"),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'export',
                            child: ListTile(
                              leading: Icon(Icons.download),
                              title: Text("Export"),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'employees',
                            child: ListTile(
                              leading: Icon(Icons.people),
                              title: Text("Employees"),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      )
                    else ...[
                      _appBarIcon(
                        Icons.upload_file,
                        "Import Excel",
                        _handleImport,
                      ),
                      _appBarIcon(
                        Icons.download,
                        "Export Excel",
                        _handleExport,
                      ),
                      _appBarIcon(
                        Icons.people,
                        "Manage Employees",
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const EmployeesPage(),
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _appBarIcon(IconData icon, String tooltip, VoidCallback onTap) {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.2),
        shape: BoxShape.circle,
      ),
      child: IconButton(
        icon: Icon(icon, color: Colors.white, size: 20),
        onPressed: onTap,
        tooltip: tooltip,
      ),
    );
  }

  Widget _buildSearchHeader() {
    final searchColumns = TableConfig.columns
        .where((c) => c.key != 'status')
        .toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool isMobile = constraints.maxWidth < 600;

              return Container(
                height: 60,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 15,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                padding: const EdgeInsets.only(left: 16, right: 8),
                child: Row(
                  children: [
                    // Dropdown
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _searchColumnKey,
                        icon: const Icon(
                          Icons.keyboard_arrow_down,
                          color: Color(0xFF3F51B5),
                        ),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF3F51B5),
                          fontSize: 13,
                        ),
                        items: searchColumns
                            .map(
                              (col) => DropdownMenuItem(
                                value: col.key,
                                child: TranslatableText(col.label),
                              ),
                            )
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _searchColumnKey = val!),
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: Colors.grey.shade300,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),

                    // Text Field
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: "Search...",
                          border: InputBorder.none,
                          prefixIcon: Icon(Icons.search, color: Colors.grey),
                          contentPadding: EdgeInsets.symmetric(vertical: 15),
                          isDense: true,
                        ),
                        onChanged: (val) => setState(() => _searchQuery = val),
                      ),
                    ),

                    // Filter/Sort Controls
                    if (isMobile)
                      // Mobile: Show Filter Icon
                      IconButton(
                        icon: const Icon(Icons.tune, color: Color(0xFF3F51B5)),
                        onPressed: _showFilterSheet,
                        tooltip: "Filter & Sort",
                      )
                    else
                      // Desktop: Show Inline Controls
                      Row(
                        children: [
                          _buildSortButton(),
                          _buildDurationFilter(),
                          _statusChip("All", Colors.blue),
                          const SizedBox(width: 4),
                          _statusChip("Pending", Colors.red),
                          const SizedBox(width: 4),
                          _statusChip("Completed", Colors.green),
                          const SizedBox(width: 8),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDurationFilter() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _pendingDurationFilter,
          isDense: true,
          style: const TextStyle(fontSize: 12, color: Colors.black),
          items: [
            "All",
            "1 Month+",
            "2 Months+",
            "3 Months+",
            "6 Months+",
            "1 Year+",
            "2 Years+",
          ].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
          onChanged: (val) => setState(() => _pendingDurationFilter = val!),
        ),
      ),
    );
  }

  Widget _buildSortButton() {
    return IconButton(
      icon: Icon(
        _sortBalanceHighToLow == null
            ? Icons.sort
            : (_sortBalanceHighToLow!
                  ? Icons.arrow_downward
                  : Icons.arrow_upward),
        color: _sortBalanceHighToLow == null
            ? Colors.grey
            : const Color(0xFF3F51B5),
      ),
      onPressed: () => setState(() {
        if (_sortBalanceHighToLow == null)
          _sortBalanceHighToLow = true;
        else if (_sortBalanceHighToLow == true)
          _sortBalanceHighToLow = false;
        else
          _sortBalanceHighToLow = null;
      }),
      tooltip: "Sort by Balance",
    );
  }

  void _showFilterSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            // Use main setState to update parent, but we might need to reflect changes here
            // Actually, since we update parent variables, calling main setState is enough if we rebuild sheet?
            // Or just use main setState.
            return Container(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Sort & Filter",
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF3F51B5),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Duration Filter
                  const Text(
                    "Pending Duration",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children:
                        [
                          "All",
                          "1 Month+",
                          "2 Months+",
                          "6 Months+",
                          "1 Year+",
                        ].map((e) {
                          final isSelected = _pendingDurationFilter == e;
                          return ChoiceChip(
                            label: Text(e),
                            selected: isSelected,
                            onSelected: (val) {
                              // Update parent state
                              setState(() => _pendingDurationFilter = e);
                              // Update sheet state
                              setSheetState(() {});
                            },
                          );
                        }).toList(),
                  ),
                  const SizedBox(height: 20),

                  // Sort
                  const Text(
                    "Sort via Balance",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                  Row(
                    children: [
                      ActionChip(
                        avatar: Icon(
                          Icons.sort,
                          color: _sortBalanceHighToLow == null
                              ? Colors.white
                              : Colors.blue.shade900,
                        ),
                        label: const Text("Default"),
                        backgroundColor: _sortBalanceHighToLow == null
                            ? Colors.blue
                            : Colors.grey.shade200,
                        labelStyle: TextStyle(
                          color: _sortBalanceHighToLow == null
                              ? Colors.white
                              : Colors.black,
                        ),
                        onPressed: () {
                          setState(() => _sortBalanceHighToLow = null);
                          setSheetState(() {});
                        },
                      ),
                      const SizedBox(width: 10),
                      ActionChip(
                        avatar: const Icon(Icons.arrow_downward, size: 16),
                        label: const Text("High to Low"),
                        backgroundColor: _sortBalanceHighToLow == true
                            ? Colors.blue
                            : Colors.grey.shade200,
                        labelStyle: TextStyle(
                          color: _sortBalanceHighToLow == true
                              ? Colors.white
                              : Colors.black,
                        ),
                        onPressed: () {
                          setState(() => _sortBalanceHighToLow = true);
                          setSheetState(() {});
                        },
                      ),
                      const SizedBox(width: 10),
                      ActionChip(
                        avatar: const Icon(Icons.arrow_upward, size: 16),
                        label: const Text("Low to High"),
                        backgroundColor: _sortBalanceHighToLow == false
                            ? Colors.blue
                            : Colors.grey.shade200,
                        labelStyle: TextStyle(
                          color: _sortBalanceHighToLow == false
                              ? Colors.white
                              : Colors.black,
                        ),
                        onPressed: () {
                          setState(() => _sortBalanceHighToLow = false);
                          setSheetState(() {});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Filter
                  const Text(
                    "Filter Status",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    children: [
                      _filterChipOption("All", setSheetState),
                      _filterChipOption("Pending", setSheetState),
                      _filterChipOption("Completed", setSheetState),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3F51B5),
                      ),
                      child: const Text(
                        "Done",
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _filterChipOption(String status, StateSetter setSheetState) {
    bool isSelected = _statusFilter == status;
    return ChoiceChip(
      label: TranslatableText(status),
      selected: isSelected,
      selectedColor: const Color(0xFF3F51B5),
      labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black),
      onSelected: (val) {
        if (val) {
          setState(() => _statusFilter = status);
          setSheetState(() {});
        }
      },
    );
  }

  Widget _statusChip(String status, Color color) {
    bool isSelected = _statusFilter == status;
    return GestureDetector(
      onTap: () => setState(() => _statusFilter = status),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.1) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: isSelected ? color : Colors.grey.shade300),
        ),
        child: Text(
          status,
          style: TextStyle(
            color: isSelected ? color : Colors.grey,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildTable() {
    if (!_columnsLoaded)
      return const Center(child: CircularProgressIndicator());

    final visibleColumns = TableConfig.columns
        .where((col) => _visibleColumnKeys.contains(col.key))
        .toList();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: DataTable(
          showCheckboxColumn: _isSelectionMode,
          headingRowColor: MaterialStateProperty.all(const Color(0xFFE0E0E0)),
          headingTextStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.black87,
            fontSize: 14,
          ),
          dataRowMinHeight: 50,
          dataRowMaxHeight: 60,
          columns: [
            const DataColumn(label: Text('No.')),
            ...visibleColumns.map(
              (col) => DataColumn(label: TranslatableText(col.label)),
            ),
            const DataColumn(label: Text('')), // Arrow
          ],
          rows: _filteredCustomers.asMap().entries.map((entry) {
            final int index = entry.key;
            final cust = entry.value;
            final isSelected = _selectedIds.contains(cust.id);
            return DataRow(
              color: MaterialStateProperty.resolveWith<Color?>((
                Set<MaterialState> states,
              ) {
                if (cust.status == "Pending") {
                  return Colors.red.withOpacity(0.1);
                } else if (cust.status == "Completed") {
                  return Colors.green.withOpacity(0.1);
                }
                return null;
              }),
              selected: isSelected,
              onSelectChanged: (bool? selected) async {
                if (_isSelectionMode) {
                  setState(() {
                    if (selected == true)
                      _selectedIds.add(cust.id);
                    else
                      _selectedIds.remove(cust.id);
                  });
                } else {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => CustomerDetailPage(
                        customer: cust,
                        onDelete: _handleDelete,
                        onUpdate: () async {
                          // Save changes to backend
                          await ApiService.saveCustomer(cust);
                          // Refresh local UI
                          setState(() {});
                        },
                        currentUser: widget.table,
                      ),
                    ),
                  );
                  setState(() => _recalculateAllStatuses());
                }
              },
              cells: [
                DataCell(
                  Text(
                    (index + 1).toString().padLeft(2, '0'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                ),
                ...visibleColumns.map((col) {
                  String value;
                  if (col.isExtraDetail) {
                    value = cust.extraDetails[col.key]?.toString() ?? "-";
                  } else {
                    switch (col.key) {
                      case 'id':
                        value = cust.id;
                        break;
                      case 'name':
                        value = cust.name;
                        break;
                      case 'phone':
                        value = cust.phone;
                        break;
                      case 'balance':
                        value = "₹${cust.balance}";
                        break;
                      case 'status':
                        value = cust.status;
                        break;
                      default:
                        value = "-";
                    }
                  }

                  if (col.key == 'balance') {
                    return DataCell(
                      TranslatableText(
                        value,
                        style: TextStyle(
                          color: cust.balance != "0"
                              ? Colors.red
                              : Colors.black,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    );
                  } else if (col.key == 'status') {
                    return DataCell(
                      TranslatableText(
                        value,
                        style: TextStyle(
                          color: cust.status == "Pending"
                              ? Colors.red
                              : Colors.green,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    );
                  }
                  return DataCell(TranslatableText(value));
                }),
                const DataCell(Icon(Icons.chevron_right, color: Colors.grey)),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}
