import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../screens/dashboard_screen.dart';
import '../screens/scan_history_screen.dart';
import '../screens/admin_portal_screen.dart';

final GlobalKey<MainLayoutState> mainLayoutKey = GlobalKey<MainLayoutState>();

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => MainLayoutState();
}

class MainLayoutState extends State<MainLayout> {
  void switchToAnalyses() {
    setState(() => _selectedIndex = 1);
  }
  int _selectedIndex = 0;

  static const Color deepPurple = Color(0xFF860CFF);
  static const Color lightPurple = Color(0xFFF3E7FD);

  final List<Widget> _screens = [
    const DashboardScreen(),
    const ScanHistoryScreen(),
    const AdminPortalScreen(),
  ];

  final List<_NavItem> _navItems = [
    _NavItem(
      inactiveIcon: 'assets/icons/home.svg',
      activeIcon: 'assets/icons/home_duo.svg',
      label: 'Dashboard',
    ),
    _NavItem(
      inactiveIcon: 'assets/icons/scan.svg',
      activeIcon: 'assets/icons/scan-duotone.svg',
      label: 'Analyses',
    ),
    _NavItem(
      inactiveIcon: 'assets/icons/circuitry.svg',
      activeIcon: 'assets/icons/circuitry-duotone.svg',
      label: 'Data Engine',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      body: Row(
        children: [
          // Sidebar
          Container(
            width: 220,
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                right: BorderSide(color: Color(0xFFE5E7EB), width: 1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Logo
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
                  child: Row(
                    children: [
                      SvgPicture.asset(
                        'assets/icons/clinico_logo.svg',
                        width: 32,
                        height: 32,
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'Clinico',
                        style: TextStyle(
                          fontFamily: 'Ronzino',
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1A1A2E),
                        ),
                      ),
                    ],
                  ),
                ),

                // Nav Items
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _navItems.length,
                    itemBuilder: (context, index) {
                      final item = _navItems[index];
                      final isSelected = _selectedIndex == index;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() => _selectedIndex = index),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: isSelected ? lightPurple : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  SvgPicture.asset(
                                    isSelected ? item.activeIcon : item.inactiveIcon,
                                    width: 20,
                                    height: 20,
                                    colorFilter: ColorFilter.mode(
                                      isSelected ? deepPurple : const Color(0xFF6B7280),
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      style: TextStyle(
                                        fontFamily: 'Ronzino',
                                        fontSize: 14,
                                        fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
                                        color: isSelected ? deepPurple : const Color(0xFF374151),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // User profile at bottom
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFE5E7EB), width: 1)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3E7FD),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Center(
                          child: Text(
                            'SH',
                            style: TextStyle(
                              fontFamily: 'Ronzino',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF860CFF),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Sam Hellena',
                          style: TextStyle(
                            fontFamily: 'Ronzino',
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: Color(0xFF374151),
                          ),
                        ),
                      ),
                      SvgPicture.asset(
                        'assets/icons/caret_up_down.svg',
                        width: 16,
                        height: 16,
                        colorFilter: const ColorFilter.mode(
                          Color(0xFF9CA3AF),
                          BlendMode.srcIn,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Main Content Area
          Expanded(
            child: _screens[_selectedIndex],
          ),
        ],
      ),
    );
  }
}

class _NavItem {
  final String inactiveIcon;
  final String activeIcon;
  final String label;

  _NavItem({required this.inactiveIcon, required this.activeIcon, required this.label});
}
