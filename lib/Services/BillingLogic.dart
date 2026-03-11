import 'package:datatable/Data/Data.dart';
import 'package:datatable/Services/ApiService.dart';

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
  /// If paymentDate is before [targetDay] of current valid month, target is [targetDay].
  /// Generally returns [targetDay] of Next Month.
  /// Logic:
  /// 1. We look at the 'paymentDate'.
  /// 2. We aim for 'targetDay' of the NEXT month.
  /// 3. EXCEPTION: If 'paymentDate' is late in the month (e.g. >= 26) AND targetDay is early (e.g. 1),
  ///    then "Next Month 1st" is too soon (only a few days away).
  ///    So we skip to "Month After Next".
  static DateTime getNextRechargeDate(
    DateTime paymentDate,
    int targetDay, {
    int periodMonths = 1,
  }) {
    // Check Provider specific logic
    try {
      final provider = ApiService.currentProvider.name;
      if (provider == 'BSNL' || provider == 'Asianet') {
        // Interval Logic: Just add months
        if (periodMonths < 1) periodMonths = 1;
        int newMonth = paymentDate.month + periodMonths;
        return DateTime(paymentDate.year, newMonth, paymentDate.day);
      }
    } catch (_) {
      // Fallback if ApiService is not initialized or error
    }

    final day = paymentDate.day;
    final year = paymentDate.year;
    final month = paymentDate.month;

    // Default targetDay logic if invalid input
    if (targetDay < 1 || targetDay > 31) targetDay = 1;

    // Determine target Month/Year
    // Default: Next Month
    int targetMonth = month + 1;
    int targetYear = year;

    // Date Logic Exception: Late payment for Early target
    // If paid on 26th, and target is 1st.
    // 26 Jan -> Target 1 Feb is only 6 days.
    // Should be 1 March.
    if (day >= 26 && targetDay < 10) {
      targetMonth = month + 2;
    }

    // Wrap month/year
    // Note: DateTime handles month overflow (e.g. month 13 becomes next year month 1) automatically.
    return DateTime(targetYear, targetMonth, targetDay);
  }

  /// Regenerates the billing history.
  /// 1. Clears all 'Pending' bills.
  /// 2. Sorts 'Paid' bills.
  /// 3. Fills gaps between payments.
  /// 4. Adds the next future/due bill.
  static void updateBills(CustomerModel customer, DateTime systemDate) {
    // 0. Rent Check
    // Handle currency symbols or empty string safely
    String cleanRentStr = customer.rent.replaceAll(RegExp(r'[^\d.]'), '');
    if (cleanRentStr.isEmpty || cleanRentStr == '.') cleanRentStr = '0';
    double rentVal = double.tryParse(cleanRentStr) ?? 0.0;
    bool hasRent = rentVal > 0;

    // Parse Rent Start Date
    DateTime? rentStart;
    if (customer.extraDetails['rentStartDate'] != null &&
        customer.extraDetails['rentStartDate'].toString().isNotEmpty) {
      rentStart = _parseDateLocal(customer.extraDetails['rentStartDate']);
    } else if (customer.rentStartDate.isNotEmpty) {
      rentStart = _parseDateLocal(customer.rentStartDate);
    }

    // 1. Separate Bills
    List<Map<String, dynamic>> cycleBills = [];
    List<Map<String, dynamic>> balanceBills = [];

    for (var item in customer.history) {
      String plan = item['plan']?.toString() ?? "";
      String type = item['type']?.toString() ?? "";
      String amountStr = item['amount']?.toString() ?? "";
      String status = item['status']?.toString() ?? "";

      // Treat as Balance Adjustment if:
      // 1. Plan is 'Balance'
      // 2. Type starts with 'TXN' (Legacy)
      // 3. Status starts with 'TXN' (Manual Transaction)
      // 4. Amount is Negative (Charge/Debit)
      bool isManual =
          plan == 'Balance' ||
          type.startsWith('TXN') ||
          status.startsWith('TXN') ||
          amountStr.startsWith("-");

      // Auto-Fill Particulars if missing
      if (item['particulars'] == null ||
          item['particulars'].toString().isEmpty) {
        item['particulars'] = isManual ? "Manual Bill" : "Automated Bill";
      }

      if (isManual) {
        balanceBills.add(item);
      } else if (item['status'] != 'Pending') {
        cycleBills.add(item);
      }
    }

    // FIX: Format dates for balance bills IMMEDIATELY
    // This ensures they are converted to Local Time (IST) before any early returns.
    // Handles Manual Charges, Old Rent Dues, etc.
    for (var b in balanceBills) {
      if (b['date'] != null) {
        b['date'] = _formatDate(_parseDateLocal(b['date']));
      }
    }

    List<Map<String, dynamic>> newHistory = [];

    // Helper to check if a manual bill exists for this date (prevents duplicates)
    bool hasManualBill(DateTime targetDate) {
      String targetStr = _formatDate(targetDate);
      return balanceBills.any((b) {
        // Check date match
        String bDate = b['date']?.toString() ?? "";
        if (bDate.isEmpty) return false;
        if (_formatDate(_parseDateLocal(bDate)) != targetStr) return false;

        // Check if it's a Bill (Manual or Automated label)
        // If it's a debit (negative amount) and labeled as a Bill, it counts.
        String particulars = b['particulars']?.toString() ?? "";
        return particulars.contains("Bill");
      });
    }

    // 2. No Rent (e.g. Inactive or Custom) logic.
    // Ensure history handles balance bills properly, then fall through to the AI engine.
    if (!hasRent) {
      newHistory.addAll(cycleBills); // Keep paid cycle bills
      newHistory.addAll(balanceBills); // Keep credits
      // Skip the rest of generation since there's no rent, but DO NOT return.
      // We wrap the rest in an `else` or restructure?
      // Best to just let it fall through but skip cycle generation.
    } else if (cycleBills.isEmpty) {
      // Determine Anchor Date: Rent Start Date > Connection Date > Null
      DateTime? anchor;
      if (rentStart != null) {
        anchor = rentStart;
      } else if (customer.extraDetails['Connection Date'] != null &&
          customer.extraDetails['Connection Date'].isNotEmpty) {
        anchor = _parseDateLocal(customer.extraDetails['Connection Date']);
      }

      if (anchor != null) {
        DateTime normalizedSystemDate = DateTime(
          systemDate.year,
          systemDate.month,
          systemDate.day,
        );

        List<Map<String, dynamic>> initialPending = [];

        // Generate first due date based on anchor
        // If anchor is rentStart, the first bill IS rentStart?
        // Usually bill is Prepaid/Advance or Postpaid.
        // Assuming Prepaid: Bill Date = Start Date.
        // Assuming Postpaid: Bill Date = Start Date + 1 Month.
        // Logic: getNextRechargeDate(anchor) -> Target Day of Next Month.
        // IF we want the FIRST bill to be exactly on Start Date (e.g. today), we should add it?

        // Current logic: nextDue = getNextRechargeDate(anchor).
        // If I start Rent today (Jan 27), next due is Jan 27? Or Feb 1?
        // If Rent Start Date is Set, we probably want a bill on THAT date?
        // Let's assume standard flow: If Rent Start Date is provided, check if it fits the cycle.

        // Simplification: We use the standardized next recharge date logic.
        // BUT if rentStart is provided, we ensure we don't start BEFORE it.

        DateTime nextDue;

        // Fix for Rent Start Date:
        // Logic:
        // If Rent Start Date is ON or BEFORE the Recharge Day of that month -> First Bill is THAT Month's Recharge Day.
        // If Rent Start Date is AFTER the Recharge Day of that month -> First Bill is NEXT Month's Recharge Day.
        // Example: Target 15. Start Jan 5 -> Bill Jan 15.
        // Example: Target 15. Start Jan 20 -> Bill Feb 15.

        if (rentStart != null && anchor == rentStart) {
          final providerName = ApiService.currentProvider.name;
          // CABLE: Align to Recharge Day (1, 15, 25)
          if (providerName == 'Cable') {
            int targetDay = customer.rechargeDay;
            if (targetDay < 1 || targetDay > 31) targetDay = 1;

            if (anchor.day <= targetDay) {
              nextDue = DateTime(anchor.year, anchor.month, targetDay);
            } else {
              nextDue = DateTime(anchor.year, anchor.month + 1, targetDay);
            }
          } else {
            // BSNL/ASIANET: Start Date + Period (Next Due is AFTER the period)
            nextDue = getNextRechargeDate(
              rentStart,
              customer.rechargeDay,
              periodMonths: customer.rentPeriod,
            );
          }
        } else {
          nextDue = getNextRechargeDate(
            anchor,
            customer.rechargeDay,
            periodMonths: customer.rentPeriod,
          );
        }

        // SPECIAL CASE: If Rent Start Date is used as anchor, maybe we want an immediate bill?
        // If I set Start Date to "Jan 1", and current date is "Jan 27".
        // getNextRechargeDate("Jan 1") -> "Feb 1".
        // So we miss Jan bill?
        // Let's check if anchor itself should be billed.
        // If rentStart != null, we might consider anchor as the first billable date.
        if (rentStart != null) {
          // For simplicity, let's start projection from nextDue, but IF anchor is in the past/today, add it?
          // Actually, the loop handles "missed" bills.
          // If anchor is Jan 1. nextDue is Feb 1.
          // We missed Jan 1 bill.

          // Let's stick to getNextRechargeDate for consistency, but if rentStart is used,
          // we might want to ensure the logic covers the start period.

          // If I set Rent Start Date to Today (Jan 27). Next due = Feb 25 (if day 25).
          // Do I pay for Jan 27-Feb 25?
          // If yes, I need a bill for Jan 27.

          // Correct logic: If rentStart is present, add it as the first pending bill?
          // Only if it's not in the future?

          // Let's modify: nextDue starts at anchor if anchor == rentStart?
          // It's safer to rely on 'nextDue' logic to align with 1/15/25 cycles.
          // But if Rent Start Date is Jan 27, and Cycle is 1.
          // Next Due = March 1 (Rule 3A).
          // Period Jan 27 - Mar 1 is unbilled?

          // Let's stick to existing logic for now to minimize regression.
        }

        int safety = 0;

        // SKIP Generation if account is on HOLD
        if (customer.status != 'Hold') {
          while (true) {
            String nextDueStr = _formatDate(nextDue);
            DateTime justNextDue = DateTime(
              nextDue.year,
              nextDue.month,
              nextDue.day,
            );

            bool isFuture = justNextDue.isAfter(normalizedSystemDate);

            // Check against Rent Start Date (redundant if anchor=rentStart, but safe)
            if (rentStart != null && justNextDue.isBefore(rentStart)) {
              nextDue = getNextRechargeDate(
                nextDue,
                customer.rechargeDay,
                periodMonths: customer.rentPeriod,
              );
              safety++;
              if (safety > 120) break;
              continue;
            }

            if (isFuture) {
              initialPending.add({
                'date': nextDueStr,
                'amount': customer.rent,
                'plan': 'Standard',
                'status': 'Pending',
                'particulars': 'Upcoming Bill',
                'isDue': false,
              });
              break;
            }

            // Prevent Duplicate if Manual Bill exists
            if (hasManualBill(nextDue)) {
              // Move existing manual bill so it covers this slot
              var existing = balanceBills.firstWhere((b) {
                String bDate = b['date']?.toString() ?? "";
                if (bDate.isEmpty) return false;
                if (_formatDate(_parseDateLocal(bDate)) != _formatDate(nextDue))
                  return false;
                return (b['particulars']?.toString() ?? "").contains("Bill");
              }, orElse: () => {});

              if (existing.isNotEmpty) {
                if (existing['date'] != null) {
                  existing['date'] = _formatDate(
                    _parseDateLocal(existing['date']),
                  );
                }
                initialPending.add(existing);
                balanceBills.remove(existing);
              }

              // Continue to next date
              nextDue = getNextRechargeDate(
                nextDue,
                customer.rechargeDay,
                periodMonths: customer.rentPeriod,
              );
              safety++;
              if (safety > 120) break;
              continue;
            }

            initialPending.add({
              'date': nextDueStr,
              'amount': customer.rent,
              'plan': 'Standard',
              'status': 'Pending',
              'particulars': 'Automated Bill',
              'isDue': true,
            });

            if (safety > 120) break;

            // Move to next
            nextDue = getNextRechargeDate(
              nextDue,
              customer.rechargeDay,
              periodMonths: customer.rentPeriod,
            );
            safety++;
          }
        }
        newHistory.addAll(initialPending);
      }
    }

    // 2. Sort Cycle Bills
    cycleBills.sort((a, b) {
      DateTime dA = _parseDateLocal(a['date']);
      DateTime dB = _parseDateLocal(b['date']);
      return dA.compareTo(dB);
    });

    DateTime normalizedSystemDate = DateTime(
      systemDate.year,
      systemDate.month,
      systemDate.day,
    );

    // 3. Process Cycle Bills
    // --- BACKFILL: Check for missing bills BEFORE the first paid bill ---
    // SKIP if account is on HOLD
    if (cycleBills.isNotEmpty &&
        rentStart != null &&
        customer.status != 'Hold') {
      DateTime firstBillDate = _parseDateLocal(cycleBills[0]['date']);

      // Determine where billing SHOULD have started
      // Logic copied from 'Initial Generation' block (lines 203-229)
      DateTime nextDue;
      DateTime anchor = rentStart; // Safe assumption for backfill
      final providerName = ApiService.currentProvider.name;

      if (providerName == 'Cable') {
        int targetDay = customer.rechargeDay;
        if (targetDay < 1 || targetDay > 31) targetDay = 1;

        if (anchor.day <= targetDay) {
          nextDue = DateTime(anchor.year, anchor.month, targetDay);
        } else {
          nextDue = DateTime(anchor.year, anchor.month + 1, targetDay);
        }
      } else {
        nextDue = getNextRechargeDate(
          rentStart,
          customer.rechargeDay,
          periodMonths: customer.rentPeriod,
        );
      }

      // Generate bills until we reach the first actual bill
      int safety = 0;
      // Allow a buffer (e.g. 5 days) to avoid duplicate bill if dates are close
      DateTime cutoff = firstBillDate.subtract(const Duration(days: 5));

      while (nextDue.isBefore(cutoff)) {
        // Prevent Duplicate if Manual Bill exists
        if (!hasManualBill(nextDue)) {
          String pendingDateStr = _formatDate(nextDue);

          // Add Pending Bill
          newHistory.add({
            'date': pendingDateStr,
            'amount': customer.rent,
            'plan': 'Standard',
            'status': 'Pending',
            'particulars': 'Automated Bill',
            'isDue': true,
          });
        }

        // Move to next
        nextDue = getNextRechargeDate(
          nextDue,
          customer.rechargeDay,
          periodMonths: customer.rentPeriod,
        );
        safety++;
        if (safety > 120) break; // Terminate if infinite loop
      }
    }

    for (int i = 0; i < cycleBills.length; i++) {
      var currentBill = cycleBills[i];

      if (currentBill['paid_on'] == null) {
        currentBill['paid_on'] = currentBill['date'];
      }
      currentBill['date'] = _formatDate(_parseDateLocal(currentBill['date']));
      newHistory.add(currentBill);

      if (i == cycleBills.length - 1) break;

      DateTime payDate = _parseDateLocal(currentBill['date']);
      DateTime expectedNext = getNextRechargeDate(
        payDate,
        customer.rechargeDay,
        periodMonths: customer.rentPeriod,
      );
      DateTime nextActualDate = _parseDateLocal(cycleBills[i + 1]['date']);

      int safety = 0;
      // SKIP filling gaps if account is on HOLD
      while (nextActualDate.difference(expectedNext).inDays > 25 &&
          safety < 24 &&
          customer.status != 'Hold') {
        String missedDateStr = _formatDate(expectedNext);

        // Skip if before rentStartDate
        if (rentStart != null && expectedNext.isBefore(rentStart)) {
          expectedNext = getNextRechargeDate(
            expectedNext,
            customer.rechargeDay,
            periodMonths: customer.rentPeriod,
          );
          safety++;
          continue;
        }

        // Prevent Duplicate if Manual Bill exists
        if (!hasManualBill(expectedNext)) {
          newHistory.add({
            'date': missedDateStr,
            'amount': customer.rent,
            'plan': currentBill['plan'] ?? 'Standard',
            'status': 'Pending',
            'particulars': 'Automated Bill',
            'isDue': true,
          });
        }

        expectedNext = getNextRechargeDate(
          expectedNext,
          customer.rechargeDay,
          periodMonths: customer.rentPeriod,
        );
        safety++;
      }
    }

    // 4. Future Projection
    // SKIP if account is on HOLD
    if (newHistory.isNotEmpty && customer.status != 'Hold') {
      int safety = 0;
      while (true) {
        var lastItem = newHistory.last;
        DateTime lastDate = _parseDateLocal(lastItem['date']);

        // Pass customer.rechargeDay
        DateTime nextDue = getNextRechargeDate(
          lastDate,
          customer.rechargeDay,
          periodMonths: customer.rentPeriod,
        );

        // Barrier: If Rent Start Date is newer than this projected date, we must jump forward.
        // This handles the case where "Old Rent Dues" (lastDate) are far in the past,
        // but the new Rent Start Date is recent. We shouldn't fill the gap with new bills.
        // We should skip straight to the Rent Start logic.
        if (rentStart != null && nextDue.isBefore(rentStart)) {
          DateTime anchor = rentStart;
          int targetDay = customer.rechargeDay;
          if (targetDay < 1 || targetDay > 31) targetDay = 1;

          if (anchor.day <= targetDay) {
            nextDue = DateTime(anchor.year, anchor.month, targetDay);
          } else {
            nextDue = DateTime(anchor.year, anchor.month + 1, targetDay);
          }
        }

        // Prevent Duplicate if Manual Bill exists
        if (hasManualBill(nextDue)) {
          // Fix: We must temporarily add a 'Dummy' bill or the actual Manual Bill to 'newHistory'
          // so the loop checks the month AFTER it.

          // Let's implement: Find the Manual Bill item, move it to newHistory.
          var existing = balanceBills.firstWhere((b) {
            String bDate = b['date']?.toString() ?? "";
            if (bDate.isEmpty) return false;
            if (_formatDate(_parseDateLocal(bDate)) != _formatDate(nextDue))
              return false;
            return (b['particulars']?.toString() ?? "").contains("Bill");
          });

          // Format Date for consistency
          if (existing['date'] != null) {
            existing['date'] = _formatDate(_parseDateLocal(existing['date']));
          }
          newHistory.add(existing);
          balanceBills.remove(existing); // Remove so it's not added again

          if (safety > 120) break;
          safety++;
          continue; // Loop again from this new 'lastItem'
        }

        String nextDueStr = _formatDate(nextDue);

        DateTime justNextDue = DateTime(
          nextDue.year,
          nextDue.month,
          nextDue.day,
        );
        bool isFuture = justNextDue.isAfter(normalizedSystemDate);

        if (isFuture) {
          if (newHistory.isEmpty || newHistory.last['isDue'] != false) {
            newHistory.add({
              'date': nextDueStr,
              'amount': customer.rent,
              'plan': 'Standard',
              'status': 'Pending',
              'particulars': 'Upcoming Bill',
              'isDue': false,
            });
          }
          break; // Stop strictly at current date (No MORE Upcoming Bills)
        }

        newHistory.add({
          'date': nextDueStr,
          'amount': customer.rent,
          'plan': 'Standard',
          'status': 'Pending',
          'particulars': 'Automated Bill',
          'isDue': true, // Always due since we filtered out future
        });

        if (safety > 120) break;
        safety++;
      }
    }

    // 5. Merge Balance Bills
    // Fix: Format dates for balance bills too (they might be raw UTC)
    for (var b in balanceBills) {
      if (b['date'] != null) {
        b['date'] = _formatDate(_parseDateLocal(b['date']));
      }
    }
    newHistory.addAll(balanceBills);

    // 6. Sort Final History
    newHistory.sort((a, b) {
      DateTime dA = _parseDateLocal(a['date']);
      DateTime dB = _parseDateLocal(b['date']);
      return dA.compareTo(dB);
    });

    customer.history.clear();
    customer.history.addAll(newHistory);

    // ==========================================
    // --- NEW CLEAN DART BILLING ENGINE ---
    // ==========================================
    double oldBalance = 0.0;
    double paid = 0.0;
    // Extract numbers only for rent
    double rentAmount =
        double.tryParse(customer.rent.replaceAll(RegExp(r'[^0-9.]'), '')) ??
        0.0;

    // Sort chronological: oldest to newest (ascending)
    List<Map<String, dynamic>> cronHistory = List.from(customer.history);

    print("DEBUG BILLING - Checking Input History");
    print("Rent: $rentAmount");

    cronHistory.sort((a, b) {
      DateTime dA = _parseDateLocal(a['date']?.toString() ?? '');
      DateTime dB = _parseDateLocal(b['date']?.toString() ?? '');
      return dA.compareTo(dB); // Ascending order: Oldest -> Newest
    });

    for (var item in cronHistory) {
      String rawAmount = item['amount']?.toString() ?? '0';
      // Bulletproof extraction: Keep minus, digits, and dot
      String cleanAmount = rawAmount.replaceAll(RegExp(r'[^\d.-]'), '');
      if (cleanAmount.isEmpty || cleanAmount == "-" || cleanAmount == ".") {
        cleanAmount = "0";
      }
      double amount = double.tryParse(cleanAmount) ?? 0.0;

      String particulars = item['particulars']?.toString() ?? '';
      String status = item['status']?.toString().toLowerCase() ?? '';
      String plan = item['plan']?.toString() ?? '';

      bool isOldRent = status.contains('old rent due');

      // Manual charges: Negative amounts OR explicitly "old rent due" OR manual additions
      bool isManualCharge =
          amount < 0 || isOldRent || particulars.contains('Old Balance Added');

      // Automated Bill: Denotes cycle boundary
      bool isAutomatedBill =
          amount > 0 &&
          particulars.contains('Automated Bill') &&
          plan != 'Balance';

      // Payment: Positive amount, not automated bill, not old rent, not old balance
      bool isPayment =
          amount > 0 &&
          !isAutomatedBill &&
          !isOldRent &&
          !particulars.contains('Old Balance Added') &&
          !particulars.contains('Upcoming Bill');

      if (isManualCharge) {
        // Increases Debt
        oldBalance += amount.abs();
      } else if (isPayment) {
        // Payments recorded in history increase Paid amount in current cycle
        paid += amount;
      } else if (isAutomatedBill) {
        // Cycle Boundary (Recharge Day Passes)
        // Calculate what was left unpaid from the previous cycle.
        // Outstanding = Old Balance + Rent - Paid
        double outstanding = oldBalance + rentAmount - paid;

        if (outstanding < 0) {
          oldBalance = 0;
          paid = outstanding.abs();
        } else {
          oldBalance = outstanding;
          paid = 0;
        }
      }
    }

    // After scanning all history, we compute the CURRENT cycle's total
    double finalTotal = oldBalance + rentAmount - paid;
    if (finalTotal < 0) {
      // Optional: finalTotal = 0; depending if you want negative totals to show credit
      // Since the prompt asks to "show 0 if old balance < 0", but total can be 0 when paid in full:
      // If finalTotal is negative, it just means they overpaid for the current cycle.
      // We cap the total at 0 for display, but keep the `paid` value for the UI.
      finalTotal = 0;
    }

    print("DEBUG BILLING - Final Values Check:");
    print("Old Balance: $oldBalance");
    print("Rent Amount: $rentAmount");
    print("Paid: $paid");
    print("Total: $finalTotal");

    // Assign exactly to CustomerModel
    customer.balance = oldBalance.toStringAsFixed(0);
    customer.extraDetails['paidAmount'] = paid.toStringAsFixed(0);
    customer.extraDetails['totalAmount'] = finalTotal.toStringAsFixed(0);

    // Nullify legacy advanceAmount so UI stops confusing it
    customer.extraDetails['advanceAmount'] = "0";

    // Preserve 'Hold' status if set manually
    if (customer.status != 'Hold') {
      if (finalTotal > 0) {
        customer.status = "Pending";
      } else {
        customer.status = "Completed";
      }
    }
  }
}
