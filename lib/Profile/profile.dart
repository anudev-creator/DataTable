import 'dart:math';

import 'package:datatable/Data/Data.dart';
import 'package:datatable/Data/TableslistData.dart';
import 'package:datatable/History/History.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/Services/BillingLogic.dart';
import 'package:datatable/Services/PdfService.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:flutter/material.dart';

const Color primaryBlue = Color(0xFF3F51B5);

class CustomerDetailPage extends StatefulWidget {
  final CustomerModel customer;
  final Function(String) onDelete;
  final Future<void> Function() onUpdate;
  final AdminItem currentUser;

  const CustomerDetailPage({
    super.key,
    required this.customer,
    required this.onDelete,
    required this.onUpdate,
    required this.currentUser,
  });

  @override
  State<CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends State<CustomerDetailPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  String? _paymentType;
  String? _selectedAmount;
  String _currentStatusDisplay = "Completed";
  double _totalBalanceDisplay = 0.0;
  final List<String> _amounts = ["100", "200", "400"];

  late AnimationController _animController;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _animController.forward();

    _refreshPageLogic();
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
      _refreshPageLogic();
    }
  }

  void _refreshPageLogic() {
    setState(() {
      BillingLogic.updateBills(widget.customer, DateTime.now());
      double totalDue = double.tryParse(widget.customer.balance) ?? 0.0;
      _totalBalanceDisplay = totalDue;
      _currentStatusDisplay = widget.customer.status;
      _determinePaymentDropdownOptions();
    });
  }

  void _determinePaymentDropdownOptions() {
    if (widget.customer.history.isEmpty) {
      _paymentType = "New Plan";
      _selectedAmount = "100";
      return;
    }

    try {
      final dueRecord = widget.customer.history.firstWhere(
        (e) => e['isDue'] == true,
      );
      _paymentType = "Pay Due: ${dueRecord['date']} (₹${dueRecord['amount']})";
      _selectedAmount = dueRecord['amount'].toString();
    } catch (e) {
      _paymentType = "New Plan";
      try {
        final lastPaid = widget.customer.history.lastWhere(
          (e) => e['status'] != 'Pending',
        );
        _selectedAmount = lastPaid['amount'].toString();
      } catch (e) {
        _selectedAmount = "100";
      }
    }
  }

  void _processRecharge() async {
    final String txnId = "TXN-${Random().nextInt(900000) + 100000}";
    final now = DateTime.now();
    String todayStr =
        "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

    setState(() {
      if (_paymentType != null && _paymentType!.startsWith("Pay Due")) {
        String targetDate = _paymentType!.split(": ")[1].split(" (")[0];
        int index = widget.customer.history.indexWhere(
          (e) => e['date'] == targetDate,
        );

        if (index != -1) {
          widget.customer.history[index]['status'] = txnId;
          widget.customer.history[index]['paid_on'] = todayStr;
          widget.customer.history[index]['isDue'] = false;
        }
      } else {
        widget.customer.history.add({
          'date': todayStr,
          'paid_on': todayStr,
          'amount': _selectedAmount,
          'plan': 'Standard',
          'status': txnId,
          'isDue': false,
        });
      }
      _refreshPageLogic();
    });

    try {
      await widget.onUpdate().timeout(
        const Duration(seconds: 2),
        onTimeout: () => "",
      );
    } catch (e) {
      print("Save warning: $e");
    }

    Future(() {
      ApiService.saveCustomer(widget.customer).catchError((e) {
        print("Background Push Failed: $e");
      });
    });

    _showSuccessPopup(txnId, todayStr);
  }

  void _showEditModal() {
    final nameCtrl = TextEditingController(text: widget.customer.name);
    final phoneCtrl = TextEditingController(text: widget.customer.phone);
    final addressCtrl = TextEditingController(text: widget.customer.address);

    String getDetail(String key) =>
        widget.customer.extraDetails[key]?.toString() ?? "";

    final postCtrl = TextEditingController(text: getDetail("Post No"));
    final workPhoneCtrl = TextEditingController(text: getDetail("Work Phone"));
    final macCtrl = TextEditingController(text: getDetail("Mac Address"));
    final signalCtrl = TextEditingController(text: getDetail("Signal"));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TranslatableText("Edit Customer Details"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _editField(nameCtrl, "Name"),
              _editField(postCtrl, "Post No"),
              _editField(phoneCtrl, "Mobile No", true),
              _editField(addressCtrl, "Address", false, 2),
              _editField(workPhoneCtrl, "Work Phone", true),
              _editField(macCtrl, "Mac Address"),
              _editField(signalCtrl, "Signal (dBm)"),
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
              setState(() {
                widget.customer.name = nameCtrl.text;
                widget.customer.phone = phoneCtrl.text;
                widget.customer.address = addressCtrl.text;
                widget.customer.extraDetails['Post No'] = postCtrl.text;
                widget.customer.extraDetails['Work Phone'] = workPhoneCtrl.text;
                widget.customer.extraDetails['Mac Address'] = macCtrl.text;
                widget.customer.extraDetails['Signal'] = signalCtrl.text;
              });
              widget.onUpdate();
              Navigator.pop(ctx);
            },
            child: const TranslatableText("Save Changes"),
          ),
        ],
      ),
    );
  }

  Widget _editField(
    TextEditingController c,
    String l, [
    bool num = false,
    int lines = 1,
  ]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      decoration: InputDecoration(label: TranslatableText(l)),
      keyboardType: num ? TextInputType.phone : TextInputType.text,
      maxLines: lines,
    ),
  );

  @override
  Widget build(BuildContext context) {
    List<String> options = ["New Plan"];
    var dueItems = widget.customer.history
        .where((e) => e['isDue'] == true)
        .toList();
    dueItems.sort(
      (a, b) => DateTime.parse(a['date']).compareTo(DateTime.parse(b['date'])),
    );

    for (var item in dueItems) {
      options.add("Pay Due: ${item['date']} (₹${item['amount']})");
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF0F2F5),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 220,
            floating: false,
            pinned: true,
            backgroundColor: primaryBlue,
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF3F51B5), Color(0xFF5C6BC0)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 50),
                    Hero(
                      tag: 'avatar_${widget.customer.id}',
                      child: CircleAvatar(
                        radius: 50,
                        backgroundColor: Colors.white,
                        child: CircleAvatar(
                          radius: 46,
                          backgroundColor: primaryBlue.withOpacity(0.1),
                          child: Text(
                            widget.customer.name.isNotEmpty
                                ? widget.customer.name[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                              color: primaryBlue,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      widget.customer.name,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      "ID: ${widget.customer.id}",
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.1),
                  end: Offset.zero,
                ).animate(_fadeAnim),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      _buildInfoCard(),
                      const SizedBox(height: 20),
                      _buildRechargeCard(options),
                      const SizedBox(height: 20),
                      _buildActions(context),
                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRechargeCard(List<String> options) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.06),
          blurRadius: 15,
          spreadRadius: 2,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: primaryBlue.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.payment, color: primaryBlue),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: TranslatableText(
                "Recharge / Pay Bill",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        // Dropdowns
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: options.contains(_paymentType)
                  ? _paymentType
                  : options.first,
              isExpanded: true,
              items: options.map((e) {
                bool isDue = e.startsWith("Pay Due");
                return DropdownMenuItem(
                  value: e,
                  child: TranslatableText(
                    e,
                    style: TextStyle(
                      color: isDue ? Colors.red : Colors.black87,
                      fontWeight: isDue ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                );
              }).toList(),
              onChanged: (v) {
                setState(() {
                  _paymentType = v;
                  if (v != null && v.startsWith("Pay Due")) {
                    String amt = v.split("₹")[1].split(")")[0];
                    _selectedAmount = amt;
                  }
                });
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: _paymentType == "New Plan"
                ? Colors.grey.shade50
                : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _amounts.contains(_selectedAmount)
                  ? _selectedAmount
                  : _amounts.first,
              isExpanded: true,
              items: _amounts
                  .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                  .toList(),
              onChanged: _paymentType == "New Plan"
                  ? (v) => setState(() => _selectedAmount = v)
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            onPressed: _processRecharge,
            icon: const Icon(Icons.credit_card, color: Colors.white),
            label: const TranslatableText(
              "MAKE PAYMENT",
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryBlue,
              elevation: 4,
              shadowColor: primaryBlue.withOpacity(0.4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildInfoCard() => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.06),
          blurRadius: 15,
          spreadRadius: 2,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          _infoRow("Status", _currentStatusDisplay, true),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(),
          ),
          _infoRow(
            "Total Due",
            "₹${_totalBalanceDisplay.toStringAsFixed(0)}",
            true,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(),
          ),
          _infoRow("Phone", widget.customer.phone),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(),
          ),
          _infoRow(
            "Post No",
            widget.customer.extraDetails['Post No']?.toString() ?? "-",
          ),
        ],
      ),
    ),
  );

  void _showSuccessPopup(String txnId, String dateStr) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(
              radius: 30,
              backgroundColor: Colors.green,
              child: Icon(Icons.check, color: Colors.white, size: 40),
            ),
            const SizedBox(height: 16),
            const TranslatableText(
              "Payment Successful!",
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            Text(
              "Transaction: $txnId\nDate: $dateStr\nAmount: ₹$_selectedAmount",
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      PdfService.generateAndPrintReceipt(
                        customer: widget.customer,
                        txnId: txnId,
                        date: dateStr,
                        amount: _selectedAmount ?? "0",
                      );
                    },
                    icon: const Icon(Icons.print),
                    label: const TranslatableText("Print"),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.done, color: Colors.white),
                    label: const TranslatableText(
                      "Done",
                      style: TextStyle(color: Colors.white),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryBlue,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActions(BuildContext ctx) => Row(
    children: [
      Expanded(
        child: _actionBtn(
          Icons.history,
          "History",
          Colors.orange,
          () => Navigator.push(
            ctx,
            MaterialPageRoute(
              builder: (c) => HistoryPage(customer: widget.customer),
            ),
          ),
        ),
      ),
      if (widget.currentUser.role == 'admin') ...[
        const SizedBox(width: 8),
        Expanded(
          child: _actionBtn(Icons.edit, "Edit", Colors.green, _showEditModal),
        ),
      ],
      const SizedBox(width: 8),
      Expanded(
        child: _actionBtn(
          Icons.info_outline,
          "Details",
          Colors.blue,
          () => _showFullDetails(ctx),
        ),
      ),
      if (widget.currentUser.role == 'admin') ...[
        const SizedBox(width: 8),
        Expanded(
          child: _actionBtn(
            Icons.delete_outline,
            "Delete",
            Colors.red,
            () => _confirmDelete(ctx),
          ),
        ),
      ],
    ],
  );

  Widget _infoRow(String l, String v, [bool s = false]) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TranslatableText(l, style: const TextStyle(color: Colors.grey)),
        TranslatableText(
          v,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color:
                s &&
                    (l == "Status" && v == "Pending" ||
                        l == "Total Due" && v != "₹0")
                ? Colors.red
                : Colors.black,
          ),
        ),
      ],
    ),
  );

  Widget _actionBtn(IconData i, String l, Color c, VoidCallback t) =>
      GestureDetector(
        onTap: t,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: c.withOpacity(0.08),
                child: Icon(i, color: c, size: 22),
              ),
              const SizedBox(height: 10),
              TranslatableText(
                l,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: Colors.grey.shade800,
                ),
              ),
            ],
          ),
        ),
      );

  void _showFullDetails(BuildContext ctx) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (c) => DraggableScrollableSheet(
        initialChildSize: 0.75,
        builder: (context, scrollController) {
          return Container(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const TranslatableText(
                  "Full Details",
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: primaryBlue,
                  ),
                ),
                const Divider(height: 30),
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    children: [
                      _tile(Icons.person, "Name", widget.customer.name),
                      _tile(Icons.badge, "ID", widget.customer.id),
                      _tile(Icons.phone, "Phone", widget.customer.phone),
                      _tile(
                        Icons.location_on,
                        "Address",
                        widget.customer.address,
                      ),
                      ...widget.customer.extraDetails.entries.map(
                        (e) => _tile(
                          Icons.info_outline,
                          e.key,
                          e.value.toString(),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(c),
                    child: const TranslatableText("Close"),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tile(IconData i, String l, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Icon(i, color: Colors.grey),
        const SizedBox(width: 15),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TranslatableText(
                l,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              TranslatableText(
                v,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  void _confirmDelete(BuildContext ctx) {
    final p = TextEditingController();
    showDialog(
      context: ctx,
      builder: (c) => AlertDialog(
        title: const TranslatableText("Confirm Delete"),
        content: TextField(
          controller: p,
          obscureText: true,
          decoration: const InputDecoration(
            label: TranslatableText("Admin Password"),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const TranslatableText("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              if (p.text == widget.currentUser.password) {
                widget.onDelete(widget.customer.id);
                Navigator.pop(c); // Close Dialog
                Navigator.pop(ctx); // Close Page
              } else {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text("Incorrect Password")),
                );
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
}
