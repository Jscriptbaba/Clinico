import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:record/record.dart';
import '../services/clinic_api_service.dart';
import '../widgets/genogram_widget.dart';

class LiveConsultationScreen extends StatefulWidget {
  final Map<String, dynamic> patientData;

  const LiveConsultationScreen({super.key, required this.patientData});

  @override
  State<LiveConsultationScreen> createState() => _LiveConsultationScreenState();
}

class _LiveConsultationScreenState extends State<LiveConsultationScreen> {
  final ClinicApiService _apiService = ClinicApiService();
  final TextEditingController _transcriptController = TextEditingController();
  final TextEditingController _soapController = TextEditingController();
  
  bool _isRecording = false;
  bool _isGenerating = false;
  String? _consultationId;
  
  // App Mode State
  bool _isAccessibleMode = false;
  bool _isTranscribingSegment = false;
  String? _tempSegmentPath;

  // Phase 3: Genogram State
  bool _showGenogram = false;
  Timer? _debounce;
  Map<String, dynamic> _genogramData = {'nodes': [], 'edges': []};
  bool _isLoadingGenogram = false;

  // Real-time Accessible Chat Session
  WebSocketChannel? _channel;
  String? _sessionId;
  Timer? _mockTranscribeTimer;  // Keeping pointer for backwards compatibility just in case
  OverlayEntry? _overlayEntry;
  final GlobalKey _qrButtonKey = GlobalKey();
  
  // Real Audio Streaming
  final AudioRecorder _audioRecorder = AudioRecorder();
  StreamSubscription<List<int>>? _audioStreamSubscription;

  // UI States
  bool _hasStarted = false;
  bool _isFinished = false;
  String _lastSender = ''; // Track last sender for chat consolidation

  @override
  void initState() {
    super.initState();
    _transcriptController.addListener(_onTranscriptChanged);
  }

  @override
  void dispose() {
    _hideQRCodeOverlay();
    // Cancel timers and streams BEFORE disposing the recorder
    _mockTranscribeTimer?.cancel();
    _debounce?.cancel();
    _audioStreamSubscription?.cancel();
    
    // Attempt graceful stop, then dispose
    _audioRecorder.stop().then((_) {
         _audioRecorder.dispose();
    }).catchError((e) {
         _audioRecorder.dispose();
    });

    _channel?.sink.close();
    
    _transcriptController.removeListener(_onTranscriptChanged);
    _transcriptController.dispose();
    _soapController.dispose();
    super.dispose();
  }
  
  void _cleanupSession() {
    _mockTranscribeTimer?.cancel();
    _channel?.sink.close();
  }

  void _startAccessibleSession() {
    if (_sessionId != null) return;
    _sessionId = DateTime.now().millisecondsSinceEpoch.toString();
    
    // Connect to WebSockets
    final wsUrl = Uri.parse('ws://127.0.0.1:8000/ws/consultation/$_sessionId/doctor');
    _channel = WebSocketChannel.connect(wsUrl);
    
    _channel!.stream.listen((message) {
      try {
        final data = json.decode(message);
        if (data['sender'] == 'patient') {
          setState(() {
            final current = _transcriptController.text.trim();
            if (current.isEmpty || current == 'Conversation will appear here...') {
              _transcriptController.text = "Patient: ${data['text']}";
            } else {
              _transcriptController.text = "$current\n\nPatient: ${data['text']}";
            }
            _lastSender = 'patient';
          });
        } else if (data['sender'] == 'doctor' && data['type'] == 'transcript') {
          final text = data['text']?.toString().trim() ?? '';
          if (text.isEmpty) return;
          
          setState(() {
            final current = _transcriptController.text.trim();
            if (current.isEmpty || current == 'Conversation will appear here...') {
              _transcriptController.text = "Doctor: $text";
            } else if (_lastSender == 'doctor') {
              _transcriptController.text = "$current $text";
            } else {
              _transcriptController.text = "$current\n\nDoctor: $text";
            }
            _lastSender = 'doctor';
          });
        }
      } catch (e) {
        print("WebSocket parse error: $e");
      }
    });

    _showQRCodeOverlay();
  }

  void _showQRCodeOverlay() {
    if (_overlayEntry != null) return; // already showing
    if (_sessionId == null) return;

    final RenderBox? renderBox = _qrButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    
    final size = renderBox.size;
    final offset = renderBox.localToGlobal(Offset.zero);

    String localIp = "172.20.10.2"; 
    String patientUrl = 'http://$localIp:8000/patient-chat/$_sessionId';

    _overlayEntry = OverlayEntry(
      builder: (context) => Stack(
        children: [
          GestureDetector(
            onTap: _hideQRCodeOverlay,
            behavior: HitTestBehavior.translucent,
            child: Container(color: Colors.transparent),
          ),
          Positioned(
            top: offset.dy + size.height + 8,
            right: 16,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
              child: Container(
                width: 250,
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("Accessible Session", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF1A1A2E))),
                        InkWell(
                          onTap: _hideQRCodeOverlay,
                          child: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "1. Connect to Wi-Fi: Clinico\n   Password: Clinico123\n2. Scan this QR code:", 
                      style: TextStyle(fontSize: 13, color: Colors.grey, height: 1.4)
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: QrImageView(
                        data: patientUrl,
                        version: QrVersions.auto,
                        size: 150.0,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    Overlay.of(context).insert(_overlayEntry!);
  }

  void _hideQRCodeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _toggleRecording() {
    if (!_hasStarted) {
      setState(() {
        _hasStarted = true;
        _isRecording = true;
      });
      if (_isAccessibleMode) {
        _startAccessibleSession();
      } else {
        _startStandardRecording();
      }
      return;
    }

    setState(() {
      _isRecording = !_isRecording;
    });

    if (_isRecording) {
      if (_isAccessibleMode) {
        if (_sessionId == null) {
          _startAccessibleSession();
        } else {
          _showQRCodeOverlay();
        }
      } else {
        _startStandardRecording(); // Resume Standard mode (future consideration)
      }
    } else {
      if (_isAccessibleMode) {
         // Stopping recording in accessible mode doesn't do anything special here, 
         // push-to-talk handles it.
      } else {
         _stopStandardRecording();
      }
    }
  }

  void _finishConsultation() async {
      setState(() {
        _isRecording = false;
        _isFinished = true;
      });
      
      if (!_isAccessibleMode && _hasStarted) {
         await _stopStandardRecordingAndProcess();
      }
      
      _updateGenogram();
  }

  // ===== STANDARD MODE AUDIO RECORDING =====
  
  Future<void> _startStandardRecording() async {
    print("----- [Standard] Starting continuous audio recording...");
    try {
      bool hasPermission = await _audioRecorder.hasPermission();
      if (hasPermission) {
        // Just record to a temp file as WAV for reliable backend processing
        final tempDir = Directory.systemTemp;
        _tempSegmentPath = '${tempDir.path}/standard_consultation_${DateTime.now().millisecondsSinceEpoch}.wav';
        
        await _audioRecorder.start(
          const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1),
          path: _tempSegmentPath!,
        );
      }
    } catch (e) {
      print('----- [Standard] Recording Error: $e');
    }
  }

  Future<void> _stopStandardRecording() async {
    try {
      if (await _audioRecorder.isRecording()) {
        await _audioRecorder.stop();
      }
    } catch (e) {
      print('----- [Standard] Stop error: $e');
    }
  }
  
  Future<void> _stopStandardRecordingAndProcess() async {
     try {
         String? path = await _audioRecorder.stop();
         if (path != null) {
            print("----- [Standard] Saved recording to: $path");
            // 1. Show UI indication
            setState(() { _isGenerating = true; });
            
            // 2. Upload file to /consultations
            var request = http.MultipartRequest('POST', Uri.parse('${ClinicApiService.baseUrl}/consultations'));
            request.fields['patient_id'] = widget.patientData['id'] ?? 'unknown';
            request.fields['consultation_type'] = 'consultation';
            request.files.add(await http.MultipartFile.fromPath('audio', path));
            
            var response = await request.send();
            if (response.statusCode == 200) {
               var resBody = await response.stream.bytesToString();
               String transcript = "";
               try {
                  final data = json.decode(resBody);
                  transcript = data['transcript'] ?? '';
               } catch (e) {
                  print("Error decoding consultation response: $e");
               }
               
               if (mounted) {
                   if (transcript.isNotEmpty) {
                       setState(() {
                           _transcriptController.text = transcript;
                       });
                       // Call SOAP note generation automatically now that we have the text
                       _generateSoapNote();
                   } else {
                       ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Processing consultation audio in background...')));
                   }
               }
            }
         }
     } catch (e) {
         print("----- [Standard] Error processing file: $e");
     } finally {
         if (mounted) setState(() { _isGenerating = false; });
     }
  }

  // ===== ACCESSIBLE MODE: Discrete Segments =====

  Future<void> _startRecordingSegment() async {
    print("----- [Accessible] Starting segment recording...");
    try {
      bool hasPermission = await _audioRecorder.hasPermission();
      if (hasPermission) {
        final tempDir = Directory.systemTemp;
        _tempSegmentPath = '${tempDir.path}/segment_${DateTime.now().millisecondsSinceEpoch}.wav';
        await _audioRecorder.start(
          const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1),
          path: _tempSegmentPath!,
        );
      }
    } catch (e) {
      print('----- [Accessible] Record Error: $e');
    }
  }

  Future<void> _stopAndTranscribeSegment() async {
      try {
          String? path = await _audioRecorder.stop();
          if (path != null) {
             print("----- [Accessible] Saved segment to: $path");
             setState(() { _isTranscribingSegment = true; });
             
             var request = http.MultipartRequest('POST', Uri.parse('${ClinicApiService.baseUrl}/consultations/transcribe_segment'));
             request.files.add(await http.MultipartFile.fromPath('audio', path));
             
             var response = await request.send();
             var resBody = await response.stream.bytesToString();
             
             if (response.statusCode == 200) {
                 final data = json.decode(resBody);
                 final transcript = data['transcript'] ?? '';
                 if (transcript.isNotEmpty) {
                     // Add to the editor where the doctor can review it BEFORE sending
                     if (mounted) {
                         setState(() {
                             final current = _transcriptController.text.trim();
                             if (current.isEmpty || current == 'Conversation will appear here...') {
                                 _transcriptController.text = "Doctor: $transcript";
                             } else {
                                 _transcriptController.text = "$current\n\nDoctor: $transcript";
                             }
                             _lastSender = 'doctor';
                         });
                     }
                 }
             } else {
                 print("----- [Accessible] Transcription failed: ${response.statusCode}");
             }
          }
      } catch (e) {
          print("----- [Accessible] Stop/Transcribe Error: $e");
      } finally {
          if (mounted) setState(() { _isTranscribingSegment = false; });
      }
  }
  
  void _sendApprovedTranscript() {
       // Find the last "Doctor: " segment in the text area
       final lines = _transcriptController.text.split('\n');
       String lastDoctorMessage = "";
       for (var i = lines.length - 1; i >= 0; i--) {
           if (lines[i].startsWith("Doctor: ")) {
               lastDoctorMessage = lines[i].substring(8);
               break;
           }
       }
       
       if (lastDoctorMessage.isEmpty) return;
       
       // Send it over WS
       if (_channel != null) {
           _channel!.sink.add(json.encode({
               "type": "transcript",
               "text": lastDoctorMessage
           }));
           print("----- [Accessible] Sent approved transcript to patient tablet");
           ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sent to patient tablet')));
       }
  }

  
  void _onTranscriptChanged() {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(seconds: 2), () {
        _updateGenogram();
    });
  }
  
  Future<void> _updateGenogram() async {
      if (!mounted) return;
      setState(() => _isLoadingGenogram = true);
      
      final text = _transcriptController.text;
      final patientId = widget.patientData['id'] ?? 'unknown';
      
      final data = await _apiService.extractGenogram(patientId, transcript: text);
      
      if (mounted) {
          setState(() {
              _genogramData = data;
              _isLoadingGenogram = false;
          });
      }
  }

  Future<void> _generateSoapNote() async {
    if (_transcriptController.text.trim().isEmpty) return;
    
    setState(() => _isGenerating = true);
    
    try {
      final uri = Uri.parse('${ClinicApiService.baseUrl}/report');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'transcript': _transcriptController.text}),
      );
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final soap = data['soap_notes'] ?? data;
        
        final buffer = StringBuffer();
        if (soap is Map) {
          soap.forEach((key, value) {
            buffer.writeln('## ${key.toString().toUpperCase()}');
            buffer.writeln(value.toString());
            buffer.writeln();
          });
        } else {
          buffer.write(soap.toString());
        }
        
        if (mounted) {
          setState(() {
            _soapController.text = buffer.toString();
          });
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Report generation failed: ${response.statusCode}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      appBar: AppBar(
        title: const Text('Live Consultation', style: TextStyle(fontFamily: 'Ronzino', color: Color(0xFF1A1A2E))),
        backgroundColor: Colors.white,
        elevation: 1,
        iconTheme: const IconThemeData(color: Color(0xFF1A1A2E)),
        actions: [
          // QR Code Button (Only show if started)
          if (_hasStarted)
            IconButton(
              key: _qrButtonKey,
              icon: const Icon(Icons.qr_code, color: Color(0xFF860CFF)),
              tooltip: "Accessible Session QR",
              onPressed: () {
                  if (_sessionId == null) {
                      _startAccessibleSession();
                  } else {
                      _showQRCodeOverlay();
                  }
              },
            ),
          // Toggle Genogram (Only show if finished)
          if (_isFinished)
            IconButton(
              icon: Icon(_showGenogram ? Icons.account_tree : Icons.edit_document, color: const Color(0xFF860CFF)),
              tooltip: _showGenogram ? "Switch to Notes" : "Show Genogram",
              onPressed: () {
                  setState(() => _showGenogram = !_showGenogram);
              },
            ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: _isFinished 
               ? ElevatedButton(
                  onPressed: () {
                     Navigator.pop(context);
                     ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Consultation Saved!")));
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.white),
                  child: const Text("Save & Exit"),
                )
               : ElevatedButton(
                  onPressed: _hasStarted ? _finishConsultation : null,
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF860CFF), foregroundColor: Colors.white),
                  child: const Text("End Consultation"),
                ),
          )
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (!_hasStarted) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildPatientHeader(large: true),
            const SizedBox(height: 48),
            GestureDetector(
              onTap: _toggleRecording,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF860CFF).withOpacity(0.1),
                  border: Border.all(color: const Color(0xFF860CFF), width: 4),
                  boxShadow: [
                    BoxShadow(color: const Color(0xFF860CFF).withOpacity(0.3), blurRadius: 20, spreadRadius: 5)
                  ]
                ),
                child: const Center(
                  child: Icon(Icons.mic, size: 48, color: Color(0xFF860CFF)),
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text("Tap to Start Consultation", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1A1A2E))),
            const SizedBox(height: 8),
            const Text("Live transcription and accessible tools will activate.", style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 32),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text("Standard", style: TextStyle(fontWeight: !_isAccessibleMode ? FontWeight.bold : FontWeight.normal, color: !_isAccessibleMode ? const Color(0xFF1A1A2E) : Colors.grey)),
                  const SizedBox(width: 8),
                  Switch(
                    value: _isAccessibleMode,
                    activeColor: const Color(0xFF860CFF),
                    onChanged: (val) {
                      setState(() { _isAccessibleMode = val; });
                    },
                  ),
                  const SizedBox(width: 8),
                  Text("Accessible", style: TextStyle(fontWeight: _isAccessibleMode ? FontWeight.bold : FontWeight.normal, color: _isAccessibleMode ? const Color(0xFF1A1A2E) : Colors.grey)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        // Left Panel: Patient Context & Transcript (Full width if not finished)
        Expanded(
          flex: _isFinished ? 2 : 1,
          child: Padding(
            padding: EdgeInsets.fromLTRB(24.0, 24.0, _isFinished ? 24.0 : 64.0, 24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildPatientHeader(),
                const SizedBox(height: 24),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white, borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.record_voice_over, size: 18, color: Color(0xFF6B7280)),
                              const SizedBox(width: 8),
                               const Text("Consultation Transcript", style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF374151))),
                              const Spacer(),
                              // Mode Indicator
                              if (_hasStarted)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF3F4F6),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    _isAccessibleMode ? "Accessible Mode" : "Standard Mode",
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF6B7280)),
                                  ),
                                ),
                              if (_hasStarted && !_isFinished && !_isAccessibleMode)
                                Row(
                                  children: [
                                     const Text("Recording...", style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                                     const SizedBox(width: 8),
                                     const Icon(Icons.mic, color: Colors.red),
                                  ],
                                )
                            ],
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                                TextField(
                                  controller: _transcriptController,
                                  maxLines: null,
                                  readOnly: _isFinished || !_isAccessibleMode,
                                  decoration: InputDecoration(
                                    border: InputBorder.none,
                                    contentPadding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: _isAccessibleMode && !_isFinished ? 80 : 16),
                                    hintText: _isAccessibleMode 
                                        ? "Hold 'Record' to dictate, review here, then 'Send' to patient..."
                                        : "Standard Mode active.\n\nAudio is recording in the background.\nThe full transcript and SOAP note will be generated when you end the consultation.",
                                  ),
                                ),
                                // Accessible Recording Controls overlay
                                if (_hasStarted && !_isFinished && _isAccessibleMode)
                                   Positioned(
                                      bottom: 16,
                                      left: 16,
                                      right: 16,
                                      child: Row(
                                          children: [
                                              GestureDetector(
                                                onTapDown: (_) {
                                                    setState(() { _isRecording = true; });
                                                    _startRecordingSegment();
                                                },
                                                onTapUp: (_) {
                                                    setState(() { _isRecording = false; });
                                                    _stopAndTranscribeSegment();
                                                },
                                                onTapCancel: () {
                                                    setState(() { _isRecording = false; });
                                                    _stopAndTranscribeSegment();
                                                },
                                                child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                                    decoration: BoxDecoration(
                                                        color: _isRecording ? Colors.red : const Color(0xFF860CFF),
                                                        borderRadius: BorderRadius.circular(24),
                                                    ),
                                                    child: Row(
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                            const Icon(Icons.mic, color: Colors.white),
                                                            const SizedBox(width: 8),
                                                            Text(_isRecording ? "Listening..." : "Hold to Talk", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                                        ],
                                                    ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              if (_isTranscribingSegment)
                                                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                                              const Spacer(),
                                              ElevatedButton(
                                                  onPressed: _sendApprovedTranscript,
                                                  style: ElevatedButton.styleFrom(
                                                      backgroundColor: const Color(0xFF10B981),
                                                      foregroundColor: Colors.white,
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))
                                                  ),
                                                  child: const Text("Approve & Send"),
                                              )
                                          ]
                                      )
                                   )
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              ],
            ),
          ),
        ),
        
        // Right Panel: Switchable (SOAP Note or Genogram)
        // Hidden until finished to reduce cognitive load
        if (_isFinished)
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 24, 24, 24),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10)],
                ),
                child: _showGenogram 
                    ? _buildGenogramPanel()
                    : _buildSoapPanel(),
              ),
            ),
          ),
      ],
    );
  }
  
  Widget _buildGenogramPanel() {
      return Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.account_tree, color: Color(0xFF860CFF)),
                  const SizedBox(width: 10),
                  const Text("Live Family Genogram", style: TextStyle(fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  if (_isLoadingGenogram)
                     const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                ],
              ),
            ),
            Expanded(
              child: ClipRect(child: GenogramWidget(data: _genogramData)),
            ),
          ],
      );
  }

  Widget _buildSoapPanel() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
          ),
          child: Row(
            children: [
              const Icon(Icons.description_outlined, size: 20, color: Color(0xFF860CFF)),
              const SizedBox(width: 10),
              const Text("SOAP Note (AI Generated)", style: TextStyle(fontFamily: 'Ronzino', fontSize: 16, fontWeight: FontWeight.bold)),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _isGenerating ? null : _generateSoapNote,
                icon: _isGenerating 
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) 
                    : const Icon(Icons.auto_awesome, size: 16),
                label: Text(_isGenerating ? "Generating..." : "Generate Draft"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF860CFF), 
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: TextField(
            controller: _soapController,
            maxLines: null,
            style: const TextStyle(height: 1.5, fontSize: 14),
            decoration: const InputDecoration(
              border: InputBorder.none,
              contentPadding: EdgeInsets.all(24),
              hintText: "Click 'Generate Draft' to create SOAP note from transcript...",
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPatientHeader({bool large = false}) {
    return Row(
      mainAxisAlignment: large ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: large ? 32 : 20,
          backgroundColor: const Color(0xFFDBEAFE),
          child: Text(widget.patientData['name']?[0] ?? "P", style: TextStyle(color: const Color(0xFF2563EB), fontSize: large ? 24 : 16)),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: large ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Text(widget.patientData['name'] ?? "Unknown Patient", style: TextStyle(fontSize: large ? 24 : 18, fontWeight: FontWeight.bold)),
            Text("ID: ${widget.patientData['id'] ?? '---'}", style: TextStyle(color: Colors.grey, fontSize: large ? 16 : 14)),
          ],
        )
      ],
    );
  }
}
