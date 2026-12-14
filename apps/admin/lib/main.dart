import 'package:al_bab_core/al_bab_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';
import 'screens/couriers_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/merchants_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/zones_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const AdminApp());
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'علباب - الإدارة',
      debugShowCheckedModeBanner: false,
      theme: albabTheme(),
      locale: albabLocale,
      supportedLocales: albabSupportedLocales,
      localizationsDelegates: albabLocalizations,
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.idTokenChanges(),
        builder: (context, auth) {
          if (auth.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          if (auth.data == null) return const PhoneLoginScreen(title: 'لوحة الإدارة');
          return FutureBuilder<String?>(
            future: AlBabApi.instance.currentRole(refresh: true),
            builder: (context, role) {
              if (!role.hasData && role.connectionState != ConnectionState.done) {
                return const Scaffold(body: Center(child: CircularProgressIndicator()));
              }
              if (role.data != 'admin') {
                return AccountStatusScreen(
                  title: 'ليست لديك صلاحية الإدارة',
                  message: 'هذا الرقم ليس حساب إدارة. راجع README لإضافة مدير.',
                  onSignOut: FirebaseAuth.instance.signOut,
                );
              }
              return const AdminShell();
            },
          );
        },
      ),
    );
  }
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  static const _pages = <(IconData, String, Widget)>[
    (Icons.dashboard, 'الرئيسية', DashboardScreen()),
    (Icons.receipt_long, 'الطلبات', OrdersScreen()),
    (Icons.delivery_dining, 'المناديب', CouriersScreen()),
    (Icons.store, 'المحلات', MerchantsScreen()),
    (Icons.map, 'المناطق', ZonesScreen()),
    (Icons.settings, 'الإعدادات', SettingsScreen()),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text('علباب', style: Theme.of(context).textTheme.titleLarge),
            ),
            trailing: IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: FirebaseAuth.instance.signOut,
              icon: const Icon(Icons.logout),
            ),
            destinations: [
              for (final p in _pages) NavigationRailDestination(icon: Icon(p.$1), label: Text(p.$2)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: _pages[_index].$3),
        ],
      ),
    );
  }
}
