import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:fl_chart/fl_chart.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import '../data/clinic_data.dart';
import '../services/clinic_api_service.dart';
import '../widgets/scan_viewer_widget.dart';
import 'scan_analysis_screen.dart';

import '../widgets/care_plan_card.dart';

class PreConsultationScreen extends StatefulWidget {
  const PreConsultationScreen({super.key});

  @override
  State<PreConsultationScreen> createState() => _PreConsultationScreenState();
}

class _PreConsultationScreenState extends State<PreConsultationScreen> {
  static const Color deepPurple = Color(0xFF860CFF);
  final TextEditingController _searchController = TextEditingController();
  final ClinicApiService _apiService = ClinicApiService();
  
  List<PreConsultRecord> _preConsultations = [];
  bool _isLoading = true;
  String? _error;
  String _searchQuery = '';
  String? _currentPatientId;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.toLowerCase();
      });
    });
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final data = await _apiService.getConsultations(type: 'pre_consultation');
      setState(() {
        _preConsultations = data.map((json) {
           // Extract symptom from SOAP notes or use placeholder
           String symptom = 'Pending analysis';
           if (json['soap_notes'] != null) {
             final soap = json['soap_notes'];
             if (soap is Map && soap.containsKey('subjective')) {
               symptom = soap['subjective'] ?? 'No symptoms listed';
             } else if (soap is Map && soap.containsKey('chief_complaint')) {
                symptom = soap['chief_complaint'];
             }
           }
           
           // Format date
           String dateTime = json['created_at'] ?? 'Unknown date';
           
           return PreConsultRecord(
             patientId: json['patient_id'] ?? 'Unknown',
             symptom: symptom,
             dateTime: dateTime,
           );
        }).toList();
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
        // Fallback to mock data for demo if API fails
        _preConsultations = allPreConsultations; 
      });
      print('Error loading pre-consultations: $e');
    }
  }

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
  void dispose() { _searchController.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator(color: deepPurple))
        : Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildTopBar(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text('Using offline data due to error: $_error', style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSearchAndFilter(),
                    const SizedBox(height: 8),
                    _buildTable(),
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
          const Text('Pre-consultations', style: TextStyle(
            fontFamily: 'Ronzino', fontSize: 22,
            fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E),
          )),
          const Spacer(),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: _analyzeScan,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SvgPicture.asset('assets/icons/scan.svg', width: 18, height: 18,
                      colorFilter: const ColorFilter.mode(deepPurple, BlendMode.srcIn)),
                    const SizedBox(width: 8),
                    const Text('Analyze scan', style: TextStyle(
                      fontFamily: 'Ronzino', fontSize: 13,
                      fontWeight: FontWeight.w500, color: Color(0xFF374151),
                    )),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: deepPurple, borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.asset('assets/icons/waveform.svg', width: 18, height: 18,
                  colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn)),
                const SizedBox(width: 8),
                const Text('Transcribe', style: TextStyle(
                  fontFamily: 'Ronzino', fontSize: 13,
                  fontWeight: FontWeight.w500, color: Colors.white,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilter() {
    return Row(
      children: [
        SizedBox(
          width: 280,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
            ),
            child: Row(
              children: [
                SvgPicture.asset('assets/icons/list_search.svg', width: 18, height: 18,
                  colorFilter: const ColorFilter.mode(Color(0xFF9CA3AF), BlendMode.srcIn)),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    style: const TextStyle(fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFF374151)),
                    decoration: const InputDecoration(
                      hintText: 'Search by name or ID',
                      hintStyle: TextStyle(fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFFBBBBBB)),
                      border: InputBorder.none, isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset('assets/icons/filter.svg', width: 16, height: 16,
                colorFilter: const ColorFilter.mode(Color(0xFF374151), BlendMode.srcIn)),
              const SizedBox(width: 8),
              const Text('Filter', style: TextStyle(fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFF374151))),
              const SizedBox(width: 6),
              SvgPicture.asset('assets/icons/caret_down.svg', width: 14, height: 14,
                colorFilter: const ColorFilter.mode(Color(0xFF9CA3AF), BlendMode.srcIn)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTable() {
    final filteredList = _preConsultations.where((pc) {
      final name = pc.patient.fullName.toLowerCase();
      final id = pc.patient.id.toLowerCase();
      return name.contains(_searchQuery) || id.contains(_searchQuery);
    }).toList();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6), width: 1)),
            ),
            child: const Row(
              children: [
                SizedBox(width: 48),
                Expanded(flex: 3, child: Text('Full name', style: _headerStyle)),
                Expanded(flex: 2, child: Text('Patient ID', style: _headerStyle)),
                Expanded(flex: 3, child: Text('Symptom', style: _headerStyle)),
                Expanded(flex: 3, child: Text('Date & time', style: _headerStyle)),
                Expanded(flex: 2, child: Text('Status', style: _headerStyle)),
                SizedBox(width: 32),
              ],
            ),
          ),
          if (filteredList.isEmpty)
             Padding(
               padding: const EdgeInsets.all(24.0),
               child: Center(child: Text(_preConsultations.isEmpty ? "No pre-consultations found." : "No matches found.")),
             ),
          ...filteredList.map((pc) => _buildRow(pc)),
          _buildFooter(),
        ],
      ),
    );
  }

  static const TextStyle _headerStyle = TextStyle(
    fontFamily: 'Ronzino', fontSize: 12, fontWeight: FontWeight.w500, color: Color(0xFF9CA3AF),
  );

  Widget _buildRow(PreConsultRecord pc) {
    final p = pc.patient;
    return InkWell(
      onTap: () => _showDetails(pc),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFF9FAFB), width: 1)),
        ),
        child: Row(
          children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(color: p.avatarColor, borderRadius: BorderRadius.circular(18)),
              child: Center(child: Text(p.initials, style: const TextStyle(
                fontFamily: 'Ronzino', fontSize: 12, fontWeight: FontWeight.w500, color: Colors.white,
              ))),
            ),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: Text(p.fullName, style: const TextStyle(
              fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w500, color: Color(0xFF1A1A2E),
            ))),
            Expanded(flex: 2, child: Text(p.id, style: const TextStyle(
              fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFF6B7280),
            ))),
            Expanded(flex: 3, child: Text(pc.symptom, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(
              fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFF374151),
            ))),
            Expanded(flex: 3, child: Text(pc.dateTime, style: const TextStyle(
              fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFF6B7280),
            ))),
            Expanded(flex: 2, child: Row(children: [_buildStatusBadge(p.triageStatus)])),
            SvgPicture.asset('assets/icons/more.svg', width: 20, height: 20,
              colorFilter: const ColorFilter.mode(Color(0xFF9CA3AF), BlendMode.srcIn)),
          ],
        ),
      ),
    );
  }

  void _showDetails(PreConsultRecord record) {
    _currentPatientId = record.patientId;
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: 800,
          height: 600,
          padding: const EdgeInsets.all(24),
          child: DefaultTabController(
            length: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Patient: ${record.patient.fullName}', style: const TextStyle(
                      fontFamily: 'Ronzino', fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF1A1A2E)
                    )),
                    const Spacer(),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context))
                  ],
                ),
                const SizedBox(height: 16),
                const TabBar(
                  labelColor: deepPurple,
                  unselectedLabelColor: Colors.grey,
                  indicatorColor: deepPurple,
                  tabs: [
                    Tab(text: "Overview"),
                    Tab(text: "Lab Results"),
                    Tab(text: "Audio Analysis"),
                    Tab(text: "Scans"),
                  ],
                ),
                Expanded(
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: _apiService.getPatientRecords(record.patientId),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(child: Text("Error: ${snapshot.error}"));
                      }
                      


                       final data = snapshot.data ?? {};
                      final labs = data['labs'] as List? ?? [];
                      final labTrends = data['lab_trends'] as Map? ?? {};
                      final audio = data['respiratory'] as List? ?? [];
                      final scans = data['scans'] as List? ?? [];
                      
                      return TabBarView(
                        children: [
                          _buildOverviewTab(record, data),
                          _buildLabsTab(labs, labTrends),
                          _buildAudioTab(audio),
                          _buildScansTab(scans),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewTab(PreConsultRecord record, Map<String, dynamic> data) {
    final vitalsHistory = data['vitals_history'] as List? ?? [];
    
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Care Plan Monitor (New)
          CarePlanCard(patientId: record.patientId),
          const SizedBox(height: 24),
          
          _buildInfoCard("Symptom", record.symptom, Icons.sick),
          const SizedBox(height: 16),
          _buildInfoCard("Analysis", "AI Analysis suggests further review of lab results and respiratory sounds.", Icons.analytics),
          const SizedBox(height: 16),
          const Text("Vitals Trend (BP/HR)", style: TextStyle(fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Container(
            height: 200,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: vitalsHistory.isEmpty
                ? const Center(child: Text("No vitals history available."))
                : LineChart(
                    LineChartData(
                      gridData: const FlGridData(show: true, drawVerticalLine: false),
                      titlesData: FlTitlesData(
                        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, getTitlesWidget: (val, meta) {
                          if (val.toInt() >= 0 && val.toInt() < vitalsHistory.length) {
                             return Padding(padding: const EdgeInsets.only(top: 4.0), 
                               child: Text(vitalsHistory[val.toInt()]['date'].toString().substring(5, 10), style: const TextStyle(fontSize: 10)));
                          }
                          return const Text('');
                        })),
                        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 30)),
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      ),
                      borderData: FlBorderData(show: true, border: Border.all(color: const Color(0xFFE5E7EB))),
                      lineBarsData: [
                        // Systolic
                        LineChartBarData(
                          spots: vitalsHistory.asMap().entries.map((e) => FlSpot(e.key.toDouble(), (e.value['systolic'] ?? 0).toDouble())).toList(),
                          isCurved: true, color: Colors.blue, barWidth: 2, dotData: const FlDotData(show: true),
                        ),
                        // Diastolic
                        LineChartBarData(
                          spots: vitalsHistory.asMap().entries.map((e) => FlSpot(e.key.toDouble(), (e.value['diastolic'] ?? 0).toDouble())).toList(),
                          isCurved: true, color: Colors.lightBlue, barWidth: 2, dotData: const FlDotData(show: true),
                        ),
                        // HR
                        LineChartBarData(
                          spots: vitalsHistory.asMap().entries.map((e) => FlSpot(e.key.toDouble(), (e.value['hr'] ?? 0).toDouble())).toList(),
                          isCurved: true, color: Colors.red, barWidth: 2, dotData: const FlDotData(show: true),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  String? _selectedLabMetric;

Widget _buildLabsTab(List<dynamic> labs, Map<dynamic, dynamic> labTrends) {
    if (labs.isEmpty) return const Center(child: Text("No lab results found."));
    
    // Sort keys alphabetically
    final metrics = labTrends.keys.toList()..sort();
    
    // Default selection
    if (_selectedLabMetric == null && metrics.isNotEmpty) {
      _selectedLabMetric = metrics.first; 
    }
    
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
               const Text("Metrics", style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, fontFamily: 'Ronzino', color: Colors.grey)),
               ElevatedButton.icon(
                  onPressed: _uploadLabResult,
                  icon: const Icon(Icons.upload_file, size: 14),
                  label: const Text("Upload Report"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: deepPurple,
                    foregroundColor: Colors.white,
                    textStyle: const TextStyle(fontSize: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
               ),
            ],
          ),
          const SizedBox(height: 8),
          
          // 1. Metric Chips (if trends exist)
          if (metrics.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: metrics.map<Widget>((metric) {
                  final isSelected = _selectedLabMetric == metric;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: ChoiceChip(
                      label: Text(metric, style: TextStyle(
                        fontSize: 12, 
                        color: isSelected ? Colors.white : Colors.black87,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal
                      )),
                      selected: isSelected,
                      selectedColor: deepPurple,
                      onSelected: (selected) {
                        if (selected) {
                           setState(() => _selectedLabMetric = metric);
                        }
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
            
            // 2. Trend Chart
            if (_selectedLabMetric != null && labTrends[_selectedLabMetric] != null)
              Container(
                height: 250,
                padding: const EdgeInsets.only(right: 16, top: 16, bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: _buildLabChart(labTrends[_selectedLabMetric]),
              ),
            const SizedBox(height: 24),
            const Text("Report History", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'Ronzino')),
            const SizedBox(height: 8),
          ],

          // 3. Existing List
          ...labs.map((lab) {
            final structured = lab['structured_data'] ?? {};
            final results = structured['results'] as List? ?? [];
            
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.science, color: deepPurple),
                    title: Text(lab['test_type'] ?? 'Unknown Lab'),
                    subtitle: Text("Date: ${lab['test_date'] ?? 'N/A'}"),
                  ),
                  if (results.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      color: Colors.grey[50],
                      child: Column(
                        children: results.map<Widget>((r) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                             Text(r['test_name'] ?? r['parameter'] ?? '', style: const TextStyle(fontWeight: FontWeight.w500)),
                             Text("${r['value']} ${r['unit'] ?? ''}", style: TextStyle(
                                 color: (r['is_abnormal'] == true || r['status'] == 'high' || r['status'] == 'low') ? Colors.red : Colors.black
                             )),
                          ],
                        )).toList(),
                      ),
                    )
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildLabChart(List<dynamic> dataPoints) {
    if (dataPoints.isEmpty) return const SizedBox.shrink();
    
    // Convert to spots
    List<FlSpot> spots = [];
    for (int i = 0; i < dataPoints.length; i++) {
        final val = dataPoints[i]['value'];
        if (val is num) {
             spots.add(FlSpot(i.toDouble(), val.toDouble()));
        }
    }
    
    // Need explicit sorting just in case logic missed it (though backend sorts)
    // Actually spots are added in index order so x is sorted.
    
    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(sideTitles: SideTitles(
            showTitles: true, 
            reservedSize: 30,
            interval: 1, // Ensure integer intervals
            getTitlesWidget: (val, meta) {
              int index = val.toInt();
              if (index >= 0 && index < dataPoints.length) {
                 final dateRaw = dataPoints[index]['date'].toString();
                 // Format YYYY-MM-DD -> MM/DD
                 if (dateRaw.length >= 10) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text("${dateRaw.substring(5, 7)}/${dateRaw.substring(8, 10)}", style: const TextStyle(fontSize: 10)),
                    );
                 }
                 return Text(dateRaw, style: const TextStyle(fontSize: 10));
              }
              return const Text('');
            }
          )),
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 40)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: true, border: Border.all(color: const Color(0xFFE5E7EB))),
        
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
             getTooltipItems: (touchedSpots) {
               return touchedSpots.map((spot) {
                 final index = spot.x.toInt();
                 if (index >= 0 && index < dataPoints.length) {
                     final point = dataPoints[index];
                     return LineTooltipItem(
                       "${point['value']} ${point['unit'] ?? ''}\n${point['date']}",
                       const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)
                     );
                 }
                 return null;
               }).toList();
             }
          )
        ),

        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: deepPurple,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(show: true, color: deepPurple.withOpacity(0.1)),
          ),
        ],
      ),
    );
  }
  
  Widget _buildInfoCard(String title, String content, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: deepPurple.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, color: deepPurple),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                const SizedBox(height: 4),
                Text(content, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScansTab(List<dynamic> scans) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: _uploadScan,
              icon: const Icon(Icons.upload_file, size: 16),
              label: const Text("Upload Scan"),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF860CFF),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ),
        ),
        if (scans.isEmpty) 
          const Expanded(child: Center(child: Text("No analyses found.")))
        else
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                childAspectRatio: 0.8,
              ),
              itemCount: scans.length,
              itemBuilder: (context, index) {
                final scan = scans[index];
                final imagePath = scan['image_path'] ?? '';
                final analysis = scan['analysis'] ?? {};
                
                String imageUrl = imagePath;
                if (!imagePath.startsWith('http')) {
                   imageUrl = 'http://127.0.0.1:8000/$imagePath'; 
                }

                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(
                        builder: (_) => ScanViewerWidget(
                          imagePath: imageUrl, 
                          label: "Scan ${scan['created_at']}",
                          scanId: scan['scan_id'] ?? scan['id'],
                        )
                      ));
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (c, e, s) => const Center(child: Icon(Icons.broken_image, size: 50, color: Colors.grey)),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Column(
                            children: [
                              Text(scan['created_at'] ?? 'Unknown Date', style: const TextStyle(fontSize: 12)),
                              if (analysis.isNotEmpty)
                                const Icon(Icons.check_circle, color: Colors.green, size: 16)
                            ],
                          ),
                        )
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _uploadScan() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.image);

      if (result != null && result.files.single.path != null) {
        File file = File(result.files.single.path!);
        final clinicService = ClinicApiService(); 
        
        // Extract patient ID from widget item
        final patientId = _currentPatientId ?? 'unknown';
        
        if (!mounted) return;
        showDialog(
          context: context, 
          barrierDismissible: false, 
          builder: (_) => const Center(child: CircularProgressIndicator())
        );
        
        final res = await clinicService.uploadScan(patientId, file);
        
        if (!mounted) return;
        Navigator.pop(context); // Close loader
        
        if (res != null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Scan uploaded successfully!"),
            backgroundColor: Colors.green,
          ));
          Navigator.pop(context); // Close details dialog to refresh
        } else {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Upload failed. Please try again."),
            backgroundColor: Colors.red,
          ));
        }
      }
    } catch (e) {
      print("Upload Error: $e");
      if (mounted) {
         ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    }
  }

  Future<void> _uploadLabResult() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.image);

      if (result != null && result.files.single.path != null) {
        File file = File(result.files.single.path!);
        final clinicService = ClinicApiService(); 
        
        // Extract patient ID from widget item
        final patientId = _currentPatientId ?? 'unknown';
        
        if (!mounted) return;
        showDialog(
          context: context, 
          barrierDismissible: false, 
          builder: (_) => const Center(child: CircularProgressIndicator())
        );
        
        final res = await clinicService.uploadLabResult(patientId, file);
        
        if (!mounted) return;
        Navigator.pop(context); // Close loader
        
        if (res != null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Lab report uploaded & parsed!"),
            backgroundColor: Colors.green,
          ));
          Navigator.pop(context); // Close details dialog to refresh
        } else {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Upload failed."),
            backgroundColor: Colors.red,
          ));
        }
      }
    } catch (e) {
      print("Lab Upload Error: $e");
      if (mounted) {
         ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    }
  }

  Widget _buildAudioTab(List<dynamic> audioList) {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.monitor_heart_outlined, size: 48, color: Colors.grey),
          SizedBox(height: 16),
          Text(
            "Respiratory Analysis Disabled",
            style: TextStyle(
              fontSize: 16, 
              fontWeight: FontWeight.bold,
              color: Colors.grey
            ),
          ),
          SizedBox(height: 8),
          Text(
            "This feature has been removed as per new requirements.",
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
  
  Widget _buildDetailRow(String label, String value, {bool isLong = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: isLong ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          SizedBox(width: 120, child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.grey))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color dotColor, bgColor, textColor;
    switch (status.toLowerCase()) {
      case 'severe':
        dotColor = const Color(0xFFEF4444); bgColor = const Color(0xFFFEE2E2); textColor = const Color(0xFFEF4444); break;
      case 'moderate':
        dotColor = const Color(0xFFF59E0B); bgColor = const Color(0xFFFEF3C7); textColor = const Color(0xFFF59E0B); break;
      case 'mild':
        dotColor = const Color(0xFF10B981); bgColor = const Color(0xFFD1FAE5); textColor = const Color(0xFF10B981); break;
      default:
        dotColor = const Color(0xFF6B7280); bgColor = const Color(0xFFF3F4F6); textColor = const Color(0xFF6B7280);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bgColor, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(status, style: TextStyle(fontFamily: 'Ronzino', fontSize: 12, fontWeight: FontWeight.w500, color: textColor)),
      ]),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFF3F4F6), width: 1)),
      ),
      child: Row(
        children: [
          Text('Showing 1 - ${_preConsultations.length} of ${_preConsultations.length}', style: const TextStyle(
            fontFamily: 'Ronzino', fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFF6B7280),
          )),
          const Spacer(),
          Row(children: [
            _buildPaginationButton(Icons.chevron_left, enabled: false),
            const SizedBox(width: 8),
            _buildPaginationButton(Icons.chevron_right, enabled: false),
          ]),
        ],
      ),
    );
  }

  Widget _buildPaginationButton(IconData icon, {required bool enabled}) {
    return Container(
      width: 32, height: 32,
      decoration: BoxDecoration(
        color: Colors.white, shape: BoxShape.circle,
        border: Border.all(color: enabled ? const Color(0xFFE5E7EB) : const Color(0xFFF3F4F6), width: 1),
      ),
      child: Center(child: Icon(icon, size: 18, color: enabled ? const Color(0xFF374151) : const Color(0xFFD1D5DB))),
    );
  }
}
