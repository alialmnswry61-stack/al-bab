import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/home_screen.dart';
import 'screens/register_screen.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initAlBab();
  runApp(const CourierApp());
}

class CourierApp extends StatelessWidget {
  const CourierApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QWK',
      debugShowCheckedModeBanner: false,
      theme: albabTheme(),
      locale: albabLocale,
      supportedLocales: albabSupportedLocales,
      localizationsDelegates: albabLocalizations,
      home: SplashGate(
        splash: (done) => CourierSplash(onDone: done),
        child: const AuthGate(),
      ),
    );
  }
}

/// Login -> registration -> waiting for approval -> home.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, _) {
        final user = Supabase.instance.client.auth.currentUser;
        if (user == null) {
          return const PhoneLoginScreen(title: 'أهلاً بك في QWK');
        }
        return EmailGate(
          key: ValueKey(user.id),
          child: StreamBuilder<Courier?>(
            stream: AlBabApi.instance.courier(user.id),
            builder: (context, snap) {
              if (snap.hasError) {
                return AccountStatusScreen(
                  title: 'تعذر الاتصال',
                  message: '${snap.error}',
                  onSignOut: signOut,
                );
              }
              if (snap.connectionState == ConnectionState.waiting) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              final account = snap.data;
              if (account == null) return const RegisterCourierScreen();
              return switch (account.status) {
                AccountStatus.active => HomeScreen(courier: account),
                AccountStatus.needs_changes => FixInfoScreen(courier: account),
                AccountStatus.pending => const AccountStatusScreen(
                  title: 'طلبك قيد المراجعة',
                  message:
                      'تراجع الإدارة صور البطاقات والتعهد، ثم يُفعَّل حسابك.',
                  onSignOut: signOut,
                ),
                _ => AccountStatusScreen(
                  title: 'الحساب ${accountStatusLabel(account.status)}',
                  message: 'تواصل مع إدارة QWK.',
                  onSignOut: signOut,
                ),
              };
            },
          ),
        );
      },
    );
  }
}

/// The admin asked the courier to correct their information: shows the note
/// and lets them send the sign-up form again.
class FixInfoScreen extends StatefulWidget {
  const FixInfoScreen({super.key, required this.courier});
  final Courier courier;

  @override
  State<FixInfoScreen> createState() => _FixInfoScreenState();
}

class _FixInfoScreenState extends State<FixInfoScreen> {
  bool _editing = false;

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return RegisterCourierScreen(
        initial: widget.courier,
        onCancel: () => setState(() => _editing = false),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('مطلوب تعديل معلوماتك'),
        actions: [
          IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.edit_document, size: 72, color: Colors.orange),
          const SizedBox(height: 16),
          const Text(
            'راجعت الإدارة معلوماتك وطلبت التعديل التالي:',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                widget.courier.statusNote,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => setState(() => _editing = true),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            icon: const Icon(Icons.edit),
            label: const Text('تعديل معلوماتي وإرسالها'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    ChatScreen(userId: widget.courier.id, title: 'الدعم'),
              ),
            ),
            icon: const Icon(Icons.support_agent),
            label: const Text('مراسلة الإدارة'),
          ),
        ],
      ),
    );
  }
}
