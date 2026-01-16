import 'package:datatable/Data/TableslistData.dart';
import 'package:datatable/Services/ApiService.dart';
import 'package:datatable/Services/FileStorageService.dart';
import 'package:datatable/Services/LanguageProvider.dart';
import 'package:datatable/Services/TranslationService.dart';
import 'package:datatable/Table/Table.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:ui'; // For BackdropFilter

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --- DEV: CLEAR DATA ON STARTUP ---
  print("DEV: Clearing all local data...");
  try {
    await const FlutterSecureStorage().deleteAll();
    await FileStorageService.delete("1_basic_info");
    await FileStorageService.delete("1_visible_columns");
    await FileStorageService.delete("sync_history_log");
  } catch (e) {
    print("DEV: Error clearing data: $e");
  }
  // ----------------------------------

  runApp(
    AnimatedBuilder(
      animation: LanguageProvider(),
      builder: (context, child) {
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
            fontFamily:
                'Roboto', // Default, can be changed if google_fonts added
          ),
        );
      },
    ),
  );
}

class IDEntryPage extends StatefulWidget {
  const IDEntryPage({super.key});

  @override
  State<IDEntryPage> createState() => _IDEntryPageState();
}

class _IDEntryPageState extends State<IDEntryPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _idController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  bool _isLoading = false;

  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);

    _slideAnim = Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero)
        .animate(
          CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
        );

    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_idController.text.isEmpty || _passController.text.isEmpty) {
      _showSnack("Please enter ID and Password", Colors.orange);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final employees = await ApiService.fetchEmployees();

      final user = employees.firstWhere(
        (e) =>
            (e.employeeId == _idController.text.trim() ||
                e.phoneNumber == _idController.text.trim()) &&
            e.password == _passController.text.trim(),
        orElse: () =>
            AdminItem(id: '', englishName: '', localName: '', iconCode: 0),
      );

      if (mounted) {
        if (user.id.isNotEmpty) {
          // Success Animation before navigate
          await Future.delayed(const Duration(milliseconds: 300));

          final defaultTable = AdminItem(
            id: "1",
            englishName: "Main Table",
            localName: "Table 1",
            iconCode: 0xe62e,
            role: user.role,
            employeeId: user.employeeId,
            phoneNumber: user.phoneNumber,
            password: user.password,
          );

          Navigator.pushReplacement(
            context,
            PageRouteBuilder(
              pageBuilder: (_, __, ___) => TableDetailPage(table: defaultTable),
              transitionsBuilder: (_, a, __, c) =>
                  FadeTransition(opacity: a, child: c),
              transitionDuration: const Duration(milliseconds: 800),
            ),
          );
        } else {
          _showSnack("Invalid Credentials!", Colors.redAccent);
        }
      }
    } catch (e) {
      if (mounted) {
        _showSnack("Login Error: $e", Colors.red);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showSnack(String msg, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(20),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF3F51B5), // Primary Blue
              Color(0xFF7986CB), // Lighter Blue
              Color(0xFF1E88E5), // Material Blue
            ],
            stops: [0.2, 0.6, 1.0],
          ),
        ),
        child: Stack(
          children: [
            // Decorative background circles
            Positioned(
              top: -100,
              right: -50,
              child: _decorativeCircle(200, Colors.white.withOpacity(0.1)),
            ),
            Positioned(
              bottom: 50,
              left: -50,
              child: _decorativeCircle(150, Colors.white.withOpacity(0.1)),
            ),

            // Main Content
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FadeTransition(
                      opacity: _fadeAnim,
                      child: SlideTransition(
                        position: _slideAnim,
                        child: Column(
                          children: [
                            // Logo / Icon
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.2),
                                    blurRadius: 20,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.admin_panel_settings,
                                size: 50,
                                color: Color(0xFF3F51B5),
                              ),
                            ),
                            const SizedBox(height: 20),
                            const TranslatableText(
                              "Admin Portal",
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 1.2,
                                shadows: [
                                  Shadow(
                                    color: Colors.black26,
                                    blurRadius: 10,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              "Sign in to manage your empire",
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 16,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 40),

                    // Login Card
                    FadeTransition(
                      opacity: _fadeAnim,
                      child: SlideTransition(
                        position: _slideAnim,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(30),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 400),
                              padding: const EdgeInsets.all(32),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(
                                  0.9,
                                ), // Glass feel
                                borderRadius: BorderRadius.circular(30),
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.5),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.1),
                                    blurRadius: 30,
                                    spreadRadius: 5,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const TranslatableText(
                                    "Welcome Back",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF3F51B5),
                                    ),
                                  ),
                                  const SizedBox(height: 30),
                                  _modernTextField(
                                    controller: _idController,
                                    icon: Icons.person_outline,
                                    hint: "Employee ID",
                                  ),
                                  const SizedBox(height: 20),
                                  _modernTextField(
                                    controller: _passController,
                                    icon: Icons.lock_outline,
                                    hint: "Password",
                                    isPassword: true,
                                  ),
                                  const SizedBox(height: 30),

                                  // Login Button
                                  SizedBox(
                                    height: 55,
                                    child: ElevatedButton(
                                      onPressed: _isLoading
                                          ? null
                                          : _handleLogin,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFF3F51B5,
                                        ),
                                        foregroundColor: Colors.white,
                                        elevation: 8,
                                        shadowColor: const Color(
                                          0xFF3F51B5,
                                        ).withOpacity(0.5),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                      ),
                                      child: _isLoading
                                          ? const SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(
                                                color: Colors.white,
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                TranslatableText(
                                                  "LOGIN",
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    letterSpacing: 1.5,
                                                  ),
                                                ),
                                                SizedBox(width: 8),
                                                Icon(
                                                  Icons.arrow_forward,
                                                  size: 20,
                                                ),
                                              ],
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _decorativeCircle(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  Widget _modernTextField({
    required TextEditingController controller,
    required IconData icon,
    required String hint,
    bool isPassword = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        obscureText: isPassword,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: Colors.black87,
        ),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: const Color(0xFF3F51B5)),
          hintText: hint,
          hintStyle: TextStyle(
            color: Colors.grey.shade500,
            fontWeight: FontWeight.normal,
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 16,
          ),
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}
