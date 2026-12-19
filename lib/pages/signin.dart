import 'package:flutter/material.dart';

import '../data/chat_store.dart';
import '../widgets/widgets.dart';
import 'forgot_password.dart';
import 'signup.dart';

class SignIn extends StatefulWidget {
  const SignIn({super.key});

  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final error = StoreScope.read(context).signIn(_email.text, _password.text);
    if (error != null) showMessage(context, error);
  }

  void _push(Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      formKey: _form,
      children: [
        AuthField(
          label: 'Email Address',
          controller: _email,
          validator: validateEmail,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
        ),
        AuthField(
          label: 'Password',
          controller: _password,
          validator: (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
          obscure: true,
          autofillHints: const [AutofillHints.password],
          onSubmitted: _submit,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => _push(const ForgotPassword()),
            child: const Text('Forgot Password', style: textWhite),
          ),
        ),
        const SizedBox(height: 24),
        GradientButton(label: 'Sign In', onTap: _submit),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text("Don't have an account yet?", style: textWhite),
            TextButton(
              onPressed: () => _push(const SignUp()),
              child: const Text(
                'Register Now',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  decoration: TextDecoration.underline,
                  decorationColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
