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
  bool _isDeleting = false; // Prevent double delete & show overlay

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

  List<String> _paymentOptions = [];

  void _determinePaymentDropdownOptions() {
    _paymentOptions = [];

    // 1. Add Balance/Credit
    _paymentOptions.add("Add Balance (Credit)");

    // 2. Add Charge/Debit
    _paymentOptions.add("Add Charge (Debit)");

    // 3. Latest Pending Bill Option
    if (widget.customer.history.isNotEmpty) {
      // Create a sorted copy of history to find the absolute latest active event
      var activeHistory = widget.customer.history.where((e) {
        return e['isDue'] == true || e['status'] != 'Pending';
      }).toList();

      activeHistory.sort(
        (a, b) =>
            DateTime.parse(b['date']).compareTo(DateTime.parse(a['date'])),
      );

      // Find absolute latest *DUE* bill, ignoring newer payments/credits
      var latestDueBill = activeHistory.firstWhere(
        (e) => e['isDue'] == true,
        orElse: () => {},
      );

      if (latestDueBill.isNotEmpty) {
        var absoluteLatest = latestDueBill;

        if (absoluteLatest['isDue'] == true) {
          final billDate = DateTime.parse(absoluteLatest['date']);
          final now = DateTime.now();
          // Filter: Show only if it is the current month's bill
          if (billDate.year == now.year && billDate.month == now.month) {
            _paymentOptions.add(
              "Pay Due: ${absoluteLatest['date']} (\u20B9${absoluteLatest['amount']})",
            );
          }
        }
      }
    }

    // Set initial selection logic
    if (_paymentType == null || !_paymentOptions.contains(_paymentType)) {
      // Priority: Pay Due -> Add Balance
      if (_paymentOptions.any((e) => e.startsWith("Pay Due"))) {
        _paymentType = _paymentOptions.firstWhere(
          (e) => e.startsWith("Pay Due"),
        );
      } else {
        _paymentType =
            _paymentOptions.first; // Default to first available (Add Balance)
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
    } else if (_paymentType!.startsWith("Add Balance (Credit)") ||
        _paymentType!.startsWith("Add Charge (Debit)")) {
      _selectedAmount = "";
      _customAmountCtrl.text = ""; // Start empty as requested
    } else if (_paymentType == "New Plan") {
      // Default to Rent amount
      _selectedAmount = widget.customer.rent;
      _customAmountCtrl.text = widget.customer.rent;
    }
  }

  void _processRecharge() async {
    if (_isProcessing) return;

    // Capture the amount for confirmation
    String finalAmount = _selectedAmount ?? "0";
    if (_paymentType != null &&
        (_paymentType!.startsWith("Add Balance (Credit)") ||
            _paymentType!.startsWith("Add Charge (Debit)") ||
            _paymentType == "New Plan")) {
      double val = double.tryParse(_customAmountCtrl.text) ?? 0.0;
      finalAmount = val.toStringAsFixed(0);
    }

    double amountVal = double.tryParse(finalAmount) ?? 0;

    if (amountVal < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: TranslatableText("Amount must be at least \u20B91"),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    // VALIDATION: Prevent Overpayment (Payment > Balance)
    // Only applies to Credit/Payment, not Debit/Charges
    if (_paymentType != null &&
        (_paymentType!.startsWith("Add Balance (Credit)") ||
            _paymentType!.startsWith("Pay Due"))) {
      double currentBalance = double.tryParse(widget.customer.balance) ?? 0.0;

      // If balance is negative (User has credit), they shouldn't be paying more?
      // Usually positive balance = Debt.
      // If Debt is 300, Payment 301 is blocked.

      if (amountVal > currentBalance) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "Payment amount (\u20B9$finalAmount) cannot exceed Total Due (\u20B9$currentBalance)",
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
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
              "Amount: \u20B9$finalAmount",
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
        (_paymentType!.startsWith("Add Balance (Credit)") ||
            _paymentType!.startsWith("Add Charge (Debit)"))) {
      double val = double.tryParse(_customAmountCtrl.text) ?? 0.0;
      finalAmount = val.toStringAsFixed(0);
    }

    // Capture Snapshot BEFORE modifying state
    final oldCustomer = widget.customer.copy();

    setState(() {
      if (_paymentType != null &&
          _paymentType!.startsWith("Add Balance (Credit)")) {
        // Decoupled Balance Payment Logic
        // Just add a new entry. BillingLogic will handle the subtraction.
        widget.customer.history.add({
          'date': todayStr,
          'paid_on': todayStr,
          'amount': finalAmount,
          'plan': 'Balance', // Special flag
          'status': txnId,
          'particulars': 'Manual Bill',
          'isDue': false,
        });

        // We do NOT clear due items anymore. They remain as "Due" in history,
        // but the balance calculation will subtract this payment from the total.
      } else if (_paymentType != null &&
          _paymentType!.startsWith("Add Charge (Debit)")) {
        // Debit (Charge): Increases Balance. Stored as NEGATIVE.
        widget.customer.history.add({
          'date': todayStr,
          'paid_on': todayStr,
          'amount': "-$finalAmount",
          'plan': 'Balance',
          'status': txnId,
          'particulars': 'Manual Bill',
          'isDue': false,
        });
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
      }
      _refreshPageLogic();
    });

    // Show Loading Indicator
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Saving Transaction..."),
          duration: Duration(seconds: 2),
        ),
      );
    }

    try {
      // 1. Sync Validity Check (Optional but good) - Save to Server
      await ApiService.saveCustomer(
        widget.customer,
        oldCustomer: oldCustomer, // Enable Client-Side Diff check
      );

      // 2. Update Parent UI in Background (Don't await for UI feedback)
      widget.onUpdate();

      if (mounted) {
        setState(() => _isProcessing = false);
        _showSuccessPopup(txnId, todayStr, finalAmount);
      }
    } catch (e) {
      print("Save Failed: $e");
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Save Failed: $e"),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showEditModal() {
    final nameCtrl = TextEditingController(text: widget.customer.name);
    final addressCtrl = TextEditingController(text: widget.customer.address);
    final locationCtrl = TextEditingController(text: widget.customer.location);
    final postCtrl = TextEditingController(text: widget.customer.postNo);
    final macCtrl = TextEditingController(text: widget.customer.macAddress);
    final signalCtrl = TextEditingController(text: widget.customer.signal);
    final rentCtrl = TextEditingController(text: widget.customer.rent);
    int tempRechargeDay = widget.customer.rechargeDay;
    // --- CHANGE 1: Use Controller for Rent Period ---
    final rentPeriodCtrl = TextEditingController(
      text: widget.customer.rentPeriod.toString(),
    );
    bool isHold = widget.customer.status == 'Hold';

    // Check Provider
    final isCable = ApiService.currentProvider.name == 'Cable';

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
                  _editField(rentCtrl, "Rent Amount", true),

                  // CONDITIONAL UI: Recharge Day OR Rent Period
                  if (isCable)
                    DropdownButtonFormField<int>(
                      value: tempRechargeDay,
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
                          setStateModal(() => tempRechargeDay = val);
                        }
                      },
                    )
                  else
                    // --- CHANGE 2: Text Field for Rent Period ---
                    _editField(
                      rentPeriodCtrl,
                      "Rent Period (Months)",
                      true,
                    ), // Numeric input

                  const SizedBox(height: 10),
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
                  const Divider(),
                  SwitchListTile(
                    title: const Text("Hold Account (Freeze Auto-Bill)"),
                    subtitle: const Text("Stops monthly rent generation"),
                    value: isHold,
                    activeColor: Colors.red,
                    onChanged: (val) {
                      setStateModal(() => isHold = val);
                    },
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
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(120, 36),
                ),
                child: const TranslatableText("Save Changes"),
                onPressed: () async {
                  print("DEBUG: Save Button Pressed");
                  // 0. Capture Snapshot BEFORE applying ANY changes locally
                  final oldCustomer = widget.customer.copy();

                  // Check for Rent Change Logic BEFORE setState updates the model
                  bool rentChanged = rentCtrl.text != widget.customer.rent;
                  String currentPeriodStr = widget.customer.rentPeriod
                      .toString();
                  bool periodChanged = rentPeriodCtrl.text != currentPeriodStr;

                  // --- RESTORED BUSINESS LOGIC START ---
                  try {
                    if (rentChanged || periodChanged) {
                      // Rent or Period has changed.
                      // 1. Capture Past Dues (at OLD Rent rate using CURRENT model state)
                      final DateTime now = DateTime.now();
                      final DateTime todayDate = DateTime(
                        now.year,
                        now.month,
                        now.day,
                      );
                      String todayStr =
                          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

                      // List to hold new debit entries so we don't modify list while iterating (though map is safe)
                      List<Map<String, dynamic>> pastDueEntries = [];

                      for (var item in widget.customer.history) {
                        if (item['status'] == 'Pending' &&
                            item['isDue'] == true) {
                          try {
                            DateTime itemDate = DateTime.parse(item['date']);
                            // Only save if it's strictly in the past (before today)
                            if (itemDate.isBefore(todayDate)) {
                              pastDueEntries.add({
                                'date':
                                    item['date'], // Keep original due date for history sorting
                                'paid_on':
                                    todayStr, // Transaction happened today
                                'amount': "-${item['amount']}", // Debit
                                'plan': 'Balance',
                                'status': 'Old Rent Due', // Descriptive status
                                'particulars':
                                    'Automated Bill', // Explicitly set to avoid "Manual Bill" default
                                'isDue': false,
                              });
                            }
                          } catch (e) {
                            /* ignore */
                          }
                        }
                      }

                      // 2. Add all detailed entries to history
                      widget.customer.history.addAll(pastDueEntries);

                      // 3. Force Update Rent Start Date to Today (Effective Date of New Rent)
                      String newStartDate =
                          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
                      widget.customer.rentStartDate = newStartDate;
                      widget.customer.extraDetails['rentStartDate'] =
                          newStartDate;
                    }

                    // Update Status based on Hold Toggle
                    if (isHold && widget.customer.status != 'Hold') {
                      // Transitioning TO Hold: Preserve Pending Bills as Static Debt
                      final now = DateTime.now();
                      String todayStr =
                          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
                      List<Map<String, dynamic>> preservedDebts = [];
                      for (var item in widget.customer.history) {
                        if (item['status'] == 'Pending' &&
                            item['isDue'] == true) {
                          preservedDebts.add({
                            'date': item['date'],
                            'paid_on': todayStr,
                            'amount': "-${item['amount']}", // Negative for Debt
                            'plan': 'Balance',
                            'status': 'Old Rent Due', // Descriptive status
                            'particulars':
                                'Automated Bill', // Explicitly set to avoid "Manual Bill" default
                            'isDue': false,
                          });
                        }
                      }
                      widget.customer.history.addAll(preservedDebts);
                    }

                    if (isHold) {
                      widget.customer.status = 'Hold';
                    } else if (widget.customer.status == 'Hold') {
                      // Un-holding: Reset Rent Start Date to Today
                      final now = DateTime.now();
                      String newStart =
                          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
                      widget.customer.rentStartDate = newStart;
                      widget.customer.extraDetails['rentStartDate'] = newStart;

                      // If Un-holding, reset to standard status logic
                      double bal =
                          double.tryParse(widget.customer.balance) ?? 0.0;
                      widget.customer.status = bal > 0
                          ? "Pending"
                          : "Completed";
                    }

                    widget.customer.name = nameCtrl.text;
                  } catch (e) {
                    print("Error in pre-save logic: $e");
                  }
                  // --- RESTORED BUSINESS LOGIC END ---

                  // Update Model Logic ... (Existing Logic kept via setStateModal) ...
                  // We need to ensure setStateModal doesn't crash
                  try {
                    setStateModal(() {
                      // Check for changes BEFORE updating the customer object
                      bool rentChanged = rentCtrl.text != widget.customer.rent;
                      int newRentPeriod =
                          int.tryParse(rentPeriodCtrl.text) ?? 1;
                      bool periodChanged =
                          newRentPeriod != widget.customer.rentPeriod;

                      if (rentChanged || (periodChanged && !isCable)) {
                        final now = DateTime.now();
                        String todayStr =
                            "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
                        widget.customer.rentStartDate = todayStr;
                        widget.customer.extraDetails['rentStartDate'] =
                            todayStr;
                      }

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
                      widget.customer.rent = rentCtrl.text;
                      widget.customer.rechargeDay = tempRechargeDay;
                      widget.customer.rentPeriod = newRentPeriod;

                      widget.customer.extraDetails['rent'] = rentCtrl.text;

                      if (isCable) {
                        widget.customer.extraDetails['rechargeDay'] =
                            tempRechargeDay;
                        widget.customer.extraDetails.remove('rentPeriod');
                      } else {
                        widget.customer.extraDetails['rentPeriod'] =
                            widget.customer.rentPeriod;
                        widget.customer.extraDetails.remove('rechargeDay');
                      }
                      if (widget.customer.rentStartDate.isEmpty &&
                          rentCtrl.text.isNotEmpty &&
                          rentCtrl.text != "0") {
                        final now = DateTime.now();
                        widget.customer.rentStartDate =
                            "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
                        widget.customer.extraDetails['rentStartDate'] =
                            widget.customer.rentStartDate;
                      }
                      _refreshPageLogic();
                    });
                  } catch (e, stack) {
                    print("ERROR in setStateModal: $e\n$stack");
                    return; // Stop if model update fails
                  }

                  // Show non-blocking indicator
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text("Saving Changes..."),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  }

                  try {
                    print("DEBUG: Calling ApiService.saveCustomer");
                    await ApiService.saveCustomer(
                      widget.customer,
                      oldCustomer: oldCustomer, // Enable Client-Side Diff
                    );
                    print("DEBUG: ApiService.saveCustomer returned");

                    // Success! Update Parent UI and Navigate Back
                    print("DEBUG: Calling widget.onUpdate");
                    await widget.onUpdate();
                    print("DEBUG: widget.onUpdate returned");

                    if (context.mounted) {
                      print("DEBUG: Popping Dialog");
                      Navigator.of(ctx).pop(); // Pop Modal using ctx
                    }
                  } catch (e) {
                    print("ERROR during Save: $e");
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text("Save Failed: $e"),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                  print("DEBUG: End of Save Handler");
                },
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
      body: Stack(
        children: [
          CustomScrollView(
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
          if (_isDeleting)
            Container(
              color: Colors.black54,
              child: const Center(
                child: CircularProgressIndicator(color: Colors.white),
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
                  (_paymentType!.startsWith("Add Balance (Credit)") ||
                      _paymentType!.startsWith("Add Charge (Debit)") ||
                      _paymentType == "New Plan")
              ? TextField(
                  controller: _customAmountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: "Enter Amount",
                    prefixText: "\u20B9 ",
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
                    "Amount: \u20B9${_selectedAmount ?? '0'}",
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
            "\u20B9${_totalBalanceDisplay.toStringAsFixed(0)}",
            true,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(),
          ),
          _infoRow("Rent Amount", "\u20B9${widget.customer.rent}"),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(),
          ),
          // CONDITIONAL INFO ROW
          if (ApiService.currentProvider.name == 'Cable')
            _infoRow(
              "Recharge Day",
              "${widget.customer.rechargeDay} of every month",
            )
          else
            _infoRow("Rent Period", "${widget.customer.rentPeriod} Month(s)"),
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
              "Transaction: $txnId\nDate: $dateStr\nAmount: \u20B9$amount",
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

  Widget _infoRow(String l, String v, [bool s = false]) {
    Color valColor = Colors.black;
    if (s) {
      if (l == "Status") {
        if (v == "Pending")
          valColor = Colors.red;
        else if (v == "Hold")
          valColor = Colors.blueGrey;
        else
          valColor = Colors.black; // Completed
      } else if (l == "Total Due" && v != "\u20B90") {
        valColor = Colors.red;
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TranslatableText(l, style: const TextStyle(color: Colors.grey)),
          TranslatableText(
            v,
            style: TextStyle(fontWeight: FontWeight.bold, color: valColor),
          ),
        ],
      ),
    );
  }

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
                        "\u20B9${widget.customer.balance}",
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
      context: context, // Use State context
      builder: (passwordDialogCtx) => AlertDialog(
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
            onPressed: () => Navigator.pop(passwordDialogCtx),
            child: const TranslatableText("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              if (p.text == widget.currentUser.password) {
                // 1. Hide Keyboard First to prevent layout jumps/black screen
                FocusScope.of(context).unfocus();

                // 2. Close Password Dialog
                Navigator.pop(passwordDialogCtx);

                // 3. Small delay to let keyboard animate out
                await Future.delayed(const Duration(milliseconds: 300));

                // 4. Set Loading State (Overlay appears)
                setState(() => _isDeleting = true);

                try {
                  // 5. Perform Delete Async
                  await widget.onDelete(widget.customer.id);

                  // 6. Artificial delay to ensure UI is stable and user sees feedback
                  await Future.delayed(const Duration(milliseconds: 500));

                  // 7. Close Profile Page with Success
                  if (mounted) {
                    Navigator.pop(context, true);
                  }
                } catch (e) {
                  // Error Handling
                  if (mounted) {
                    setState(() => _isDeleting = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text("Delete Failed: $e"),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                }
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Incorrect Password"),
                    backgroundColor: Colors.red,
                  ),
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
