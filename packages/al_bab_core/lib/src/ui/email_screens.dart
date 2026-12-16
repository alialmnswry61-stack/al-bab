import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../api.dart';
import '../models/models.dart';
import 'common_widgets.dart';
import 'logo.dart';
import 'phone_login_screen.dart';

/// Accounts start as phone accounts ({digits}@phone.albab.app). Once the
/// user adds and verifies a real email (a code sent by Supabase Auth through
/// the Gmail SMTP set in Supabase), that email becomes the account's login
/// email and is used for password resets.
bool isPhoneAccountEmail(String? email) =>
    email == null || email.endsWith('@phone.albab.app');

/// The verified email of the signed-in account, or null.
String? currentAccountEmail() {
  final email = Supabase.instance.client.auth.currentUser?.email;
  return isPhoneAccountEmail(email) ? null : email;
}

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Arabic message for Supabase Auth errors of the email screens.
String authErrorMessage(Object e) {
  if (e is AuthException) {
    return switch (e.code) {
      'email_exists' ||
      'user_already_exists' => 'هذا البريد مستخدم في حساب آخر',
      'otp_expired' ||
      'otp_disabled' => 'الرمز غير صحيح أو انتهت صلاحيته. اطلب رمزاً جديداً',
      'over_email_send_rate_limit' ||
      'over_request_rate_limit' => 'طلبت رموزاً كثيرة. انتظر دقيقة ثم حاول',
      'email_address_invalid' => 'البريد الإلكتروني غير صحيح',
      'invalid_credentials' => 'البريد أو كلمة المرور غير صحيحة',
      'same_password' => 'اختر كلمة مرور مختلفة عن القديمة',
      'weak_password' => 'كلمة المرور ضعيفة، 6 أحرف على الأقل',
      _ =>
        e.message.toLowerCase().contains('sending')
            ? 'تعذر إرسال الرمز. الإدارة لم تكمل ربط Gmail بعد'
            : e.message,
    };
  }
  return 'تعذر الاتصال، تأكد من الإنترنت';
}

/// Two steps: type the email, then the code that arrives in it.
class AddEmailScreen extends StatefulWidget {
  const AddEmailScreen({super.key, this.mandatory = false});

  /// Shown before the app can be used (no back button, sign-out instead).
  final bool mandatory;

  @override
  State<AddEmailScreen> createState() => _AddEmailScreenState();
}

class _AddEmailScreenState extends State<AddEmailScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim().toLowerCase();
    if (!_emailPattern.hasMatch(email)) {
      return setState(() => _error = 'اكتب بريداً صحيحاً، مثل name@gmail.com');
    }
    await _run(() async {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(email: email),
      );
      setState(() => _codeSent = true);
    });
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length < 6) {
      return setState(() => _error = 'اكتب الرمز الذي وصلك في البريد');
    }
    await _run(() async {
      await Supabase.instance.client.auth.verifyOTP(
        type: OtpType.emailChange,
        email: _email.text.trim().toLowerCase(),
        token: code,
      );
      await AlBabApi.instance.rpc('sync_my_email');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تأكيد بريدك الإلكتروني')),
      );
      if (!widget.mandatory) Navigator.of(context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = currentAccountEmail();
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.mandatory,
        title: Text(
          current == null ? 'إضافة البريد الإلكتروني' : 'تغيير البريد',
        ),
        actions: [
          if (widget.mandatory)
            IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.mark_email_read, size: 72, color: Colors.red),
          const SizedBox(height: 12),
          Text(
            widget.mandatory
                ? 'لحماية حسابك أضف بريدك الإلكتروني (Gmail). سيصلك رمز تحقق.'
                : 'أضف بريدك الإلكتروني (Gmail). سيصلك رمز تحقق، وتستطيع بعدها '
                      'الدخول بالبريد واسترجاع كلمة المرور إذا نسيتها.',
            textAlign: TextAlign.center,
          ),
          if (current != null) ...[
            const SizedBox(height: 8),
            Text(
              'بريدك الحالي: $current',
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
            ),
          ],
          const SizedBox(height: 24),
          TextField(
            controller: _email,
            enabled: !_codeSent,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني',
              hintText: 'name@gmail.com',
              prefixIcon: Icon(Icons.email),
            ),
          ),
          if (_codeSent) ...[
            const SizedBox(height: 12),
            Text(
              'أرسلنا رمزاً إلى ${_email.text.trim()}. افتح Gmail (وتفقد مجلد '
              'Spam) واكتب الرمز هنا.',
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _code,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 10,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'رمز التحقق',
                prefixIcon: Icon(Icons.pin),
              ),
              onSubmitted: (_) => _verify(),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : (_codeSent ? _verify : _sendCode),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
            child: Text(_codeSent ? 'تأكيد الرمز' : 'إرسال رمز التحقق'),
          ),
          if (_codeSent)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _codeSent = false;
                      _code.clear();
                    }),
              child: const Text('تغيير البريد أو إعادة إرسال الرمز'),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

/// Before the app can be used, asks for a verified email when the admin
/// turned on "require email" in the settings.
class EmailGate extends StatelessWidget {
  const EmailGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (currentAccountEmail() != null) return child;
    return StreamBuilder<AppSettings>(
      stream: AlBabApi.instance.settings(),
      builder: (context, snap) {
        if (snap.data?.requireEmail == true) {
          return const AddEmailScreen(mandatory: true);
        }
        return child;
      },
    );
  }
}

/// Settings row: the account's email, or a prompt to add one.
class EmailSettingTile extends StatelessWidget {
  const EmailSettingTile({super.key});

  @override
  Widget build(BuildContext context) {
    final email = currentAccountEmail();
    return ListTile(
      leading: const Icon(Icons.email),
      title: const Text('البريد الإلكتروني'),
      subtitle: Text(
        email ?? 'لم تضف بريدك بعد. اضغط للإضافة',
        textDirection: email == null ? null : TextDirection.ltr,
      ),
      trailing: Icon(
        email == null ? Icons.add_circle : Icons.verified,
        color: email == null ? Colors.orange : Colors.green,
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AddEmailScreen()),
      ),
    );
  }
}

/// "Forgot password": a code to the account's verified email, then a new
/// password.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email});
  final String? email;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _cleanEmail => _email.text.trim().toLowerCase();

  Future<void> _send() async {
    if (!_emailPattern.hasMatch(_cleanEmail)) {
      return setState(() => _error = 'اكتب البريد الذي أضفته لحسابك');
    }
    await _run(() async {
      await Supabase.instance.client.auth.resetPasswordForEmail(_cleanEmail);
      setState(() => _codeSent = true);
    });
  }

  Future<void> _reset() async {
    if (_code.text.trim().length < 6) {
      return setState(() => _error = 'اكتب الرمز الذي وصلك في البريد');
    }
    if (_password.text.length < 6) {
      return setState(() => _error = 'كلمة المرور 6 أحرف على الأقل');
    }
    await _run(() async {
      final auth = Supabase.instance.client.auth;
      await auth.verifyOTP(
        type: OtpType.recovery,
        email: _cleanEmail,
        token: _code.text.trim(),
      );
      await auth.updateUser(UserAttributes(password: _password.text));
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('نسيت كلمة المرور')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const AlBabLogo(size: 80),
          const SizedBox(height: 16),
          const Text(
            'اكتب البريد الإلكتروني الذي أضفته لحسابك، وسيصلك رمز لتعيين '
            'كلمة مرور جديدة.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            enabled: !_codeSent,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني',
              prefixIcon: Icon(Icons.email),
            ),
          ),
          if (_codeSent) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 10,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'رمز التحقق من البريد',
                prefixIcon: Icon(Icons.pin),
              ),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'كلمة المرور الجديدة',
                prefixIcon: Icon(Icons.lock),
              ),
              onSubmitted: (_) => _reset(),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : (_codeSent ? _reset : _send),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
            child: Text(_codeSent ? 'حفظ كلمة المرور والدخول' : 'إرسال الرمز'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Delete my account" (required by Google Play). The account stops at once
/// and the administration erases the data after settling any balance.
class DeleteAccountTile extends StatelessWidget {
  const DeleteAccountTile({super.key});

  Future<void> _ask(BuildContext context) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف الحساب'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'سيتوقف حسابك فوراً، وتحذف الإدارة بياناتك وصورك بعد تسوية أي '
              'رصيد متبقٍ. لا يمكن التراجع بعد الحذف.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'السبب (اختياري)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('احذف حسابي'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await runWithFeedback(
      context,
      () => AlBabApi.instance.rpc('request_account_deletion', {
        'p_reason': reason.text.trim(),
      }),
      success: 'تم إرسال طلب حذف الحساب',
    );
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.delete_forever, color: Colors.red),
    title: const Text('حذف الحساب', style: TextStyle(color: Colors.red)),
    subtitle: const Text('حذف حسابك وبياناتك من QWK'),
    onTap: () => _ask(context),
  );
}
