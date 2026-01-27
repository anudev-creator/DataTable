import 'dart:math';

import 'package:datatable/Data/Data.dart';
import 'package:datatable/Data/TableslistData.dart';
import 'package:datatable/History/History.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/Services/BillingLogic.dart';
import 'package:datatable/Services/PdfService.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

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
  // final List<String> _amounts = ["100", "200", "400"];

  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  final TextEditingController _customAmountCtrl =
      TextEditingController(); // Added controller
  bool _isProcessing = false; // Prevent double payment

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
    _customAmountCtrl.dispose();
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

  List<String> _paymentOptions = ["New Plan"];

  void _determinePaymentDropdownOptions() {
    _paymentOptions = ["New Plan"];

    // 1. Balance Payment Option
    if (_totalBalanceDisplay > 0) {
      _paymentOptions.add(
        "Balance Payment: (₹${_totalBalanceDisplay.toStringAsFixed(0)})",
      );
    }

    // 2. Latest Pending Bill Option
    // Logic: Show "Pay Due" ONLY if the absolute latest entry in history is overdue.
    // We do not want to show "Pay Due" for older backlogs if the current cycle is clear.

    if (widget.customer.history.isNotEmpty) {
      // Create a sorted copy of history to find the absolute latest active event
      // We must exclude "Upcoming" bills (Pending but NOT Due) because they block the current due bill.
      var activeHistory = widget.customer.history.where((e) {
        // Keep if it is Due (Current/Past Pending) OR if it is Paid (Past)
        // Exclude if it is Future Pending (isDue == false && status == Pending)
        return e['isDue'] == true || e['status'] != 'Pending';
      }).toList();

      activeHistory.sort(
        (a, b) =>
            DateTime.parse(b['date']).compareTo(DateTime.parse(a['date'])),
      );

      if (activeHistory.isNotEmpty) {
        var absoluteLatest = activeHistory.first;

        if (absoluteLatest['isDue'] == true) {
          _paymentOptions.add(
            "Pay Due: ${absoluteLatest['date']} (₹${absoluteLatest['amount']})",
          );
        }
      }
    }

    // Set initial selection logic
    if (_paymentType == null || !_paymentOptions.contains(_paymentType)) {
      // Default priority: Pay Due -> Balance Payment -> New Plan
      if (_paymentOptions.any((e) => e.startsWith("Pay Due"))) {
        _paymentType = _paymentOptions.firstWhere(
          (e) => e.startsWith("Pay Due"),
        );
      } else if (_paymentOptions.any((e) => e.startsWith("Balance Payment"))) {
        _paymentType = _paymentOptions.firstWhere(
          (e) => e.startsWith("Balance Payment"),
        );
      } else {
        _paymentType = "New Plan";
      }
    }

    _updateSelectedAmount();
  }

  void _updateSelectedAmount() {
    if (_paymentType == null) return;

    if (_paymentType!.startsWith("Pay Due")) {
      try {
        final dueRecord = widget.customer.history.firstWhere(
          (e) => e['isDue'] == true && _paymentType!.contains(e['date']),
          orElse: () => {},
        );
        if (dueRecord.isNotEmpty) {
          _selectedAmount = dueRecord['amount'].toString();
        }
      } catch (e) {
        _selectedAmount = "100";
      }
    } else if (_paymentType!.startsWith("Balance Payment")) {
      _selectedAmount = "";
      _customAmountCtrl.text = ""; // Start empty as requested
    } else if (_paymentType == "New Plan") {
      // Keep existing logic or default
      _selectedAmount = "";
      _customAmountCtrl.text = "";
    }
  }

  void _processRecharge() async {
    if (_isProcessing) return;

    // Capture the amount for confirmation
    String finalAmount = _selectedAmount ?? "0";
    if (_paymentType != null &&
        (_paymentType!.startsWith("Balance Payment") ||
            _paymentType == "New Plan")) {
      double val = double.tryParse(_customAmountCtrl.text) ?? 0.0;
      finalAmount = val.toStringAsFixed(0);
    }

    if ((double.tryParse(finalAmount) ?? 0) < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: TranslatableText("Amount must be at least ₹1"),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    bool? confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const TranslatableText("Confirm Payment"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const TranslatableText("Are you sure you want to recharge?"),
            const SizedBox(height: 10),
            Text(
              "Amount: ₹$finalAmount",
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const TranslatableText("Cancel"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const TranslatableText("Confirm"),
          ),
        ],
      ),
    );

    if (confirm == true) {
      _executeRecharge();
    }
  }

  void _executeRecharge() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    final String txnId = "TXN-${Random().nextInt(900000) + 100000}";
    final now = DateTime.now();
    String todayStr =
        "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

    // Capture the amount strictly before any resets
    String finalAmount = _selectedAmount ?? "0";
    if (_paymentType != null &&
        (_paymentType!.startsWith("Balance Payment") ||
            _paymentType == "New Plan")) {
      double val = double.tryParse(_customAmountCtrl.text) ?? 0.0;
      finalAmount = val.toStringAsFixed(0);
    }

    setState(() {
      if (_paymentType != null && _paymentType!.startsWith("Balance Payment")) {
        // Decoupled Balance Payment Logic
        // Just add a new entry. BillingLogic will handle the subtraction.
        widget.customer.history.add({
          'date': todayStr,
          'paid_on': todayStr,
          'amount': finalAmount,
          'plan': 'Balance', // Special flag
          'status': txnId,
          'isDue': false,
        });

        // We do NOT clear due items anymore. They remain as "Due" in history,
        // but the balance calculation will subtract this payment from the total.
      } else if (_paymentType != null && _paymentType!.startsWith("Pay Due")) {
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
        // Standard / New Plan addition
        widget.customer.history.add({
          'date': todayStr,
          'paid_on': todayStr,
          'amount': finalAmount,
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

    if (mounted) {
      setState(() => _isProcessing = false);
      _showSuccessPopup(txnId, todayStr, finalAmount);
    }
  }

  void _showEditModal() {
    final nameCtrl = TextEditingController(text: widget.customer.name);
    final addressCtrl = TextEditingController(text: widget.customer.address);
    final locationCtrl = TextEditingController(text: widget.customer.location);
    final postCtrl = TextEditingController(text: widget.customer.postNo);
    final macCtrl = TextEditingController(text: widget.customer.macAddress);
    final signalCtrl = TextEditingController(text: widget.customer.signal);

    List<TextEditingController> phoneCtrls = widget.customer.phones.isNotEmpty
        ? widget.customer.phones
              .map((p) => TextEditingController(text: p))
              .toList()
        : [TextEditingController()];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setStateModal) {
          return AlertDialog(
            title: const TranslatableText("Edit Customer Details"),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _editField(nameCtrl, "Name"),
                  _editField(postCtrl, "Post No"),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      "Phones:",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  ...phoneCtrls.asMap().entries.map((entry) {
                    int idx = entry.key;
                    var ctrl = entry.value;
                    return Row(
                      children: [
                        Expanded(
                          child: _editField(ctrl, "Phone ${idx + 1}", true),
                        ),
                        if (phoneCtrls.length > 1)
                          IconButton(
                            icon: const Icon(
                              Icons.remove_circle,
                              color: Colors.red,
                            ),
                            onPressed: () {
                              setStateModal(() => phoneCtrls.removeAt(idx));
                            },
                          ),
                      ],
                    );
                  }).toList(),
                  TextButton.icon(
                    onPressed: () {
                      setStateModal(
                        () => phoneCtrls.add(TextEditingController()),
                      );
                    },
                    icon: const Icon(Icons.add),
                    label: const Text("Add Phone"),
                  ),
                  _editField(addressCtrl, "Address", false, 2),
                  _editField(locationCtrl, "Location"),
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
                    widget.customer.phones = phoneCtrls
                        .map((c) => c.text.trim())
                        .where((t) => t.isNotEmpty)
                        .toList();
                    widget.customer.address = addressCtrl.text;
                    widget.customer.location = locationCtrl.text;
                    widget.customer.postNo = postCtrl.text;
                    widget.customer.macAddress = macCtrl.text;
                    widget.customer.signal = signalCtrl.text;
                  });
                  widget.onUpdate();
                  Navigator.pop(ctx);
                },
                child: const TranslatableText("Save Changes"),
              ),
            ],
          );
        },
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
      inputFormatters: num ? [FilteringTextInputFormatter.digitsOnly] : [],
      maxLines: lines,
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Options are already determined in _refreshPageLogic -> _determinePaymentDropdownOptions
    List<String> options = _paymentOptions;

    return Scaffold(
      backgroundColor: const Color(0xFFF0F2F5),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 220,
            floating: false,
            pinned: true,
            backgroundColor: primaryBlue,
            actions: [
              IconButton(
                icon: const Icon(Icons.print, color: Colors.white),
                onPressed: () =>
                    PdfService.generateCustomerHistory(widget.customer),
                tooltip: "Print History",
              ),
            ],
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
                  _updateSelectedAmount();
                });
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.grey.shade50, // Simplified color logic
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child:
              _paymentType != null &&
                  (_paymentType!.startsWith("Balance Payment") ||
                      _paymentType == "New Plan")
              ? TextField(
                  controller: _customAmountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: "Enter Amount",
                    prefixText: "₹ ",
                    prefixStyle: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onChanged: (v) {
                    _selectedAmount = v;
                  },
                )
              : Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    "Amount: ₹${_selectedAmount ?? '0'}",
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            onPressed: _isProcessing ? null : _processRecharge,
            icon: _isProcessing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.credit_card, color: Colors.white),
            label: _isProcessing
                ? const Text("Processing...")
                : const TranslatableText(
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
          ...widget.customer.phones.asMap().entries.map(
            (e) => _phoneRow("Phone ${e.key + 1}", e.value),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(),
          ),
          _infoRow("Location", widget.customer.location),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(),
          ),
          _infoRow("Post No", widget.customer.postNo),
        ],
      ),
    ),
  );

  void _showSuccessPopup(String txnId, String dateStr, String amount) {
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
              "Transaction: $txnId\nDate: $dateStr\nAmount: ₹$amount",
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
                        amount: amount,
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

  void _launchPhone(String phone) async {
    final Uri launchUri = Uri(scheme: 'tel', path: phone);
    try {
      if (!await launchUrl(launchUri)) {
        throw 'Could not launch $launchUri';
      }
    } catch (e) {
      debugPrint("Error launching phone: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open dialer: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _phoneRow(String l, String v) {
    if (v.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: () => _launchPhone(v),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.green.withOpacity(0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.green.shade100),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.phone, size: 16, color: Colors.green),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TranslatableText(
                    l,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  Text(
                    v,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Colors.black87,
                      fontFamily: 'Roboto', // Improved font feel
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const Icon(Icons.arrow_forward_ios, size: 12, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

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
                      ...widget.customer.phones.asMap().entries.map(
                        (e) => _phoneRow("Phone ${e.key + 1}", e.value),
                      ),
                      _tile(
                        Icons.location_city,
                        "Location",
                        widget.customer.location,
                      ),
                      _tile(
                        Icons.local_post_office,
                        "Post No",
                        widget.customer.postNo,
                      ),
                      _tile(
                        Icons.signal_cellular_alt,
                        "Signal",
                        widget.customer.signal,
                      ),
                      _tile(
                        Icons.router,
                        "Mac Address",
                        widget.customer.macAddress,
                      ),
                      _tile(
                        Icons.location_on,
                        "Address",
                        widget.customer.address,
                      ),
                      _tile(
                        Icons.attach_money,
                        "Balance",
                        "₹${widget.customer.balance}",
                      ),
                      _tile(Icons.info, "Status", widget.customer.status),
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
