class CustomerModel {
  final String id;
  String name;
  String balance;
  List<String> phones; // Changed from single phone to List
  String address;
  String location; // New field
  String postNo; // New field (promoted)
  String signal; // New field (promoted)
  String macAddress; // New field (promoted)
  String status;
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
    this.extraDetails = const {},
    List<Map<String, dynamic>>? history,
  }) : history = history ?? [];

  // Helper to get primary phone safely
  String get primaryPhone => phones.isNotEmpty ? phones.first : "";

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'balance': balance,
    // Prepend ' to force Google Sheets string for each phone number
    'phones': phones.map((p) => "'$p").toList(),
    'address': address,
    'location': location,
    'postNo': postNo,
    'signal': signal,
    'macAddress': macAddress,
    'status': status,
    'extraDetails': extraDetails,
    'history': history,
  };

  factory CustomerModel.fromJson(Map<String, dynamic> json) {
    // Handle phone migration: check 'phones' list, fallback to 'phone' string
    List<String> parsedPhones = [];
    if (json['phones'] != null) {
      parsedPhones = List<String>.from(json['phones']);
    } else if (json['phone'] != null) {
      parsedPhones = [json['phone'].toString()];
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
      status: json['status']?.toString() ?? "Completed",
      extraDetails: extra,
      history: List<Map<String, dynamic>>.from(json['history'] ?? []),
    );
  }
}
