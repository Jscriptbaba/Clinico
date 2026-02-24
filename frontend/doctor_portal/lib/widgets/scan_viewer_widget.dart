import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import '../services/doctor_api_service.dart';
import 'smart_scan_overlay.dart';

class ScanViewerWidget extends StatefulWidget {
  final String imagePath; // Local path or Asset path
  final String label;
  final String? scanId; // Added for backend integration

  const ScanViewerWidget({super.key, required this.imagePath, required this.label, this.scanId});

  @override
  State<ScanViewerWidget> createState() => _ScanViewerWidgetState();
}

class _ScanViewerWidgetState extends State<ScanViewerWidget> {
  final DoctorApiService _apiService = DoctorApiService();
  bool _isSearching = false;
  bool _isAnalyzing = false;
  bool _showHeatmap = false;
  bool _showOverlay = false;
  List<dynamic> _findings = [];
  ImageInfo? _imageInfo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImage();
  }

  void _resolveImage() {
    final ImageProvider provider = widget.imagePath.startsWith('http') 
        ? NetworkImage(widget.imagePath)
        : AssetImage(widget.imagePath) as ImageProvider;
        
    provider.resolve(createLocalImageConfiguration(context)).addListener(
      ImageStreamListener((info, _) {
        if (mounted) setState(() => _imageInfo = info);
      })
    );
  }

  Future<void> _toggleAnnotation() async {
      if (_showOverlay) {
          setState(() => _showOverlay = false);
          return;
      }

      if (_findings.isNotEmpty) {
          setState(() => _showOverlay = true);
          return;
      }

      setState(() => _isAnalyzing = true);
      try {
          List<dynamic> findings = [];
          
          if (widget.scanId != null) {
              // Use backend analysis for existing scan
              findings = await _apiService.analyzeScan(widget.scanId!);
          } else {
              // Prepare file for upload/analysis
              final tempDir = await getTemporaryDirectory();
              final tempFile = File('${tempDir.path}/temp_scan_analyze.jpg');
              
              if (widget.imagePath.startsWith('assets/')) {
                  final byteData = await rootBundle.load(widget.imagePath);
                  await tempFile.writeAsBytes(byteData.buffer.asUint8List());
              } else if (widget.imagePath.startsWith('http')) {
                  // Fallback: Download network image if no scanId
                   final response = await HttpClient().getUrl(Uri.parse(widget.imagePath));
                   final downloaded = await response.close();
                   await downloaded.pipe(tempFile.openWrite());
              } else {
                  await File(widget.imagePath).copy(tempFile.path);
              }

              findings = await _apiService.detectFindings(tempFile);
          }
          
          if (mounted) {
              setState(() {
                  _findings = findings;
                  _showOverlay = true;
                  _isAnalyzing = false;
              });
              if (findings.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("No findings detected.")));
              }
          }
      } catch (e) {
          if (mounted) {
              setState(() => _isAnalyzing = false);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Analysis failed: $e")));
          }
      }
  }

  Future<void> _toggleHeatmap() async {
      if (_findings.isEmpty) {
          await _toggleAnnotation(); // Trigger analysis
          if (_findings.isNotEmpty) {
              setState(() => _showHeatmap = true);
          }
      } else {
          setState(() {
              _showHeatmap = !_showHeatmap;
              if (_showHeatmap) _showOverlay = true; // Ensure overlay is visible
          });
      }
  }

  Future<void> _searchSimilarCases() async {
      setState(() => _isSearching = true);
      
      try {
          final tempDir = await getTemporaryDirectory();
          final tempFile = File('${tempDir.path}/temp_query.jpg');
          
          if (widget.imagePath.startsWith('assets/')) {
              final byteData = await rootBundle.load(widget.imagePath);
              await tempFile.writeAsBytes(byteData.buffer.asUint8List());
          } else if (widget.imagePath.startsWith('http')) {
              // Download network image
               final response = await HttpClient().getUrl(Uri.parse(widget.imagePath));
               final downloaded = await response.close();
               await downloaded.pipe(tempFile.openWrite());
          } else {
              await File(widget.imagePath).copy(tempFile.path);
          }
          
          final results = await _apiService.searchSimilarCases(tempFile);
          
          if (mounted) {
              _showResults(results);
          }
      } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Search failed: $e")));
      } finally {
          if (mounted) setState(() => _isSearching = false);
      }
  }

  void _showResults(List<dynamic> results) {
      showModalBottomSheet(
          context: context,
          backgroundColor: const Color(0xFF0F172A),
          builder: (context) => Container(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                      const Text("Similar Rare Cases (RAG)", style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 16),
                      if (results.isEmpty)
                          const Text("No similar cases found.", style: TextStyle(color: Colors.grey))
                      else
                          Expanded(
                              child: ListView.builder(
                                  itemCount: results.length,
                                  itemBuilder: (context, index) {
                                      final result = results[index];
                                      return ListTile(
                                          leading: const Icon(Icons.dataset_linked, color: Colors.blueAccent),
                                          title: Text(result['title'], style: const TextStyle(color: Colors.white)),
                                          subtitle: Text(result['diagnosis'], style: const TextStyle(color: Colors.grey)),
                                          trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.white54),
                                          onTap: () {
                                              showDialog(
                                                  context: context, 
                                                  builder: (context) => AlertDialog(
                                                      title: Text(result['title']),
                                                      content: SingleChildScrollView(
                                                        child: Column(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                              Text(result['description']),
                                                              if (result['citations'] != null && (result['citations'] as List).isNotEmpty) ...[
                                                                  const SizedBox(height: 16),
                                                                  const Text("Evidence Sources", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                                                  const SizedBox(height: 8),
                                                                  ...((result['citations'] as List).map<Widget>((c) => Card(
                                                                      color: Colors.grey[200],
                                                                      margin: const EdgeInsets.only(bottom: 8),
                                                                      child: ListTile(
                                                                          contentPadding: const EdgeInsets.all(8),
                                                                          title: Text(c['source'] ?? 'Unknown Source', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                                                          subtitle: Padding(
                                                                            padding: const EdgeInsets.only(top: 4),
                                                                            child: Text(c['snippet'] ?? '', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                                                                          ),
                                                                          trailing: const Icon(Icons.open_in_new, size: 16),
                                                                          dense: true,
                                                                      ),
                                                                  )).toList())
                                                              ]
                                                          ],
                                                        ),
                                                      ),
                                                      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("Close"))],
                                                  )
                                              );
                                          },
                                      );
                                  },
                              ),
                          )
                  ],
              ),
          )
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        appBar: AppBar(
            title: Text(widget.label),
            actions: [
                if (_isAnalyzing)
                    const Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)))
                else ...[
                    IconButton(
                        onPressed: _toggleAnnotation,
                        icon: Icon(_showOverlay ? Icons.visibility_off : Icons.smart_toy),
                        color: _showOverlay ? Colors.lightGreenAccent : Colors.white,
                        tooltip: "Toggle Bounding Boxes",
                    ),
                    IconButton(
                        onPressed: _toggleHeatmap,
                        icon: Icon(_showHeatmap ? Icons.blur_off : Icons.blur_on),
                        color: _showHeatmap ? Colors.orangeAccent : Colors.white,
                        tooltip: "Toggle AI Heatmap",
                    ),
                ],
                
                if (_isSearching)
                    const Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)))
                else
                    IconButton(
                        onPressed: _searchSimilarCases, 
                        icon: const Icon(Icons.image_search),
                        tooltip: "Find Similar Cases",
                    )
            ],
        ),
        body: _imageInfo == null 
            ? const Center(child: CircularProgressIndicator())
            : PhotoView.customChild(
                childSize: Size(_imageInfo!.image.width.toDouble(), _imageInfo!.image.height.toDouble()),
                initialScale: PhotoViewComputedScale.contained,
                minScale: PhotoViewComputedScale.contained * 0.8,
                maxScale: PhotoViewComputedScale.covered * 2,
                child: Stack(
                    children: [
                        Image(
                            image: widget.imagePath.startsWith('http') 
                                ? NetworkImage(widget.imagePath) 
                                : AssetImage(widget.imagePath) as ImageProvider,
                            width: _imageInfo!.image.width.toDouble(),
                            height: _imageInfo!.image.height.toDouble(),
                            fit: BoxFit.fill,
                        ),
                        if (_showOverlay)
                            Positioned.fill(
                                child: SmartScanOverlay(findings: _findings, showHeatmap: _showHeatmap)
                            )
                    ],
                ),
                backgroundDecoration: const BoxDecoration(color: Colors.black),
            ),
    );
  }
}
