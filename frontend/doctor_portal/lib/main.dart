import 'package:flutter/material.dart';
import 'widgets/main_layout.dart';

void main() {
  runApp(const DoctorApp());
}

class DoctorApp extends StatelessWidget {
  const DoctorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Clinico Doctor Portal',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light().copyWith(
        scaffoldBackgroundColor: const Color(0xFFFAFAFA),
        primaryColor: const Color(0xFF860CFF),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF860CFF),
          secondary: Color(0xFFF3E7FD),
          surface: Colors.white,
          error: Color(0xFFEF4444),
        ),
        textTheme: ThemeData.light().textTheme.apply(
          fontFamily: 'Ronzino',
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE5E7EB), width: 1),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: false,
          foregroundColor: Color(0xFF1A1A2E),
        ),
        dividerColor: const Color(0xFFE5E7EB),
      ),
      home: MainLayout(key: mainLayoutKey),
    );
  }
}
