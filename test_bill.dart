
import 'dart:convert';
import 'lib/Data/Data.dart';
import 'lib/Services/BillingLogic.dart';

void main() {
  CustomerModel c = CustomerModel(
    id: '1',
    englishName: 'Test',
    localName: '',
    profileImageUrl: '',
    location: '',
    rentPeriod: 1,
    rechargeDay: 1,
    rentStartDate: '2026-03-01',
    phones: [],
    boxNo: '',
    postNo: '',
    rent: '250',
    status: 'Pending',
    balance: '0',
    history: [],
    extraDetails: {},
  );

  BillingLogic.updateBills(c, DateTime.parse('2026-04-10'));

  print('Old Balance: \');
  print('Paid: \');
  print('Total: \');
  print('History Length: \');
  print('History: \');
}

