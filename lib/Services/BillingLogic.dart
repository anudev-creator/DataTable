import 'package:datatable/Data/Data.dart';

class BillingLogic {
  /// Parses a date string strictly as YYYY-MM-DD local time.
  /// Uses toLocal() to handle UTC shifts (e.g. 18:30Z -> Next Day IST).
  static DateTime _parseDateLocal(dynamic date) {
    if (date == null) return DateTime.now();
    try {
      DateTime parsed = DateTime.parse(date.toString());
      return parsed.toLocal();
    } catch (e) {
      print("BillingLogic: Failed to parse date: $date");
      return DateTime.now();
    }
  }

  /// Formats a DateTime as YYYY-MM-DD string
  static String _formatDate(DateTime date) {
    return "${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";
  }

  /// Calculates next recharge date.
  /// Rules:
  /// Day 2-15  -> 15th of Next Month
  /// Day 16-25 -> 25th of Next Month
  /// Day 26-1  -> 1st of Month After Next (or Next Month if paid on 1st)
  static DateTime getNextRechargeDate(DateTime paymentDate) {
    final day = paymentDate.day;
    final year = paymentDate.year;
    final month = paymentDate.month;

    // Rule 1: Day 2-15 -> 15th of Next Month
    if (day >= 2 && day <= 15) {
      return DateTime(year, month + 1, 15);
    }

    // Rule 2: Day 16-25 -> 25th of Next Month
    if (day >= 16 && day <= 25) {
      return DateTime(year, month + 1, 25);
    }

    // Rule 3 (Part A): Day 26-End -> 1st of Month After Next
    // e.g. Jan 26 -> March 1
    if (day >= 26) {
      return DateTime(year, month + 2, 1);
    }

    // Rule 3 (Part B): Day 1 -> 1st of Next Month
    // e.g. Feb 1 -> March 1
    if (day == 1) {
      return DateTime(year, month + 1, 1);
    }

    // Default Fallback (Should not be reached)
    return DateTime(year, month + 1, day);
  }

  /// Regenerates the billing history.
  /// 1. Clears all 'Pending' bills.
  /// 2. Sorts 'Paid' bills.
  /// 3. Fills gaps between payments.
  /// 4. Adds the next future/due bill.
  static void updateBills(CustomerModel customer, DateTime systemDate) {
    // 1. Separate Paid vs Pending
    // We treat existing 'Pending' bills as temporary/calculated.
    // 'Paid' bills are the source of truth.
    List<Map<String, dynamic>> paidBills = customer.history
        .where((e) => e['status'] != 'Pending')
        .toList();

    if (paidBills.isEmpty) {
      // New customer logic could go here if needed,
      // ensuring at least one initial bill if desired.
      // For now, if no history, just return 0 balance.
      customer.balance = "0";
      customer.status = "Completed";

      // Cleanup history to be empty just in case
      customer.history.clear();
      return;
    }

    // 2. Sort Paid Bills by DATE strictly
    paidBills.sort((a, b) {
      DateTime dA = _parseDateLocal(a['date']);
      DateTime dB = _parseDateLocal(b['date']);
      return dA.compareTo(dB);
    });

    // We will build a NEW history list strictly
    List<Map<String, dynamic>> newHistory = [];

    // Normalize System Date for comparison (Midnight Local)
    DateTime normalizedSystemDate = DateTime(
      systemDate.year,
      systemDate.month,
      systemDate.day,
    );

    // 3. Process Paid Bills and Fill Gaps
    for (int i = 0; i < paidBills.length; i++) {
      var currentBill = paidBills[i];

      // Add the actual paid bill to history
      // Ensure paid_on is set (migration)
      if (currentBill['paid_on'] == null) {
        currentBill['paid_on'] = currentBill['date'];
      }

      // Format date strictly to remove time components
      currentBill['date'] = _formatDate(_parseDateLocal(currentBill['date']));
      newHistory.add(currentBill);

      // If this is the last paid bill, we stop GAP filling and move to FUTURE projection
      if (i == paidBills.length - 1) break;

      // Gap Fill Logic:
      // Calculate Expected Next based on CURRENT Bill
      DateTime payDate = _parseDateLocal(currentBill['date']);
      DateTime expectedNext = getNextRechargeDate(payDate);

      DateTime nextActualDate = _parseDateLocal(paidBills[i + 1]['date']);

      // While Expected Next is BEFORE the Next Actual Payment (with buffer), insert a "Missed" bill
      // Buffer: If user pays on July 12, and Expected was July 1, that's fine, it covers July 1.
      // But if Expected was July 1 and next pay is Aug 15, then July 1 is MISSED.
      // We use a ~25 day buffer. If pay is > 25 days late, we assume a missed cycle.

      int safety = 0;
      while (nextActualDate.difference(expectedNext).inDays > 25 &&
          safety < 24) {
        String missedDateStr = _formatDate(expectedNext);

        newHistory.add({
          'date': missedDateStr,
          'amount': currentBill['amount'],
          'plan': currentBill['plan'] ?? 'Standard',
          'status': 'Pending',
          'isDue': true, // It is in the past, so it was due
        });

        // Calculate next expected from THIS missed bill
        // Note: If a bill is missed (Pending), the rule is usually standard monthly cycle
        // or same as previous rule. Here we assume standard monthly progression for missed bills?
        // Or recursively apply rules?
        // Simple approach: Missed bills usually land on fixed dates (1, 15, 25).
        // Let's use the same logic: If due on 1st, next is 1st next month.
        // If due on 15th, next is 15th next month.
        expectedNext = getNextRechargeDate(expectedNext);
        safety++;
      }
    }

    // 4. Future Projection (Loop until we reach the future)
    if (newHistory.isNotEmpty) {
      int safety = 0;
      while (true) {
        // Find the last record's effective date
        var lastItem = newHistory.last;
        DateTime lastDate = _parseDateLocal(lastItem['date']);

        // Calculate Next Due
        DateTime nextDue = getNextRechargeDate(lastDate);
        String nextDueStr = _formatDate(nextDue);

        // Add it as Pending
        // Comparison needs to be strict date logic
        DateTime justNextDue = DateTime(
          nextDue.year,
          nextDue.month,
          nextDue.day,
        );
        bool isFuture = justNextDue.isAfter(normalizedSystemDate);

        newHistory.add({
          'date': nextDueStr,
          'amount': lastItem['amount'],
          'plan': lastItem['plan'] ?? 'Standard',
          'status': 'Pending',
          'isDue': !isFuture, // If today or past, it IS due.
        });

        // 1. If we just added a FUTURE bill, we are done "predicting".
        // 2. OR if we hit a safety limit (prevent infinite loops)
        if (isFuture) break;
        if (safety > 120) break; // Limit to ~10 years to prevent crash
        safety++;
      }
    }

    // 5. Update Customer Object
    customer.history.clear();
    customer.history.addAll(newHistory);

    // Calculate Balance
    double totalDue = 0.0;
    bool hasPending = false;

    for (var item in customer.history) {
      if (item['status'] == 'Pending' && item['isDue'] == true) {
        totalDue += double.tryParse(item['amount'].toString()) ?? 0.0;
        hasPending = true;
      }
    }

    customer.balance = totalDue.toStringAsFixed(0);
    customer.status = hasPending ? "Pending" : "Completed";
  }
}
