import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../models/models.dart';

/// Conversation between one account (courier or merchant) and the
/// administration. Automatic notices (top-ups, rewards) appear here too.
/// With [asAdmin] the admin is writing to [userId].
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.userId,
    required this.title,
    this.asAdmin = false,
    this.intro,
  });
  final String userId;
  final String title;
  final bool asAdmin;
  final String? intro;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _api = AlBabApi.instance;
  final _text = TextEditingController();
  bool _sending = false;

  void _markRead() => _api
      .markMessagesRead(widget.asAdmin ? widget.userId : null)
      .catchError((_) {});

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      widget.asAdmin
          ? await _api.adminSendMessage(widget.userId, body)
          : await _api.sendMessage(body);
      _text.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is AlBabException ? e.message : 'تعذر الإرسال، حاول مرة أخرى',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<ChatMessage>>(
              stream: _api.messages(widget.userId),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = snap.data!;
                final unread = list.any(
                  (m) => widget.asAdmin ? !m.readByAdmin : !m.readByUser,
                );
                if (unread) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _markRead(),
                  );
                }
                return ListView(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  children: [
                    for (final m in list.reversed) _bubble(theme, m),
                    if (widget.intro != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          widget.intro!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'اكتب رسالتك...',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(ThemeData theme, ChatMessage m) {
    // "Mine" is on the start side (right in Arabic).
    final mine = widget.asAdmin ? !m.fromUser : m.fromUser;
    final color = m.fromSystem
        ? theme.colorScheme.tertiaryContainer
        : mine
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.surfaceContainerHighest;
    final who = switch (m.sender) {
      'system' => 'إشعار من علباب',
      'admin' => 'الإدارة',
      _ => widget.asAdmin ? widget.title : 'أنت',
    };
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(who, style: theme.textTheme.labelSmall),
            const SizedBox(height: 2),
            Text(m.body),
            const SizedBox(height: 2),
            Text(
              formatDateTime(m.createdAt),
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
