import 'package:flutter/material.dart';
import 'package:datatable/Data/Data.dart';
import 'package:datatable/Services/TranslationService.dart';

class HistoryPage extends StatelessWidget {
  final CustomerModel customer;

  const HistoryPage({super.key, required this.customer});

  @override
  Widget build(BuildContext context) {
    // 1. Show all history (including future "Upcoming" bills)
    final visibleHistory = List<Map<String, dynamic>>.from(customer.history);

    // 2. Sort by date descending (Newest first)
    visibleHistory.sort(
      (a, b) => DateTime.parse(b['date']).compareTo(DateTime.parse(a['date'])),
    );

    return Scaffold(
      appBar: AppBar(title: const TranslatableText("History")),
      body: visibleHistory.isEmpty
          ? const Center(child: TranslatableText("No history available"))
          : ListView.builder(
              itemCount: visibleHistory.length,
              padding: const EdgeInsets.all(16),
              itemBuilder: (context, index) {
                final item = visibleHistory[index];
                bool isPending = item['status'] == 'Pending';
                // Check if it is actually due (past or today) vs future
                bool isDue = item['isDue'] == true;

                return Card(
                  color: isPending
                      ? (isDue ? Colors.red.shade50 : Colors.orange.shade50)
                      : Colors.white,
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    title: TranslatableText(
                      item['date'].toString().split('T')[0],
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: TranslatableText(
                      isPending
                          ? (isDue ? "⚠️ Payment Due" : "📅 Upcoming Bill")
                          : "Paid: ${item['status']}",
                    ),
                    trailing: TranslatableText(
                      "₹${item['amount']}",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isPending
                            ? (isDue ? Colors.red : Colors.orange)
                            : Colors.green,
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
