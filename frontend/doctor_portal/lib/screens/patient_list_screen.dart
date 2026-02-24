import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../data/clinic_data.dart';
import '../services/clinic_api_service.dart';

class PatientListScreen extends StatefulWidget {
  const PatientListScreen({super.key});

  @override
  State<PatientListScreen> createState() => _PatientListScreenState();
}

class _PatientListScreenState extends State<PatientListScreen> {
  static const Color deepPurple = Color(0xFF860CFF);
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<PatientRecord> _patients = [];
  bool _isLoading = true;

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
      // Fetch from API (assuming ClinicApiService instance is needed or static access)
      // Since ClinicApiService is not a singleton or static, we instantiate it.
      // Better to import it if not already imported.
      // Assuming import '../services/clinic_api_service.dart'; is needed
      final data = await ClinicApiService().getAllPatients();
      
      setState(() {
        _patients = data.map<PatientRecord>((json) {
           final firstName = json['first_name'] ?? '';
           final lastName = json['last_name'] ?? '';
           final fullName = '$firstName $lastName'.trim();
           final initials = (firstName.isNotEmpty ? firstName[0] : '') + (lastName.isNotEmpty ? lastName[0] : '');
           return PatientRecord(
             id: json['id'] ?? 'Unknown',
             fullName: fullName.isNotEmpty ? fullName : 'Unknown',
             initials: initials.isNotEmpty ? initials : '?',
             age: 45, // Placeholder if DOB math not ready
             gender: json['gender'] ?? 'Male', // Placeholder
             triageStatus: json['status'] ?? 'Stable',
             lastVisit: 'Today', // Placeholder
             avatarColor: const Color(0xFF860CFF),
           );
        }).toList();
        _isLoading = false;
      });
    } catch (e) {
      print("Error loading patients: $e");
      setState(() {
        _isLoading = false;
        // Fallback to mock if failed, or just empty
         _patients = allPatients;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
                    _buildSearchAndFilter(),
                    const SizedBox(height: 8),
                    _buildPatientTable(),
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
          const Text('Patients', style: TextStyle(
            fontFamily: 'Ronzino', fontSize: 22,
            fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E),
          )),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: deepPurple, borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add, color: Colors.white, size: 18),
                SizedBox(width: 6),
                Text('Add patient', style: TextStyle(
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
                    style: const TextStyle(
                      fontFamily: 'Ronzino', fontSize: 13,
                      fontWeight: FontWeight.w400, color: Color(0xFF374151),
                    ),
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

  Widget _buildPatientTable() {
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
                Expanded(flex: 2, child: Text('Age & Gender', style: _headerStyle)),
                Expanded(flex: 3, child: Text('Last visit', style: _headerStyle)),
                Expanded(flex: 2, child: Text('Status', style: _headerStyle)),
                SizedBox(width: 32),
              ],
            ),
          ),
          if (_isLoading)
             const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else
            ..._patients.where((p) {
             final name = p.fullName.toLowerCase();
             final id = p.id.toLowerCase();
             return name.contains(_searchQuery) || id.contains(_searchQuery);
          }).map((p) => _buildPatientRow(p)),
          _buildFooter(),
        ],
      ),
    );
  }

  static const TextStyle _headerStyle = TextStyle(
    fontFamily: 'Ronzino', fontSize: 12,
    fontWeight: FontWeight.w500, color: Color(0xFF9CA3AF),
  );

  Widget _buildPatientRow(PatientRecord p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF9FAFB), width: 1)),
      ),
      child: Row(
        children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: p.avatarColor, borderRadius: BorderRadius.circular(18),
            ),
            child: Center(child: Text(p.initials, style: const TextStyle(
              fontFamily: 'Ronzino', fontSize: 12,
              fontWeight: FontWeight.w500, color: Colors.white,
            ))),
          ),
          const SizedBox(width: 12),
          Expanded(flex: 3, child: Text(p.fullName, style: const TextStyle(
            fontFamily: 'Ronzino', fontSize: 13,
            fontWeight: FontWeight.w500, color: Color(0xFF1A1A2E),
          ))),
          Expanded(flex: 2, child: Text(p.id, style: const TextStyle(
            fontFamily: 'Ronzino', fontSize: 13,
            fontWeight: FontWeight.w400, color: Color(0xFF6B7280),
          ))),
          Expanded(flex: 2, child: Text('${p.age} / ${p.gender}', style: const TextStyle(
            fontFamily: 'Ronzino', fontSize: 13,
            fontWeight: FontWeight.w500, color: Color(0xFF1A1A2E),
          ))),
          Expanded(flex: 3, child: Text(p.lastVisit, style: const TextStyle(
            fontFamily: 'Ronzino', fontSize: 13,
            fontWeight: FontWeight.w400, color: Color(0xFF6B7280),
          ))),
          Expanded(flex: 2, child: Row(children: [_buildStatusBadge(p.triageStatus)])),
          SvgPicture.asset('assets/icons/more.svg', width: 20, height: 20,
            colorFilter: const ColorFilter.mode(Color(0xFF9CA3AF), BlendMode.srcIn)),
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
          Text('Showing 1 - ${_patients.length} of ${_patients.length}', style: const TextStyle(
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
        border: Border.all(
          color: enabled ? const Color(0xFFE5E7EB) : const Color(0xFFF3F4F6), width: 1,
        ),
      ),
      child: Center(child: Icon(icon, size: 18,
        color: enabled ? const Color(0xFF374151) : const Color(0xFFD1D5DB))),
    );
  }
}
