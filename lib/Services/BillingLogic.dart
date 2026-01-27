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
    // 1. Separate Bills
    // 'Balance' plan items are credits, they don't affect the cycle.
    // 'Pending' items are likely previous auto-generated, we'll regenerate them.
    List<Map<String, dynamic>> cycleBills = [];
    List<Map<String, dynamic>> balanceBills = [];

    for (var item in customer.history) {
      if (item['plan'] == 'Balance') {
        balanceBills.add(item);
      } else if (item['status'] != 'Pending') {
        cycleBills.add(item);
      }
    }

    if (cycleBills.isEmpty) {
      // Check if we have a Connection Date to seed the cycle
      if (customer.extraDetails['Connection Date'] != null) {
        String connDateStr = customer.extraDetails['Connection Date'];
        if (connDateStr.isNotEmpty) {
          // Parse Connection Date
          DateTime connDate = _parseDateLocal(connDateStr);

          // Treat connection date as the "start".
          // We need to generate bills starting from this date up to now.
          // Since there are no payments, we generate pending bills from getNextRechargeDate(connDate) ?
          // Or is the connection date itself the first bill date?
          // Usually connection date = subscription start. First bill depends on policy.
          // Let's assume First Bill is 30 days after connection date? Or immediate?
          // "Pending" usually means prepaid or postpaid due.
          // Let's assume standard logic:
          // If Connected Jan 23. Next Recharge Date rules apply.
          // We simulate a "virtual" payment on connection date to start the chain?
          // No, that implies they paid.
          // We should project FROM connection date.

          DateTime anchor = connDate;
          // Loop to fill gaps from anchor to now
          DateTime normalizedSystemDate = DateTime(
            systemDate.year,
            systemDate.month,
            systemDate.day,
          );

          List<Map<String, dynamic>> initialPending = [];

          // Generate first due date based on connection date
          DateTime nextDue = getNextRechargeDate(anchor);
          int safety = 0;

          // If Connection Date is very old, we generate series of pending bills
          // We treat 'anchor' as the 0-th point. The first bill is 'nextDue'.

          // Edge case: If connection date was yesterday, and rule says next due is next month, then nothing due?
          // But if connection date was last month?

          // We use the same loop logic as 'Future Projection' but starting from anchor
          while (true) {
            String nextDueStr = _formatDate(nextDue);
            DateTime justNextDue = DateTime(
              nextDue.year,
              nextDue.month,
              nextDue.day,
            );

            bool isFuture = justNextDue.isAfter(normalizedSystemDate);

            if (isFuture) break;

            initialPending.add({
              'date': nextDueStr,
              'amount':
                  '300', // Default amount? Or from Plan? Let's use 300 default.
              'plan': 'Standard',
              'status': 'Pending',
              'isDue': true,
            });

            if (safety > 120) break;

            // Move to next
            nextDue = getNextRechargeDate(nextDue);
            safety++;
          }

          customer.history.clear();
          customer.history.addAll(initialPending);
          customer.history.addAll(balanceBills); // Add credits back

          // Continue to calculation...
          // We need to jump to step 7 (Calculation), skipping sort/gap logic which is already done.
          // Or simpler: define logic to populate 'newHistory' and fall through?

          // Fall through approach:
          // newHistory = initialPending + balanceBills
          // Go to calc.

          // Let's just do calc here to return early, or restructure function?
          // Restructure is risky. Let's do a localized calc.

          double pendingSum = 0.0;
          for (var item in initialPending) {
            if (item['isDue'] == true) {
              pendingSum += double.tryParse(item['amount'].toString()) ?? 0.0;
            }
          }

          double balancePaidSum = 0.0;
          for (var b in balanceBills) {
            balancePaidSum += double.tryParse(b['amount'].toString()) ?? 0.0;
          }

          double finalBalance = pendingSum - balancePaidSum;
          customer.balance = finalBalance.toStringAsFixed(0);

          if (finalBalance > 0) {
            // Status Logic for initial
            var oldestDue = initialPending.firstWhere(
              (h) => h['isDue'] == true,
              orElse: () => {},
            );
            if (oldestDue.isNotEmpty) {
              customer.status = "Pending";
            } else {
              customer.status = "Pending";
            }
          } else {
            customer.status = "Completed";
          }
          return;
        }
      }

      // No cycle bills.
      // If we have balance payments, they are just credits against nothing?
      // Or maybe initial setup. For now, standard logic.
      customer.balance = "0";
      customer.status = "Completed";

      // Keep balance bills if any?
      customer.history.clear();
      customer.history.addAll(balanceBills);

      // Calculate credit if any
      double credit = 0.0;
      for (var b in balanceBills) {
        credit += double.tryParse(b['amount'].toString()) ?? 0.0;
      }
      if (credit > 0) {
        customer.balance =
            "-${credit.toStringAsFixed(0)}"; // Negative balance means credit
      }
      return;
    }

    // 2. Sort Cycle Bills by DATE strictly
    cycleBills.sort((a, b) {
      DateTime dA = _parseDateLocal(a['date']);
      DateTime dB = _parseDateLocal(b['date']);
      return dA.compareTo(dB);
    });

    List<Map<String, dynamic>> newHistory = [];
    DateTime normalizedSystemDate = DateTime(
      systemDate.year,
      systemDate.month,
      systemDate.day,
    );

    // 3. Process Cycle Bills (Timeline/Gap Filling)
    for (int i = 0; i < cycleBills.length; i++) {
      var currentBill = cycleBills[i];

      if (currentBill['paid_on'] == null) {
        currentBill['paid_on'] = currentBill['date'];
      }
      currentBill['date'] = _formatDate(_parseDateLocal(currentBill['date']));
      newHistory.add(currentBill);

      if (i == cycleBills.length - 1) break;

      DateTime payDate = _parseDateLocal(currentBill['date']);
      DateTime expectedNext = getNextRechargeDate(payDate);
      DateTime nextActualDate = _parseDateLocal(cycleBills[i + 1]['date']);

      int safety = 0;
      while (nextActualDate.difference(expectedNext).inDays > 25 &&
          safety < 24) {
        String missedDateStr = _formatDate(expectedNext);
        newHistory.add({
          'date': missedDateStr,
          'amount': currentBill['amount'],
          'plan': currentBill['plan'] ?? 'Standard',
          'status': 'Pending',
          'isDue': true,
        });
        expectedNext = getNextRechargeDate(expectedNext);
        safety++;
      }
    }

    // 4. Future Projection
    if (newHistory.isNotEmpty) {
      int safety = 0;
      while (true) {
        var lastItem = newHistory.where((e) => e['status'] != 'Pending').last;
        // Optimization: Find the last "anchored" date (real payment or generated pending?)
        // Logic says we project from last ITEM in list, regardless of status?
        // Actually, if we just added a Pending item, we should project from THAT.
        lastItem = newHistory.last;

        DateTime lastDate = _parseDateLocal(lastItem['date']);
        DateTime nextDue = getNextRechargeDate(lastDate);
        String nextDueStr = _formatDate(nextDue);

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
          'isDue': !isFuture,
        });

        if (isFuture) break;
        if (safety > 120) break;
        safety++;
      }
    }

    // 5. Merge Balance Bills
    newHistory.addAll(balanceBills);

    // 6. Sort Final History by Date
    newHistory.sort((a, b) {
      DateTime dA = _parseDateLocal(a['date']);
      DateTime dB = _parseDateLocal(b['date']);
      int cmp = dA.compareTo(dB);
      if (cmp == 0) {
        // If dates are equal, put 'Paid' items before 'Pending' items?
        // Or 'Balance' items last?
        return 0;
      }
      return cmp;
    });

    customer.history.clear();
    customer.history.addAll(newHistory);

    // 7. Calculate Balance
    // Sum of all Due Pending items
    double pendingSum = 0.0;
    bool hasPending = false;
    for (var item in customer.history) {
      if (item['status'] == 'Pending' && item['isDue'] == true) {
        pendingSum += double.tryParse(item['amount'].toString()) ?? 0.0;
        hasPending = true;
      }
    }

    // Sum of all Balance Payments (Credits)
    // Note: 'Balance' payments in history are "Paid" status (with txnId), but plan is 'Balance'.
    // They are NOT 'Pending'.
    // We already excluded them from 'cycleBills', so they aren't part of the timeline logic.
    // They are just credits waiting to offset the pending sum.
    double balancePaidSum = 0.0;
    for (var b in balanceBills) {
      balancePaidSum += double.tryParse(b['amount'].toString()) ?? 0.0;
    }

    double finalBalance = pendingSum - balancePaidSum;

    // If final balance is negative, it means they overpaid? (Credit)
    // If positive, they still owe.

    // Logic check: The user said "minimize the amount from the balance".
    // So yes, Balance = Pending - BalancePayments.

    customer.balance = finalBalance.toStringAsFixed(0);
    // Status Logic:
    if (finalBalance > 0) {
      // Find oldest due bill
      var oldestDue = customer.history.firstWhere(
        (h) => h['status'] == 'Pending' && h['isDue'] == true,
        orElse: () => {},
      );

      if (oldestDue.isNotEmpty) {
        // Check if same month & year

        customer.status = "Pending";
      } else {
        // Fallback (shouldn't happen if balance > 0)
        customer.status = "Pending";
      }
    } else {
      customer.status = "Completed";
    }
  }
}
