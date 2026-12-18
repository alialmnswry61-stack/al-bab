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

/// The admin app's frame. Wide screens: a purple side menu (lime = the open
/// page, a lime pill = things waiting). Phones: a bottom bar with the main
/// pages and "المزيد" for the rest.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _Page {
  const _Page(this.icon, this.label, this.screen);
  final IconData icon;
  final String label;
  final Widget screen;
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;
  final _settings = AlBabApi.instance.settings();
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

  static const _pages = <_Page>[
    _Page(Icons.grid_view_rounded, 'لوحة التحكم', DashboardScreen()),
    _Page(Icons.receipt_long, 'الطلبات', OrdersScreen()),
    _Page(Icons.delivery_dining, 'المناديب', CouriersScreen()),
    _Page(Icons.storefront, 'المحلات', MerchantsScreen()),
    _Page(
      Icons.person_outline,
      'الحسابات الشخصية',
      MerchantsScreen(personal: true),
    ),
    _Page(Icons.add_card, 'الشحن', TopUpsScreen()),
    _Page(Icons.account_balance, 'المالية', FinanceScreen()),
    _Page(Icons.mail_outline, 'الرسائل', MessagesScreen()),
    _Page(Icons.local_shipping_outlined, 'العجلات والأسعار', VehiclesScreen()),
    _Page(Icons.map_outlined, 'المناطق', ZonesScreen()),
    _Page(Icons.settings_outlined, 'الإعدادات', SettingsScreen()),
  ];

  /// Things waiting on a page: signups, top-ups or unread messages.
  int _badge(int page) => switch (page) {
    2 => _alerts.pendingCouriers,
    3 => _alerts.pendingMerchants,
    5 => _alerts.pendingTopUps,
    7 => _alerts.unreadMessages,
    _ => 0,
  };

  Widget _menuItem(int i, AppSettings? s) {
    final selected = i == _index;
    final page = _pages[i];
    final n = _badge(i);
    final closed = i == 4 && s != null && !s.personalEnabled;
    final fg = selected ? qwkPurple : const Color(0xFFE9DDF7);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? qwkLime : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _index = i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(page.icon, color: fg, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    page.label,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (n > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: selected ? qwkPurple : qwkLime,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$n',
                      style: TextStyle(
                        color: selected ? qwkLime : qwkPurple,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (closed)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFF8E6BBF)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'مغلقة',
                      style: TextStyle(
                        color: selected ? qwkPurple : const Color(0xFFC9B6E4),
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sideMenu(AppSettings? s) => Container(
    width: 264,
    color: qwkPurple,
    child: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset('assets/icon.png', width: 44, height: 44),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إدارة QWK',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                      ),
                    ),
                    Text('النجف', style: TextStyle(color: Color(0xFFC9B6E4))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          for (var i = 0; i < _pages.length; i++) _menuItem(i, s),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: signOut,
            icon: const Icon(Icons.logout, color: Color(0xFFC9B6E4)),
            label: const Text(
              'تسجيل الخروج',
              style: TextStyle(color: Color(0xFFC9B6E4)),
            ),
          ),
        ],
      ),
    ),
  );

  /// Phone: the other pages in a sheet, in the same purple style.
  Future<void> _more(AppSettings? s) => showModalBottomSheet<void>(
    context: context,
    backgroundColor: qwkPurple,
    isScrollControlled: true,
    builder: (context) => ListenableBuilder(
      listenable: _alerts,
      builder: (context, _) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 4; i < _pages.length; i++)
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: _menuItem(i, s),
                ),
              TextButton.icon(
                onPressed: signOut,
                icon: const Icon(Icons.logout, color: Color(0xFFC9B6E4)),
                label: const Text(
                  'تسجيل الخروج',
                  style: TextStyle(color: Color(0xFFC9B6E4)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppSettings>(
      stream: _settings,
      builder: (context, snap) => ListenableBuilder(
        listenable: _alerts,
        builder: (context, _) {
          final wide = MediaQuery.sizeOf(context).width >= 900;
          final page = KeyedSubtree(
            key: ValueKey(_index),
            child: _pages[_index].screen,
          );
          if (wide) {
            return Scaffold(
              body: Row(
                children: [
                  _sideMenu(snap.data),
                  Expanded(child: page),
                ],
              ),
            );
          }
          final moreBadge = [
            for (var i = 4; i < _pages.length; i++) _badge(i),
          ].fold<int>(0, (a, b) => a + b);
          return Scaffold(
            body: page,
            bottomNavigationBar: NavigationBarTheme(
              data: const NavigationBarThemeData(
                labelTextStyle: WidgetStatePropertyAll(
                  TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              child: NavigationBar(
                backgroundColor: qwkPurple,
                indicatorColor: qwkLime,
                selectedIndex: _index < 4 ? _index : 4,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (i) =>
                    i < 4 ? setState(() => _index = i) : _more(snap.data),
                destinations: [
                  for (var i = 0; i < 4; i++)
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: _badge(i) > 0,
                        label: Text('${_badge(i)}'),
                        child: Icon(_pages[i].icon, color: Colors.white70),
                      ),
                      selectedIcon: Icon(_pages[i].icon, color: qwkPurple),
                      label: i == 0 ? 'الرئيسية' : _pages[i].label,
                    ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: moreBadge > 0,
                      label: Text('$moreBadge'),
                      child: const Icon(Icons.menu, color: Colors.white70),
                    ),
                    selectedIcon: const Icon(Icons.menu, color: qwkPurple),
                    label: _index < 4 ? 'المزيد' : _pages[_index].label,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
