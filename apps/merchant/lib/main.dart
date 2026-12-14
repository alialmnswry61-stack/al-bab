import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/home_screen.dart';
import 'screens/register_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initAlBab();
  runApp(const MerchantApp());
}

class MerchantApp extends StatelessWidget {
  const MerchantApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'علباب - النشاط التجاري',
      debugShowCheckedModeBanner: false,
      theme: albabTheme(),
      locale: albabLocale,
      supportedLocales: albabSupportedLocales,
      localizationsDelegates: albabLocalizations,
      home: const AuthGate(),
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
          return const PhoneLoginScreen(title: 'دخول أصحاب المطاعم والمحلات');
        }
        return StreamBuilder<Merchant?>(
          key: ValueKey(user.id),
          stream: AlBabApi.instance.merchant(user.id),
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
            if (account == null) return const RegisterMerchantScreen();
            return switch (account.status) {
              AccountStatus.active => HomeScreen(merchant: account),
              AccountStatus.pending => const AccountStatusScreen(
                title: 'حسابك قيد المراجعة',
                message: 'سيتم تفعيل حسابك بعد موافقة الإدارة.',
                onSignOut: signOut,
              ),
              _ => AccountStatusScreen(
                title: 'الحساب ${accountStatusLabel(account.status)}',
                message: 'تواصل مع إدارة علباب.',
                onSignOut: signOut,
              ),
            };
          },
        );
      },
    );
  }
}
