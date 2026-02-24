import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import '../services/clinic_api_service.dart';
import '../widgets/main_layout.dart';
import 'package:flutter_svg/flutter_svg.dart';

class ScanAnalysisScreen extends StatefulWidget {
  final String imagePath;
  final Map<String, dynamic>? preloadedData; // If provided, opens in Review Mode

  const ScanAnalysisScreen({super.key, required this.imagePath, this.preloadedData});

  @override
  State<ScanAnalysisScreen> createState() => _ScanAnalysisScreenState();
}

class _ScanAnalysisScreenState extends State<ScanAnalysisScreen> with SingleTickerProviderStateMixin {
  bool _isAnalyzing = true;
  String? _error;
  Map<String, dynamic>? _analysisResults;
  bool _isFinalizing = false;
  bool _isGeneratingReport = false;
  // Report cache: avoids re-calling the backend if nothing changed
  Map<String, dynamic>? _cachedReport;
  String? _reportCacheKey;

  // Real-time progress from backend SSE
  String _progressStage = 'Connecting to analysis server';
  String _progressDetail = 'Establishing connection…';
  
  // Doctor's Annotations
  List<Map<String, dynamic>> _doctorAnnotations = [];
  int? _hoveredAnnotationIndex; // Tracking which doctor's annotation is hovered
  int? _selectedAnnotationIndex; // Tracking which annotation is explicitly selected for chat

  String _annotationMode = 'pan'; // 'pan', 'pin', 'box'
  Offset? _dragStart;
  Offset? _dragCurrent;

  late TabController _tabController;
  final ScrollController _rightScroll = ScrollController();
  final GlobalKey _annotationsKey = GlobalKey();
  Offset? _mousePosition;

  // Similar Cases RAG
  bool _isSearchingCases = true;
  List<dynamic>? _similarCases;

  // Final Review Form
  final TextEditingController _diagnosisController = TextEditingController();

  final ValueNotifier<bool> _repaintTrigger = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    
    if (widget.preloadedData != null) {
      // Review Mode: Populate state from existing hospital case
      setState(() {
        _isAnalyzing = false;
        _isSearchingCases = false;
        _similarCases = []; // Don't search for similar cases when viewing a history case

        final data = widget.preloadedData!;
        _analysisResults = {
          'findings': data['findings'] ?? [],
          'modality': data['modality'] ?? 'unknown',
          'image_path': data['image_path'] ?? widget.imagePath,
          if (data['assessment'] != null) 'assessment': data['assessment'],
          if (data['recommendation'] != null) 'recommendation': data['recommendation'],
        };
        
        // Load doctor annotations if available
        if (data['doctor_annotations'] != null) {
          _doctorAnnotations = List<Map<String, dynamic>>.from(data['doctor_annotations']);
        }
        
        if (data['diagnosis'] != null && data['diagnosis'] != 'Pending Review') {
          _diagnosisController.text = data['diagnosis'];
        }
      });
    } else {
      // Normal Mode: stream real-time progress from backend
      _analyzeScan();
      _fetchSimilarCases();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _rightScroll.dispose();
    _repaintTrigger.dispose();
    super.dispose();
  }

  Future<void> _analyzeScan() async {
    try {
      // Step 1: Upload the image and get a request_id
      final uri = Uri.parse('${ClinicApiService.baseUrl}/scan/detect');
      final request = http.MultipartRequest('POST', uri);
      request.files.add(await http.MultipartFile.fromPath('image', widget.imagePath));
      final streamed = await request.send();
      final uploadResponse = await http.Response.fromStream(streamed);

      if (!mounted) return;

      if (uploadResponse.statusCode != 200) {
        String errorMsg = 'Upload failed: ${uploadResponse.statusCode}';
        try {
          final body = json.decode(uploadResponse.body);
          errorMsg = body['detail'] ?? errorMsg;
        } catch (_) {}
        setState(() { _error = errorMsg; _isAnalyzing = false; });
        return;
      }

      final requestId = json.decode(uploadResponse.body)['request_id'] as String;

      // Step 2: Poll for progress every 500ms
      final pollUri = Uri.parse('${ClinicApiService.baseUrl}/scan/progress/$requestId');
      while (mounted) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (!mounted) return;

        try {
          final pollResponse = await http.get(pollUri);
          if (pollResponse.statusCode != 200) continue;

          final data = json.decode(pollResponse.body) as Map<String, dynamic>;
          final status = data['status'] as String? ?? 'running';

          if (status == 'running') {
            setState(() {
              _progressStage = data['stage'] as String? ?? _progressStage;
              _progressDetail = data['detail'] as String? ?? _progressDetail;
            });
          } else if (status == 'done') {
            setState(() {
              _analysisResults = Map<String, dynamic>.from(data['result'] as Map);
              _isAnalyzing = false;
            });
            return;
          } else if (status == 'error') {
            setState(() {
              _error = data['message'] as String? ?? 'Analysis failed';
              _isAnalyzing = false;
            });
            return;
          }
        } catch (_) {
          // Network hiccup on a single poll — just retry
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error connecting to analysis server: $e';
        _isAnalyzing = false;
      });
    }
  }

  Future<void> _fetchSimilarCases() async {
    try {
      final cases = await ClinicApiService().searchSimilarCases(File(widget.imagePath));
      if (!mounted) return;
      setState(() {
        _similarCases = cases;
        _isSearchingCases = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearchingCases = false;
        // Keep _similarCases null or empty on error
      });
    }
  }

  Future<void> _finalizeScan() async {
    if (_analysisResults == null) return;
    
    setState(() => _isFinalizing = true);
    try {
      final payload = {
        'patient_id': 'PATIENT-123',
        'image_path': _analysisResults!['image_path'] ?? widget.imagePath,
        'analysis': {
          'findings': _analysisResults!['findings'] ?? [],
          'doctor_annotations': _doctorAnnotations,
          if (_analysisResults!['assessment'] != null) 'assessment': _analysisResults!['assessment'],
          if (_analysisResults!['recommendation'] != null) 'recommendation': _analysisResults!['recommendation'],
        },
        'title': 'Analysis',
        'description': 'AI and Doctor Analysis',
        'diagnosis': _diagnosisController.text.trim().isEmpty ? 'Pending Review' : _diagnosisController.text.trim(),
        'modality': _analysisResults!['modality'] ?? 'unknown',
        'contributing_doctor': 'Dr. Sam Hellena'
      };

      final success = await ClinicApiService().finalizeScan(payload);

      if (!mounted) return;
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Scan finalized and saved to repository!'), backgroundColor: Colors.green),
        );
        Navigator.pop(context);
        mainLayoutKey.currentState?.switchToAnalyses();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to finalize scan. Please try again.'), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error finalizing scan: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() => _isFinalizing = false);
      }
    }
  }

  // ─── Clinical Report ─────────────────────────────────────────────────────────

  // Cache key: a cheap fingerprint of the inputs used to generate the last report.
  // If nothing changed, we can re-show the cached report instantly.
  String _buildReportCacheKey() {
    final data = _analysisResults ?? {};
    return [
      data['image_path'] ?? '',
      data['modality'] ?? '',
      (data['findings'] as List?)?.length.toString() ?? '0',
      data['assessment'] ?? '',
      data['recommendation'] ?? '',
      _doctorAnnotations.length.toString(),
      _doctorAnnotations.map((a) => a['note'] ?? '').join('|'),
      _diagnosisController.text.trim(),
    ].join('__');
  }

  Future<void> _generateReport() async {
    if (_analysisResults == null) return;

    // ── Cache hit: re-show dialog instantly without calling the backend
    final cacheKey = _buildReportCacheKey();
    if (_cachedReport != null && _reportCacheKey == cacheKey) {
      final r = _cachedReport!;
      _showReportDialog(
        reportText: r['report'] as String,
        generatedAt: r['generated_at'] as String,
        imagePath: r['image_path'] as String,
        modality: r['modality'] as String,
        patientName: r['patient_name'] as String,
        patientDob: r['patient_dob'] as String,
        referringPhysician: r['referring_physician'] as String,
        examLabel: r['exam_label'] as String,
      );
      return;
    }

    setState(() => _isGeneratingReport = true);

    try {
      final data = _analysisResults!;
      final imagePath = data['image_path'] ?? widget.imagePath;
      final modality = data['modality']?.toString() ?? 'Unknown';

      final result = await ClinicApiService().generateClinicalReport(
        imagePath: imagePath,
        modality: modality,
        findings: (data['findings'] as List?) ?? [],
        assessment: data['assessment']?.toString() ?? '',
        recommendation: data['recommendation']?.toString() ?? '',
        doctorAnnotations: _doctorAnnotations,
        doctorDiagnosis: _diagnosisController.text.trim(),
        // Dummy patient info — replace with real patient context when available
        patientName: 'John Doe',
        patientDob: '05/12/1978',
        referringPhysician: 'Dr. Jane Smith',
      );

      if (!mounted) return;

      // Save to cache
      _cachedReport = {
        ...result,
        'image_path': imagePath,
        'modality': modality,
      };
      _reportCacheKey = cacheKey;

      setState(() => _isGeneratingReport = false);

      _showReportDialog(
        reportText: result['report'] as String? ?? 'Report could not be generated.',
        generatedAt: result['generated_at'] as String? ?? '',
        imagePath: imagePath,
        modality: modality,
        patientName: result['patient_name'] as String? ?? 'John Doe',
        patientDob: result['patient_dob'] as String? ?? '05/12/1978',
        referringPhysician: result['referring_physician'] as String? ?? 'Dr. Jane Smith',
        examLabel: result['exam_label'] as String? ?? modality.toUpperCase(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isGeneratingReport = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to generate report: $e'), backgroundColor: Colors.red),
      );
    }
  }

  void _showReportDialog({
    required String reportText,
    required String generatedAt,
    required String imagePath,
    required String modality,
    required String patientName,
    required String patientDob,
    required String referringPhysician,
    required String examLabel,
  }) {
    const _purple = Color(0xFF860CFF);

    // Parse report into sections for styled rendering
    final sections = _parseReportSections(reportText);

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => ScaffoldMessenger(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860, maxHeight: 900),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 40, offset: const Offset(0, 16)),
                  ],
                ),
                child: Column(
                  children: [
                // ── Header bar ─────────────────────────────────────────────────────
                // ── Header ───────────────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.fromLTRB(28, 24, 20, 20),
                  decoration: const BoxDecoration(
                    color: Color(0xFF1A1A2E),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40, height: 40,
                        decoration: BoxDecoration(
                          color: _purple, borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.description_outlined, color: Colors.white, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Clinical Report', style: TextStyle(
                              fontFamily: 'Ronzino', fontSize: 18, fontWeight: FontWeight.w800,
                              color: Colors.white,
                            )),
                            Text('Generated $generatedAt · ${modality.toUpperCase()}',
                              style: const TextStyle(
                                fontFamily: 'Ronzino', fontSize: 12, color: Color(0xFF9CA3AF),
                              )),
                          ],
                        ),
                      ),
                      // Copy All
                      Tooltip(
                        message: 'Copy full report',
                        child: InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: reportText));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Report copied to clipboard'), backgroundColor: Color(0xFF860CFF)),
                            );
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white.withOpacity(0.2)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.copy_outlined, size: 15, color: Colors.white),
                                SizedBox(width: 6),
                                Text('Copy All', style: TextStyle(
                                  fontFamily: 'Ronzino', fontSize: 13, color: Colors.white, fontWeight: FontWeight.w500,
                                )),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white70, size: 22),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),

                // ── Body ─────────────────────────────────────────────────────
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(28, 24, 28, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Report sections
                        // ── Patient Info Card ─────────────────────────────────────
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          margin: const EdgeInsets.only(bottom: 24),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8F5FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE9D5FF)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('PATIENT INFORMATION',
                                style: TextStyle(
                                  fontFamily: 'Ronzino', fontSize: 10, fontWeight: FontWeight.w800,
                                  color: Color(0xFF860CFF), letterSpacing: 1.2,
                                )),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(child: _infoRow('PATIENT', patientName)),
                                  Expanded(child: _infoRow('DOB', patientDob)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: _infoRow('EXAM', examLabel)),
                                  Expanded(child: _infoRow('DATE OF EXAM', generatedAt)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _infoRow('REFERRING PHYSICIAN', referringPhysician),
                            ],
                          ),
                        ),
                        // ── MedGemma-generated sections ───────────────────────────
                        ...sections.map((section) => _buildReportSection(section['header']!, section['body']!, _purple)),


                        const SizedBox(height: 32),
                        const Divider(color: Color(0xFFE5E7EB)),
                        const SizedBox(height: 20),

                        // ── Annotated Image Section (only if annotations exist) ─
                        if (_doctorAnnotations.isNotEmpty) ...[
                          Row(
                            children: [
                              const Icon(Icons.photo_outlined, size: 18, color: Color(0xFF4B5563)),
                              const SizedBox(width: 8),
                              const Text('Annotated Imaging', style: TextStyle(
                                fontFamily: 'Ronzino', fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF1F2937),
                              )),
                              const Spacer(),
                              _AnnotatedImageDownloadButton(
                                imagePath: imagePath,
                                doctorAnnotations: _doctorAnnotations,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Image preview WITH live annotation overlay
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              height: 260,
                              width: double.infinity,
                              color: Colors.black87,
                              child: _buildAnnotatedImagePreview(imagePath),
                            ),
                          ),
                        ],

                        // ── Annotation chips with copy buttons ────────────────
                        if (_doctorAnnotations.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          const Text('Specialist Annotations', style: TextStyle(
                            fontFamily: 'Ronzino', fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF1F2937),
                          )),
                          const SizedBox(height: 12),
                          ..._doctorAnnotations.asMap().entries.map((entry) {
                            final i = entry.key;
                            final ann = entry.value;
                            final note = ann['note']?.toString() ?? '';
                            final label = String.fromCharCode(65 + i);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF9FAFB),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFE5E7EB)),
                                ),
                                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 26, height: 26,
                                      decoration: BoxDecoration(
                                        color: _purple, shape: BoxShape.circle,
                                      ),
                                      child: Center(
                                        child: Text(label, style: const TextStyle(
                                          color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold,
                                        )),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(note, style: const TextStyle(
                                        fontFamily: 'Ronzino', fontSize: 14, color: Color(0xFF374151), height: 1.5,
                                      )),
                                    ),
                                    // Copy icon
                                    Tooltip(
                                      message: 'Copy annotation',
                                      child: InkWell(
                                        onTap: () {
                                          Clipboard.setData(ClipboardData(text: 'Region $label: $note'));
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text('Region $label copied'),
                                              backgroundColor: _purple,
                                              duration: const Duration(seconds: 1),
                                            ),
                                          );
                                        },
                                        borderRadius: BorderRadius.circular(6),
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Icon(Icons.copy_outlined, size: 16, color: Colors.grey[500]),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),

                // ── Footer ───────────────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.fromLTRB(28, 12, 28, 16),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                  ),
                   child: Text(
                    'AI-generated report. Verify before clinical use.',
                    style: TextStyle(fontFamily: 'Ronzino', fontSize: 11,
                      color: Colors.grey[400], fontStyle: FontStyle.italic),
                  ),
                ),
              ],
            ),
          ),
        ),
        ),   // closes Dialog body:
        ),   // closes Scaffold
      ),     // closes ScaffoldMessenger
    );
  }

  /// Parse the flat report text into header+body pairs for styled rendering.
  List<Map<String, String>> _parseReportSections(String text) {
    final sections = <Map<String, String>>[];
    // Known section headers (uppercase)
    final headerPattern = RegExp(
      r'^(EXAM|DATE OF EXAM|FINDINGS|IMPRESSION \(ASSESSMENT\)|IMPRESSION|ASSESSMENT|RECOMMENDATION|CLINICAL INDICATION|COMPARISON|TECHNIQUE)\s*:',
      multiLine: true,
    );

    final matches = headerPattern.allMatches(text).toList();
    if (matches.isEmpty) {
      sections.add({'header': 'REPORT', 'body': text.trim()});
      return sections;
    }

    for (int i = 0; i < matches.length; i++) {
      final header = matches[i].group(1)!.trim();
      final bodyStart = matches[i].end;
      final bodyEnd = i + 1 < matches.length ? matches[i + 1].start : text.length;
      final body = text.substring(bodyStart, bodyEnd).trim();
      sections.add({'header': header, 'body': body});
    }
    return sections;
  }

  /// Small label + value pair used in the patient info card.
  Widget _infoRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(
          fontFamily: 'Ronzino', fontSize: 10, fontWeight: FontWeight.w700,
          color: Color(0xFF6B7280), letterSpacing: 0.6,
        )),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(
          fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w600,
          color: Color(0xFF1F2937),
        )),
      ],
    );
  }

  Widget _buildReportSection(String header, String body, Color accent) {
    final isImpression = header.contains('IMPRESSION') || header.contains('ASSESSMENT');
    final isFindings = header == 'FINDINGS';
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row with label pill + copy icon
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isImpression ? const Color(0xFFF3E7FD) : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  header,
                  style: TextStyle(
                    fontFamily: 'Ronzino', fontSize: 11, fontWeight: FontWeight.w700,
                    color: isImpression ? accent : const Color(0xFF6B7280),
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // Per-section copy button
              Builder(builder: (ctx) {
                return Tooltip(
                  message: 'Copy $header',
                  child: InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: '$header:\n$body'));
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text('$header copied'),
                          backgroundColor: accent,
                          duration: const Duration(seconds: 1),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Icon(Icons.copy_outlined, size: 14, color: Colors.grey[400]),
                    ),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: isFindings || isImpression
                ? const EdgeInsets.all(14)
                : EdgeInsets.zero,
            decoration: isFindings || isImpression
                ? BoxDecoration(
                    color: isImpression ? const Color(0xFFFAF5FF) : const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: isImpression ? const Color(0xFFE9D5FF) : const Color(0xFFE5E7EB)),
                  )
                : null,
            child: Text(
              body,
              style: TextStyle(
                fontFamily: 'Ronzino', fontSize: 14, height: 1.65,
                color: const Color(0xFF1F2937),
                fontWeight: isImpression ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the image with the doctor annotations drawn live on top.
  Widget _buildAnnotatedImagePreview(String imagePath) {
    final repaint = ValueNotifier<bool>(false);
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          // Base image
          _buildImagePreview(imagePath),
          // Annotation overlay — uses the same HotspotPainter as the workspace
          Positioned.fill(
            child: ValueListenableBuilder<bool>(
              valueListenable: repaint,
              builder: (_, __, ___) => CustomPaint(
                painter: HotspotPainter(
                  findings: const [],
                  doctorAnnotations: _doctorAnnotations,
                  hoveredAnnotationIndex: null,
                  selectedAnnotationIndex: null,
                  imagePath: imagePath,
                  repaintTrigger: repaint,
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _buildImagePreview(String imagePath) {
    if (imagePath.startsWith('http')) {
      return Image.network(imagePath, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 40)));
    } else if (!imagePath.startsWith('/')) {
      return Image.network('${ClinicApiService.baseUrl}/$imagePath', fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 40)));
    } else {
      return Image.file(File(imagePath), fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 40)));
    }
  }

  @override
  Widget build(BuildContext context) {
    List findings = [];
    if (_analysisResults != null && _analysisResults!['findings'] is List) {
      findings = _analysisResults!['findings'];
    }

    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      appBar: AppBar(
        leading: IconButton(
          icon: SvgPicture.asset(
            'assets/icons/arrow-left.svg',
            width: 24, height: 24,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Analysis Workspace', style: TextStyle(fontFamily: 'Ronzino', color: Color(0xFF1A1A2E), fontSize: 22, fontWeight: FontWeight.w700)),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Color(0xFF1A1A2E)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.0),
          child: Container(
            color: const Color(0xFFE5E7EB),
            height: 1.0,
          ),
        ),
        actions: [
          if (widget.preloadedData != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFD1FAE5)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.verified, color: Color(0xFF10B981), size: 16),
                    SizedBox(width: 8),
                    Text('Finalized Case', style: TextStyle(fontFamily: 'Ronzino', fontWeight: FontWeight.bold, color: Color(0xFF047857))),
                  ],
                ),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Row(
        children: [
          // Left Panel: Workspace (Image viewer with zoom & hotspots)
          Expanded(
            flex: 3,
            child: Container(
              color: Colors.black87,
              child: Stack(
                children: [
                  Center(
                    child: MouseRegion(
                      cursor: _annotationMode == 'pan' 
                          ? SystemMouseCursors.grab 
                          : (_annotationMode == 'pin' 
                              ? SystemMouseCursors.none 
                              : SystemMouseCursors.precise),
                      onHover: (event) {
                        if (_annotationMode != 'pan') {
                          setState(() => _mousePosition = event.localPosition);
                        }
                      },
                      onExit: (_) {
                        setState(() => _mousePosition = null);
                      },
                      child: InteractiveViewer(
                        minScale: 0.5,
                        maxScale: 5.0,
                        panEnabled: _annotationMode == 'pan',
                        boundaryMargin: const EdgeInsets.all(100),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            return Stack(
                              fit: StackFit.passthrough,
                              children: [
                                widget.preloadedData != null || widget.imagePath.startsWith('http')
                                ? Image.network(
                                    widget.imagePath.startsWith('http') ? widget.imagePath : '${ClinicApiService.baseUrl}/${widget.imagePath}',
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, size: 100, color: Colors.grey)),
                                  )
                                : Image.file(
                                    File(widget.imagePath),
                                    fit: BoxFit.contain,
                                  ),
                                if (!_isAnalyzing && _error == null)
                                  Positioned.fill(
                                    child: LayoutBuilder(builder: (context, paintConstraints) {
                                      return GestureDetector(
                                        onTapUp: _annotationMode == 'pin' ? (details) => _handleAddPin(details, paintConstraints.biggest) : null,
                                        onPanStart: _annotationMode == 'box' ? (details) {
                                          setState(() { _dragStart = details.localPosition; _dragCurrent = details.localPosition; });
                                        } : null,
                                        onPanUpdate: _annotationMode == 'box' ? (details) {
                                          setState(() { _dragCurrent = details.localPosition; });
                                        } : null,
                                        onPanEnd: _annotationMode == 'box' ? (details) => _handleBoxDrawEnd(paintConstraints.biggest) : null,
                                        child: CustomPaint(
                                          painter: HotspotPainter(
                                            findings: findings,
                                            doctorAnnotations: _doctorAnnotations,
                                            hoveredAnnotationIndex: _hoveredAnnotationIndex,
                                            selectedAnnotationIndex: _selectedAnnotationIndex,
                                            dragStart: _dragStart,
                                            dragCurrent: _dragCurrent,
                                            imagePath: widget.imagePath,
                                            repaintTrigger: _repaintTrigger,
                                          ),
                                        ),
                                      );
                                    }),
                                  )
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  if (!_isAnalyzing && _error == null) // Show controls when done
                    Positioned(
                      top: 16,
                      right: 16,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, spreadRadius: 1)],
                        ),
                        padding: const EdgeInsets.all(4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildModeButton('pan', Icons.pan_tool, 'Pan / Zoom'),
                            const SizedBox(width: 4),
                            _buildModeButton('pin', Icons.location_on, 'Drop Marker'),
                            const SizedBox(width: 4),
                            _buildModeButton('box', Icons.crop_square, 'Draw Region'),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    top: 16,
                    left: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: const [
                          Icon(Icons.zoom_in, color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Text('Pinch to zoom, drag to pan', style: TextStyle(color: Colors.white, fontSize: 12, fontFamily: 'Ronzino')),
                        ],
                      ),
                    ),
                  ),
                  if (_mousePosition != null && _annotationMode != 'pan')
                    Positioned(
                      left: _mousePosition!.dx,
                      top: _mousePosition!.dy,
                      child: IgnorePointer(
                        child: Transform.translate(
                          offset: _annotationMode == 'pin' 
                              ? const Offset(-12, -24) 
                              : const Offset(12, 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_annotationMode == 'pin') ...[
                                const Icon(
                                  Icons.location_on,
                                  color: Color(0xFF860CFF),
                                  size: 24,
                                  shadows: [Shadow(color: Colors.white, blurRadius: 4, offset: Offset(0, 1))],
                                ),
                                const SizedBox(width: 4),
                              ],
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(4),
                                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, spreadRadius: 1)]
                                ),
                                child: Text(
                                  _annotationMode == 'pin' ? 'Click to drop marker' : 'Drag to draw region',
                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontFamily: 'Ronzino'),
                                ),
                              )
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          
          // Right Panel: Results
          Expanded(
            flex: 2,
            child: Container(
              color: Colors.white,
              child: _buildRightPanel(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeButton(String mode, IconData icon, String tooltip) {
    final isSelected = _annotationMode == mode;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isSelected ? const Color(0xFF860CFF).withOpacity(0.1) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: () => setState(() => _annotationMode = mode),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              border: Border.all(color: isSelected ? const Color(0xFF860CFF) : Colors.transparent),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 20, color: isSelected ? const Color(0xFF860CFF) : Colors.grey[600]),
          ),
        ),
      ),
    );
  }

  void _handleAddPin(TapUpDetails details, Size renderSize) {
    if (_imageSizeCache[widget.imagePath] == null) return;
    
    final imageSize = _imageSizeCache[widget.imagePath]!;
    
    double scale = renderSize.width / imageSize.width;
    if (imageSize.height * scale > renderSize.height) {
      scale = renderSize.height / imageSize.height;
    }

    final double renderedWidth = imageSize.width * scale;
    final double renderedHeight = imageSize.height * scale;

    final double offsetX = (renderSize.width - renderedWidth) / 2;
    final double offsetY = (renderSize.height - renderedHeight) / 2;
    
    final localPosition = details.localPosition;
    
    if (localPosition.dx < offsetX || localPosition.dx > offsetX + renderedWidth ||
        localPosition.dy < offsetY || localPosition.dy > offsetY + renderedHeight) {
      return;
    }
    
    final xPercent = (localPosition.dx - offsetX) / renderedWidth;
    final yPercent = (localPosition.dy - offsetY) / renderedHeight;
    
    _promptForAnnotationNote(xPercent, yPercent, type: 'pin');
  }

  void _handleBoxDrawEnd(Size renderSize) {
    if (_dragStart == null || _dragCurrent == null || _imageSizeCache[widget.imagePath] == null) {
      setState(() { _dragStart = null; _dragCurrent = null; });
      return;
    }

    final imageSize = _imageSizeCache[widget.imagePath]!;
    double scale = renderSize.width / imageSize.width;
    if (imageSize.height * scale > renderSize.height) {
      scale = renderSize.height / imageSize.height;
    }

    final double renderedWidth = imageSize.width * scale;
    final double renderedHeight = imageSize.height * scale;
    final double offsetX = (renderSize.width - renderedWidth) / 2;
    final double offsetY = (renderSize.height - renderedHeight) / 2;
    
    final left = _dragStart!.dx < _dragCurrent!.dx ? _dragStart!.dx : _dragCurrent!.dx;
    final top = _dragStart!.dy < _dragCurrent!.dy ? _dragStart!.dy : _dragCurrent!.dy;
    final width = (_dragStart!.dx - _dragCurrent!.dx).abs();
    final height = (_dragStart!.dy - _dragCurrent!.dy).abs();
    
    if (width < 10 || height < 10) {
      setState(() { _dragStart = null; _dragCurrent = null; });
      return;
    }

    double xPercent = (left - offsetX) / renderedWidth;
    double yPercent = (top - offsetY) / renderedHeight;
    double wPercent = width / renderedWidth;
    double hPercent = height / renderedHeight;
    
    if (xPercent < 0) { wPercent += xPercent; xPercent = 0; }
    if (yPercent < 0) { hPercent += yPercent; yPercent = 0; }
    if (xPercent + wPercent > 1) { wPercent = 1.0 - xPercent; }
    if (yPercent + hPercent > 1) { hPercent = 1.0 - yPercent; }

    setState(() { _dragStart = null; _dragCurrent = null; });

    if (wPercent > 0 && hPercent > 0) {
      _promptForAnnotationNote(xPercent, yPercent, type: 'box', widthPercent: wPercent, heightPercent: hPercent);
    }
  }

  void _promptForAnnotationNote(double xPercent, double yPercent, {String type = 'pin', double? widthPercent, double? heightPercent}) {
    final noteController = TextEditingController();
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Annotation Note', style: TextStyle(fontFamily: 'Ronzino', fontSize: 18, fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 500, // Forces the dialog to be wider
          child: TextField(
            controller: noteController,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Enter your clinical observation...',
              hintStyle: TextStyle(fontFamily: 'Ronzino', color: Colors.grey, fontSize: 14, fontWeight: FontWeight.w400),
              border: OutlineInputBorder(),
            ),
            minLines: 5,
            maxLines: 5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontFamily: 'Ronzino')),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: noteController,
            builder: (context, value, child) {
              // Checks if the string is empty after removing whitespace
              final isValid = value.text.trim().isNotEmpty; 
              
              return ElevatedButton(
                // Setting onPressed to null automatically disables the button visually and functionally
                onPressed: isValid ? () {
                  setState(() {
                    _doctorAnnotations.add({
                      'type': type,
                      'x': xPercent,
                      'y': yPercent,
                      if (widthPercent != null) 'width': widthPercent,
                      if (heightPercent != null) 'height': heightPercent,
                      'note': noteController.text.trim(), // Truncates whitespace before saving
                      'timestamp': DateTime.now().toIso8601String(),
                    });
                  });
                  _tabController.animateTo(0); 
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    final ctx = _annotationsKey.currentContext;
                    if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
                  });
                  Navigator.pop(context);
                } : null, 
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF860CFF),
                  disabledBackgroundColor: const Color(0xFFE5E7EB), // Light gray when disabled
                  disabledForegroundColor: const Color(0xFF9CA3AF), // Darker gray text when disabled
                ),
                child: Text(
                  'Save Note', 
                  style: TextStyle(
                    color: isValid ? Colors.white : const Color(0xFF9CA3AF), 
                    fontFamily: 'Ronzino'
                  )
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRightPanel() {
    if (_isAnalyzing) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 32, height: 32,
                child: CircularProgressIndicator(
                  color: Color(0xFF860CFF),
                  strokeWidth: 3,
                ),
              ),
              const SizedBox(height: 28),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero)
                      .animate(animation),
                    child: child,
                  ),
                ),
                child: Column(
                  key: ValueKey(_progressStage),
                  children: [
                    Text(
                      _progressStage,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Ronzino', fontSize: 20,
                        color: Color(0xFF1F2937), fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _progressDetail,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Ronzino', fontSize: 14, color: Color(0xFF9CA3AF),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 64),
              const SizedBox(height: 16),
              Text('Analysis Failed', style: const TextStyle(fontFamily: 'Ronzino', fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF1F2937))),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Ronzino', fontSize: 14, color: Colors.red)),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _isAnalyzing = true;
                    _error = null;
                  });
                  _analyzeScan();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Retry Analysis'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF860CFF), foregroundColor: Colors.white),
              )
            ],
          ),
        ),
      );
    }

    final data = _analysisResults ?? {};
    final hasAssessment = data['assessment'] != null && data['assessment'].toString().isNotEmpty;
    final hasRecommendation = data['recommendation'] != null && data['recommendation'].toString().isNotEmpty;
    final findings = data['findings'] as List?;
    final modality = data['modality'] as String?;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Analysis Results', style: TextStyle(fontFamily: 'Ronzino', fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF1F2937))),
                  if (modality != null && modality != 'unknown')
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE0E7FF),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: const Color(0xFFC7D2FE)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.auto_awesome, size: 14, color: Color(0xFF4338CA)),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      modality.toUpperCase(),
                                      style: const TextStyle(fontFamily: 'Ronzino', fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF4338CA)),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TabBar(
                  controller: _tabController,
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  labelColor: const Color(0xFF860CFF),
                  unselectedLabelColor: const Color(0xFF6B7280),
                  labelStyle: const TextStyle(fontFamily: 'Ronzino', fontSize: 14, fontWeight: FontWeight.w700),
                  unselectedLabelStyle: const TextStyle(fontFamily: 'Ronzino', fontSize: 14, fontWeight: FontWeight.w500),
                  indicatorColor: const Color(0xFF860CFF),
                  indicatorWeight: 3,
                  tabs: const [
                    Tab(text: 'AI Analysis'),
                    Tab(text: 'Similar Cases'),
                  ],
                ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              TabBarView(
                controller: _tabController,
                children: [
                  // --- TAB 1: AI Analysis ---
                  SingleChildScrollView(
                    controller: _rightScroll,
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (findings == null || findings.isEmpty) ...[
                          const SizedBox(height: 100),
                          const Center(child: Text('No significant findings detected.', style: TextStyle(fontFamily: 'Ronzino', fontSize: 16, color: Colors.grey))),
                        ] else ...[
                          ...findings.asMap().entries.map((entry) {
                            final i = entry.key;
                            final f = entry.value as Map<String, dynamic>;
                            final label = f['label'] ?? 'Unknown';
                            final confidence = ((f['confidence'] ?? 0) * 100).toStringAsFixed(1);
                            final isHigh = (f['confidence'] ?? 0) >= 0.8;
                            
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isHigh ? const Color(0xFFFECACA) : const Color(0xFFFDE68A),
                                    width: 1,
                                  ),
                                  color: isHigh ? const Color(0xFFFFF5F5) : const Color(0xFFFFFBEB),
                                ),
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 28, height: 28,
                                      decoration: BoxDecoration(
                                        color: isHigh ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Center(child: Text('${i + 1}', style: TextStyle(
                                        fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w700,
                                        color: isHigh ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
                                      ))),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(label, style: const TextStyle(fontFamily: 'Ronzino', fontSize: 15, fontWeight: FontWeight.w700)),
                                        if (f['description'] != null && f['description'].toString().isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(f['description'].toString(),
                                            style: TextStyle(fontFamily: 'Ronzino', fontSize: 13, color: Colors.grey[700], height: 1.4),
                                          ),
                                        ],
                                      ],
                                    )),
                                    const SizedBox(width: 12),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isHigh ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text('$confidence%', style: const TextStyle(
                                        fontFamily: 'Ronzino', fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white,
                                      )),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          })
                        ],

                        if (hasAssessment) ...[
                          const SizedBox(height: 24),
                          Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color: const Color(0xFFEFF6FF),
                              border: Border.all(color: const Color(0xFFBFDBFE)),
                            ),
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: const [
                                  Icon(Icons.medical_information, size: 20, color: Color(0xFF2563EB)),
                                  SizedBox(width: 10),
                                  Text('Assessment', style: TextStyle(
                                    fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.w700,
                                    color: Color(0xFF1E40AF),
                                  )),
                                ]),
                                const SizedBox(height: 12),
                                Text(data['assessment'].toString(), style: const TextStyle(
                                  fontFamily: 'Ronzino', fontSize: 14, color: Color(0xFF1E3A8A), height: 1.5,
                                )),
                              ],
                            ),
                          ),
                        ],

                        if (hasRecommendation) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color: const Color(0xFFF0FDF4),
                              border: Border.all(color: const Color(0xFFBBF7D0)),
                            ),
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: const [
                                  Icon(Icons.assignment_outlined, size: 20, color: Color(0xFF16A34A)),
                                  SizedBox(width: 10),
                                  Text('Recommendation', style: TextStyle(
                                    fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.w700,
                                    color: Color(0xFF15803D),
                                  )),
                                ]),
                                const SizedBox(height: 12),
                                Text(data['recommendation'].toString(), style: const TextStyle(
                                  fontFamily: 'Ronzino', fontSize: 14, color: Color(0xFF14532D), height: 1.5,
                                )),
                              ],
                            ),
                          ),
                        ],
                        // --- Annotations Section ---
                        const SizedBox(height: 28),
                        Container(
                          key: _annotationsKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text("Doctor's Annotations", style: TextStyle(fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF1F2937))),
                              const SizedBox(height: 4),
                              const Text('Use the left panel to tap or drag to add clinical notes on the scan.', style: TextStyle(fontFamily: 'Ronzino', fontSize: 13, color: Colors.grey)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_doctorAnnotations.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(24),
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF9FAFB),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFE5E7EB)),
                            ),
                            child: const Center(
                              child: Text('No custom annotations yet.', style: TextStyle(fontFamily: 'Ronzino', color: Colors.grey)),
                            ),
                          )
                        else
                          ..._doctorAnnotations.asMap().entries.map((entry) {
                            final i = entry.key;
                            final note = entry.value['note'];
                            final isHovered = _hoveredAnnotationIndex == i;
                            final isSelected = _selectedAnnotationIndex == i;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: MouseRegion(
                                onEnter: (_) => setState(() => _hoveredAnnotationIndex = i),
                                onExit: (_) => setState(() => _hoveredAnnotationIndex = null),
                                child: GestureDetector(
                                  onTap: () => setState(() =>
                                    _selectedAnnotationIndex = (_selectedAnnotationIndex == i) ? null : i),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    decoration: BoxDecoration(
                                      color: isSelected ? const Color(0xFFF5F3FF) : (isHovered ? const Color(0xFFF9FAFB) : Colors.white),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isSelected ? const Color(0xFF860CFF) : (isHovered ? const Color(0xFFD8B4FE) : const Color(0xFFE5E7EB)),
                                        width: isSelected ? 2 : 1,
                                      ),
                                    ),
                                    padding: const EdgeInsets.all(16),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Container(
                                          width: 24, height: 24,
                                          decoration: BoxDecoration(
                                            color: isSelected ? const Color(0xFF860CFF) : (isHovered ? const Color(0xFFA855F7) : const Color(0xFF9CA3AF)),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Center(child: Text(String.fromCharCode(65 + i),
                                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(child: Text(note, style: const TextStyle(fontFamily: 'Ronzino', fontSize: 14, color: Color(0xFF374151), height: 1.4))),
                                        if (widget.preloadedData == null)
                                          IconButton(
                                            icon: const Icon(Icons.close, size: 16, color: Colors.grey),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                            onPressed: () => setState(() {
                                              _doctorAnnotations.removeAt(i);
                                              if (_hoveredAnnotationIndex == i) _hoveredAnnotationIndex = null;
                                              if (_selectedAnnotationIndex == i) _selectedAnnotationIndex = null;
                                              else if (_selectedAnnotationIndex != null && _selectedAnnotationIndex! > i) _selectedAnnotationIndex = _selectedAnnotationIndex! - 1;
                                            }),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        const SizedBox(height: 24),
                        const Text('Confirmed Diagnosis', style: TextStyle(fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF1F2937))),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _diagnosisController,
                          readOnly: widget.preloadedData != null,
                          maxLines: 4,
                          decoration: InputDecoration(
                            hintText: 'Enter final confirmed diagnosis...',
                            hintStyle: const TextStyle(fontSize: 14, color: Colors.grey),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
                            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF860CFF), width: 2)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                            filled: true, fillColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  
                  // --- TAB 2: Similar Cases ---
                  SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_isSearchingCases)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 40),
                              child: CircularProgressIndicator(color: Color(0xFF860CFF)),
                            ),
                          )
                        else if (_similarCases == null || _similarCases!.isEmpty)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 40),
                              child: Text("No similar cases found in repository.", style: TextStyle(fontFamily: 'Ronzino', color: Colors.grey)),
                            ),
                          )
                        else
                          ..._similarCases!.map((caseData) {
                            final title = caseData['title'] ?? 'Unknown Case';
                            final diagnosis = caseData['diagnosis'] ?? 'Pending Diagnosis';
                            final description = caseData['description'] ?? 'No description provided.';
                            final imagePath = caseData['image_path'];
                            final imageUrl = imagePath != null ? '${ClinicApiService.baseUrl}/$imagePath' : null;
                            
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: InkWell(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => ScanAnalysisScreen(
                                        imagePath: imagePath ?? 'Unknown',
                                        preloadedData: {
                                          'findings': caseData['findings'] ?? [],
                                          'doctor_annotations': caseData['doctor_annotations'] ?? [],
                                          'modality': caseData['modality'] ?? 'Unknown',
                                          'image_path': imagePath,
                                          'diagnosis': diagnosis,
                                        },
                                      ),
                                    ),
                                  );
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE5E7EB)),
                                    boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, spreadRadius: 1, offset: Offset(0, 2))],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (imageUrl != null)
                                          Container(
                                            height: 120,
                                            width: double.infinity,
                                            color: Colors.black,
                                            child: Image.network(imageUrl, fit: BoxFit.cover,
                                              errorBuilder: (context, error, stackTrace) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 40)),
                                            ),
                                          ),
                                        Padding(
                                          padding: const EdgeInsets.all(16),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(title, style: const TextStyle(fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF1F2937))),
                                              const SizedBox(height: 4),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(color: const Color(0xFFE0E7FF), borderRadius: BorderRadius.circular(4)),
                                                child: Text(diagnosis, style: const TextStyle(fontFamily: 'Ronzino', fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF4338CA))),
                                              ),
                                              const SizedBox(height: 12),
                                              Text(description, style: const TextStyle(fontFamily: 'Ronzino', fontSize: 14, color: Color(0xFF4B5563), height: 1.4), maxLines: 3, overflow: TextOverflow.ellipsis),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ],
              ),
              // Sticky footer: Report + Finalize buttons
              if (widget.preloadedData == null)
                Positioned(
                  left: 0, right: 0, bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: const Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 10, offset: const Offset(0, -3)),
                      ],
                    ),
                    child: Row(
                      children: [
                        // Generate Clinical Report button
                        Expanded(
                          flex: 5,
                          child: OutlinedButton.icon(
                            onPressed: _isGeneratingReport || _isAnalyzing || _analysisResults == null
                                ? null
                                : _generateReport,
                            icon: _isGeneratingReport
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF860CFF)))
                                : const Icon(Icons.description_outlined, size: 16),
                            label: Text(
                              _isGeneratingReport ? 'Generating…' : 'Clinical Report',
                              style: const TextStyle(fontFamily: 'Ronzino', fontWeight: FontWeight.w500, fontSize: 14),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF860CFF),
                              side: const BorderSide(color: Color(0xFF860CFF)),
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Finalize & Save button
                        Expanded(
                          flex: 6,
                          child: ElevatedButton(
                            onPressed: _isFinalizing || _isAnalyzing ? null : _finalizeScan,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF860CFF),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: const Color(0xFFD8B4FE),
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              elevation: 0,
                            ),
                            child: _isFinalizing
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Text('Finalize & Save', style: TextStyle(fontFamily: 'Ronzino', fontWeight: FontWeight.w500, fontSize: 15)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// Global cache for image sizes to avoid async decoding in paint
final Map<String, Size> _imageSizeCache = {};

class HotspotPainter extends CustomPainter {
  final List findings;
  final List<Map<String, dynamic>> doctorAnnotations;
  final int? hoveredAnnotationIndex;
  final int? selectedAnnotationIndex;
  final String imagePath;
  final Offset? dragStart;
  final Offset? dragCurrent;
  Size? _imageSize;
  final ValueNotifier<bool> _repaintTrigger;

  HotspotPainter({
    required this.findings,
    required this.doctorAnnotations,
    this.hoveredAnnotationIndex,
    this.selectedAnnotationIndex,
    required this.imagePath,
    this.dragStart,
    this.dragCurrent,
    required ValueNotifier<bool> repaintTrigger,
  })  : _repaintTrigger = repaintTrigger,
        super(repaint: repaintTrigger) {
    if (_imageSizeCache.containsKey(imagePath)) {
      _imageSize = _imageSizeCache[imagePath];
    } else {
      _decodeImageSize();
    }
  }

  Future<void> _decodeImageSize() async {
    try {
      late Uint8List bytes;
      // Use HTTP for server-relative paths or http URLs; otherwise read local file
      if (imagePath.startsWith('http')) {
        final response = await http.get(Uri.parse(imagePath));
        bytes = response.bodyBytes;
      } else if (!imagePath.startsWith('/')) {
        // Server-relative path (e.g. data/scans/...)
        final url = '${ClinicApiService.baseUrl}/$imagePath';
        final response = await http.get(Uri.parse(url));
        bytes = response.bodyBytes;
      } else {
        bytes = await File(imagePath).readAsBytes();
      }
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final size = Size(frame.image.width.toDouble(), frame.image.height.toDouble());
      _imageSizeCache[imagePath] = size;
      _imageSize = size;
      _repaintTrigger.value = !_repaintTrigger.value; // Force repaint
    } catch (e) {
      debugPrint("Could not decode image size: $e");
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (_imageSize == null) return;

    double scale = size.width / _imageSize!.width;
    if (_imageSize!.height * scale > size.height) {
      scale = size.height / _imageSize!.height;
    }

    final double renderedWidth = _imageSize!.width * scale;
    final double renderedHeight = _imageSize!.height * scale;

    final double offsetX = (size.width - renderedWidth) / 2;
    final double offsetY = (size.height - renderedHeight) / 2;

    if (dragStart != null && dragCurrent != null) {
      final rect = Rect.fromPoints(dragStart!, dragCurrent!);
      final activePaint = Paint()..color = const Color(0xFF860CFF).withOpacity(0.2)..style = PaintingStyle.fill;
      final activeStroke = Paint()..color = const Color(0xFF860CFF)..style = PaintingStyle.stroke..strokeWidth = 2.0;
      canvas.drawRect(rect, activePaint);
      canvas.drawRect(rect, activeStroke);
    }
    
    for (int i = 0; i < doctorAnnotations.length; i++) {
        final ann = doctorAnnotations[i];
        final type = ann['type'] ?? 'pin';
        final xPercent = ann['x'] as double;
        final yPercent = ann['y'] as double;
        final isHovered = i == hoveredAnnotationIndex;
        final isSelected = i == selectedAnnotationIndex;
        
        final color = isSelected ? const Color(0xFFC084FC) : (isHovered ? const Color(0xFFD8B4FE) : const Color(0xFF860CFF));
        final primaryColor = isSelected ? const Color(0xFF860CFF) : color;
        final strokeWidth = isSelected ? 3.0 : (isHovered ? 3.0 : 2.0);
        
        if (type == 'box') {
          final wPercent = (ann['width'] as num).toDouble();
          final hPercent = (ann['height'] as num).toDouble();
          
          final left = offsetX + (xPercent * renderedWidth);
          final top = offsetY + (yPercent * renderedHeight);
          final actW = wPercent * renderedWidth;
          final actH = hPercent * renderedHeight;
          final rect = Rect.fromLTWH(left, top, actW, actH);
          
          if (isHovered || isSelected) {
             final glowPaint = Paint()..color = primaryColor.withOpacity(0.2)..style = PaintingStyle.fill;
             canvas.drawRect(rect, glowPaint);
          }
          
          final boxPaint = Paint()
            ..color = primaryColor.withOpacity(0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth;
          canvas.drawRect(rect, boxPaint);
          
          final badgeCenter = Offset(left, top);
          final badgeP = Paint()..color = primaryColor..style = PaintingStyle.fill;
          canvas.drawCircle(badgeCenter, 12, badgeP);
          
          final textSpan = TextSpan(text: String.fromCharCode(65 + i), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold));
          final textPainter = TextPainter(text: textSpan, textDirection: TextDirection.ltr, textAlign: TextAlign.center)..layout();
          textPainter.paint(canvas, Offset(badgeCenter.dx - (textPainter.width / 2), badgeCenter.dy - (textPainter.height / 2)));
          
        } else {
          final dx = offsetX + (xPercent * renderedWidth);
          final dy = offsetY + (yPercent * renderedHeight);
          final center = Offset(dx, dy);
          
          if (isHovered || isSelected) {
            final glowPaint = Paint()
              ..shader = RadialGradient(
                colors: [primaryColor.withOpacity(0.5), primaryColor.withOpacity(0.1), primaryColor.withOpacity(0.0)],
                stops: const [0.2, 0.7, 1.0],
              ).createShader(Rect.fromCircle(center: center, radius: 40))
              ..style = PaintingStyle.fill;
            canvas.drawCircle(center, 40, glowPaint);
          }
          
          final pinPaint = Paint()..color = primaryColor..style = PaintingStyle.fill;
          canvas.drawCircle(center, 12, pinPaint);
          
          final innerPaint = Paint()..color = Colors.white..style = PaintingStyle.fill;
          canvas.drawCircle(center, 4, innerPaint);
          
          final textSpan = TextSpan(text: String.fromCharCode(65 + i), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold));
          final textPainter = TextPainter(text: textSpan, textDirection: TextDirection.ltr, textAlign: TextAlign.center)..layout();
          textPainter.paint(canvas, Offset(center.dx - (textPainter.width / 2), center.dy - 20 - (textPainter.height / 2)));
          
          final linePaint = Paint()..color = primaryColor..style = PaintingStyle.stroke..strokeWidth = 2.0;
          canvas.drawLine(Offset(center.dx, center.dy - 8), Offset(center.dx, center.dy - 16), linePaint);
        }
    }
  }

  Rect? _getRectForRegion(String region, double width, double height) {
    final double colWidth = width / 3;
    final double rowHeight = height / 3;

    switch (region) {
      case 'upper_left': 
        return Rect.fromLTWH(colWidth * 2, 0, colWidth, rowHeight);
      case 'mid_left':
        return Rect.fromLTWH(colWidth * 2, rowHeight, colWidth, rowHeight);
      case 'lower_left':
        return Rect.fromLTWH(colWidth * 2, rowHeight * 2, colWidth, rowHeight);
      case 'upper_right': 
        return Rect.fromLTWH(0, 0, colWidth, rowHeight);
      case 'mid_right':
        return Rect.fromLTWH(0, rowHeight, colWidth, rowHeight);
      case 'lower_right':
        return Rect.fromLTWH(0, rowHeight * 2, colWidth, rowHeight);
      case 'cardiac':
        return Rect.fromLTWH(colWidth * 1.2, rowHeight * 1.5, colWidth * 1.5, rowHeight * 1.2);
      case 'central':
        return Rect.fromLTWH(colWidth, rowHeight, colWidth, rowHeight);
      default:
        return null;
    }
  }

  @override
  bool shouldRepaint(covariant HotspotPainter oldDelegate) {
    return oldDelegate.hoveredAnnotationIndex != hoveredAnnotationIndex ||
           oldDelegate.selectedAnnotationIndex != selectedAnnotationIndex ||
           oldDelegate.findings != findings ||
           oldDelegate.dragStart != dragStart ||
           oldDelegate.dragCurrent != dragCurrent ||
           oldDelegate.doctorAnnotations != doctorAnnotations;
  }
}

// ─── Annotated Image Download ─────────────────────────────────────────────────
/// A stateful button that renders the image + all doctor annotations into a
/// composited PNG (at the original image's pixel resolution) and saves it.
class _AnnotatedImageDownloadButton extends StatefulWidget {
  final String imagePath;
  final List<Map<String, dynamic>> doctorAnnotations;

  const _AnnotatedImageDownloadButton({
    required this.imagePath,
    required this.doctorAnnotations,
  });

  @override
  State<_AnnotatedImageDownloadButton> createState() => _AnnotatedImageDownloadButtonState();
}

class _AnnotatedImageDownloadButtonState extends State<_AnnotatedImageDownloadButton> {
  bool _isExporting = false;

  Future<Uint8List?> _compositeAnnotatedImage() async {
    // 1. Load image bytes
    late Uint8List rawBytes;
    final path = widget.imagePath;
    if (path.startsWith('http')) {
      final resp = await http.get(Uri.parse(path));
      rawBytes = resp.bodyBytes;
    } else if (!path.startsWith('/')) {
      final resp = await http.get(Uri.parse('${ClinicApiService.baseUrl}/$path'));
      rawBytes = resp.bodyBytes;
    } else {
      rawBytes = await File(path).readAsBytes();
    }

    // 2. Decode into ui.Image
    final codec = await ui.instantiateImageCodec(rawBytes);
    final frame = await codec.getNextFrame();
    final srcImage = frame.image;
    final imgW = srcImage.width.toDouble();
    final imgH = srcImage.height.toDouble();

    // 3. Paint the image + overlays onto a canvas at full resolution
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, imgW, imgH));

    // Draw the original image
    canvas.drawImage(srcImage, Offset.zero, Paint());

    const accentColor = Color(0xFF860CFF);

    for (int i = 0; i < widget.doctorAnnotations.length; i++) {
      final ann = widget.doctorAnnotations[i];
      final type = ann['type'] ?? 'pin';
      final xPct = (ann['x'] as num).toDouble();
      final yPct = (ann['y'] as num).toDouble();
      final label = String.fromCharCode(65 + i);

      final strokePaint = Paint()
        ..color = accentColor.withOpacity(0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (imgW * 0.003).clamp(2, 6);

      final fillPaint = Paint()
        ..color = accentColor.withOpacity(0.18)
        ..style = PaintingStyle.fill;

      final badgePaint = Paint()
        ..color = accentColor
        ..style = PaintingStyle.fill;

      final badgeRadius = (imgW * 0.018).clamp(10.0, 20.0);

      if (type == 'box') {
        final wPct = (ann['width'] as num).toDouble();
        final hPct = (ann['height'] as num).toDouble();
        final rect = Rect.fromLTWH(xPct * imgW, yPct * imgH, wPct * imgW, hPct * imgH);
        canvas.drawRect(rect, fillPaint);
        canvas.drawRect(rect, strokePaint);
        final badgeCenter = Offset(rect.left, rect.top);
        canvas.drawCircle(badgeCenter, badgeRadius, badgePaint);
        _drawLabel(canvas, label, badgeCenter, badgeRadius);
      } else {
        final center = Offset(xPct * imgW, yPct * imgH);
        // Outer glow
        canvas.drawCircle(center, badgeRadius * 2.5,
            Paint()..color = accentColor.withOpacity(0.15)..style = PaintingStyle.fill);
        canvas.drawCircle(center, badgeRadius, badgePaint);
        canvas.drawCircle(center, badgeRadius * 0.33,
            Paint()..color = Colors.white..style = PaintingStyle.fill);
        _drawLabel(canvas, label, Offset(center.dx, center.dy - badgeRadius * 2.5), badgeRadius);
      }
    }

    final picture = recorder.endRecording();
    final composited = await picture.toImage(srcImage.width, srcImage.height);
    final byteData = await composited.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  void _drawLabel(Canvas canvas, String label, Offset center, double radius) {
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: Colors.white,
          fontSize: radius * 1.1,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  Future<void> _onDownload() async {
    setState(() => _isExporting = true);
    try {
      final pngBytes = await _compositeAnnotatedImage();
      if (pngBytes == null) throw Exception('Could not composite image.');

      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Annotated Image',
        fileName: 'annotated_scan.png',
        type: FileType.custom,
        allowedExtensions: ['png'],
        bytes: pngBytes,
      );

      if (savePath == null) return; // user cancelled

      final file = File(savePath);
      if (!await file.exists()) await file.writeAsBytes(pngBytes);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved to $savePath'), backgroundColor: const Color(0xFF860CFF)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Download annotated image',
      child: InkWell(
        onTap: _isExporting ? null : _onDownload,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFF3E7FD),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE9D5FF)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _isExporting
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF860CFF)))
                  : const Icon(Icons.download_outlined, size: 15, color: Color(0xFF860CFF)),
              const SizedBox(width: 6),
              Text(
                _isExporting ? 'Saving…' : 'Download',
                style: const TextStyle(
                  fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF860CFF),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}