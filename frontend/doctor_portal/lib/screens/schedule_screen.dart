import 'package:flutter/material.dart';
import '../data/clinic_data.dart';
import '../services/clinic_api_service.dart';

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  static const Color deepPurple = Color(0xFF860CFF);
  static const Color lightPurple = Color(0xFFF3E7FD);

  late DateTime _weekStart;
  final int _startHour = 7;
  final int _endHour = 20;
  final double _hourHeight = 64.0;
  final double _timeGutterWidth = 64.0;
  final double _topPad = 16.0;

  final ScrollController _scrollController = ScrollController();
  final List<GlobalKey> _columnKeys = List.generate(7, (_) => GlobalKey());

  final List<String> _dayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  List<ScheduleEvent> _events = [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _weekStart = now.subtract(Duration(days: now.weekday - 1));
    _loadEvents();
  }

  Future<void> _loadEvents() async {
      try {
          final consultations = await ClinicApiService().getConsultations();
          setState(() {
              _events = consultations.map((json) {
                  // Map Consultation to ScheduleEvent
                  // Use created_at as start time
                  final createdAt = DateTime.parse(json['created_at']);
                  final patientId = json['patient_id'] ?? 'Unknown';
                  final type = json['consultation_type'] ?? 'consultation';
                  
                  // Color based on type
                  Color color = deepPurple;
                  if (type == 'pre_consultation') color = Colors.orange;
                  
                  return ScheduleEvent(
                      id: json['consultation_id'] ?? json['id'],
                      patientId: patientId,
                      subtitle: type == 'pre_consultation' ? 'Pre-Consultation' : 'Consultation',
                      start: createdAt,
                      end: createdAt.add(const Duration(minutes: 45)), // Default duration
                      color: color
                  );
              }).toList();
          });
      } catch (e) {
          print("Error loading schedule: $e");
          // Keep empty or show error
          setState(() => _events = []);
      }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _navigateWeek(int offset) {
    setState(() {
      _weekStart = _weekStart.add(Duration(days: 7 * offset));
      // Re-filter if we were fetching by date range, but we fetch all currently
    });
  }

  String _formatMonthRange() {
    final end = _weekStart.add(const Duration(days: 6));
    const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    if (_weekStart.month == end.month) {
      return '${months[_weekStart.month - 1]} ${_weekStart.day} – ${end.day}, ${_weekStart.year}';
    }
    return '${months[_weekStart.month - 1]} ${_weekStart.day} – ${months[end.month - 1]} ${end.day}, ${_weekStart.year}';
  }

  DateTime? _globalToTime(int dayIndex, Offset globalPos) {
    final key = _columnKeys[dayIndex];
    final RenderBox? box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final localY = box.globalToLocal(globalPos).dy - _topPad;
    final totalMinutes = (localY / _hourHeight * 60).round();
    final snapped = (totalMinutes / 15).round() * 15;
    final hour = _startHour + snapped ~/ 60;
    final minute = snapped % 60;
    if (hour < _startHour || hour >= _endHour) return null;
    final dayDate = _weekStart.add(Duration(days: dayIndex));
    return DateTime(dayDate.year, dayDate.month, dayDate.day, hour, minute.clamp(0, 45));
  }

  void _moveEvent(String eventId, int dayIndex, Offset globalPos) {
    // Note: This only updates local state. In real app, call API to reschedule.
    final newTime = _globalToTime(dayIndex, globalPos);
    if (newTime == null) return;
    setState(() {
      final idx = _events.indexWhere((e) => e.id == eventId);
      if (idx == -1) return;
      final event = _events[idx];
      var duration = event.end.difference(event.start);
      // Keep duration positive
      if (duration.isNegative) duration = const Duration(minutes: 30);
      
      event.start = newTime;
      event.end = newTime.add(duration);
    });
  }

  void _showDatePicker(ScheduleEvent event) async {
    final picked = await showDatePicker(
      context: context, initialDate: event.start,
      firstDate: DateTime(2025), lastDate: DateTime(2028),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: const ColorScheme.light(
          primary: deepPurple, onPrimary: Colors.white,
          surface: Colors.white, onSurface: Color(0xFF1A1A2E),
        )),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        final duration = event.end.difference(event.start);
        event.start = DateTime(picked.year, picked.month, picked.day, event.start.hour, event.start.minute);
        event.end = event.start.add(duration);
      });
    }
  }

  void _showTimePicker(ScheduleEvent event) async {
    final picked = await showTimePicker(
      context: context, initialTime: TimeOfDay.fromDateTime(event.start),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: const ColorScheme.light(
          primary: deepPurple, onPrimary: Colors.white,
          surface: Colors.white, onSurface: Color(0xFF1A1A2E),
        )),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        final duration = event.end.difference(event.start);
        event.start = DateTime(event.start.year, event.start.month, event.start.day, picked.hour, picked.minute);
        event.end = event.start.add(duration);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      body: Column(
        children: [
          _buildTopBar(),
          _buildWeekNavigation(),
          _buildDayHeaders(),
          Expanded(child: _buildCalendarGrid()),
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
          const Text('Schedule', style: TextStyle(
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
                Text('New appointment', style: TextStyle(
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

  Widget _buildWeekNavigation() {
    return Container(
      padding: const EdgeInsets.fromLTRB(32, 16, 32, 12),
      color: Colors.white,
      child: Row(
        children: [
          Text(_formatMonthRange(), style: const TextStyle(
            fontFamily: 'Ronzino', fontSize: 16,
            fontWeight: FontWeight.w800, color: Color(0xFF1A1A2E),
          )),
          const SizedBox(width: 16),
          _buildNavArrow(Icons.chevron_left, () => _navigateWeek(-1)),
          const SizedBox(width: 4),
          _buildNavArrow(Icons.chevron_right, () => _navigateWeek(1)),
          const SizedBox(width: 16),
          GestureDetector(
            onTap: () {
              setState(() {
                final now = DateTime.now();
                _weekStart = now.subtract(Duration(days: now.weekday - 1));
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
              ),
              child: const Text('Today', style: TextStyle(
                fontFamily: 'Ronzino', fontSize: 13,
                fontWeight: FontWeight.w500, color: Color(0xFF374151),
              )),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavArrow(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30, height: 30,
        decoration: BoxDecoration(
          color: Colors.white, shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
        ),
        child: Icon(icon, size: 18, color: const Color(0xFF374151)),
      ),
    );
  }

  Widget _buildDayHeaders() {
    final today = DateTime.now();
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB), width: 1)),
      ),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(width: _timeGutterWidth),
          ...List.generate(7, (i) {
            final date = _weekStart.add(Duration(days: i));
            final isToday = date.year == today.year && date.month == today.month && date.day == today.day;
            return Expanded(
              child: Column(
                children: [
                  Text(_dayLabels[i], style: TextStyle(
                    fontFamily: 'Ronzino', fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: isToday ? deepPurple : const Color(0xFF9CA3AF),
                  )),
                  const SizedBox(height: 4),
                  Container(
                    width: 32, height: 32,
                    decoration: BoxDecoration(
                      color: isToday ? deepPurple : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text('${date.day}', style: TextStyle(
                        fontFamily: 'Ronzino', fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: isToday ? Colors.white : const Color(0xFF1A1A2E),
                      )),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCalendarGrid() {
    final totalHours = _endHour - _startHour;
    final totalHeight = totalHours * _hourHeight + _topPad + 24;

    return SingleChildScrollView(
      controller: _scrollController,
      child: SizedBox(
        height: totalHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _timeGutterWidth,
              height: totalHeight,
              child: Stack(
                children: List.generate(totalHours + 1, (i) {
                  final hour = _startHour + i;
                  if (hour > _endHour) return const SizedBox();
                  final label = hour == 12 ? '12 PM'
                    : hour > 12 ? '${hour - 12} PM'
                    : '$hour AM';
                  return Positioned(
                    top: _topPad + i * _hourHeight - 7,
                    left: 8, right: 8,
                    child: Text(label, textAlign: TextAlign.right, style: const TextStyle(
                      fontFamily: 'Ronzino', fontSize: 11,
                      fontWeight: FontWeight.w400, color: Color(0xFF9CA3AF),
                    )),
                  );
                }),
              ),
            ),
            ...List.generate(7, (dayIndex) {
              return Expanded(
                child: _buildDayColumn(dayIndex, totalHeight, totalHours),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildDayColumn(int dayIndex, double totalHeight, int totalHours) {
    final dayDate = _weekStart.add(Duration(days: dayIndex));
    // Safe check for null _events (though initialized)
    final dayEvents = _events.where((e) =>
      e.start.year == dayDate.year &&
      e.start.month == dayDate.month &&
      e.start.day == dayDate.day
    ).toList();

    return DragTarget<ScheduleEvent>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) {
        _moveEvent(details.data.id, dayIndex, details.offset);
      },
      builder: (context, candidateData, rejectedData) {
        final isHovering = candidateData.isNotEmpty;
        return Container(
          key: _columnKeys[dayIndex],
          height: totalHeight,
          decoration: BoxDecoration(
            color: isHovering ? lightPurple.withValues(alpha: 0.3) : Colors.transparent,
            border: Border(
              left: const BorderSide(color: Color(0xFFF3F4F6), width: 1),
              right: dayIndex == 6 ? const BorderSide(color: Color(0xFFF3F4F6), width: 1) : BorderSide.none,
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ...List.generate(totalHours + 1, (i) {
                return Positioned(
                  top: _topPad + i * _hourHeight,
                  left: 0, right: 0,
                  child: Container(height: 1, color: const Color(0xFFF3F4F6)),
                );
              }),
              ...List.generate(totalHours, (i) {
                return Positioned(
                  top: _topPad + i * _hourHeight + _hourHeight / 2,
                  left: 0, right: 0,
                  child: Container(height: 1, color: const Color(0xFFF3F4F6).withValues(alpha: 0.5)),
                );
              }),
              ...dayEvents.map((event) => _buildEventBlock(event)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEventBlock(ScheduleEvent event) {
    final startMinutes = (event.start.hour - _startHour) * 60 + event.start.minute;
    final durationMinutes = event.end.difference(event.start).inMinutes;
    final top = _topPad + startMinutes * _hourHeight / 60;
    final height = (durationMinutes * _hourHeight / 60).clamp(32.0, double.infinity);
    final timeLabel = '${_formatTime(event.start)} – ${_formatTime(event.end)}';

    return Positioned(
      top: top, left: 3, right: 3, height: height,
      child: LongPressDraggable<ScheduleEvent>(
        data: event,
        delay: const Duration(milliseconds: 150),
        hapticFeedbackOnStart: true,
        feedback: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(8),
          shadowColor: event.color.withValues(alpha: 0.3),
          child: Container(
            width: 160,
            height: height.clamp(40.0, 80.0),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: event.color, borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(event.title, style: const TextStyle(
                  fontFamily: 'Ronzino', fontSize: 11,
                  fontWeight: FontWeight.w600, color: Colors.white,
                  decoration: TextDecoration.none,
                ), overflow: TextOverflow.ellipsis),
                if (height > 44)
                  Text(timeLabel, style: TextStyle(
                    fontFamily: 'Ronzino', fontSize: 10,
                    fontWeight: FontWeight.w400,
                    color: Colors.white.withValues(alpha: 0.85),
                    decoration: TextDecoration.none,
                  )),
              ],
            ),
          ),
        ),
        childWhenDragging: Container(
          decoration: BoxDecoration(
            color: event.color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: event.color.withValues(alpha: 0.25), width: 1.5),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 5, 4, 4),
          decoration: BoxDecoration(
            color: event.color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border(left: BorderSide(color: event.color, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(event.title, style: TextStyle(
                      fontFamily: 'Ronzino', fontSize: 11,
                      fontWeight: FontWeight.w600, color: event.color,
                    ), overflow: TextOverflow.ellipsis, maxLines: 1),
                  ),
                  _buildMiniIconButton(Icons.calendar_today_rounded, event.color, () => _showDatePicker(event)),
                  _buildMiniIconButton(Icons.access_time_rounded, event.color, () => _showTimePicker(event)),
                ],
              ),
              if (height > 38)
                Text(event.subtitle, style: TextStyle(
                  fontFamily: 'Ronzino', fontSize: 10,
                  fontWeight: FontWeight.w400,
                  color: event.color.withValues(alpha: 0.7),
                ), overflow: TextOverflow.ellipsis, maxLines: 1),
              if (height > 52)
                Text(timeLabel, style: TextStyle(
                  fontFamily: 'Ronzino', fontSize: 10,
                  fontWeight: FontWeight.w400,
                  color: event.color.withValues(alpha: 0.55),
                )),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMiniIconButton(IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(left: 2),
        child: Icon(icon, size: 13, color: color.withValues(alpha: 0.5)),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute == 0 ? '' : ':${dt.minute.toString().padLeft(2, '0')}';
    return '$hour$min $ampm';
  }
}
