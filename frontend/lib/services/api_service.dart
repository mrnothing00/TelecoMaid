import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiService {
  String get baseUrl {
    if (kIsWeb) {
      return 'http://127.0.0.1:8000';
    } else {
      return 'http://10.0.2.2:8000';
    }
  }

  Future<Map<String, dynamic>?> analyzeNetwork({
    required String projectName,
    required double lat1,
    required double lng1,
    required double lat2,
    required double lng2,
    required String imageBase64,
    required String idToken,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/analyze-image');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'project_name': projectName,
          'station_1': {'latitude': lat1, 'longitude': lng1},
          'station_2': {'latitude': lat2, 'longitude': lng2},
          'image_base64': imageBase64,
        }),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else if (response.statusCode == 404) {
        throw Exception(
            'Backend server not reachable (404). Please ensure the backend is running on $baseUrl.\n'
            'Run: cd backend && python main.py');
      } else {
        print('Server Error ${response.statusCode}: ${response.body}');
        throw Exception(
            'Server error ${response.statusCode}: ${response.body}');
      }
    } on http.ClientException {
      throw Exception('Cannot connect to the backend server at $baseUrl.\n'
          'Please ensure it is running: cd backend && python main.py');
    } catch (e) {
      print('API Error: $e');
      rethrow;
    }
  }

  /// Sends a site sketch image to Gemini Vision AI for coordinate extraction.
  Future<Map<String, dynamic>> analyzeSketch({
    required String imageBase64,
    required String idToken,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/analyze-sketch');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({'image_base64': imageBase64}),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        // Parse error detail from backend response
        String detail = 'Server error ${response.statusCode}';
        try {
          final errBody = jsonDecode(response.body);
          if (errBody is Map && errBody['detail'] != null) {
            detail = errBody['detail'].toString();
          }
        } catch (_) {}
        throw Exception(detail);
      }
    } on http.ClientException {
      throw Exception('Cannot connect to the backend server at $baseUrl.\n'
          'Please ensure it is running.');
    }
  }

  Future<Map<String, dynamic>?> getTerrainDistance({
    required double lat1,
    required double lng1,
    required double lat2,
    required double lng2,
    required String idToken,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/terrain-distance');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'station_1': {'latitude': lat1, 'longitude': lng1},
          'station_2': {'latitude': lat2, 'longitude': lng2},
        }),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      print('Terrain Distance Error: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> checkLineOfSight({
    required double lat1,
    required double lng1,
    required double lat2,
    required double lng2,
    double frequencyMhz = 400.0,
    required String idToken,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/check-los');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'station_1': {'latitude': lat1, 'longitude': lng1},
          'station_2': {'latitude': lat2, 'longitude': lng2},
          'frequency_mhz': frequencyMhz,
        }),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      print('LoS Check Error: $e');
      return null;
    }
  }
}
