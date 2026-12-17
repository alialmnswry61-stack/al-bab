import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../api.dart';
import '../format.dart';
import 'email_screens.dart';
import 'logo.dart';

/// Sign in with phone number or email + password. New accounts give phone,
/// email and password; the email is the Supabase login (confirmed with a
/// code when "Confirm email" is on) and the phone goes in the metadata.
/// Older accounts are email accounts named {phone digits}@phone.albab.app.
/// Experimental builds (--dart-define=PHONE_ONLY=true) sign up with phone
/// and password only, as {digits}@phone.albab.app, with no email step.
const phoneOnlySignup = bool.fromEnvironment('PHONE_ONLY');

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
  final _login = TextEditingController(); // phone or email (sign in)
  final _phone = TextEditingController(); // new account
  final _email = TextEditingController(); // new account
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _newAccount = false;
  bool _busy = false;
  String? _error;

  /// Email waiting for its sign-up code (when "Confirm email" is on).
  String? _pendingEmail;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  GoTrueClient get _auth => Supabase.instance.client.auth;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AlBabException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fail(String message) => setState(() => _error = message);

  Future<void> _signIn() async {
    final input = _login.text.trim();
    if (_password.text.isEmpty) return _fail('اكتب كلمة المرور');
    await _run(() async {
      String? email;
      if (input.contains('@')) {
        email = input.toLowerCase();
      } else {
        final phone = normalizeIraqiPhone(input);
        if (phone == null) {
          return _fail('اكتب رقم هاتف عراقي صحيح أو بريدك الإلكتروني');
        }
        email = await AlBabApi.instance.rpc<String>('login_email', {
          'p_phone': phone,
          'p_password': _password.text,
        });
        if (email == null) return _fail('الرقم أو كلمة المرور غير صحيحة');
      }
      await _auth.signInWithPassword(email: email, password: _password.text);
    });
  }

  Future<void> _signUp() async {
    final phone = normalizeIraqiPhone(_phone.text);
    final email = phoneOnlySignup && phone != null
        ? phoneAccountEmail(phone)
        : _email.text.trim().toLowerCase();
    if (phone == null) {
      return _fail('اكتب رقم هاتف عراقي صحيح، مثل 07701234567');
    }
    if (!_emailPattern.hasMatch(email)) {
      return _fail('اكتب بريداً إلكترونياً صحيحاً، مثل name@gmail.com');
    }
    if (_password.text.length < 6) {
      return _fail('كلمة المرور 6 أحرف على الأقل');
    }
    await _run(() async {
      final taken = await AlBabApi.instance.rpc<bool>('phone_registered', {
        'p_phone': phone,
      });
      if (taken == true) {
        return _fail('رقم الهاتف هذا مسجل. اختر "لدي حساب"');
      }
      final res = await _auth.signUp(
        email: email,
        password: _password.text,
        data: {'phone': phone},
      );
      // Supabase hides an already used email when confirmation is on.
      if (res.user != null && (res.user!.identities ?? const []).isEmpty) {
        return _fail('هذا البريد مسجل في حساب آخر');
      }
      if (res.session == null) setState(() => _pendingEmail = email);
    });
  }

  Future<void> _confirmCode() async {
    if (_code.text.trim().length < 6) {
      return _fail('اكتب الرمز الذي وصلك في البريد');
    }
    await _run(
      () => _auth.verifyOTP(
        type: OtpType.signup,
        email: _pendingEmail!,
        token: _code.text.trim(),
      ),
    );
  }

  Future<void> _resendCode() => _run(() async {
    await _auth.resend(type: OtpType.signup, email: _pendingEmail!);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('أرسلنا رمزاً جديداً')));
    }
  });

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    IconData? icon,
    TextInputType? type,
    bool obscure = false,
    VoidCallback? onDone,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      keyboardType: type,
      obscureText: obscure,
      textDirection: TextDirection.ltr,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: icon == null ? null : Icon(icon),
      ),
      onSubmitted: onDone == null ? null : (_) => onDone(),
    ),
  );

  List<Widget> _codeStep() => [
    Text(
      'أرسلنا رمز تأكيد إلى $_pendingEmail. افتح Gmail (وتفقد مجلد Spam) '
      'واكتب الرمز هنا.',
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _code,
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 10,
      textDirection: TextDirection.ltr,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: const InputDecoration(
        labelText: 'رمز التأكيد',
        prefixIcon: Icon(Icons.pin),
      ),
      onSubmitted: (_) => _confirmCode(),
    ),
    const SizedBox(height: 8),
    FilledButton(
      onPressed: _busy ? null : _confirmCode,
      child: const Text('تأكيد وإنشاء الحساب'),
    ),
    TextButton(
      onPressed: _busy ? null : _resendCode,
      child: const Text('إعادة إرسال الرمز'),
    ),
    TextButton(
      onPressed: () => setState(() => _pendingEmail = null),
      child: const Text('رجوع'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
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
                if (_pendingEmail != null)
                  ..._codeStep()
                else ...[
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('لدي حساب')),
                      ButtonSegment(value: true, label: Text('حساب جديد')),
                    ],
                    selected: {_newAccount},
                    onSelectionChanged: (s) => setState(() {
                      _newAccount = s.first;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 16),
                  if (_newAccount) ...[
                    _field(
                      _phone,
                      'رقم الهاتف',
                      hint: '07xx xxx xxxx',
                      icon: Icons.phone,
                      type: TextInputType.phone,
                    ),
                    if (!phoneOnlySignup)
                      _field(
                        _email,
                        'البريد الإلكتروني',
                        hint: 'name@gmail.com',
                        icon: Icons.email,
                        type: TextInputType.emailAddress,
                      ),
                    _field(
                      _password,
                      'إنشاء كلمة المرور',
                      icon: Icons.lock,
                      obscure: true,
                      onDone: _signUp,
                    ),
                  ] else ...[
                    _field(
                      _login,
                      'رقم الهاتف أو البريد الإلكتروني',
                      icon: Icons.person,
                      type: TextInputType.emailAddress,
                    ),
                    _field(
                      _password,
                      'كلمة المرور',
                      icon: Icons.lock,
                      obscure: true,
                      onDone: _signIn,
                    ),
                  ],
                  FilledButton(
                    onPressed: _busy ? null : (_newAccount ? _signUp : _signIn),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    child: Text(_newAccount ? 'إنشاء الحساب' : 'دخول'),
                  ),
                  if (!_newAccount)
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ForgotPasswordScreen(
                            email: _login.text.contains('@')
                                ? _login.text.trim()
                                : null,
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
