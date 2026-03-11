import 'dart:convert';
import 'package:datatable/Data/Data.dart';
import 'package:datatable/Data/TableslistData.dart';
import 'package:datatable/Profile/profile.dart';
import 'package:datatable/Services/BillingLogic.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/Services/LanguageProvider.dart';
import 'package:datatable/Data/TableConfig.dart';
import 'package:datatable/Employee/Employees.dart';
import 'package:datatable/Import/ImportWizard.dart';
import 'package:datatable/Services/ExcelService.dart';
import 'package:datatable/Services/PdfService.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:datatable/Services/FileStorageService.dart';
import 'package:datatable/History/SystemLogPage.dart'; // Added Import
import 'package:datatable/Login/login.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
// import 'package:datatable/main.dart';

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
  Set<String> _statusFilters = {"All"};
  String? _locationFilter; // Null = All
  String _pendingDurationFilter = "All"; // New Filter State
  String _unpaidCountFilter = ""; // New Filter State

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

  // Scroll Controllers for Desktop Table
  final ScrollController _horizontalScrollController = ScrollController();
  final ScrollController _verticalScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // --- NEW: Switch Provider based on Table Name ---
    if (widget.table.englishName.toLowerCase().contains("bsnl")) {
      ApiService.switchProvider("BSNL");
    } else if (widget.table.englishName.toLowerCase().contains("asianet")) {
      ApiService.switchProvider("Asianet");
    } else {
      ApiService.switchProvider("Cable");
    }
    // ------------------------------------------------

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
    _horizontalScrollController.dispose();
    _verticalScrollController.dispose();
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
      "${widget.table.id}_visible_columns_v2",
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

  Future<void> _addCustomer({
    required String name,
    required List<String> phones,
    required String address,
    required String location,
    required String postNo,
    required String macAddress,
    required String signal,
    required String rent,
    required int rechargeDay,
    required int rentPeriod, // New Parameter
    String rentStartDate = "",
  }) async {
    final now = DateTime.now();
    final todayStr =
        "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
    final isCable = ApiService.currentProvider.name == 'Cable';

    Map<String, dynamic> extras = {
      "Connection Date": todayStr, // Fixed hardcoded date
      "rent": rent,
      "rentStartDate": rentStartDate,
    };

    if (isCable) {
      extras["rechargeDay"] = rechargeDay;
    } else {
      extras["rentPeriod"] = rentPeriod;
    }

    // 1. Create Model (Empty ID initially)
    final newCustomer = CustomerModel(
      id: "",
      name: name,
      balance: "0",
      phones: phones,
      address: address,
      location: location,
      postNo: postNo,
      signal: signal,
      macAddress: macAddress,
      status: "Completed",
      rent: rent,
      rechargeDay: rechargeDay,
      rentPeriod: rentPeriod,
      rentStartDate: rentStartDate,
      extraDetails: extras,
    );

    // 2. Add Locally (Optimistic UI)
    setState(() {
      _customers.add(newCustomer);
    });

    // 3. Sync & Get ID
    try {
      String? serverId = await ApiService.saveCustomer(
        newCustomer,
        isNew: true,
      );

      if (serverId != null && mounted) {
        setState(() {
          newCustomer.id = serverId;
        });
        _showSnack("Added Customer ID: $serverId");
      } else {
        // Fallback: This means the Script is NOT updated
        if (mounted) {
          _showSnack(
            "❌ Critical: Server did not return ID! Please update your Google Apps Script.",
          );
          // Attempt to reload just in case
          _loadData();
        }
      }
    } catch (e) {
      if (mounted) _showSnack("Warning: Cloud sync failed. ($e)");
    }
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
    final phoneCtrl = TextEditingController(); // Comma separated for now
    final addressCtrl = TextEditingController();
    final locationCtrl = TextEditingController();
    final postCtrl = TextEditingController();
    final macCtrl = TextEditingController();
    final signalCtrl = TextEditingController();
    final rentCtrl = TextEditingController(text: "0");
    final rentPeriodCtrl = TextEditingController(text: "1"); // For Custom Input

    // UI State
    int selectedRechargeDay = 1;
    // int selectedRentPeriod = 1; // Removed in favor of Controller

    // Check Provider
    final isCable = ApiService.currentProvider.name == 'Cable';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setStateModal) {
          return AlertDialog(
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
                    decoration: const InputDecoration(
                      labelText: "Phones (comma separated)",
                    ),
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9,]')),
                    ],
                  ),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(labelText: "Address"),
                  ),
                  Autocomplete<String>(
                    optionsBuilder: (TextEditingValue textEditingValue) {
                      if (textEditingValue.text == '') {
                        return const Iterable<String>.empty();
                      }
                      final existingLocations = _customers
                          .map((c) => c.location)
                          .where((l) => l.isNotEmpty)
                          .toSet()
                          .toList();
                      return existingLocations.where((option) {
                        return option.toLowerCase().contains(
                          textEditingValue.text.toLowerCase(),
                        );
                      });
                    },
                    onSelected: (String selection) {
                      locationCtrl.text = selection;
                      debugPrint('You just selected $selection');
                    },
                    fieldViewBuilder:
                        (
                          BuildContext context,
                          TextEditingController fieldTextEditingController,
                          FocusNode fieldFocusNode,
                          VoidCallback onFieldSubmitted,
                        ) {
                          return TextField(
                            controller: fieldTextEditingController,
                            focusNode: fieldFocusNode,
                            decoration: const InputDecoration(
                              labelText: "Location",
                            ),
                            onChanged: (val) => locationCtrl.text = val,
                          );
                        },
                  ),
                  TextField(
                    controller: postCtrl,
                    decoration: const InputDecoration(labelText: "Post No"),
                  ),
                  TextField(
                    controller: macCtrl,
                    decoration: const InputDecoration(labelText: "Mac Address"),
                  ),
                  TextField(
                    controller: signalCtrl,
                    decoration: const InputDecoration(
                      labelText: "Signal Strength",
                    ),
                  ),
                  TextField(
                    controller: rentCtrl,
                    decoration: const InputDecoration(labelText: "Rent Amount"),
                    keyboardType: TextInputType.number,
                  ),

                  // CONDITIONAL UI: Recharge Day OR Rent Period
                  if (isCable)
                    DropdownButtonFormField<int>(
                      value: selectedRechargeDay,
                      decoration: const InputDecoration(
                        labelText: "Recharge Day",
                      ),
                      items: [1, 15, 25].map((day) {
                        return DropdownMenuItem<int>(
                          value: day,
                          child: Text(day.toString()),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setStateModal(() => selectedRechargeDay = val);
                        }
                      },
                    )
                  else
                    TextField(
                      controller: rentPeriodCtrl,
                      decoration: const InputDecoration(
                        labelText: "Rent Period (Months)",
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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

                  String startDate = "";
                  if (rentCtrl.text.isNotEmpty && rentCtrl.text != "0") {
                    final now = DateTime.now();
                    startDate =
                        "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
                  }

                  int parsedRentPeriod = int.tryParse(rentPeriodCtrl.text) ?? 1;

                  _addCustomer(
                    name: nameCtrl.text,
                    phones: phoneCtrl.text
                        .split(',')
                        .map((e) => e.trim())
                        .toList(),
                    address: addressCtrl.text,
                    location: locationCtrl.text,
                    postNo: postCtrl.text,
                    macAddress: macCtrl.text,
                    signal: signalCtrl.text,
                    rent: rentCtrl.text,
                    rechargeDay: selectedRechargeDay,
                    rentPeriod: parsedRentPeriod,
                    rentStartDate: startDate,
                  );
                  Navigator.pop(ctx);
                },
                child: const TranslatableText("Add"),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleImport() async {
    // Calculate next ID
    String nextIdStr = _generateNextId();
    int nextId = int.tryParse(nextIdStr) ?? 1001;

    final newCustomers = await Navigator.push<List<CustomerModel>>(
      context,
      MaterialPageRoute(builder: (_) => ImportWizard(startingId: nextId)),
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

  Future<void> _handleLogout() async {
    bool confirm =
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const TranslatableText("Logout?"),
            content: const TranslatableText("Are you sure you want to logout?"),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const TranslatableText("Cancel"),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const TranslatableText("Logout"),
              ),
            ],
          ),
        ) ??
        false;

    if (confirm && mounted) {
      // Clear specific login keys or all?
      // Plan says "Clear credentials", so let's delete keys.
      // Or deleteAll as in dev mode? Safer to just delete credentials.
      const storage = FlutterSecureStorage();
      await storage.delete(key: 'login_phone');
      await storage.delete(key: 'login_pass');

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const IDEntryPage()),
      );
    }
  }

  Future<void> _handleExport() async {
    setState(() => _isLoading = true);
    try {
      if (_filteredCustomers.isEmpty) {
        _showSnack("List is empty, nothing to export.");
        return;
      }
      // Uses _filteredCustomers so it respects all active filters/sorts
      String? path = await ExcelService.exportCustomers(_filteredCustomers);
      if (path != null) _showSnack("Exported to $path");
    } catch (e) {
      _showSnack("Export Error: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _handlePrintList() async {
    setState(() => _isLoading = true);
    try {
      if (_filteredCustomers.isEmpty) {
        _showSnack("List is empty, nothing to print.");
        return;
      }
      await PdfService.generateCustomerList(_filteredCustomers);
    } catch (e) {
      _showSnack("Print Error: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  List<CustomerModel> get _filteredCustomers {
    List<CustomerModel> result = List.from(_customers);

    // 1. Status Filter
    if (!_statusFilters.contains("All")) {
      bool hasPending = _statusFilters.contains("Pending");
      bool hasCompleted = _statusFilters.contains("Completed");
      bool hasHold = _statusFilters.contains("Hold");

      result = result.where((c) {
        double balance = double.tryParse(c.balance) ?? 0.0;

        // CASE 1: Hold is SELECTED.
        // It acts as a "Strict Mode". We only show Hold customers.
        // Pending/Completed become sub-filters for the Hold list.
        if (hasHold) {
          if (c.status != "Hold") return false; // Hide non-Hold

          // If both sub-filters are checked (or neither), show ALL Hold
          if (hasPending && hasCompleted) return true;
          if (!hasPending && !hasCompleted) return true;

          // Sub-filter Logic
          if (hasPending && balance > 0) return true;
          if (hasCompleted && balance <= 0) return true;

          return false;
        }

        // CASE 2: Hold is NOT Selected.
        // Pending/Completed are "smart" and include relevant Hold items.
        if (hasPending) {
          if (c.status == "Pending") return true;
          if (c.status == "Hold" && balance > 0) return true;
        }

        if (hasCompleted) {
          if (c.status == "Completed") return true;
          if (c.status == "Hold" && balance <= 0) return true;
        }

        return false;
      }).toList();
    }

    // 2. Pending Duration Filter (New)
    if (_pendingDurationFilter != "All") {
      final now = DateTime.now();
      int minDays = 0;

      switch (_pendingDurationFilter) {
        case "Current Month":
          minDays = 0;
          break;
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

    // 2.5 Unpaid Month Count Filter (New)
    if (_unpaidCountFilter.isNotEmpty) {
      int? minCount = int.tryParse(_unpaidCountFilter);
      if (minCount != null && minCount > 0) {
        result = result.where((c) {
          // Count items that are 'Pending' and 'isDue' = true
          int count = c.history.where((h) {
            final status = h['status'].toString();
            final isDue = h['isDue'] == true;
            return (status == 'Pending' && isDue) ||
                status.contains('Old Rent Due');
          }).length;
          return count >= minCount;
        }).toList();
      }
    }

    // 3. Location Filter
    if (_locationFilter != null && _locationFilter != "All") {
      result = result.where((c) => c.location == _locationFilter).toList();
    }

    // 4. Search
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
            value = c.phones.join(" ");
            break;
          case 'address':
            value = c.address;
            break;
          case 'location':
            value = c.location;
            break;
          case 'postNo':
            value = c.postNo;
            break;
          case 'macAddress':
            value = c.macAddress;
            break;
          case 'signal':
            value = c.signal;
            break;
          case 'balance':
            value = c.balance;
            break;
          case 'rent':
            value = c.rent;
            break;
          case 'total':
            value =
                ((double.tryParse(c.balance) ?? 0.0) +
                        (double.tryParse(c.rent) ?? 0.0))
                    .toStringAsFixed(0);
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
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF3F51B5), Color(0xFF5C6BC0)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.only(
                bottomLeft: const Radius.circular(40),
                bottomRight: const Radius.circular(40),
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
      drawer: _buildDrawer(),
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

  Widget _buildDrawer() {
    return Drawer(
      child: Column(
        children: [
          UserAccountsDrawerHeader(
            decoration: const BoxDecoration(color: Color(0xFF3F51B5)),
            accountName: Text(widget.table.englishName),
            accountEmail: Text("ID: ${widget.table.id}"),
            currentAccountPicture: const CircleAvatar(
              backgroundColor: Colors.white,
              child: Icon(Icons.admin_panel_settings, color: Color(0xFF3F51B5)),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.language),
            title: const Text("Language"),
            trailing: AnimatedBuilder(
              animation: LanguageProvider(),
              builder: (context, _) => Switch(
                value: LanguageProvider().isMalayalam,
                onChanged: (_) => LanguageProvider().toggleLanguage(),
                activeColor: const Color(0xFF3F51B5),
              ),
            ),
          ),
          const Divider(),
          if (widget.table.role == 'admin') ...[
            ListTile(
              leading: const Icon(Icons.people),
              title: const TranslatableText("Manage Employees"),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const EmployeesPage()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const TranslatableText("Import Excel"),
              onTap: () {
                Navigator.pop(context);
                _handleImport();
              },
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const TranslatableText("Export Excel"),
              onTap: () {
                Navigator.pop(context);
                _handleExport();
              },
            ),
            ListTile(
              leading: const Icon(Icons.print),
              title: const TranslatableText("Print List (PDF)"),
              onTap: () {
                Navigator.pop(context);
                _handlePrintList();
              },
            ),
            const Divider(),
          ],
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const TranslatableText("Refresh Data"),
            onTap: () async {
              Navigator.pop(context);
              setState(() => _isLoading = true);
              await _loadData();
              _showSnack("Data Refreshed");
            },
          ),
          const Spacer(),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: const TranslatableText(
              "Logout",
              style: TextStyle(color: Colors.red),
            ),
            onTap: () {
              Navigator.pop(context);
              _handleLogout();
            },
          ),
          const SizedBox(height: 20),
        ],
      ),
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
              // Menu Button (Opens Drawer)
              IconButton(
                icon: const Icon(Icons.menu, color: Colors.white),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
              const SizedBox(width: 10),

              // Title Section (Provider Selector)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Provider Dropdown
                    Theme(
                      data: Theme.of(context).copyWith(
                        canvasColor: const Color(0xFF3F51B5), // Match Header
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: ApiService.currentProvider.name,
                          icon: const Icon(
                            Icons.arrow_drop_down,
                            color: Colors.white,
                          ),
                          isDense: true,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: isMobile ? 20 : 24,
                            fontWeight: FontWeight.bold,
                            shadows: const [
                              Shadow(color: Colors.black26, blurRadius: 4),
                            ],
                          ),
                          items: ApiService.providers.map((p) {
                            return DropdownMenuItem(
                              value: p.name,
                              child: Text(p.label),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null &&
                                val != ApiService.currentProvider.name) {
                              setState(() {
                                ApiService.switchProvider(val);
                                _isLoading = true;
                              });
                              _loadData();
                              _showSnack(
                                "Switched to ${ApiService.currentProvider.label}",
                              );
                            }
                          },
                        ),
                      ),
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

              // Actions (Only Selection Mode remains in AppBar)
              if (widget.table.role == 'admin')
                Row(
                  children: [
                    // --- NEW HISTORY ICON ---
                    _appBarIcon(
                      Icons.history_edu,
                      "View Logs",
                      () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => SystemLogPage(
                            expectedPassword: widget.table.password,
                          ),
                        ),
                      ),
                    ),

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
              final bool isMobile = constraints.maxWidth < 1100;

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
                    const SizedBox(width: 16),
                    // Main Search Icon
                    const Icon(Icons.search, color: Colors.grey),
                    const SizedBox(width: 8),

                    // Column Dropdown
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _searchColumnKey,
                        icon: const Icon(
                          Icons.keyboard_arrow_down,
                          color: Color(0xFF3F51B5),
                          size: 18,
                        ),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF3F51B5),
                          fontSize: 14,
                        ),
                        items: searchColumns
                            .map(
                              (col) => DropdownMenuItem(
                                value: col.key,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: TranslatableText(col.label),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _searchColumnKey = val!),
                      ),
                    ),

                    // Divider
                    Container(
                      width: 1,
                      height: 24,
                      color: Colors.grey.shade300,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                    ),

                    // Text Field
                    Expanded(
                      child: TextField(
                        decoration: InputDecoration(
                          hintText: "Search by ${_searchColumnKey}...",
                          hintStyle: TextStyle(
                            color: Colors.grey.shade400,
                            fontSize: 14,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                          isDense: true,
                        ),
                        style: const TextStyle(fontSize: 14),
                        onChanged: (val) => setState(() => _searchQuery = val),
                      ),
                    ),

                    // Filter/Sort Controls
                    if (isMobile)
                      // Mobile: Show Filter Icon
                      Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: IconButton(
                              icon: const Icon(
                                Icons.view_column,
                                color: Color(0xFF3F51B5),
                              ),
                              onPressed: _showColumnVisibilitySheet,
                              tooltip: "View Columns",
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: IconButton(
                              icon: const Icon(
                                Icons.tune,
                                color: Color(0xFF3F51B5),
                              ),
                              onPressed: _showFilterSheet,
                              tooltip: "Filter & Sort",
                            ),
                          ),
                        ],
                      )
                    else
                      // Desktop: Show Inline Controls with better spacing
                      Row(
                        children: [
                          Container(
                            height: 30,
                            width: 1,
                            color: Colors.grey.shade300,
                            margin: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.view_column,
                              color: Color(0xFF3F51B5),
                            ),
                            onPressed: _showColumnVisibilitySheet,
                            tooltip: "View Columns",
                          ),
                          const SizedBox(width: 8),
                          _buildSortButton(),
                          const SizedBox(width: 8),
                          _buildLocationFilter(),
                          const SizedBox(width: 8),
                          _buildUnpaidCountInput(),
                          const SizedBox(width: 8),
                          _buildDurationFilter(),
                          const SizedBox(width: 16),
                          // Status Chips Group
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: [
                                _statusChip("All", Colors.blue),
                                const SizedBox(width: 4),
                                _statusChip("Pending", Colors.red),
                                const SizedBox(width: 4),
                                _statusChip("Completed", Colors.green),
                                const SizedBox(width: 4),
                                _statusChip("Hold", Colors.blueGrey),
                              ],
                            ),
                          ),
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
            "Current Month", // New option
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

  Widget _buildUnpaidCountInput() {
    return Container(
      width: 60,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: TextField(
        controller: TextEditingController(text: _unpaidCountFilter),
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          hintText: "Count",
          hintStyle: TextStyle(fontSize: 12),
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 8),
        ),
        style: const TextStyle(fontSize: 12),
        onChanged: (val) {
          setState(() {
            _unpaidCountFilter = val;
          });
        },
      ),
    );
  }

  Widget _buildLocationFilter() {
    // Extract unique locations and Add "All" option
    final locations = [
      "All",
      ..._customers
          .map((c) => c.location)
          .where((l) => l.isNotEmpty)
          .toSet()
          .toList(),
    ];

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
          value: _locationFilter ?? "All",
          isDense: true,
          hint: const Text("Location"),
          style: const TextStyle(fontSize: 12, color: Colors.black),
          items: locations
              .map(
                (loc) => DropdownMenuItem(
                  value: loc,
                  child: Text(
                    loc.length > 15 ? "${loc.substring(0, 15)}..." : loc,
                  ),
                ),
              )
              .toList(),
          onChanged: (val) =>
              setState(() => _locationFilter = (val == "All" ? null : val)),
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

  void _showColumnVisibilitySheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: const EdgeInsets.all(24),
              height: MediaQuery.of(context).size.height * 0.8,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "Visible Columns",
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF3F51B5),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            // Reset to default TableConfig columns
                            _visibleColumnKeys = TableConfig.columns
                                .map((c) => c.key)
                                .toSet();
                          });
                          FileStorageService.write(
                            "${widget.table.id}_visible_columns_v2",
                            json.encode(_visibleColumnKeys.toList()),
                          );
                          setSheetState(() {});
                        },
                        child: const Text("Reset Default"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    "Select the columns you want to display in the table. "
                    "This setting is saved automatically.",
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: ListView(
                      children: TableConfig.columns.map((col) {
                        final isVisible = _visibleColumnKeys.contains(col.key);
                        return CheckboxListTile(
                          title: TranslatableText(col.label),
                          value: isVisible,
                          activeColor: const Color(0xFF3F51B5),
                          onChanged: (bool? value) {
                            if (value == null) return;
                            setState(() {
                              if (value) {
                                _visibleColumnKeys.add(col.key);
                              } else {
                                // Ensure at least one column remains visible
                                if (_visibleColumnKeys.length > 1) {
                                  _visibleColumnKeys.remove(col.key);
                                } else {
                                  _showSnack(
                                    "At least one column must be visible",
                                  );
                                  return;
                                }
                              }
                            });
                            // Save preference
                            FileStorageService.write(
                              "${widget.table.id}_visible_columns_v2",
                              json.encode(_visibleColumnKeys.toList()),
                            );
                            setSheetState(() {});
                          },
                        );
                      }).toList(),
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

  void _showFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true, // Allow it to take more height if needed
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: const Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: const EdgeInsets.all(24),
              height: MediaQuery.of(context).size.height * 0.8, // Taller sheet
              child: SingleChildScrollView(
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

                    // Status Filter
                    const Text(
                      "Status",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: ["All", "Pending", "Completed", "Hold"]
                          .map((s) => _filterChipOption(s, setSheetState))
                          .toList(),
                    ),
                    const SizedBox(height: 20),

                    // Location Filter
                    const Text(
                      "Location",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(children: [_buildLocationFilter()]),
                    const SizedBox(height: 20),

                    // Unpaid Count Filter
                    const Text(
                      "Min Unpaid Months",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: "Enter number (e.g., 2)",
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setState(() => _unpaidCountFilter = val);
                        setSheetState(() {});
                      },
                      controller: TextEditingController(
                        text: _unpaidCountFilter,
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
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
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
              ),
            );
          },
        );
      },
    );
  }

  Widget _filterChipOption(String status, StateSetter setSheetState) {
    bool isSelected = _statusFilters.contains(status);
    return ChoiceChip(
      label: TranslatableText(status),
      selected: isSelected,
      selectedColor: const Color(0xFF3F51B5),
      labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black),
      onSelected: (val) {
        setState(() {
          if (status == "All") {
            // "All" clears others
            _statusFilters = {"All"};
          } else {
            // Toggle specific status
            if (_statusFilters.contains("All")) {
              _statusFilters.remove("All");
            }
            if (val) {
              _statusFilters.add(status);
            } else {
              _statusFilters.remove(status);
            }
            // If empty, revert to All
            if (_statusFilters.isEmpty) {
              _statusFilters.add("All");
            }
          }
        });
        setSheetState(() {});
      },
    );
  }

  Widget _statusChip(String status, Color color) {
    bool isSelected = _statusFilters.contains(status);
    return GestureDetector(
      onTap: () => setState(() {
        if (status == "All") {
          _statusFilters = {"All"};
        } else {
          if (_statusFilters.contains("All")) {
            _statusFilters.remove("All");
          }
          if (isSelected) {
            _statusFilters.remove(status);
          } else {
            _statusFilters.add(status);
          }
          if (_statusFilters.isEmpty) {
            _statusFilters.add("All");
          }
        }
      }),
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

    // Responsive Layout Check
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 800) {
          return _buildMobileList();
        }
        return _buildDesktopTable();
      },
    );
  }

  Widget _buildDesktopTable() {
    final visibleColumns = TableConfig.columns
        .where((col) => _visibleColumnKeys.contains(col.key))
        .toList();

    return Scrollbar(
      controller: _horizontalScrollController,
      thumbVisibility: true,
      trackVisibility: true,
      notificationPredicate: (ScrollNotification notification) =>
          notification.depth == 1,
      child: Scrollbar(
        controller: _verticalScrollController,
        thumbVisibility: true,
        trackVisibility: true,
        notificationPredicate: (ScrollNotification notification) =>
            notification.depth == 0,
        child: SingleChildScrollView(
          controller: _verticalScrollController,
          scrollDirection: Axis.vertical,
          child: SingleChildScrollView(
            controller: _horizontalScrollController,
            scrollDirection: Axis.horizontal,
            child: DataTable(
              showCheckboxColumn: _isSelectionMode,
              headingRowColor: MaterialStateProperty.all(
                const Color(0xFFE0E0E0),
              ),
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
                    double totalAmt =
                        double.tryParse(
                          cust.extraDetails['totalAmount']?.toString() ?? "0",
                        ) ??
                        0.0;
                    if (cust.status == "Pending" || totalAmt > 0) {
                      return Colors.red.withOpacity(0.2);
                    } else {
                      return Colors.green.withOpacity(0.1);
                    }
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
                      final result = await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => CustomerDetailPage(
                            customer: cust,
                            currentUser: widget.table,
                            onUpdate: () async {
                              setState(() {});
                            },
                            onDelete: (id) async {
                              await ApiService.deleteCustomer(id);
                              // Navigator logic handled by pop(true) result below
                            },
                          ),
                        ),
                      );
                      if (result == true) {
                        _loadData();
                      }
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
                            value = cust.primaryPhone;
                            break;
                          case 'address':
                            value = cust.address;
                            break;
                          case 'location':
                            value = cust.location;
                            break;
                          case 'postNo':
                            value = cust.postNo;
                            break;
                          case 'macAddress':
                            value = cust.macAddress;
                            break;
                          case 'signal':
                            value = cust.signal;
                            break;
                          case 'balance': // Now labeled as Old Balance
                            value = "\u20B9${cust.balance}";
                            break;
                          case 'rent':
                            value = "\u20B9${cust.rent}";
                            break;
                          case 'total':
                            value =
                                "\u20B9${cust.extraDetails['totalAmount']?.toString() ?? '0'}";
                            break;
                          case 'status':
                            value = cust.status;
                            break;
                          default:
                            value =
                                cust.extraDetails[col.key]?.toString() ?? "";
                        }
                      }

                      // UI POLISH: Show spinner if ID is being generated
                      if (col.key == 'id' &&
                          (cust.id.isEmpty || cust.id == "null")) {
                        return const DataCell(
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF3F51B5),
                            ),
                          ),
                        );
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
                              color: (cust.status == "Pending")
                                  ? Colors.red
                                  : Colors.green,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      }
                      return DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: TranslatableText(
                            value,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      );
                    }),
                    const DataCell(
                      Icon(Icons.chevron_right, color: Colors.grey),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileList() {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: _filteredCustomers.length,
      itemBuilder: (context, index) {
        final cust = _filteredCustomers[index];
        final isSelected = _selectedIds.contains(cust.id);

        Color cardColor = Colors.white;
        if (cust.status == "Pending") {
          cardColor = Colors.red.shade50;
        }

        return Card(
          elevation: 2,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
            side: isSelected
                ? const BorderSide(color: Color(0xFF3F51B5), width: 2)
                : BorderSide.none,
          ),
          color: cardColor,
          child: InkWell(
            onTap: () async {
              if (_isSelectionMode) {
                setState(() {
                  if (isSelected)
                    _selectedIds.remove(cust.id);
                  else
                    _selectedIds.add(cust.id);
                });
              } else {
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => CustomerDetailPage(
                      customer: cust,
                      currentUser: widget.table,
                      onUpdate: () async {
                        // Callback to refresh data if needed
                      },
                      onDelete: (id) async {
                        await ApiService.deleteCustomer(id);
                        Navigator.pop(context);
                        _loadData();
                      },
                    ),
                  ),
                );
                if (result == true) {
                  _loadData();
                }

                setState(() => _recalculateAllStatuses());
              }
            },
            borderRadius: BorderRadius.circular(15),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TranslatableText(
                        cust.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (cust.status == "Pending")
                              ? Colors.red
                              : Colors.green,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: TranslatableText(
                          cust.status,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.phone, size: 14, color: Colors.grey.shade600),
                      const SizedBox(width: 4),
                      Text(
                        cust.primaryPhone,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade800,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Icon(
                        Icons.location_on,
                        size: 14,
                        color: Colors.grey.shade600,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: TranslatableText(
                          cust.location,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade800,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "ID: ${cust.id}",
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade500,
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            "Old Bal: \u20B9${cust.balance} | Rent: \u20B9${cust.rent}",
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          Text(
                            "Total: \u20B9${cust.extraDetails['totalAmount']?.toString() ?? '0'}",
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color:
                                  (double.tryParse(
                                            cust.extraDetails['totalAmount']
                                                    ?.toString() ??
                                                '0',
                                          ) ??
                                          0.0) >
                                      0
                                  ? Colors.red
                                  : Colors.green,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
