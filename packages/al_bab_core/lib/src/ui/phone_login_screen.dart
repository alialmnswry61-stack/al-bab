import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../format.dart';
import 'email_screens.dart';
import 'logo.dart';

/// Phone number + password. New users create an account on the same screen.
/// To work without an SMS provider, the account is stored in Supabase as an
/// email account named {phone digits}@phone.albab.app (no email is ever sent).
/// SMS codes can be added later with an SMS provider in Supabase.
String phoneAccountEmail(String e164Phone) =>
    '${e164Phone.replaceAll('+', '')}@phone.albab.app';

class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _newAccount = false;

  /// Sign in with the email added to the account instead of the phone.
  bool _useEmail = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (_useEmail && !_newAccount) return _submitEmail();
    final phone = normalizeIraqiPhone(_phone.text);
    if (phone == null) {
      return setState(
        () => _error = 'اكتب رقم هاتف عراقي صحيح، مثل 07701234567',
      );
    }
    if (_password.text.length < 6) {
      return setState(() => _error = 'كلمة المرور 6 أحرف على الأقل');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = Supabase.instance.client.auth;
    try {
      if (_newAccount) {
        await auth.signUp(
          email: phoneAccountEmail(phone),
          password: _password.text,
          data: {'phone': phone},
        );
      } else {
        await auth.signInWithPassword(
          email: phoneAccountEmail(phone),
          password: _password.text,
        );
      }
    } on AuthException catch (e) {
      setState(
        () => _error = switch (e.code) {
          'invalid_credentials' =>
            'الرقم أو كلمة المرور غير صحيحة. إذا أضفت بريداً إلكترونياً '
                'لحسابك، اختر "الدخول بالبريد الإلكتروني"',
          'user_already_exists' ||
          'email_exists' => 'هذا الرقم مسجل، اختر "لدي حساب"',
          'email_not_confirmed' => 'أوقف "Confirm email" في إعدادات Supabase',
          _ => e.message,
        },
      );
    } catch (_) {
      setState(() => _error = 'تعذر الاتصال، تأكد من الإنترنت');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitEmail() async {
    final email = _phone.text.trim().toLowerCase();
    if (!email.contains('@')) {
      return setState(() => _error = 'اكتب بريدك الإلكتروني');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: email,
        password: _password.text,
      );
    } catch (e) {
      setState(() => _error = authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final byEmail = _useEmail && !_newAccount;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                const AlBabLogo(size: 110),
                const SizedBox(height: 8),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (widget.subtitle != null)
                  Text(widget.subtitle!, textAlign: TextAlign.center),
                const SizedBox(height: 24),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('لدي حساب')),
                    ButtonSegment(value: true, label: Text('حساب جديد')),
                  ],
                  selected: {_newAccount},
                  onSelectionChanged: (s) =>
                      setState(() => _newAccount = s.first),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: ValueKey(byEmail),
                  controller: _phone,
                  keyboardType: byEmail
                      ? TextInputType.emailAddress
                      : TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: byEmail ? 'البريد الإلكتروني' : 'رقم الهاتف',
                    hintText: byEmail ? 'name@gmail.com' : '07xx xxx xxxx',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'كلمة المرور'),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(_newAccount ? 'إنشاء الحساب' : 'دخول'),
                ),
                if (!_newAccount) ...[
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _useEmail = !_useEmail;
                      _phone.clear();
                      _error = null;
                    }),
                    icon: Icon(byEmail ? Icons.phone : Icons.email),
                    label: Text(
                      byEmail
                          ? 'الدخول برقم الهاتف'
                          : 'الدخول بالبريد الإلكتروني',
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ForgotPasswordScreen(
                          email: byEmail ? _phone.text.trim() : null,
                        ),
                      ),
                    ),
                    child: const Text('نسيت كلمة المرور؟'),
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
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
}

Future<void> signOut() => Supabase.instance.client.auth.signOut();
