import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'providers/admin_auth_provider.dart';
import 'providers/admin_provider.dart';
import 'screens/admin_shell.dart';
import 'screens/login_screen.dart';
import 'widgets/admin_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Built without the Firebase values (see firebase_options.dart)? Say so plainly.
  if (!DefaultFirebaseOptions.isConfigured) {
    runApp(const _MessageApp(
      title: 'Firebase is not configured',
      message: 'This build has no Firebase settings. Set the variables in the '
          'Codemagic "firebase_admin" group (see README.md) and build again.',
    ));
    return;
  }

  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.macos);
  } catch (e) {
    runApp(_MessageApp(title: 'Could not start Firebase', message: '$e'));
    return;
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AdminAuthProvider()),
        ChangeNotifierProvider(create: (_) => AdminProvider()),
      ],
      child: const AdminApp(),
    ),
  );
}

ThemeData _theme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AdminColors.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AdminColors.accent,
        brightness: Brightness.dark,
      ),
      dialogBackgroundColor: AdminColors.panel,
    );

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SecureVision Admin',
      debugShowCheckedModeBanner: false,
      theme: _theme(),
      home: const _AuthGate(),
    );
  }
}

/// Decides what to show: login, an access-denied page, or the admin console.
class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  AdminAuthStatus? _last;

  @override
  Widget build(BuildContext context) {
    return Consumer<AdminAuthProvider>(
      builder: (context, auth, _) {
        final admin = context.read<AdminProvider>();

        // Start/stop the live Firestore listeners as the admin signs in and out.
        if (auth.status != _last) {
          _last = auth.status;
          final status = auth.status;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (status == AdminAuthStatus.admin) {
              admin.start();
            } else {
              admin.stop();
            }
          });
        }

        switch (auth.status) {
          case AdminAuthStatus.checking:
            return const Scaffold(
              body: Center(
                child: Text('Checking access…', style: TextStyle(color: Colors.white54)),
              ),
            );
          case AdminAuthStatus.signedOut:
            return const LoginScreen();
          case AdminAuthStatus.notAdmin:
            return _NotAdminScreen(email: auth.email, error: auth.error);
          case AdminAuthStatus.admin:
            return const AdminShell();
        }
      },
    );
  }
}

class _NotAdminScreen extends StatelessWidget {
  const _NotAdminScreen({required this.email, required this.error});

  final String? email;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 48, color: AdminColors.bad),
                const SizedBox(height: 16),
                const Text(
                  'This account is not an administrator',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  error ??
                      '${email ?? 'This account'} does not have admin access. '
                          'Ask the owner to add it (see README.md), or sign in with a different account.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withOpacity(0.6), height: 1.4),
                ),
                const SizedBox(height: 20),
                AdminButton(
                  label: 'Sign out',
                  icon: Icons.logout,
                  onPressed: () => context.read<AdminAuthProvider>().signOut(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageApp extends StatelessWidget {
  const _MessageApp({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _theme(),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.settings_suggest_outlined, size: 48, color: AdminColors.warn),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withOpacity(0.65), height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
