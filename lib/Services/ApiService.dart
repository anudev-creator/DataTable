import 'dart:convert';
import 'dart:developer' as developer;
import 'package:http/http.dart' as http;
import 'package:datatable/Data/Data.dart';
import 'package:datatable/Data/TableslistData.dart'; // Added for AdminItem
import 'package:datatable/Data/LogModel.dart'; // Added for Logs

class ServiceProvider {
  final String name;
  final String label;
  final String mainUrl;
  final String backupUrl;

  const ServiceProvider({
    required this.name,
    required this.label,
    required this.mainUrl,
    required this.backupUrl,
  });
}

class ApiService {
  // --- PROVIDER CONFIGURATION ---

  static final List<ServiceProvider> providers = [
    const ServiceProvider(
      name: 'Cable',
      label: 'Cable TV',
      mainUrl:
          'https://script.google.com/macros/s/AKfycbwbdIQwTsLwkFYOsUsb_1kO0bzLVIQzUdUt9_XRysl1iuFIZLRAk41z6n4n8VgiRZeM/exec',
      backupUrl:
          'https://script.google.com/macros/s/AKfycbxJg71k_u9ToVphvdQs_EA6s__rvIpTI-8JWd4uReTaraAWwynt66qyPOJuyDzpHRkwdA/exec',
    ),
    const ServiceProvider(
      name: 'BSNL',
      label: 'BSNL',
      mainUrl:
          'https://script.google.com/macros/s/AKfycbzBkC5BHFlZVwaAVeRusNC2K0uLjiABC_pH30KNiGmhfra0HR6hFu7xL9gRZ1My4o0q/exec',
      backupUrl:
          'https://script.google.com/macros/s/AKfycby-NEju5z8YNwKNRa5RYg7Q12_-2Yb9FoRS55N4pJYS7i9sLewXrJCRbFzrNaE7ScNunA/exec',
    ),
    const ServiceProvider(
      name: 'Asianet',
      label: 'Asianet',
      mainUrl:
          'https://script.google.com/macros/s/AKfycbxTYF6xd3VBYN4NJ33OTQOnysLvWepPDYz3v7hkRTnaAZW3Oeh9oDP1OLEyAgv9aXiJmg/exec',
      backupUrl:
          'https://script.google.com/macros/s/AKfycbxHwUR7GmXffTUbgh-gUQ-F4yMdPtO0rEdjt11ouDjo01INmh1EGHKZWPD7Jd4lm0m-gg/exec',
    ),
  ];

  static ServiceProvider _current = providers[0]; // Default to Cable

  static ServiceProvider get currentProvider => _current;

  static void switchProvider(String providerName) {
    try {
      _current = providers.firstWhere((p) => p.name == providerName);
      developer.log(
        "Switched to Provider: ${_current.label}",
        name: 'ApiService',
      );
    } catch (e) {
      developer.log(
        "Provider Not Found: $providerName",
        name: 'ApiService',
        error: e,
      );
    }
  }

  // --- API METHODS ---

  static Future<List<CustomerModel>> fetchCustomers() async {
    try {
      final response = await http.get(
        Uri.parse('${_current.mainUrl}?action=getCustomers'),
      );

      if (response.statusCode == 200 || response.statusCode == 302) {
        final dynamic decoded = json.decode(response.body);

        // Check if GAS returned an error object
        if (decoded is Map && decoded.containsKey('error')) {
          throw Exception("Server Error: ${decoded['error']}");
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

  static Future<List<LogModel>> fetchLogs() async {
    try {
      final response = await http.get(
        Uri.parse('${_current.backupUrl}?action=getLogs'),
      );

      if (response.statusCode == 200 || response.statusCode == 302) {
        final dynamic decoded = json.decode(response.body);

        if (decoded is Map && decoded.containsKey('error')) {
          // If error is "Action not supported", return empty list or throw
          throw Exception("Server Error: ${decoded['error']}");
        }

        if (decoded is List) {
          return decoded.map((json) => LogModel.fromJson(json)).toList();
        } else {
          return [];
        }
      } else {
        throw Exception('Failed to load logs: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService FetchLogs Error: $e');
      return [];
    }
  }

  static Future<String?> saveCustomer(
    CustomerModel customer, {
    bool isNew = false,
    CustomerModel? oldCustomer, // New optional param for diffing
  }) async {
    try {
      // Check for changes before sending to server (Optimization & Log Purity)
      // Only applicable if oldCustomer is provided (Edit Flow)
      Map<String, dynamic> diff = {};
      if (!isNew && oldCustomer != null) {
        diff = _calculateDiff(oldCustomer, customer);
        if (diff.isEmpty) {
          developer.log(
            "No changes detected. Skipping Server Save.",
            name: 'ApiService',
          );
          return null;
        }
      }

      final action = isNew ? 'create' : 'update';
      final url = Uri.parse('${_current.mainUrl}?action=$action');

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

      final response = await _postWithRedirects(url, customerJson);

      // Google Apps Script usually returns 200 even on error if not handled carefully,
      // but our script wraps everything in try/catch and returns JSON.
      // However, redirects (302) are common for POST in GAS. Package 'http' follows them.

      String? newId;

      if (response.statusCode == 200 || response.statusCode == 302) {
        // ... (Error handling logic for Main Save) ...
        try {
          print('DEBUG SERVER RESPONSE: ${response.body}'); // <--- DEBUG LOG
          final body = json.decode(response.body);
          if (body['error'] != null) throw Exception(body['error']);
          if (body['id'] != null) newId = body['id'].toString();
        } catch (_) {}

        // --- BACKUP SYNC ---
        // Fire and forget (or await if strict). We await to ensure valid backup.
        try {
          final backupUri = Uri.parse('${_current.backupUrl}?action=$action');

          // Prepare Payload (add diff if applicable)
          Map<String, dynamic> backupPayload = Map.from(customerJson);
          print(
            "DEBUG: Sending Backup Payload: $backupPayload",
          ); // <--- DEBUG LOG

          if (newId != null) backupPayload['id'] = newId;

          if (newId != null) backupPayload['id'] = newId;

          // Send Diff if available (Rule: Log Changes)
          if (!isNew && oldCustomer != null && diff.isNotEmpty) {
            backupPayload['diff'] = diff;
          }

          // Send the payload to backup use same redirect logic
          // FIRE-AND-FORGET: Do not await backup save to speed up UI
          _postWithRedirects(backupUri, backupPayload)
              .then((_) {
                developer.log(
                  "✅ Backup Logged: $action (${_current.name})",
                  name: 'BackupService',
                );
              })
              .catchError((err) {
                developer.log(
                  "❌ Backup Failed: $err",
                  name: 'BackupService',
                  error: err,
                );
              });
        } catch (backupErr) {
          developer.log(
            "❌ Backup Failed: $backupErr",
            name: 'BackupService',
            error: backupErr,
          );
          // We do NOT throw here, as Main save succeeded.
          // We just log the failure.
        }
        return newId;
      } else {
        throw Exception('Failed to save customer: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService Save Error: $e');
      throw e;
    }
  }

  // --- RECOVERY SYSTEM ---
  static Future<void> recoverCustomer(String id, String password) async {
    // We send this to the BACKUP URL because that's where the logic lives
    final url = Uri.parse('${_current.backupUrl}?action=recover');
    final body = {'id': id, 'password': password};

    try {
      final response = await _postWithRedirects(url, body);

      // Parse Response
      if (response.statusCode == 200 || response.statusCode == 302) {
        try {
          // Helper to handle partial JSON or HTML error responses
          final jsonStart = response.body.indexOf('{');
          final jsonEnd = response.body.lastIndexOf('}');
          if (jsonStart != -1 && jsonEnd != -1) {
            final jsonStr = response.body.substring(jsonStart, jsonEnd + 1);
            final jsonResponse = json.decode(jsonStr);

            if (jsonResponse['error'] != null) {
              throw Exception(jsonResponse['error']);
            }
            if (jsonResponse['result'] != 'success') {
              throw Exception("Recovery failed: ${jsonResponse['result']}");
            }
            return; // Success
          }
        } catch (_) {}

        // Fallback if parsing fails but code is 200 (unlikely for our script but possible)
        // If body contains "success", assume good.
        if (response.body.contains("success")) return;

        throw Exception("Invalid Server Response: ${response.body}");
      } else {
        throw Exception("Server Error: ${response.statusCode}");
      }
    } catch (e) {
      developer.log("Recovery Error: $e");
      throw e;
    }
  }

  /// Helper to properly follow 302 Redirects while preserving POST method & Body.
  /// Standard http.post switches to GET on 302, which breaks GAS.
  static Future<http.Response> _postWithRedirects(
    Uri url,
    Map<String, dynamic> body,
  ) async {
    var currentUrl = url;
    var method = 'POST';
    var attempts = 0;

    while (attempts < 5) {
      final client = http.Client();
      final request = http.Request(method, currentUrl);

      // Only attach body for POST
      if (method == 'POST') {
        request.body = json.encode(body);
        print("DEBUG HTTP BODY: ${request.body}"); // <--- RAW PAYLOAD DEBUG
      }

      request.followRedirects = false; // We handle manually

      final streamedResponse = await client.send(request);
      final response = await http.Response.fromStream(streamedResponse);
      client.close();

      if (response.statusCode == 302 ||
          response.statusCode == 301 ||
          response.statusCode == 307) {
        final location = response.headers['location'];
        if (location != null) {
          currentUrl = Uri.parse(location);
          attempts++;
          // CRITICAL: Google Apps Script 302 means "Result is ready, GET it here"
          method = 'GET';
          continue;
        }
      }

      return response; // Return final response (200 or error)
    }
    throw Exception('Too many redirects');
  }

  static Future<void> deleteCustomer(String id) async {
    try {
      final url = Uri.parse('${_current.mainUrl}?action=delete');
      final response = await _postWithRedirects(url, {'id': id});

      if (response.statusCode == 200 || response.statusCode == 302) {
        try {
          final body = json.decode(response.body);
          if (body['error'] != null) throw Exception(body['error']);
        } catch (_) {}

        // --- BACKUP SYNC (Fire & Forget) ---
        final backupUri = Uri.parse('${_current.backupUrl}?action=delete');
        _postWithRedirects(backupUri, {'id': id})
            .then((_) {
              developer.log(
                "✅ Backup Delete Logged (${_current.name})",
                name: 'BackupService',
              );
            })
            .catchError((backupErr) {
              developer.log(
                "❌ Backup Delete Failed: $backupErr",
                name: 'BackupService',
                error: backupErr,
              );
            });
      } else {
        throw Exception('Failed to delete customer: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService Delete Error: $e');
      throw e;
    }
  }

  // --- EMPLOYEE API ---
  // Employees are shared and stored ONLY in the Cable Sheet.
  // We always use the Cable Provider URL for employee operations.

  static String get _employeeBaseUrl {
    final cable = providers.firstWhere(
      (p) => p.name == 'Cable',
      orElse: () => providers[0],
    );
    return cable.mainUrl;
  }

  static Future<List<AdminItem>> fetchEmployees() async {
    try {
      final response = await http.get(
        Uri.parse('$_employeeBaseUrl?action=getEmployees'),
      );

      if (response.statusCode == 200 || response.statusCode == 302) {
        final dynamic decoded = json.decode(response.body);
        if (decoded is List) {
          return decoded.map((json) => AdminItem.fromJson(json)).toList();
        } else if (decoded is Map && decoded.containsKey('error')) {
          throw Exception("Server Error: ${decoded['error']}");
        } else {
          return [];
        }
      } else {
        throw Exception('Failed to load employees: ${response.statusCode}');
      }
    } catch (e) {
      print('ApiService FetchEmployees Error: $e');
      return [];
    }
  }

  static Future<void> saveEmployee(AdminItem employee) async {
    try {
      final url = Uri.parse('$_employeeBaseUrl?action=saveEmployee');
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
      final url = Uri.parse('$_employeeBaseUrl?action=deleteEmployee');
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

  static Map<String, dynamic> _calculateDiff(
    CustomerModel oldData,
    CustomerModel newData,
  ) {
    final changes = <String, dynamic>{};

    // Helper to normalize and compare strings
    // Treats null, empty, and "0" as equivalent for numeric fields
    String normalize(String? val) {
      if (val == null) return "0";
      String v = val.trim();
      if (v.isEmpty) return "0";
      return v;
    }

    // Helper for strict string comparison (names, address etc)
    void checkStrict(String key, String v1, String v2) {
      if (v1.trim() != v2.trim()) {
        changes[key] = {'from': v1.trim(), 'to': v2.trim()};
      }
    }

    // Helper for numeric/amount fields where "" == "0"
    void checkNumeric(String key, String v1, String v2) {
      if (normalize(v1) != normalize(v2)) {
        changes[key] = {'from': normalize(v1), 'to': normalize(v2)};
      }
    }

    checkStrict('name', oldData.name, newData.name);
    checkStrict('address', oldData.address, newData.address);
    checkStrict('location', oldData.location, newData.location);
    checkStrict('postNo', oldData.postNo, newData.postNo);
    checkStrict('macAddress', oldData.macAddress, newData.macAddress);
    checkStrict('signal', oldData.signal, newData.signal);

    // Use numeric check for balance, rent, etc.

    checkNumeric('rent', oldData.rent, newData.rent);
    checkNumeric('balance', oldData.balance, newData.balance);

    // Check if History changed (e.g. paying a bill or adding a manual Credit/Debit)
    String getCleanHistoryStr(List<dynamic> historyList) {
      // We only care if Paid/Completed history changed (Pending is auto-generated)
      var paidOnly = historyList
          .where((item) => item['status'] != 'Pending')
          .toList();
      return json.encode(paidOnly);
    }

    if (getCleanHistoryStr(oldData.history) !=
        getCleanHistoryStr(newData.history)) {
      changes['history'] = {
        'from': 'previous_history',
        'to': 'updated_history',
      };
    }

    checkStrict('status', oldData.status, newData.status);
    checkStrict('rentStartDate', oldData.rentStartDate, newData.rentStartDate);

    // Cable TV Uses 'rechargeDay'
    if (_current.name == 'Cable') {
      if (oldData.rechargeDay != newData.rechargeDay) {
        changes['rechargeDay'] = {
          'from': oldData.rechargeDay,
          'to': newData.rechargeDay,
        };
      }
    } else {
      // BSNL/Asianet Uses 'rentPeriod'
      if (oldData.rentPeriod != newData.rentPeriod) {
        changes['rentPeriod'] = {
          'from': oldData.rentPeriod,
          'to': newData.rentPeriod,
        };
      }
    }

    // Phones Comparison - Strip quotes before comparing
    String cleanPhones(List<String> list) {
      return list
          .map((e) => e.replaceAll("'", "").trim()) // Remove all quotes
          .where((e) => e.isNotEmpty)
          .join(", ");
    }

    String p1 = cleanPhones(oldData.phones);
    String p2 = cleanPhones(newData.phones);

    if (p1 != p2) {
      changes['phones'] = {'from': p1, 'to': p2};
    }

    return changes;
  }
}
