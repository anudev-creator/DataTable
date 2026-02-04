class CustomerModel {
  String id;
  String name;
  String balance;
  List<String> phones; // Changed from single phone to List
  String address;
  String location; // New field
  String postNo; // New field (promoted)
  String signal; // New field (promoted)
  String macAddress; // New field (promoted)
  String status;
  String rent; // New Rent Amount
  int rechargeDay; // New Recharge Day (1, 15, 25)
  String rentStartDate; // New Rent Start Date
  int rentPeriod; // New: Billing Frequency in Months (for BSNL/Asianet)
  Map<String, dynamic> extraDetails;
  final List<Map<String, dynamic>> history;

  CustomerModel({
    required this.id,
    required this.name,
    required this.balance,
    required this.phones,
    required this.address,
    required this.location,
    required this.postNo,
    required this.signal,
    required this.macAddress,
    required this.status,
    this.rent = "0",
    this.rechargeDay = 1,
    this.rentStartDate = "",
    this.rentPeriod = 1, // Default to 1 month
    this.extraDetails = const {},
    List<Map<String, dynamic>>? history,
  }) : history = history ?? [];

  // Create a deep copy of the customer
  CustomerModel copy() {
    return CustomerModel.fromJson(this.toJson());
  }

  // Helper to get primary phone safely
  String get primaryPhone => phones.isNotEmpty ? phones.first : "";

  Map<String, dynamic> toJson() {
    // Ensure rent and rechargeDay are inside extraDetails for backend persistence
    final Map<String, dynamic> exportExtra = Map.from(extraDetails);
    exportExtra['rent'] = rent;
    // REMOVED: exportExtra['rechargeDay'] = rechargeDay; (Handled explicitly in UI logic)
    exportExtra['rentStartDate'] = rentStartDate;
    // REMOVED: exportExtra['rentPeriod'] = rentPeriod; (Handled explicitly in UI logic)
    exportExtra['status'] = status;

    // DEBUG LOG
    // print("DEBUG Model.toJson: Rent=$rent, ExtraRent=${exportExtra['rent']}");

    return {
      'id': id,
      'name': name,
      'balance': balance,
      'phones': phones,
      'address': address,
      'location': location,
      'postNo': postNo,
      'signal': signal,
      'macAddress': macAddress,
      'status': status,
      'rent': rent, // Added top-level
      'rechargeDay': rechargeDay, // Added top-level
      'rentStartDate': rentStartDate, // Added top-level
      'rentPeriod': rentPeriod, // Added top-level
      'extraDetails': exportExtra,
      'history': history,
    };
  }

  factory CustomerModel.fromJson(Map<String, dynamic> json) {
    // Handle phone migration: check 'phones' list, fallback to 'phone' string
    List<String> parsedPhones = [];
    if (json['phones'] != null) {
      parsedPhones = List<String>.from(json['phones']).map((p) {
        return p.startsWith("'") ? p.substring(1) : p;
      }).toList();
    } else if (json['phone'] != null) {
      String p = json['phone'].toString();
      parsedPhones = [p.startsWith("'") ? p.substring(1) : p];
    }

    // Handle promoted fields: check top-level, fallback to extraDetails
    Map<String, dynamic> extra = Map<String, dynamic>.from(
      json['extraDetails'] ?? {},
    );

    String valOrExtra(String key, String extraKey) {
      if (json[key] != null) return json[key].toString();
      if (extra.containsKey(extraKey)) return extra[extraKey].toString();
      return "";
    }

    // Rent Logic: Check Top -> Check Extra -> Default 0
    String parsedRent = "0";
    if (json['rent'] != null) {
      parsedRent = json['rent'].toString();
    } else if (extra['rent'] != null) {
      parsedRent = extra['rent'].toString();
    }

    // Recharge Day Logic
    int parsedRechargeDay = 1;
    if (json['rechargeDay'] != null) {
      parsedRechargeDay = int.tryParse(json['rechargeDay'].toString()) ?? 1;
    } else if (extra['rechargeDay'] != null) {
      parsedRechargeDay = int.tryParse(extra['rechargeDay'].toString()) ?? 1;
    }

    // Rent Start Date Logic
    String parsedRentStart = "";
    if (json['rentStartDate'] != null) {
      parsedRentStart = json['rentStartDate'].toString();
    } else if (extra['rentStartDate'] != null) {
      parsedRentStart = extra['rentStartDate'].toString();
    }

    // Rent Period Logic (New)
    int parsedRentPeriod = 1;
    if (json['rentPeriod'] != null) {
      parsedRentPeriod = int.tryParse(json['rentPeriod'].toString()) ?? 1;
    } else if (extra['rentPeriod'] != null) {
      parsedRentPeriod = int.tryParse(extra['rentPeriod'].toString()) ?? 1;
    }

    // Status Logic
    String parsedStatus = "Completed";
    if (json['status'] != null && json['status'].toString().isNotEmpty) {
      parsedStatus = json['status'].toString();
    } else if (extra['status'] != null) {
      parsedStatus = extra['status'].toString();
    }

    return CustomerModel(
      id: json['id']?.toString() ?? "",
      name: json['name']?.toString() ?? "",
      balance: json['balance']?.toString() ?? "0",
      phones: parsedPhones,
      address: json['address']?.toString() ?? "",
      location: json['location']?.toString() ?? "",
      postNo: valOrExtra('postNo', 'Post No'),
      signal: valOrExtra('signal', 'Signal'),
      macAddress: valOrExtra('macAddress', 'Mac Address'),
      status: parsedStatus,
      rent: parsedRent,
      rechargeDay: parsedRechargeDay,
      rentStartDate: parsedRentStart,
      rentPeriod: parsedRentPeriod,
      extraDetails: extra,
      history: List<Map<String, dynamic>>.from(json['history'] ?? []),
    );
  }
}
