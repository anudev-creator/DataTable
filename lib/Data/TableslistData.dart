import 'package:flutter/material.dart';

class AdminItem {
  final String id;
  final String englishName;
  final String localName;
  final int iconCode;
  final String? employeeId;
  final String? phoneNumber;
  final String? password;
  final String role; // Added role field

  AdminItem({
    required this.id,
    required this.englishName,
    required this.localName,
    required this.iconCode,
    this.employeeId,
    this.phoneNumber,
    this.password,
    this.role = 'employee',
  });

  // Serialization to save in flutter_secure_storage
  Map<String, dynamic> toJson() => {
    'id': id,
    'englishName': englishName,
    'localName': localName,
    'iconCode': iconCode,
    'employeeId': employeeId,
    // Prepend ' to force Google Sheets string format (preserves leading zeros)
    'phoneNumber': phoneNumber != null ? "'$phoneNumber" : null,
    // Prepend ' to force Google Sheets string format (preserves leading zeros)
    'password': password != null ? "'$password" : null,
    'role': role,
  };

  factory AdminItem.fromJson(Map<String, dynamic> json) => AdminItem(
    id: json['id']?.toString() ?? '',
    englishName: json['englishName']?.toString() ?? '',
    localName: json['localName']?.toString() ?? '',
    iconCode: json['iconCode'] is int
        ? json['iconCode']
        : int.tryParse(json['iconCode'].toString()) ?? 59389,
    employeeId: json['employeeId']?.toString(),
    phoneNumber: json['phoneNumber']?.toString(),
    password: json['password']?.toString(),
    role: json['role']?.toString() ?? 'employee',
  );

  static const List<IconData> validIcons = [
    Icons.article,
    Icons.school,
    Icons.work,
    Icons.home,
    Icons.person,
    Icons.settings,
    Icons.star,
    Icons.map,
  ];

  IconData get iconData {
    try {
      return validIcons.firstWhere((icon) => icon.codePoint == iconCode);
    } catch (_) {
      return Icons.person;
    }
  }
}
