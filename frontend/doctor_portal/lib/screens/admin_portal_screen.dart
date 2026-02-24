import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import '../services/clinic_api_service.dart';

class AdminPortalScreen extends StatefulWidget {
  const AdminPortalScreen({super.key});

  @override
  State<AdminPortalScreen> createState() => _AdminPortalScreenState();
}

class _AdminPortalScreenState extends State<AdminPortalScreen> {
  bool _isLoading = true;
  bool _isExporting = false;
  Map<String, dynamic>? _stats;
  String? _error;
  List<dynamic> _cases = [];
  Set<String> _selectedCaseIds = {};

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final stats = await ClinicApiService().getAdminStats();
      if (mounted) {
        setState(() {
          _stats = stats;
          _cases = stats['cases'] ?? [];
          // Auto-select all by default
          _selectedCaseIds = _cases.map((c) => c['case_id'] as String).toSet();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load statistics: $e';
          _isLoading = false;
        });
      }
    }
  }

  void _toggleSelectAll(bool? value) {
    setState(() {
      if (value == true) {
        _selectedCaseIds = _cases.map((c) => c['case_id'] as String).toSet();
      } else {
        _selectedCaseIds.clear();
      }
    });
  }

  void _toggleCaseSelection(String caseId, bool? value) {
    setState(() {
      if (value == true) {
        _selectedCaseIds.add(caseId);
      } else {
        _selectedCaseIds.remove(caseId);
      }
    });
  }

  Future<void> _exportData() async {
    if (_selectedCaseIds.isEmpty) return;
    
    setState(() => _isExporting = true);
    try {
      final zipBytes = await ClinicApiService().exportFinetuningDataZip(_selectedCaseIds.toList());
      
      // Show native macOS Save panel — works within the sandbox via user-selected.read-write
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Training Dataset',
        fileName: 'clinico_dataset_$timestamp.zip',
        type: FileType.custom,
        allowedExtensions: ['zip'],
        bytes: zipBytes, // On macOS this writes and returns the path
      );
      
      if (!mounted) return;
      
      if (savePath == null) {
        // User cancelled the dialog — not an error
        return;
      }

      // On desktop, if `bytes` is provided file_picker writes it automatically.
      // As a safety net, also write manually if the file doesn't exist yet.
      final file = File(savePath);
      if (!await file.exists()) {
        await file.writeAsBytes(zipBytes);
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported successfully!\n$savePath'),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB), // matches dashboard bg
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF860CFF)))
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: Colors.red),
                      const SizedBox(height: 16),
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _loadStats,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : _buildDashboard(),
    );
  }

  Widget _buildDashboard() {
    final totalCases = _stats?['total_finalized_cases'] ?? 0;
    final int modalitiesCovered = _stats?['modalities_covered'] ?? 0;

    return Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    // Top Bar with Export Action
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
              Text(
                'Data Engine',
                style: TextStyle(
                  fontFamily: 'Ronzino', 
                  fontSize: 22, 
                  fontWeight: FontWeight.w800, 
                  color: Color(0xFF1A1A2E)
                )
              ),
              SizedBox(height: 2),
              Text(
                'Manage and export finalized hospital case data for MedGemma model fine-tuning.',
                style: TextStyle(
                  fontFamily: 'Ronzino', 
                  fontSize: 14, 
                  color: Color(0xFF6B7280)
                )
              ),
            ],
          ),
          // Dynamic Export Button
          ElevatedButton.icon(
            onPressed: _isExporting || _selectedCaseIds.isEmpty ? null : _exportData,
            icon: _isExporting 
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : const Icon(Icons.download, size: 18),
            label: Text(
              'Export ${_selectedCaseIds.length} ${_selectedCaseIds.length == 1 ? 'Case' : 'Cases'}', 
              style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Ronzino', fontSize: 13)
            ),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              backgroundColor: const Color(0xFF860CFF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    ),
    
    // Scrollable Body Content
    Expanded(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Overview Cards
            Row(
              children: [
                Expanded(
                  child: _buildStatCard(
                    title: 'Total Finalized Cases',
                    value: totalCases.toString(),
                    iconPath: 'assets/icons/database-duotone.svg', // Replace with your actual SVG path
                    iconColor: const Color(0xFF860CFF),
                    iconBgColor: const Color(0xFFF3E8FF), // Light purple background
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: _buildStatCard(
                    title: 'Available Modalities',
                    value: modalitiesCovered.toString(),
                    iconPath: 'assets/icons/shapes-duotone.svg', // Replace with your actual SVG path
                    iconColor: const Color(0xFF4338CA),
                    iconBgColor: const Color(0xFFE0E7FF), // Light indigo background
                  ),
                ),
              ],
            ),
            
            const SizedBox(height: 48),
            
            // Modality Distribution Table
            const Text(
              'Saved Case Database',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1F2937),
                fontFamily: 'Ronzino',
              ),
            ),
            const SizedBox(height: 16),
            
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: _cases.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: Text('No finalized cases available in the repository.', style: TextStyle(color: Colors.grey, fontFamily: 'Ronzino'))),
                  )
                : Theme(
                    data: Theme.of(context).copyWith(
                      dividerColor: const Color(0xFFE5E7EB),
                      dataTableTheme: DataTableThemeData(
                        headingRowColor: WidgetStateProperty.all(const Color(0xFFF9FAFB)),
                        dataRowColor: WidgetStateProperty.resolveWith<Color?>((states) {
                          if (states.contains(WidgetState.selected)) {
                            return const Color(0xFFF3E8FF);
                          }
                          return null; // use default
                        }),
                      ),
                    ),
                    child: DataTable(
                      showCheckboxColumn: true,
                      // Hooking up the built-in select all checkbox to your toggle function
                      onSelectAll: _toggleSelectAll, 
                      columns: const [
                        // Replaced the manual checkbox column with a proper "Case ID" header
                        DataColumn(label: Text('Case ID', style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Ronzino', color: Color(0xFF4B5563)))),
                        DataColumn(label: Text('Modality', style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Ronzino', color: Color(0xFF4B5563)))),
                        DataColumn(label: Text('Diagnosis', style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Ronzino', color: Color(0xFF4B5563)))),
                        DataColumn(label: Text('Date Saved', style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Ronzino', color: Color(0xFF4B5563)))),
                      ],
                      rows: _cases.map((caseData) {
                        final String caseId = caseData['case_id'];
                        final bool isSelected = _selectedCaseIds.contains(caseId);
                        
                        return DataRow(
                          selected: isSelected,
                          onSelectChanged: (bool? value) {
                            _toggleCaseSelection(caseId, value);
                          },
                          cells: [
                            DataCell(Text(caseId.substring(0, 8).toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w500, fontFamily: 'Ronzino', color: Color(0xFF4B5563)))),
                            DataCell(
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(color: const Color(0xFFE0E7FF), borderRadius: BorderRadius.circular(4)),
                                child: Text(
                                  (caseData['modality'] ?? 'Unknown').toString().toUpperCase(),
                                  style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4338CA), fontSize: 12),
                                ),
                              ),
                            ),
                            DataCell(
                              SizedBox(
                                width: 300, 
                                child: Text((caseData['diagnosis'] ?? 'Pending Review'), 
                                  maxLines: 1, overflow: TextOverflow.ellipsis, 
                                  style: const TextStyle(fontFamily: 'Ronzino', color: Color(0xFF1F2937))
                                )
                              )
                            ),
                            DataCell(Text((caseData['created_at'] ?? 'Unknown Date').toString().split(' ')[0], style: const TextStyle(fontFamily: 'Ronzino', color: Color(0xFF6B7280)))),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
            ),
          ],
        ),
      ),
    ),
  ],
);
  }

  Widget _buildStatCard({required String title, required String value, required String iconPath, required Color iconColor, required Color iconBgColor}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white, 
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  title, 
                  style: const TextStyle(
                    fontFamily: 'Ronzino', 
                    fontSize: 13,
                    fontWeight: FontWeight.w400, 
                    color: Color(0xFF6B7280),
                  ), 
                  overflow: TextOverflow.ellipsis
                )
              ),
              const SizedBox(width: 8),
              Container(
                width: 36, 
                height: 36,
                decoration: BoxDecoration(
                  color: iconBgColor, 
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: SvgPicture.asset(
                    iconPath, 
                    width: 20, 
                    height: 20,
                    colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn)
                  )
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value, 
            style: const TextStyle(
              fontFamily: 'Ronzino', 
              fontSize: 36,
              fontWeight: FontWeight.w800, 
              color: Color(0xFF1A1A2E),
            )
          ),
        ],
      ),
    );
  }
}
