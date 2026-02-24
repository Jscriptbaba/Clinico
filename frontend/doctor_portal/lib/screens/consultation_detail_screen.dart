import 'dart:io';
import 'package:flutter/material.dart';
import '../models/consultation.dart';
import '../services/audio_recorder_service.dart';
import '../services/doctor_api_service.dart';
import '../widgets/trust_text_view.dart';
import '../widgets/anatomical_model_viewer.dart';

class ConsultationDetailScreen extends StatefulWidget {
  final Consultation consultation;

  const ConsultationDetailScreen({super.key, required this.consultation});

  @override
  State<ConsultationDetailScreen> createState() => _ConsultationDetailScreenState();
}

class _ConsultationDetailScreenState extends State<ConsultationDetailScreen> {
  final AudioRecorderService _recorder = AudioRecorderService();
  final DoctorApiService _apiService = DoctorApiService();
  
  bool _isRecording = false;
  bool _isUploading = false;
  String? _statusMessage;

  @override
  void dispose() {
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _toggleRecording() async {
    try {
      if (_isRecording) {
        // Stop
        setState(() => _statusMessage = "Stopping recording...");
        final path = await _recorder.stopRecording();
        setState(() { 
            _isRecording = false; 
            _statusMessage = "Uploading audio to MedASR...";
            _isUploading = true;
        });

        if (path != null) {
            // Upload
            await _apiService.uploadConsultationAudio(widget.consultation.patientId, File(path));
            setState(() {
                _statusMessage = "Audio uploaded. Processing started.";
                _isUploading = false;
            });
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Recording sent for processing")));
        } else {
            setState(() {
                _statusMessage = "Error: No recording found";
                _isUploading = false;
            });
        }

      } else {
        // Start
        setState(() => _statusMessage = "Starting recording...");
        // Use consultation ID or timestamp for filename
        final fileName = "consultation_${widget.consultation.id}_${DateTime.now().millisecondsSinceEpoch}";
        await _recorder.startRecording(fileName);
        setState(() {
            _isRecording = true;
            _statusMessage = "Recording in progress...";
        });
      }
    } catch (e) {
      setState(() {
          _isRecording = false;
          _isUploading = false;
          _statusMessage = "Error: $e";
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  void _show3DModel(BuildContext context, String bodyPart) {
      showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (context) => Container(
              height: MediaQuery.of(context).size.height * 0.7,
              decoration: const BoxDecoration(
                  color: Color(0xFF1E293B),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24))
              ),
              child: Column(
                  children: [
                      const SizedBox(height: 16),
                      Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(height: 16),
                      Text("Anatomical Context: $bodyPart", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                      const SizedBox(height: 16),
                      Expanded(
                          child: AnatomicalModelViewer(highlightBodyPart: bodyPart)
                      )
                  ],
              )
          )
      );
  }

  List<String> _detectBodyParts(String? text) {
      if (text == null) return [];
      final keywords = ['head', 'chest', 'lungs', 'heart', 'abdomen', 'liver', 'stomach', 'leg', 'foot', 'arm'];
      final found = <String>{};
      final lowerText = text.toLowerCase();
      
      for (var k in keywords) {
          if (lowerText.contains(k)) {
              found.add(k);
          }
      }
      return found.toList();
  }

  @override
  Widget build(BuildContext context) {
    final soap = widget.consultation.soapNotes;

    return Scaffold(
      appBar: AppBar(
          title: Text("Consultation: ${widget.consultation.patientId.substring(0, 8)}..."),
          actions: [
              Chip(
                  label: Text(widget.consultation.status.toUpperCase()),
                  backgroundColor: _getStatusColor(widget.consultation.status),
                  labelStyle: const TextStyle(fontSize: 10, color: Colors.white),
              ),
              const SizedBox(width: 16),
          ],
      ),
      body: Column(
        children: [
           // Recorder Section (Fixed at top)
           Container(
               padding: const EdgeInsets.all(16),
               color: Theme.of(context).scaffoldBackgroundColor,
               child: _buildRecorderSection(),
           ),
           const Divider(height: 1),
           
           // Scrollable Content
           Expanded(
             child: SingleChildScrollView(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (soap != null) ...[
                      // 1. Entities & Timeline Insights
                      if (soap['entities'] != null || soap['timeline'] != null)
                          _buildInsightsSection(soap['entities'], soap['timeline']),

                      _buildSection("Subjective", soap['subjective'], Icons.person),
                      _buildSection("Objective", soap['objective'], Icons.monitor_heart),
                      
                      // 3. Assessment with Trust Layer & Body Mapping
                      _buildSection(
                          "Assessment", 
                          soap['assessment'], 
                          Icons.analytics,
                          confidenceScores: soap['assessment_confidence'],
                          checkForBodyParts: true
                      ),
                      
                      _buildSection("Plan", soap['plan'], Icons.edit_note),
                    ] else 
                      Center(
                          child: Column(
                              children: [
                                  const SizedBox(height: 48),
                                  const Icon(Icons.sync, size: 48, color: Colors.grey),
                                  const SizedBox(height: 16),
                                  const Text("Waiting for MedASR & MedGemma...", style: TextStyle(color: Colors.grey)),
                                  if (_statusMessage != null) Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(_statusMessage!, style: const TextStyle(color: Colors.blueAccent)),
                                  ),
                              ],
                          )
                      ),
                      
                    const SizedBox(height: 24),
                    _buildActionButtons(context),
                  ],
                ),
             ),
           ),
        ],
      ),
    );
  }

  Widget _buildRecorderSection() {
      return Row(
          children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          Text("AI Scribe", style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.blueAccent)),
                          Text(_isRecording ? "Listening..." : "Ready to record", style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey)),
                      ],
                  ),
              ),
              if (_isUploading) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 16),
              FloatingActionButton(
                  onPressed: _isUploading ? null : _toggleRecording,
                  backgroundColor: _isRecording ? Colors.red : Colors.teal,
                  elevation: 0,
                  mini: false,
                  child: Icon(_isRecording ? Icons.stop : Icons.mic),
              ),
          ],
      );
  }

  Widget _buildInsightsSection(dynamic entities, dynamic timeline) {
      return Card(
          margin: const EdgeInsets.only(bottom: 16.0),
          color: const Color(0xFF1E293B).withOpacity(0.5), // Slightly darker card
          child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                      const Text("AI Insights", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueAccent)),
                      const SizedBox(height: 8),
                      
                      // Entities (Chips)
                      if (entities != null && (entities as List).isNotEmpty)
                          Wrap(
                              spacing: 8.0,
                              runSpacing: 4.0,
                              children: (entities).map<Widget>((e) {
                                  final type = e['type'] ?? 'Unknown';
                                  final name = e['name'] ?? '';
                                  Color chipColor = Colors.grey;
                                  if (type == 'Diagnosis') chipColor = Colors.redAccent;
                                  if (type == 'Medication') chipColor = Colors.green;
                                  if (type == 'Symptom') chipColor = Colors.orange;
                                  
                                  return ActionChip(
                                      avatar: Icon(Icons.local_hospital, size: 14, color: Colors.white),
                                      label: Text(name, style: const TextStyle(fontSize: 12, color: Colors.white)),
                                      backgroundColor: chipColor.withOpacity(0.2),
                                      side: BorderSide(color: chipColor.withOpacity(0.5)),
                                      onPressed: () {
                                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Action: ${e['action'] ?? 'View Details'}")));
                                      },
                                  );
                              }).toList(),
                          ),
                          
                      if (timeline != null && (timeline as List).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Divider(),
                          const SizedBox(height: 8),
                          const Text("Timeline:", style: TextStyle(fontSize: 12, color: Colors.grey)),
                          ... (timeline).map<Widget>((t) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2.0),
                              child: Row(
                                  children: [
                                      const Icon(Icons.circle, size: 6, color: Colors.blueGrey),
                                      const SizedBox(width: 8),
                                      Text(t['date'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(t['event'] ?? '', style: const TextStyle(fontSize: 12))),
                                  ],
                              ),
                          )),
                      ]
                  ],
              ),
          ),
      );
  }

  Widget _buildSection(String title, dynamic content, IconData icon, {List<dynamic>? confidenceScores, bool checkForBodyParts = false}) {
    List<String> bodyParts = [];
    if (checkForBodyParts) {
        bodyParts = _detectBodyParts(content?.toString());
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 16.0),
      child: Column(
          children: [
              ListTile(
                  leading: Icon(icon, color: Theme.of(context).primaryColor),
                  title: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                          Row(
                              children: [
                                  if (bodyParts.isNotEmpty)
                                      ...bodyParts.map((bp) => Padding(
                                          padding: const EdgeInsets.only(right: 8.0),
                                          child: ActionChip(
                                              label: Text("3D $bp", style: const TextStyle(fontSize: 10)),
                                              avatar: const Icon(Icons.view_in_ar, size: 12),
                                              backgroundColor: Colors.purple.withOpacity(0.2),
                                              onPressed: () => _show3DModel(context, bp),
                                          ),
                                      )),
                                  if (confidenceScores != null)
                                      Tooltip(
                                          message: "Colors indicate AI confidence (Green=High, Red=Low)",
                                          child: const Icon(Icons.help_outline, size: 16, color: Colors.grey)
                                      )
                              ]
                          )
                      ],
                  ),
              ),
              const Divider(height: 1),
              Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: SizedBox(
                      width: double.infinity,
                      child: confidenceScores != null 
                          ? TrustTextView(
                              text: content?.toString() ?? "N/A", 
                              confidenceScores: confidenceScores
                            )
                          : Text(
                              content?.toString() ?? "N/A",
                              style: const TextStyle(fontSize: 15, height: 1.4),
                          ),
                  ),
              ),
          ],
      ),
    );
  }
  
  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'complete': return Colors.green;
      case 'processing': return Colors.orange;
      case 'failed': return Colors.red;
      default: return Colors.grey;
    }
  }
  
  Widget _buildActionButtons(BuildContext context) {
      return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
              OutlinedButton.icon(
                  onPressed: () {}, 
                  icon: const Icon(Icons.flag, color: Colors.red), 
                  label: const Text("Flag", style: TextStyle(color: Colors.red))
              ),
              const SizedBox(width: 16),
              ElevatedButton.icon(
                  onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Consultation Signed & Finalized")));
                  }, 
                  icon: const Icon(Icons.check), 
                  label: const Text("Sign Note"),
                  style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).primaryColor, foregroundColor: Colors.white),
              ),
          ],
      );
  }
}
