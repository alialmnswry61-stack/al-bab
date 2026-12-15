import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Conversations with couriers and shops, newest first; unread ones on top.
class MessagesScreen extends StatelessWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: _MessagesAppBar(),
        body: TabBarView(
          children: [
            _Conversations(couriers: true),
            _Conversations(couriers: false),
          ],
        ),
      ),
    );
  }
}

class _MessagesAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _MessagesAppBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 48);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('الرسائل'),
      bottom: const TabBar(
        tabs: [
          Tab(icon: Icon(Icons.delivery_dining), text: 'رسائل المناديب'),
          Tab(icon: Icon(Icons.store), text: 'رسائل المحلات'),
        ],
      ),
    );
  }
}

class _Conversations extends StatelessWidget {
  const _Conversations({required this.couriers});
  final bool couriers;

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return Scaffold(
      body: StreamBuilder<List<Courier>>(
        stream: api.couriers(),
        builder: (context, cSnap) => StreamBuilder<List<Merchant>>(
          stream: api.merchants(),
          builder: (context, mSnap) => StreamBuilder<List<ChatMessage>>(
            stream: api.allMessages(),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final names = <String, String>{
                if (couriers)
                  for (final c in cSnap.data ?? const <Courier>[]) c.id: c.name,
                if (!couriers)
                  for (final m in mSnap.data ?? const <Merchant>[])
                    m.id: m.name,
              };
              final photos = <String, String?>{
                if (couriers)
                  for (final c in cSnap.data ?? const <Courier>[])
                    c.id: c.avatarPath,
                if (!couriers)
                  for (final m in mSnap.data ?? const <Merchant>[])
                    m.id: m.photoPath,
              };
              // Latest message and unread count per account. Accounts with
              // only automatic notices are left out.
              final latest = <String, ChatMessage>{};
              final unread = <String, int>{};
              final talked = <String>{};
              for (final m in snap.data!) {
                if (!names.containsKey(m.userId)) continue;
                final prev = latest[m.userId];
                if (prev == null ||
                    (m.createdAt ?? DateTime(0)).isAfter(
                      prev.createdAt ?? DateTime(0),
                    )) {
                  latest[m.userId] = m;
                }
                if (!m.fromSystem) talked.add(m.userId);
                if (!m.readByAdmin) {
                  unread[m.userId] = (unread[m.userId] ?? 0) + 1;
                }
              }
              final ids = talked.toList()
                ..sort((a, b) {
                  final u = (unread[b] ?? 0).compareTo(unread[a] ?? 0);
                  if (u != 0) return u;
                  return (latest[b]!.createdAt ?? DateTime(0)).compareTo(
                    latest[a]!.createdAt ?? DateTime(0),
                  );
                });
              if (ids.isEmpty) {
                return const Center(child: Text('لا توجد رسائل بعد'));
              }
              return ListView.separated(
                itemCount: ids.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final id = ids[i];
                  final last = latest[id]!;
                  final name = names[id] ?? 'حساب';
                  final n = unread[id] ?? 0;
                  return ListTile(
                    leading: Badge(
                      isLabelVisible: n > 0,
                      label: Text('$n'),
                      child: AlBabAvatar(
                        photos[id],
                        icon: couriers ? Icons.person : Icons.store,
                      ),
                    ),
                    title: Text(
                      name,
                      style: TextStyle(
                        fontWeight: n > 0 ? FontWeight.bold : null,
                      ),
                    ),
                    subtitle: Text(
                      last.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(formatDateTime(last.createdAt)),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            ChatScreen(userId: id, title: name, asAdmin: true),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
