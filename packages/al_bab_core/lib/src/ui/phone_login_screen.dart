import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../format.dart';

/// Phone number + password. New users create an account on the same screen.
/// (SMS codes can be added later with an SMS provider in Supabase.)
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
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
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
        await auth.signUp(phone: phone, password: _password.text);
      } else {
        await auth.signInWithPassword(phone: phone, password: _password.text);
      }
    } on AuthException catch (e) {
      setState(
        () => _error = switch (e.code) {
          'invalid_credentials' => 'الرقم أو كلمة المرور غير صحيحة',
          'user_already_exists' ||
          'phone_exists' => 'هذا الرقم مسجل، اختر "لدي حساب"',
          _ => e.message,
        },
      );
    } catch (_) {
      setState(() => _error = 'تعذر الاتصال، تأكد من الإنترنت');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
                Text(
                  'علباب',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall,
                ),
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
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف',
                    hintText: '07xx xxx xxxx',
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
