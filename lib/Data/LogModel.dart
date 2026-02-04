class LogModel {
  final String actionId;
  final String customerId;
  final String actionType;
  final String timestamp;
  final String content;

  LogModel({
    required this.actionId,
    required this.customerId,
    required this.actionType,
    required this.timestamp,
    required this.content,
  });

  factory LogModel.fromJson(Map<String, dynamic> json) {
    return LogModel(
      actionId: json['actionId']?.toString() ?? '',
      customerId: json['customerId']?.toString() ?? '',
      actionType: json['actionType']?.toString() ?? '',
      timestamp: json['timestamp']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
    );
  }
}
