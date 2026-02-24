
import 'package:flutter/material.dart';
import 'package:graphview/GraphView.dart';

class GenogramWidget extends StatefulWidget {
  final Map<String, dynamic> data; // { nodes: [], edges: [] }

  const GenogramWidget({super.key, required this.data});

  @override
  State<GenogramWidget> createState() => _GenogramWidgetState();
}

class _GenogramWidgetState extends State<GenogramWidget> {
  final Graph _graph = Graph()..isTree = true;
  BuchheimWalkerConfiguration _builder = BuchheimWalkerConfiguration();

  @override
  void initState() {
    super.initState();
    // Configure tree layout
    _builder
      ..siblingSeparation = (100)
      ..levelSeparation = (150)
      ..subtreeSeparation = (150)
      ..orientation = (BuchheimWalkerConfiguration.ORIENTATION_TOP_BOTTOM);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.data['nodes'] == null || (widget.data['nodes'] as List).isEmpty) {
       return const Center(child: Text("Start typing to generate family tree...", style: TextStyle(color: Colors.grey)));
    }

    _buildGraphFromData();

    return InteractiveViewer(
        constrained: false,
        boundaryMargin: const EdgeInsets.all(100),
        minScale: 0.01,
        maxScale: 5.6,
        child: GraphView(
          graph: _graph,
          algorithm: BuchheimWalkerAlgorithm(_builder, TreeEdgeRenderer(_builder)),
          paint: Paint()
            ..color = Colors.grey
            ..strokeWidth = 1.5
            ..style = PaintingStyle.stroke,
          builder: (Node node) {
            // "node.key.value" is the ID we passed in
            var nodeId = node.key!.value;
            var nodeData = _findNodeData(nodeId);
            return _buildNodeWidget(nodeData);
          },
        ));
  }
  
  void _buildGraphFromData() {
    _graph.nodes.clear();
    _graph.edges.clear();
    
    // 1. Create Nodes
    Map<int, Node> nodeMap = {};
    for (var n in widget.data['nodes']) {
      int id = n['id'];
      Node node = Node.Id(id);
      nodeMap[id] = node;
      _graph.addNode(node);
    }
    
    // 2. Create Edges
    for (var e in widget.data['edges']) {
      int from = e['from'];
      int to = e['to'];
      if (nodeMap.containsKey(from) && nodeMap.containsKey(to)) {
        _graph.addEdge(nodeMap[from]!, nodeMap[to]!);
      }
    }
  }
  
  Map<String, dynamic> _findNodeData(dynamic id) {
     return (widget.data['nodes'] as List).firstWhere((n) => n['id'] == id, orElse: () => {'label': 'Unknown'});
  }

  Widget _buildNodeWidget(Map<String, dynamic> data) {
    String gender = (data['gender'] ?? '').toLowerCase();
    String label = data['label'] ?? 'Unknown';
    String status = data['status'] ?? '';
    bool isPatient = label.toLowerCase() == 'patient';
    
    // Shape: Square = Male, Circle = Female
    BoxShape shape = (gender == 'male') ? BoxShape.rectangle : BoxShape.circle;
    // Color: White filled. If "deceased", usually crossed out but we'll use grey stroke
    
    return Container(
      width: 100,
      height: 80,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
         color: isPatient ? const Color(0xFF860CFF).withOpacity(0.1) : Colors.white,
         borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                shape: shape,
                color: Colors.white,
                border: Border.all(color: Colors.black, width: 2),
                borderRadius: (shape == BoxShape.rectangle) ? BorderRadius.circular(4) : null // slight rounded rect
              ),
              child: Center(
                 child: Text(label.substring(0, 1).toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
            if (status.isNotEmpty && status != 'Healthy')
              Text(status, style: const TextStyle(fontSize: 8, color: Colors.red), overflow: TextOverflow.ellipsis, maxLines: 1),
        ],
      ),
    );
  }
}
