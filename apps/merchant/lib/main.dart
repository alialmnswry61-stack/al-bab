import 'package:al_bab_core/al_bab_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';
import 'screens/home_screen.dart';
import 'screens/register_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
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
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, auth) {
        if (auth.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final user = auth.data;
        if (user == null) {
          return const PhoneLoginScreen(title: 'دخول أصحاب المطاعم والمحلات');
        }
        return StreamBuilder(
          stream: AlBabApi.instance.db.collection('merchants').doc(user.uid).snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
            if (!snap.data!.exists) return const RegisterMerchantScreen();
            final merchant = Merchant.fromDoc(snap.data!);
            return switch (merchant.status) {
              AccountStatus.active => HomeScreen(merchant: merchant),
              AccountStatus.pending => AccountStatusScreen(
                  title: 'حسابك قيد المراجعة',
                  message: 'سيتم تفعيل حسابك بعد موافقة الإدارة، وستصلك رسالة عند التفعيل.',
                  onSignOut: FirebaseAuth.instance.signOut,
                ),
              _ => AccountStatusScreen(
                  title: 'الحساب ${accountStatusLabel(merchant.status)}',
                  message: 'تواصل مع إدارة علباب.',
                  onSignOut: FirebaseAuth.instance.signOut,
                ),
            };
          },
        );
      },
    );
  }
}
