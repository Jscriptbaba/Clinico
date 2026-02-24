import 'package:flutter/material.dart';
import '../models/patient.dart';
import '../models/consultation.dart';
import '../services/doctor_api_service.dart';
import 'consultation_detail_screen.dart';
import '../widgets/genogram_widget.dart';
import '../widgets/scan_viewer_widget.dart';
import '../widgets/lung_gauge_widget.dart';

class PatientDetailScreen extends StatefulWidget {
  final Patient patient;

  const PatientDetailScreen({super.key, required this.patient});

  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<Consultation> _consultations = [];
  bool _isLoadingConsultations = true;
  final DoctorApiService _apiService = DoctorApiService();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _fetchConsultations();
  }
  
  Future<void> _fetchConsultations() async {
      try {
          final data = await _apiService.fetchConsultations(patientId: widget.patient.id);
          if (mounted) {
              setState(() {
                  _consultations = data;
                  _isLoadingConsultations = false;
              });
          }
      } catch (e) {
          print("Error loading consultations: $e");
          if (mounted) setState(() => _isLoadingConsultations = false);
      }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Patient: ${widget.patient.id.substring(0, 8)}..."),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: "Overview", icon: Icon(Icons.dashboard)),
            Tab(text: "Consultations", icon: Icon(Icons.history_edu)),
            Tab(text: "Genogram", icon: Icon(Icons.account_tree)),
            Tab(text: "Labs & Scans", icon: Icon(Icons.science)),
          ],
        ),
        actions: [
          Chip(
            label: Text(widget.patient.status),
            backgroundColor: _getStatusColor(widget.patient.status),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOverviewTab(),
          _buildConsultationsTab(),
          _buildGenogramTab(),
          _buildLabsTab(),
        ],
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'critical': return Colors.red;
      case 'moderate': return Colors.orange;
      case 'stable': return Colors.green;
      default: return Colors.grey;
    }
  }

  // --- TABS ---

  Widget _buildOverviewTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader("Vitals Trend"),
          const SizedBox(height: 200, child: Center(child: Text("Start Consult to Record Vitals"))), // Placeholder for Chart
          const SizedBox(height: 32),
          _buildSectionHeader("Active AI Alerts"),
          Card(
            color: Colors.red.withOpacity(0.1),
            child: const ListTile(
              leading: Icon(Icons.warning, color: Colors.orange),
              title: Text("Missing Family History"),
              subtitle: Text("AI Gap Detection: No cardiac history recorded for patient > 50."),
              trailing: Icon(Icons.arrow_forward_ios, size: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConsultationsTab() {
     if (_isLoadingConsultations) return const Center(child: CircularProgressIndicator());
     
     if (_consultations.isEmpty) {
         return Center(
             child: Column(
                 mainAxisAlignment: MainAxisAlignment.center,
                 children: [
                     const Text("No consultations found."),
                     const SizedBox(height: 16),
                     ElevatedButton.icon(
                         onPressed: () {
                             // Create new consult (Requires backend endpoint for 'create empty' or logic to start new)
                             // For now, simpler to just show message or go to Dash
                         }, 
                         icon: const Icon(Icons.add),
                         label: const Text("Start New Consultation")
                     )
                 ],
             )
         );
     }
     
     return ListView.builder(
         itemCount: _consultations.length,
         itemBuilder: (context, index) {
             final consult = _consultations[index];
             return Card(
                 margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                 child: ListTile(
                     title: Text("Date: ${consult.createdAt.toLocal().toString().split('.')[0]}"),
                     subtitle: Text("Status: ${consult.status}"),
                     trailing: const Icon(Icons.arrow_forward),
                     onTap: () {
                         Navigator.push(
                             context,
                             MaterialPageRoute(builder: (context) => ConsultationDetailScreen(consultation: consult))
                         ).then((_) => _fetchConsultations()); // Refresh on return
                     },
                 ),
             );
         },
     );
  }

  Widget _buildGenogramTab() {
    return Column(
        children: [
            const Padding(
                padding: EdgeInsets.all(16.0),
                child: Text("Interactive Family History (Auto-Extracted)", style: TextStyle(color: Colors.grey)),
            ),
            Expanded(child: GenogramWidget(patientId: widget.patient.id)),
        ],
    );
  }

  Widget _buildLabsTab() {
    return SingleChildScrollView(
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
                Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: LungGaugeWidget(patientId: widget.patient.id),
                ),
                const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.0),
                    child: Text("Medical Scans", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
                ),
                GridView.count(
                    crossAxisCount: 3,
                    padding: const EdgeInsets.all(16),
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                        _buildScanCard("Chest X-Ray", "assets/scans/chest_xray.png", DateTime.now().subtract(const Duration(days: 2))),
                        _buildScanCard("MRI Brain", "assets/scans/mri_brain.png", DateTime.now().subtract(const Duration(days: 45))),
                        _buildScanCard("Blood Lab", "assets/scans/blood_lab.jpg", DateTime.now().subtract(const Duration(days: 1))),
                    ],
                ),
            ],
        ),
    );
  }

  Widget _buildScanCard(String title, String path, DateTime date) {
      return InkWell(
          onTap: () {
              Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => ScanViewerWidget(imagePath: path, label: title)), // Note: Start with dummy path
              );
          },
          child: Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      Expanded(
                          child: Container(
                              color: Colors.black,
                              child: const Center(child: Icon(Icons.image, color: Colors.white54)), // Placeholder for actual image
                          ),
                      ),
                      Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text(date.toString().split(' ')[0], style: const TextStyle(fontSize: 12, color: Colors.grey)),
                              ],
                          ),
                      ),
                  ],
              ),
          ),
      );
  }

  Widget _buildSectionHeader(String title) {
    return Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white));
  }
}
