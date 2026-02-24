import 'package:flutter/material.dart';
import '../services/clinic_api_service.dart';
import 'scan_analysis_screen.dart';

class ScanHistoryScreen extends StatefulWidget {
  const ScanHistoryScreen({super.key});

  @override
  State<ScanHistoryScreen> createState() => _ScanHistoryScreenState();
}

class _ScanHistoryScreenState extends State<ScanHistoryScreen> {
  bool _isLoading = true;
  List<dynamic> _scans = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchScans();
  }

  Future<void> _fetchScans() async {
    try {
      final scans = await ClinicApiService().getAllScans();
      if (!mounted) return;
      setState(() {
        _scans = scans;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load scan history: $e';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFFAFAFA),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(32, 20, 32, 20),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB), width: 1)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Analyses', style: TextStyle(fontFamily: 'Ronzino', fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E))),
                    SizedBox(height: 2),
                    Text('Browse and review all past analyses', style: TextStyle(fontFamily: 'Ronzino', fontSize: 14, color: Color(0xFF6B7280))),
                  ],
                ),
                FilledButton.icon(
                  onPressed: _fetchScans,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Refresh', style: TextStyle(fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w500)),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF3F4F6),
                    foregroundColor: const Color(0xFF374151),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
          
          Expanded(
            child: _isLoading 
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF860CFF)))
                : _error != null
                    ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red, fontFamily: 'Ronzino')))
                    : _scans.isEmpty
                        ? const Center(child: Text("No analyses found.", style: TextStyle(color: Colors.grey, fontFamily: 'Ronzino', fontSize: 18)))
                        : GridView.builder(
                            padding: const EdgeInsets.all(32),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              childAspectRatio: 0.8,
                              crossAxisSpacing: 24,
                              mainAxisSpacing: 24,
                            ),
                            itemCount: _scans.length,
                            itemBuilder: (context, index) {
                              final scan = _scans[index];
                              final analysis = scan['analysis'] ?? {};
                              final patientId = scan['patient_id'] ?? 'Unknown';
                              final date = scan['created_at'] != null ? scan['created_at'].toString().split(' ')[0] : 'Unknown Date';
                              final modality = analysis['modality'] ?? 'Analysis';
                              final imagePath = scan['image_path'] ?? '';
                              final imageUrl = imagePath.isNotEmpty ? '${ClinicApiService.baseUrl}/$imagePath' : null;
                              
                              int findingsCount = 0;
                              if (analysis['findings'] is List) {
                                findingsCount = (analysis['findings'] as List).length;
                              }

                              return InkWell(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => ScanAnalysisScreen(
                                        imagePath: imagePath.isNotEmpty ? imagePath : 'Unknown',
                                        preloadedData: {
                                            'findings': analysis['findings'] ?? [],
                                            'assessment': analysis['assessment'],
                                            'recommendation': analysis['recommendation'],
                                            'doctor_annotations': analysis['doctor_annotations'] ?? [],
                                            'modality': modality,
                                            'image_path': imagePath,
                                            // Diagnosis is stored INSIDE the analysis blob when finalized
                                            'diagnosis': analysis['diagnosis'] ?? 'Pending Review',
                                        },
                                      ),
                                    ),
                                  );
                                },
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: const Color(0xFFE5E7EB)),
                                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10, offset: const Offset(0, 4))],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        // Image thumbnail
                                        Expanded(
                                          flex: 3,
                                          child: Container(
                                            color: const Color(0xFFF3F4F6),
                                            child: imageUrl != null
                                              ? Image.network(imageUrl, fit: BoxFit.cover, errorBuilder: (_,__,___) => const Center(child: Icon(Icons.broken_image, color: Colors.grey)))
                                              : const Center(child: Icon(Icons.image, size: 40, color: Colors.grey)),
                                          ),
                                        ),
                                        // Content
                                        Expanded(
                                          flex: 2,
                                          child: Padding(
                                            padding: const EdgeInsets.all(16),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                      decoration: BoxDecoration(color: const Color(0xFFF3E7FD), borderRadius: BorderRadius.circular(4)),
                                                      child: Text(modality.toString().toUpperCase(), style: const TextStyle(fontFamily: 'Ronzino', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF860CFF))),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    Text('Patient: $patientId', style: const TextStyle(fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF1F2937))),
                                                  ],
                                                ),
                                                Row(
                                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                  children: [
                                                    Text(date, style: const TextStyle(fontFamily: 'Ronzino', fontSize: 12, color: Color(0xFF6B7280))),
                                                    Row(
                                                      children: [
                                                        const Icon(Icons.analytics_outlined, size: 14, color: Color(0xFF9CA3AF)),
                                                        const SizedBox(width: 4),
                                                        Text('$findingsCount findings', style: const TextStyle(fontFamily: 'Ronzino', fontSize: 12, color: Color(0xFF6B7280))),
                                                      ],
                                                    ),
                                                  ],
                                                )
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
