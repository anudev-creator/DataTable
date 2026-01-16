import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart'; // For compute
import 'package:datatable/Data/Data.dart';
import 'package:datatable/Services/FileStorageService.dart';

class SyncService {
  static const storage = FlutterSecureStorage();
  static const _lastSyncKey = 'last_sync_time';
  static const _syncLogKey = 'sync_history_log';

  // Use localhost for Windows.
  // If running on Android Emulator, use 'http://10.0.2.2:3000'
  static const String _baseUrl = 'http://192.168.1.33:3000';

  /// Adds a log entry to history
  static Future<void> log(String type, String status, String message) async {
    final timestamp = DateTime.now().toIso8601String();
    final entry = {
      "time": timestamp,
      "type": type,
      "status": status,
      "message": message,
    };

    print("SYNC_LOG [$type] ($status): $message");

    // 1. Save Locally
    try {
      String? jsonStr = await FileStorageService.read(_syncLogKey);
      List<dynamic> logs = (jsonStr != null && jsonStr.isNotEmpty)
          ? json.decode(jsonStr)
          : [];
      logs.insert(0, entry); // Add to top
      if (logs.length > 50) logs = logs.sublist(0, 50); // Keep last 50
      await FileStorageService.write(_syncLogKey, json.encode(logs));
    } catch (e) {
      print("Failed to save local log: $e");
    }

    // 2. Send to Server (Fire and Forget - with Error Catching)
    try {
      final url = Uri.parse('$_baseUrl/sync-logs');
      // CRITICAL: Must catch errors on un-awaited Futures to prevent app crash
      http
          .post(
            url,
            headers: {"Content-Type": "application/json"},
            body: json.encode({
              "type": type,
              "status": status,
              "message": message,
            }),
          )
          .catchError((e) {
            print("Silently failed to send log: $e");
            // Return dummy response to satisfy type requirement
            return http.Response("Log Failed", 500);
          });
    } catch (e) {
      print("Failed to initiate log send: $e");
    }
  }

  static Future<List<Map<String, dynamic>>> getSyncLogs() async {
    try {
      String? jsonStr = await FileStorageService.read(_syncLogKey);
      if (jsonStr == null || jsonStr.isEmpty) return [];
      return List<Map<String, dynamic>>.from(json.decode(jsonStr));
    } catch (e) {
      print("Error reading logs: $e");
      return [];
    }
  }

  /// Pulls changed data from server and merges with local list.
  /// Returns the updated list.
  static Future<List<CustomerModel>> pullData(
    List<CustomerModel> currentList,
  ) async {
    await log("PULL", "START", "Starting pull request...");
    try {
      String? lastSync = await storage.read(key: _lastSyncKey);
      String url = '$_baseUrl/customers';
      if (lastSync != null && lastSync.isNotEmpty) {
        url += '?last_sync=$lastSync';
      }

      print("DEBUG: Requesting Pull from $url");
      final response = await http.get(Uri.parse(url));
      print("DEBUG: Pull Response Code: ${response.statusCode}");

      if (response.statusCode == 200) {
        // Offload parsing and merging to Isolate (Pass Maps, not Objects)
        final currentMaps = currentList.map((c) => c.toJson()).toList();

        final result = await compute(
          _processSyncResponse,
          _SyncWorkerData(response.body, currentMaps, lastSync),
        );

        if (result['maxUpdatedAt'] != null) {
          await storage.write(key: _lastSyncKey, value: result['maxUpdatedAt']);
        }
        await log("PULL", "SUCCESS", "Fetched updates.");

        // Convert back to Objects on Main Thread
        return (result['mergedList'] as List)
            .map((item) => CustomerModel.fromJson(item))
            .toList();
      } else {
        await log("PULL", "ERROR", "Status: ${response.statusCode}");
        throw Exception(
          "Server Error: ${response.statusCode} | ${response.body}",
        );
      }
    } catch (e) {
      print("Sync Error: $e");
      await log("PULL", "FAIL", e.toString());
      return currentList;
    }
  }

  /// Pushes a single customer to the server (UpSert)
  static Future<void> pushData(CustomerModel customer) async {
    await log("PUSH", "START", "Pushing ${customer.name} (${customer.id})");
    try {
      final url = Uri.parse('$_baseUrl/customers/${customer.id}');

      // Prepare payload
      final payload = json.encode(customer.toJson());
      final headers = {"Content-Type": "application/json"};

      print("DEBUG: Pushing to $url");

      final putResponse = await http.put(url, headers: headers, body: payload);
      print("DEBUG: PUT Response: ${putResponse.statusCode}");

      if (putResponse.statusCode == 404 || putResponse.statusCode == 500) {
        // Assume not found, try create
        print("DEBUG: PUT failed, trying POST");
        final postUrl = Uri.parse('$_baseUrl/customers');
        final postResponse = await http.post(
          postUrl,
          headers: headers,
          body: payload,
        );
        print("DEBUG: POST Response: ${postResponse.statusCode}");
        if (postResponse.statusCode != 200) {
          await log("PUSH", "ERROR", "POST Failed: ${postResponse.statusCode}");
          throw Exception("Failed to Create: ${postResponse.body}");
        }
      } else if (putResponse.statusCode != 200) {
        await log("PUSH", "ERROR", "PUT Failed: ${putResponse.statusCode}");
        throw Exception("Failed to Update: ${putResponse.body}");
      }

      await log("PUSH", "SUCCESS", "Synced ${customer.id}");
    } catch (e) {
      print("Push Error: $e");
      await log("PUSH", "FAIL", e.toString());
      rethrow;
    }
  }

  /// Deletes a customer from the server
  static Future<void> deleteData(String customerId) async {
    await log("DELETE", "START", "Deleting $customerId");
    try {
      final url = Uri.parse('$_baseUrl/customers/$customerId');
      final response = await http.delete(url);
      print("DEBUG: DELETE Response: ${response.statusCode}");
      if (response.statusCode == 200) {
        await log("DELETE", "SUCCESS", "Deleted $customerId");
      } else {
        await log("DELETE", "ERROR", "Status: ${response.statusCode}");
      }
    } catch (e) {
      print("Delete Error: $e");
      await log("DELETE", "FAIL", e.toString());
      rethrow;
    }
  }
}

// --- ISOLATE WORKERS ---

class _SyncWorkerData {
  final String responseBody;
  final List<Map<String, dynamic>> currentList;
  final String? lastSync;
  _SyncWorkerData(this.responseBody, this.currentList, this.lastSync);
}

Map<String, dynamic> _processSyncResponse(_SyncWorkerData data) {
  final List<dynamic> decoded = json.decode(data.responseBody);

  if (decoded.isEmpty) {
    return {'mergedList': data.currentList, 'maxUpdatedAt': null};
  }

  // Merge Logic
  final Map<String, Map<String, dynamic>> customerMap = {
    for (var c in data.currentList) c['id']: c,
  };

  String? maxUpdatedAt = data.lastSync;

  for (var item in decoded) {
    // Process incoming item
    // Ensure extraDetails is a valid Map if it comes as string
    if (item['extraDetails'] is String) {
      try {
        item['extraDetails'] = json.decode(item['extraDetails']);
      } catch (_) {
        item['extraDetails'] = {};
      }
    }

    customerMap[item['id']] = item;

    // Track latest timestamp
    if (item['updated_at'] != null) {
      String ts = item['updated_at'].toString();
      if (maxUpdatedAt == null || ts.compareTo(maxUpdatedAt) > 0) {
        maxUpdatedAt = ts;
      }
    }
  }

  return {
    'mergedList': customerMap.values.toList(),
    'maxUpdatedAt': maxUpdatedAt,
  };
}
