import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:file_picker/file_picker.dart';
import '../services/clinic_api_service.dart';
import 'scan_analysis_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const Color deepPurple = Color(0xFF860CFF);
  static const Color lightPurple = Color(0xFFF3E7FD);

  Future<void> _analyzeScan() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) return;

    final filePath = result.files.single.path;
    if (filePath == null) return;

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScanAnalysisScreen(imagePath: filePath),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildTopBar(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Stat cards from admin/stats
                    FutureBuilder<Map<String, dynamic>>(
                      future: ClinicApiService().getAdminStats(),
                      builder: (context, statsSnapshot) {
                        final stats = statsSnapshot.data ?? {};
                        final totalAnalyses = stats['total_analyses'] ?? 0;
                        final reviewed = stats['reviewed_analyses'] ?? 0;
                        final pending = stats['pending_reviews'] ?? 0;
                        final modalitiesCovered = stats['modalities_covered'] ?? 0;
                        return Row(
                          children: [
                            Expanded(child: _buildStatCard(
                              title: 'Total Analyses',
                              value: totalAnalyses.toString(),
                              iconPath: 'assets/icons/scan-duotone.svg',
                              iconColor: deepPurple,
                              iconBgColor: lightPurple,
                            )),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(
                              title: 'Reviewed Analyses',
                              value: reviewed.toString(),
                              iconPath: 'assets/icons/shield-check-duotone.svg',
                              iconColor: const Color(0xFF10B981),
                              iconBgColor: const Color(0xFFD1FAE5),
                            )),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(
                              title: 'Pending Reviews',
                              value: pending.toString(),
                              iconPath: 'assets/icons/hourglass-medium-duotone.svg',
                              iconColor: const Color(0xFFF59E0B),
                              iconBgColor: const Color(0xFFFEF3C7),
                            )),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(
                              title: 'Modalities Covered',
                              value: modalitiesCovered.toString(),
                              iconPath: 'assets/icons/image-square-duotone.svg',
                              iconColor: const Color(0xFF4338CA),
                              iconBgColor: const Color(0xFFE0E7FF),
                            )),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 32),
                    // Recent Analyses grid — same source as Analyses tab
                    FutureBuilder<List<dynamic>>(
                      future: ClinicApiService().getAllScans(),
                      builder: (context, scansSnapshot) {
                        final scans = scansSnapshot.data ?? [];
                        // Map scans to the shape _buildRecentAnalysis expects
                        final cases = scans.map((s) {
                          final analysis = (s['analysis'] as Map<String, dynamic>?) ?? {};
                          return {
                            'case_id': s['scan_id'],
                            'image_path': s['image_path'] ?? '',
                            'modality': analysis['modality'] ?? 'Unknown',
                            'diagnosis': analysis['diagnosis'] ?? 'Pending Review',
                            'created_at': s['created_at'] ?? '',
                            'findings': analysis['findings'] ?? [],
                            'assessment': analysis['assessment'],
                            'recommendation': analysis['recommendation'],
                            'doctor_annotations': analysis['doctor_annotations'] ?? [],
                          };
                        }).toList();
                        return _buildRecentAnalysis(cases);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(32, 20, 32, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB), width: 1)),
      ),
      child: Row(
        children: [
          const Text('Dashboard', style: TextStyle(
            fontFamily: 'Ronzino', fontSize: 22,
            fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E),
          )),
          const Spacer(),
          FilledButton.icon(
            onPressed: _analyzeScan,
            icon: SvgPicture.asset('assets/icons/scan.svg', width: 18, height: 18,
              colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn)),
            label: const Text('New Analysis', style: TextStyle(
              fontFamily: 'Ronzino', fontSize: 13,
              fontWeight: FontWeight.w500, color: Colors.white,
            )),
            style: FilledButton.styleFrom(
              backgroundColor: deepPurple,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String title, required String value,
    required String iconPath, required Color iconColor, required Color iconBgColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text(title, style: const TextStyle(
                fontFamily: 'Ronzino', fontSize: 13,
                fontWeight: FontWeight.w400, color: Color(0xFF6B7280),
              ), overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(
                  color: iconBgColor, borderRadius: BorderRadius.circular(8),
                ),
                child: Center(child: SvgPicture.asset(iconPath, width: 20, height: 20,
                  colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn))),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(value, style: const TextStyle(
            fontFamily: 'Ronzino', fontSize: 36,
            fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E),
          )),
        ],
      ),
    );
  }

  Widget _buildRecentAnalysis(List<dynamic> allCases) {
    // Take the 6 most recent cases (already sorted DESC from backend)
    final recentCases = allCases.take(6).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Recent Analyses', style: TextStyle(
          fontFamily: 'Ronzino', fontSize: 17,
          fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E),
        )),
        const SizedBox(height: 16),
        if (recentCases.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(40),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: const Center(child: Text(
              'No finalized analyses yet. Use "Analyze Scan" to get started.',
              style: TextStyle(fontFamily: 'Ronzino', color: Color(0xFF6B7280)),
              textAlign: TextAlign.center,
            )),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              childAspectRatio: 1.4,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
            ),
            itemCount: recentCases.length,
            itemBuilder: (context, index) {
              final caseData = recentCases[index];
              final modality = (caseData['modality'] ?? 'Unknown').toString().toUpperCase();
              final diagnosis = caseData['diagnosis'] ?? 'Pending Review';
              final dateStr = (caseData['created_at'] ?? '').toString().split(' ')[0];
              final imagePath = caseData['image_path'] ?? '';
              final imageUrl = imagePath.isNotEmpty ? '${ClinicApiService.baseUrl}/$imagePath' : null;

              return InkWell(
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(
                    builder: (_) => ScanAnalysisScreen(
                      imagePath: imagePath.isNotEmpty ? imagePath : 'Unknown',
                      preloadedData: {
                        'findings': caseData['findings'] ?? [],
                        'assessment': caseData['assessment'],
                        'recommendation': caseData['recommendation'],
                        'doctor_annotations': caseData['doctor_annotations'] ?? [],
                        'modality': caseData['modality'] ?? 'Unknown',
                        'image_path': imagePath,
                        'diagnosis': diagnosis,
                      },
                    ),
                  ));
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Image thumbnail
                        Expanded(
                          flex: 3,
                          child: Container(
                            color: const Color(0xFFF3F4F6),
                            child: imageUrl != null
                              ? Image.network(imageUrl, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.grey)))
                              : const Center(child: Icon(Icons.image, size: 40, color: Colors.grey)),
                          ),
                        ),
                        // Info row
                        Expanded(
                          flex: 2,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE0E7FF),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        modality,
                                        style: const TextStyle(
                                          fontFamily: 'Ronzino', fontSize: 10,
                                          fontWeight: FontWeight.w700, color: Color(0xFF4338CA),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  diagnosis,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Ronzino', fontSize: 12,
                                    fontWeight: FontWeight.w600, color: Color(0xFF1A1A2E),
                                  ),
                                ),
                                Text(
                                  dateStr,
                                  style: const TextStyle(
                                    fontFamily: 'Ronzino', fontSize: 11, color: Color(0xFF9CA3AF),
                                  ),
                                ),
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
      ],
    );
  }
}
