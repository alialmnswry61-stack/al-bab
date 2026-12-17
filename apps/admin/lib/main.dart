import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_alerts.dart';
import 'screens/couriers_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/finance_screen.dart';
import 'screens/merchants_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/topups_screen.dart';
import 'screens/vehicles_screen.dart';
import 'screens/zones_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initAlBab();
  runApp(const AdminApp());
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QWK - الإدارة',
      debugShowCheckedModeBanner: false,
      theme: albabTheme().copyWith(
        scaffoldBackgroundColor: const Color(0xFFF4F0FA),
      ),
      locale: albabLocale,
      supportedLocales: albabSupportedLocales,
      localizationsDelegates: albabLocalizations,
      home: StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, _) {
          final user = Supabase.instance.client.auth.currentUser;
          if (user == null) {
            return const PhoneLoginScreen(title: 'لوحة الإدارة');
          }
          return FutureBuilder<String?>(
            key: ValueKey(user.id),
            future: AlBabApi.instance.myRole(),
            builder: (context, role) {
              if (!role.hasData &&
                  role.connectionState != ConnectionState.done) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              if (role.hasError) {
                return AccountStatusScreen(
                  title: 'تعذر قراءة صلاحية الحساب',
                  message: '${role.error}',
                  onSignOut: signOut,
                );
              }
              if (role.data != 'admin') {
                return AccountStatusScreen(
                  title: 'ليست لديك صلاحية الإدارة',
                  message:
                      'هذا الرقم ليس حساب إدارة. لجعله مديراً شغّل في Supabase:\n'
                      "select make_admin('${user.userMetadata?['phone'] ?? ''}');\n"
                      'ثم سجّل الخروج والدخول.',
                  onSignOut: signOut,
                );
              }
              return const EmailGate(child: AdminShell());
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
  late final _alerts = AdminAlerts()
    ..onAlert = (title, body) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$title\n$body', maxLines: 3),
          duration: const Duration(seconds: 6),
        ),
      );
    };

  @override
  void dispose() {
    _alerts.dispose();
    super.dispose();
  }

  /// Number shown on a menu item: signups waiting, or unread messages.
  int _badge(int page) => switch (page) {
    2 => _alerts.pendingCouriers,
    3 => _alerts.pendingMerchants,
    4 => _alerts.unreadMessages,
    5 => _alerts.pendingTopUps,
    _ => 0,
  };

  static const _pages = <(IconData, String, Widget)>[
    (Icons.dashboard, 'الرئيسية', DashboardScreen()),
    (Icons.receipt_long, 'الطلبات', OrdersScreen()),
    (Icons.delivery_dining, 'المناديب', CouriersScreen()),
    (Icons.store, 'المحلات', MerchantsScreen()),
    (Icons.mail, 'الرسائل', MessagesScreen()),
    (Icons.add_card, 'الشحن', TopUpsScreen()),
    (Icons.account_balance, 'المالية', FinanceScreen()),
    (Icons.map, 'المناطق', ZonesScreen()),
    (Icons.local_shipping, 'العجلات والأسعار', VehiclesScreen()),
    (Icons.settings, 'الإعدادات', SettingsScreen()),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: _alerts,
        builder: (context, _) => Row(
          children: [
            // Brand side menu: royal purple with lime for the open page.
            DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF1C0333), qwkPurple, Color(0xFF2A0548)],
                ),
              ),
              // Scrolls when the menu is taller than the screen.
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: IntrinsicHeight(
                      child: NavigationRail(
                        backgroundColor: Colors.transparent,
                        selectedIndex: _index,
                        onDestinationSelected: (i) =>
                            setState(() => _index = i),
                        labelType: NavigationRailLabelType.all,
                        indicatorColor: qwkLime,
                        selectedIconTheme: const IconThemeData(
                          color: qwkPurple,
                        ),
                        unselectedIconTheme: const IconThemeData(
                          color: Colors.white70,
                        ),
                        selectedLabelTextStyle: const TextStyle(
                          color: qwkLime,
                          fontWeight: FontWeight.bold,
                        ),
                        unselectedLabelTextStyle: const TextStyle(
                          color: Colors.white70,
                        ),
                        leading: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Image.asset('assets/icon.png', width: 64),
                        ),
                        trailing: IconButton(
                          tooltip: 'تسجيل الخروج',
                          onPressed: signOut,
                          icon: const Icon(Icons.logout, color: Colors.white70),
                        ),
                        destinations: [
                          for (var i = 0; i < _pages.length; i++)
                            NavigationRailDestination(
                              icon: Badge(
                                isLabelVisible: _badge(i) > 0,
                                label: Text('${_badge(i)}'),
                                child: Icon(_pages[i].$1),
                              ),
                              label: Text(_pages[i].$2),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: _pages[_index].$3),
          ],
        ),
      ),
    );
  }
}
