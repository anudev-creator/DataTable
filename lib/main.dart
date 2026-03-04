import 'package:datatable/Services/LanguageProvider.dart';
import 'package:datatable/Login/login.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // add this
import 'package:google_fonts/google_fonts.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock screen rotation to portrait
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  runApp(
    AnimatedBuilder(
      animation: LanguageProvider(),
      builder: (context, child) {
        return const MyApp();
      },
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: const IDEntryPage(),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3F51B5),
          primary: const Color(0xFF3F51B5),
          secondary: const Color(0xFFFF4081),
        ),
        textTheme: GoogleFonts.poppinsTextTheme(),
      ),
    );
  }
}
