import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:datatable/Home/Home.dart';

// Global theme color
const Color primaryBlue = Color(0xFF3F51B5);

class TableDetailPage extends StatefulWidget {
  final AdminItem table;
  const TableDetailPage({super.key, required this.table});

  @override
  State<TableDetailPage> createState() => _TableDetailPageState();
}

class _TableDetailPageState extends State<TableDetailPage> {
  final _storage = const FlutterSecureStorage();
  List<Map<String, dynamic>> _customers = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadCustomerData();
  }

  /// Loads data under specific table ID and "basic_info" key
  Future<void> _loadCustomerData() async {
    String storageKey = "${widget.table.id}_basic_info";
    try {
      String? data = await _storage.read(key: storageKey);
      if (data != null) {
        setState(() {
          _customers = List<Map<String, dynamic>>.from(json.decode(data));
        });
      }
    } catch (e) {
      debugPrint("Storage Error: $e");
    }
    setState(() => _isLoading = false);
  }

  /// Saves data to flutter_secure_storage
  Future<void> _saveCustomerData() async {
    String storageKey = "${widget.table.id}_basic_info";
    await _storage.write(key: storageKey, value: json.encode(_customers));
  }

  /// Adds a new row/customer to the specific table with default "Completed" status
  void _addCustomer(String name, String phone, String address) {
    setState(() {
      _customers.add({
        "id": (101 + _customers.length).toString(),
        "name": name,
        "balance": "0",
        "phone": phone,
        "address": address,
        "status": "Completed", // Default status
      });
    });
    _saveCustomerData();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: primaryBlue,
      appBar: AppBar(
        backgroundColor: primaryBlue,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          widget.table.englishName,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Column(
        children: [
          // Header: Search only
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const TextField(
                decoration: InputDecoration(
                  hintText: "Search Name...",
                  prefixIcon: Icon(Icons.search, color: primaryBlue),
                  border: InputBorder.none,
                ),
              ),
            ),
          ),

          // Main Content Area
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Color(0xFFF5F7FB),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30),
                  topRight: Radius.circular(30),
                ),
              ),
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 24, 16, 80),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(15),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.05),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(15),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8.0,
                                ),
                                child: DataTable(
                                  showCheckboxColumn: false,
                                  headingRowColor: MaterialStateProperty.all(
                                    const Color(0xFFE8EAF6),
                                  ),
                                  columns: const [
                                    DataColumn(
                                      label: Text(
                                        'ID',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DataColumn(
                                      label: Text(
                                        'Name',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DataColumn(
                                      label: Text(
                                        'Balance',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DataColumn(
                                      label: Text(
                                        'Phone',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DataColumn(
                                      label: Text(
                                        'Address',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DataColumn(
                                      label: Text(
                                        'Status',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DataColumn(label: Text('')),
                                  ],
                                  rows: _customers.map((cust) {
                                    return DataRow(
                                      onSelectChanged: (val) {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                CustomerDetailPage(data: cust),
                                          ),
                                        );
                                      },
                                      color: MaterialStateProperty.all(
                                        _getStatusBg(cust['status']),
                                      ),
                                      cells: [
                                        DataCell(Text(cust['id'])),
                                        DataCell(Text(cust['name'])),
                                        DataCell(Text(cust['balance'])),
                                        DataCell(Text(cust['phone'])),
                                        DataCell(Text(cust['address'])),
                                        DataCell(
                                          Text(
                                            cust['status'],
                                            style: TextStyle(
                                              color: _getStatusTextColor(
                                                cust['status'],
                                              ),
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        const DataCell(
                                          Icon(
                                            Icons.chevron_right,
                                            size: 18,
                                            color: primaryBlue,
                                          ),
                                        ),
                                      ],
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: primaryBlue,
        onPressed: () => _showAddCustomerModal(context),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text("Add User", style: TextStyle(color: Colors.white)),
      ),
    );
  }

  Color _getStatusBg(String status) {
    if (status == "Completed") return Colors.green.withOpacity(0.05);
    if (status == "Pendding") return Colors.orange.withOpacity(0.05);
    return Colors.grey.withOpacity(0.05);
  }

  Color _getStatusTextColor(String status) {
    if (status == "Completed") return Colors.green;
    if (status == "Pendding") return Colors.orange;
    return Colors.black;
  }

  void _showAddCustomerModal(BuildContext context) {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addrCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text("Add New Customer"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: "Name"),
            ),
            TextField(
              controller: phoneCtrl,
              decoration: const InputDecoration(labelText: "Phone"),
            ),
            TextField(
              controller: addrCtrl,
              decoration: const InputDecoration(labelText: "Address"),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: primaryBlue),
            onPressed: () {
              if (nameCtrl.text.isNotEmpty) {
                _addCustomer(nameCtrl.text, phoneCtrl.text, addrCtrl.text);
                Navigator.pop(context);
              }
            },
            child: const Text("Add", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

class CustomerDetailPage extends StatelessWidget {
  final Map<String, dynamic> data;
  const CustomerDetailPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: primaryBlue,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(data['name'], style: const TextStyle(color: Colors.white)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "ID: ${data['id']}",
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(
              "Phone: ${data['phone']}",
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 10),
            Text(
              "Address: ${data['address']}",
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 10),
            Text(
              "Status: ${data['status']}",
              style: TextStyle(
                fontSize: 18,
                color: data['status'] == "Completed"
                    ? Colors.green
                    : Colors.orange,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
