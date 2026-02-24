import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:permission_handler/permission_handler.dart';

class AudioRecorderService {
  final AudioRecorder _audioRecorder = AudioRecorder();
  String? _currentPath;

  Future<bool> hasPermission() async {
    final status = await Permission.microphone.request();
    return status == PermissionStatus.granted;
  }

  Future<void> startRecording(String fileName) async {
    if (!await hasPermission()) {
      throw Exception('Microphone permission denied');
    }

    final dir = await getApplicationDocumentsDirectory();
    _currentPath = '${dir.path}/$fileName.m4a';

    // Start recording to file
    await _audioRecorder.start(const RecordConfig(), path: _currentPath!);
  }

  Future<String?> stopRecording() async {
    final path = await _audioRecorder.stop();
    return path;
  }
  
  Future<void> pauseRecording() async {
    await _audioRecorder.pause();
  }
  
  Future<void> resumeRecording() async {
    await _audioRecorder.resume();
  }

  Future<void> dispose() async {
    _audioRecorder.dispose();
  }

  Future<bool> isRecording() async {
    return await _audioRecorder.isRecording();
  }
}
