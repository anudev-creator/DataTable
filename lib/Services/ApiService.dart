import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:datatable/Data/Data.dart';
import 'package:datatable/Data/TableslistData.dart'; // Added for AdminItem

class ApiService {
  // TODO: Replace with your actual Google Apps Script Web App URL
  static const String _baseUrl =
      'https://script.google.com/macros/s/AKfycbw5qtZrVTSTWNHcbaADJnaer_yc7KysXUW6bcelWwtKEwSHXaeK3tX-SxQYfrPzbm8R/exec';
  static Future<List<CustomerModel>> fetchCustomers() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl?action=getCustomers'),
      );

      if (response.statusCode == 200 || response.statusCode == 302) {
        final dynamic decoded = json.decode(response.body);

        // Check if GAS returned an error object
        if (decoded is Map<String, dynamic>) {
          if (decoded.containsKey('error')) {
            throw Exception("Server Error: ${decoded['error']}");
          }
          // If it's a map but not a known error, it's unexpected for this endpoint
          throw Exception(
            "Unexpected response format: Expected List, got Map.",
          );
        }

        if (decoded is List) {
          return decoded.map((json) => CustomerModel.fromJson(json)).toList();
        } else {
          throw Exception("Unexpected response type: ${decoded.runtimeType}");
        }
      } else {
        throw Exception('Failed to load customers: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService Error: $e');
      throw e;
    }
  }

  static Future<void> saveCustomer(
    CustomerModel customer, {
    bool isNew = false,
  }) async {
    try {
      final action = isNew ? 'create' : 'update';
      final url = Uri.parse('$_baseUrl?action=$action');

      // CLONE and FILTER: Don't save 'Pending' or projected bills to the server.
      // We only want 'Paid' history in the Sheet.

      // 1. Create a deep copy of the map to avoid mutating the UI object
      Map<String, dynamic> customerJson = customer.toJson();

      // 2. Filter history if present
      if (customerJson['history'] != null) {
        List<dynamic> rawHistory = customerJson['history'];
        List<dynamic> paidOnly = rawHistory.where((item) {
          return item['status'] != 'Pending';
        }).toList();
        customerJson['history'] = paidOnly;
      }

      final response = await http.post(url, body: json.encode(customerJson));

      // Google Apps Script usually returns 200 even on error if not handled carefully,
      // but our script wraps everything in try/catch and returns JSON.
      // However, redirects (302) are common for POST in GAS. Package 'http' follows them.

      if (response.statusCode == 200 || response.statusCode == 302) {
        // Check for error in JSON body if available
        // Sometimes GAS returns HTML on raw errors, so assume success if no error field?
        // Our script returns {result: "success"} or {error: "..."}
        try {
          final body = json.decode(response.body);
          if (body['error'] != null) {
            throw Exception(body['error']);
          }
        } catch (_) {
          // If parsing fails, it might be a simple text response or redirect HTML
          // If status is 200, assume OK for now.
        }
      } else {
        throw Exception('Failed to save customer: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService Save Error: $e');
      throw e;
    }
  }

  static Future<void> deleteCustomer(String id) async {
    try {
      final url = Uri.parse('$_baseUrl?action=delete');
      final response = await http.post(url, body: json.encode({'id': id}));

      if (response.statusCode == 200 || response.statusCode == 302) {
        try {
          final body = json.decode(response.body);
          if (body['error'] != null) {
            throw Exception(body['error']);
          }
        } catch (_) {}
      } else {
        throw Exception('Failed to delete customer: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService Delete Error: $e');
      throw e;
    }
  }

  // --- EMPLOYEE API ---

  static Future<List<AdminItem>> fetchEmployees() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl?action=getEmployees'),
      );

      if (response.statusCode == 200 || response.statusCode == 302) {
        final dynamic decoded = json.decode(response.body);
        if (decoded is List) {
          return decoded.map((json) => AdminItem.fromJson(json)).toList();
        } else if (decoded is Map && decoded.containsKey('error')) {
          throw Exception("Server Error: ${decoded['error']}");
        } else {
          // If empty or unexpected, return empty list safely
          return [];
        }
      } else {
        throw Exception('Failed to load employees: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService FetchEmployees Error: $e');
      // Return empty list on error to allow offline/first-run scenarios gracefully
      return [];
    }
  }

  static Future<void> saveEmployee(AdminItem employee) async {
    try {
      final url = Uri.parse('$_baseUrl?action=saveEmployee');
      final response = await http.post(
        url,
        body: json.encode(employee.toJson()),
      );

      if (response.statusCode == 200 || response.statusCode == 302) {
        try {
          final body = json.decode(response.body);
          if (body['error'] != null) throw Exception(body['error']);
        } catch (_) {}
      } else {
        throw Exception('Failed to save employee: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService SaveEmployee Error: $e');
      throw e;
    }
  }

  static Future<void> deleteEmployee(String id) async {
    try {
      final url = Uri.parse('$_baseUrl?action=deleteEmployee');
      final response = await http.post(url, body: json.encode({'id': id}));

      if (response.statusCode == 200 || response.statusCode == 302) {
        try {
          final body = json.decode(response.body);
          if (body['error'] != null) throw Exception(body['error']);
        } catch (_) {}
      } else {
        throw Exception('Failed to delete employee: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService DeleteEmployee Error: $e');
      throw e;
    }
  }
}
