import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class ClinicApiService {
  // Use 10.0.2.2 for Android emulator, localhost for iOS simulator/web
  // But since Doctor Portal is likely Web/Desktop, localhost is fine.
  static const String baseUrl = 'http://127.0.0.1:8000';

  Future<Map<String, dynamic>> getPatientRecords(String patientId) async {
    final url = Uri.parse('$baseUrl/patients/$patientId/records');
    try {
      final response = await http.get(url);

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to load records: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching patient records: $e');
    }
  }

  Future<Map<String, dynamic>?> uploadScan(String patientId, File file) async {
    try {
      final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/scans/$patientId'));
      request.files.add(await http.MultipartFile.fromPath('image', file.path));
      
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      
      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        print("Upload failed: ${response.statusCode} ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error uploading scan: $e");
      return null;
    }
  }

  Future<Map<String, dynamic>?> uploadLabResult(String patientId, File file) async {
    try {
      final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/lab-results/$patientId'));
      request.files.add(await http.MultipartFile.fromPath('lab_image', file.path));
      
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      
      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        print("Lab upload failed: ${response.statusCode} ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error uploading lab: $e");
      return null;
    }
  }

  Future<List<dynamic>> searchSimilarCases(File file) async {
    try {
      final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/cases/search'));
      request.files.add(await http.MultipartFile.fromPath('image', file.path));
      
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      
      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        print("Search similar cases failed: ${response.statusCode} ${response.body}");
        return [];
      }
    } catch (e) {
      print("Error finding similar cases: $e");
      return [];
    }
  }

  Future<bool> finalizeScan(Map<String, dynamic> payload) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/scans/finalize'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(payload),
      );
      return response.statusCode == 200;
    } catch (e) {
      print("Error finalizing scan: $e");
      return false;
    }
  }

  Future<List<dynamic>> getAllScans() async {
    try {
      final response = await http.get(Uri.parse('$baseUrl/scans'));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['scans'] ?? [];
      } else {
        print("Failed to load scans: ${response.statusCode}");
        return [];
      }
    } catch (e) {
      print("Error loading scans: $e");
      return [];
    }
  }

  Future<List<dynamic>> getConsultations({String? type}) async {
    // Build query parameters
    final queryParams = <String, String>{};
    if (type != null) queryParams['consultation_type'] = type;
    
    final uri = Uri.parse('$baseUrl/consultations').replace(queryParameters: queryParams);
    
    try {
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to load consultations: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching consultations: $e');
    }
  }

  Future<Map<String, dynamic>> extractGenogram(String patientId, {String? transcript}) async {
    try {
      final uri = Uri.parse('$baseUrl/patients/$patientId/genogram/extract');
      var request = http.MultipartRequest('POST', uri);
      
      if (transcript != null && transcript.isNotEmpty) {
        request.fields['transcript'] = transcript;
      }
      
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
         return json.decode(response.body);
      } else {
         return {'nodes': [], 'edges': []};
      }
    } catch (e) {
      print("Genogram API Error: $e");
      return {'nodes': [], 'edges': []};
    }
  }

  Future<Map<String, dynamic>> getDashboardStats() async {
    final url = Uri.parse('$baseUrl/dashboard/stats');
    try {
      final response = await http.get(url);

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to load stats: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching stats: $e');
    }
  }

  Future<List<dynamic>> getAllPatients() async {
    final url = Uri.parse('$baseUrl/patients');
    try {
      final response = await http.get(url);

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to load patients: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching patients: $e');
    }
  }

  Future<String> chatAboutScan(String imagePath, String message, {Map<String, dynamic>? region}) async {
    final url = Uri.parse('$baseUrl/scan/chat');
    try {
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'image_path': imagePath,
          'message': message,
          'region': region,
        }),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['response'] as String;
      } else {
        throw Exception('Chat failed: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error during chat: $e');
    }
  }

  Future<Map<String, dynamic>> getAdminStats() async {
    final url = Uri.parse('$baseUrl/admin/stats');
    try {
      final response = await http.get(url);
      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to load admin stats: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error fetching admin stats: $e');
    }
  }

  Future<String> exportFinetuningData() async {
    final url = Uri.parse('$baseUrl/admin/dataset/export');
    try {
      final response = await http.get(url);
      if (response.statusCode == 200) {
        return response.body;
      } else {
        throw Exception('Failed to export dataset: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error exporting dataset: $e');
    }
  }

  Future<Uint8List> exportFinetuningDataZip(List<String> caseIds) async {
    final url = Uri.parse('$baseUrl/admin/dataset/export_zip');
    try {
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'case_ids': caseIds}),
      );
      if (response.statusCode == 200) {
        return response.bodyBytes;
      } else {
        throw Exception('Failed to export ZIP dataset: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error exporting ZIP dataset: $e');
    }
  }

  Future<Map<String, dynamic>> generateClinicalReport({
    required String imagePath,
    required String modality,
    required List<dynamic> findings,
    required String assessment,
    required String recommendation,
    required List<Map<String, dynamic>> doctorAnnotations,
    required String doctorDiagnosis,
    String patientName = 'John Doe',
    String patientDob = '05/12/1978',
    String referringPhysician = 'Dr. Jane Smith',
  }) async {
    final url = Uri.parse('$baseUrl/scan/generate-report');
    try {
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'image_path': imagePath,
          'modality': modality,
          'findings': findings,
          'assessment': assessment,
          'recommendation': recommendation,
          'doctor_annotations': doctorAnnotations,
          'doctor_diagnosis': doctorDiagnosis,
          'patient_name': patientName,
          'patient_dob': patientDob,
          'referring_physician': referringPhysician,
        }),
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to generate report: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Error generating clinical report: $e');
    }
  }
}
