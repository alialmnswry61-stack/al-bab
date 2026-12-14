import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';

/// Phone number + SMS code sign-in, shared by all apps.
class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _verificationId;
  ConfirmationResult? _webConfirmation;
  bool _busy = false;
  String? _error;

  Future<void> _sendCode() async {
    final phone = normalizeIraqiPhone(_phone.text);
    if (phone == null) {
      setState(() => _error = 'اكتب رقم هاتف عراقي صحيح، مثل 07701234567');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = FirebaseAuth.instance;
    if (kIsWeb) {
      try {
        final c = await auth.signInWithPhoneNumber(phone);
        setState(() {
          _webConfirmation = c;
          _busy = false;
        });
      } on FirebaseAuthException catch (e) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
      return;
    }
    await auth.verifyPhoneNumber(
      phoneNumber: phone,
      verificationCompleted: (cred) => auth.signInWithCredential(cred),
      verificationFailed: (e) => setState(() {
        _error = e.code == 'too-many-requests' ? 'محاولات كثيرة، انتظر قليلاً' : 'تعذر إرسال الرمز';
        _busy = false;
      }),
      codeSent: (id, _) => setState(() {
        _verificationId = id;
        _busy = false;
      }),
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_webConfirmation != null) {
        await _webConfirmation!.confirm(_code.text.trim());
      } else {
        await FirebaseAuth.instance.signInWithCredential(
          PhoneAuthProvider.credential(verificationId: _verificationId!, smsCode: _code.text.trim()),
        );
      }
    } on FirebaseAuthException {
      setState(() {
        _error = 'الرمز غير صحيح';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final codeSent = _verificationId != null || _webConfirmation != null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Text('علباب', textAlign: TextAlign.center, style: Theme.of(context).textTheme.displaySmall),
                const SizedBox(height: 8),
                Text(widget.title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                if (widget.subtitle != null) Text(widget.subtitle!, textAlign: TextAlign.center),
                const SizedBox(height: 32),
                if (!codeSent) ...[
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'رقم الهاتف', hintText: '07xx xxx xxxx'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _sendCode, child: const Text('إرسال رمز التحقق')),
                ] else ...[
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'رمز التحقق (SMS)'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _verify, child: const Text('دخول')),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
