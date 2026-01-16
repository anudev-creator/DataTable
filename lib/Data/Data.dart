class CustomerModel {
  final String id; // Keep ID final (usually doesn't change)
  String name; // <-- REMOVED 'final'
  String balance;
  String phone; // <-- REMOVED 'final'
  String address; // <-- REMOVED 'final'
  String status;
  Map<String, dynamic> extraDetails; // <-- REMOVED 'final'
  final List<Map<String, dynamic>>
  history; // List reference can be final, content is mutable

  CustomerModel({
    required this.id,
    required this.name,
    required this.balance,
    required this.phone,
    required this.address,
    required this.status,
    this.extraDetails = const {},
    List<Map<String, dynamic>>? history,
  }) : history = history ?? [];

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'balance': balance,
    'phone': phone,
    'address': address,
    'status': status,
    'extraDetails': extraDetails,
    'history': history,
  };

  factory CustomerModel.fromJson(Map<String, dynamic> json) => CustomerModel(
    id: json['id']?.toString() ?? "",
    name: json['name']?.toString() ?? "",
    balance: json['balance']?.toString() ?? "0",
    phone: json['phone']?.toString() ?? "",
    address: json['address']?.toString() ?? "",
    status: json['status']?.toString() ?? "Completed",
    // Ensure extraDetails is a mutable map
    extraDetails: Map<String, dynamic>.from(json['extraDetails'] ?? {}),
    history: List<Map<String, dynamic>>.from(json['history'] ?? []),
  );
}
