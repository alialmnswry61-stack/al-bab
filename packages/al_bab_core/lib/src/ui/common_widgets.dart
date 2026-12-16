import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../theme.dart';
import '../uploads.dart';

/// Runs [action], shows a spinner dialog meanwhile and the server's Arabic
/// error message if it fails. Returns true on success.
Future<bool> runWithFeedback(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  try {
    await action();
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    if (success != null) {
      messenger.showSnackBar(SnackBar(content: Text(success)));
    }
    return true;
  } catch (e) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    final msg = e is AlBabException ? e.message : 'حدث خطأ، حاول مرة أخرى';
    messenger.showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700),
    );
    return false;
  }
}

/// Shows an image stored in Firebase Storage.
class StorageImage extends StatelessWidget {
  const StorageImage(this.path, {super.key, this.height = 160});
  final String? path;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (path == null) {
      return SizedBox(
        height: height,
        child: const Center(child: Text('لا توجد صورة')),
      );
    }
    return FutureBuilder<String>(
      future: photoUrl(path!),
      builder: (context, snap) {
        if (!snap.hasData) {
          return SizedBox(
            height: height,
            child: const Center(child: CircularProgressIndicator()),
          );
        }
        return GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => Dialog(
              child: InteractiveViewer(child: Image.network(snap.data!)),
            ),
          ),
          child: Image.network(snap.data!, height: height, fit: BoxFit.cover),
        );
      },
    );
  }
}

/// Full-screen message for accounts waiting for admin approval or suspended.
class AccountStatusScreen extends StatelessWidget {
  const AccountStatusScreen({
    super.key,
    required this.title,
    required this.message,
    this.onSignOut,
  });
  final String title, message;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.hourglass_top, size: 72),
              const SizedBox(height: 16),
              Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              if (onSignOut != null)
                TextButton(
                  onPressed: onSignOut,
                  child: const Text('تسجيل الخروج'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round photo of a person or shop from storage, with an icon when missing.
class AlBabAvatar extends StatelessWidget {
  const AlBabAvatar(
    this.path, {
    super.key,
    this.size = 48,
    this.icon = Icons.person,
  });
  final String? path;
  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: path == null
            ? ColoredBox(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Icon(icon, size: size * 0.6),
              )
            : StorageImage(path, key: ValueKey(path), height: size),
      ),
    );
  }
}

/// "Featured" badge (lime star on royal purple) for the most active
/// couriers and shops of the last 30 days.
class FeaturedBadge extends StatelessWidget {
  const FeaturedBadge({super.key, this.label = 'مميز', this.small = false});
  final String label;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 12,
        vertical: small ? 2 : 5,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [qwkPurple, qwkPurpleLight]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: qwkLime, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, color: qwkLime, size: small ? 14 : 18),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: small ? 11 : 13,
            ),
          ),
        ],
      ),
    );
  }
}
