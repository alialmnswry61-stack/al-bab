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
  runApp(const CourierApp());
}

class CourierApp extends StatelessWidget {
  const CourierApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'علباب - المندوب',
      debugShowCheckedModeBanner: false,
      theme: albabTheme(),
      locale: albabLocale,
      supportedLocales: albabSupportedLocales,
      localizationsDelegates: albabLocalizations,
      home: const AuthGate(),
    );
  }
}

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
        if (user == null) return const PhoneLoginScreen(title: 'دخول المناديب');
        return StreamBuilder(
          stream: AlBabApi.instance.db.collection('couriers').doc(user.uid).snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
            if (!snap.data!.exists) return const RegisterCourierScreen();
            final courier = Courier.fromDoc(snap.data!);
            return switch (courier.status) {
              AccountStatus.active => HomeScreen(courier: courier),
              AccountStatus.pending => AccountStatusScreen(
                  title: 'طلبك قيد المراجعة',
                  message: 'تراجع الإدارة صور البطاقات والتعهد. ستصلك رسالة عند التفعيل.',
                  onSignOut: FirebaseAuth.instance.signOut,
                ),
              _ => AccountStatusScreen(
                  title: 'الحساب ${accountStatusLabel(courier.status)}',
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
