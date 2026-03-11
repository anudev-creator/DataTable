import 'package:flutter/material.dart';
import 'package:datatable/Data/Data.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:datatable/Services/BillingLogic.dart';

class HistoryPage extends StatefulWidget {
  final CustomerModel customer;

  const HistoryPage({super.key, required this.customer});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late List<Map<String, dynamic>> _visibleHistory;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _initHistory();
  }

  void _initHistory() {
    // 1. Show all history (including future "Upcoming" bills)
    _visibleHistory = List<Map<String, dynamic>>.from(widget.customer.history);

    // 2. Sort by date descending (Newest first)
    _visibleHistory.sort(
      (a, b) => DateTime.parse(b['date']).compareTo(DateTime.parse(a['date'])),
    );
  }

  Future<void> _handleRefresh() async {
    setState(() => _isLoading = true);
    try {
      // Fetch latest data from cloud
      final latestList = await ApiService.fetchCustomers();

      // Find current customer
      final updatedCustomer = latestList.firstWhere(
        (c) => c.id == widget.customer.id,
        orElse: () => widget.customer,
      );

      // Recalculate logic to ensure latest bills/balances are derived
      // Even if customer looks same, force update in case logic changed or deep unseen data changed
      BillingLogic.updateBills(updatedCustomer, DateTime.now());

      if (mounted) {
        setState(() {
          // Update the widget's customer reference
          // Using .clear() and .addAll() because history is likely final/const in model
          widget.customer.history.clear();
          widget.customer.history.addAll(updatedCustomer.history);
          widget.customer.balance = updatedCustomer.balance;
          widget.customer.status = updatedCustomer.status;

          _initHistory();
        });

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("History Updated")));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Refresh Failed: $e")));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const TranslatableText("History"),
        actions: [
          IconButton(
            icon: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.blue,
                    ),
                  )
                : const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _handleRefresh,
            tooltip: "Refresh History",
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(),
          Expanded(
            child: _visibleHistory.isEmpty
                ? const Center(child: TranslatableText("No history available"))
                : ListView.builder(
                    itemCount: _visibleHistory.length,
                    padding: const EdgeInsets.all(16),
                    itemBuilder: (context, index) {
                      final item = _visibleHistory[index];
                      bool isPending = item['status'] == 'Pending';
                      bool isDue = item['isDue'] == true;
                      String status = item['status'].toString();
                      String amountStr = item['amount'].toString();
                      bool isDebit = amountStr.startsWith("-");
                      bool isOldRent = status.toLowerCase().contains(
                        "old rent",
                      );

                      Color cardColor = Colors.white;
                      Color textColor = Colors.green;
                      Color subTitleColor = Colors.grey;

                      if (isPending) {
                        if (isDue) {
                          cardColor = Colors.red.shade50;
                          textColor = Colors.red;
                        } else {
                          cardColor = Colors.orange.shade50;
                          textColor = Colors.orange;
                        }
                      } else if (isOldRent) {
                        // Old Rent Backlog -> Orange
                        cardColor = Colors.orange.shade50;
                        textColor = Colors.deepOrange;
                        subTitleColor = Colors.deepOrange;
                      } else if (isDebit) {
                        // Manual Charge / Debit -> Dark Red
                        cardColor = Colors.red.shade50;
                        textColor = Colors.red.shade900; // Dark red
                        subTitleColor = Colors.red.shade900;
                      }

                      String plan = item['plan']?.toString() ?? '';
                      bool isBalanceCredit = plan == 'Balance' && !isDebit;

                      return Card(
                        color: cardColor,
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                          title: TranslatableText(
                            item['date'].toString().split('T')[0],
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: TranslatableText(
                            isPending
                                ? (isDue
                                      ? "⚠️ Old Balance"
                                      : "📅 Upcoming Bill")
                                : (isOldRent
                                      ? "⚠️ Old Rent Due"
                                      : (isDebit
                                            ? "⚠️ Old Balance"
                                            : (isBalanceCredit
                                                  ? "Balance Added"
                                                  : "Paid: ${item['status']}"))),
                            style: TextStyle(color: subTitleColor),
                          ),
                          trailing: TranslatableText(
                            "₹${item['amount']}",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
