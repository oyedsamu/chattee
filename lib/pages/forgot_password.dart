import 'package:flutter/material.dart';

import '../data/chat_store.dart';
import '../widgets/widgets.dart';

class ForgotPassword extends StatefulWidget {
  const ForgotPassword({super.key});

  @override
  State<ForgotPassword> createState() => _ForgotPasswordState();
}

class _ForgotPasswordState extends State<ForgotPassword> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final error = StoreScope.read(
      context,
    ).resetPassword(_email.text, _name.text, _password.text);
    showMessage(context, error ?? 'Password changed. You can sign in now.');
    if (error == null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      formKey: _form,
      children: [
        const Text(
          'Your account lives on this device, so there is no email to wait '
          'for. Confirm your details and choose a new password.',
          style: textWhite,
        ),
        const SizedBox(height: 16),
        AuthField(
          label: 'Email Address',
          controller: _email,
          validator: validateEmail,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
        ),
        AuthField(
          label: 'Name you registered with',
          controller: _name,
          validator: validateName,
          keyboardType: TextInputType.name,
        ),
        AuthField(
          label: 'New Password',
          controller: _password,
          validator: validateNewPassword,
          obscure: true,
          autofillHints: const [AutofillHints.newPassword],
          onSubmitted: _submit,
        ),
        const SizedBox(height: 32),
        GradientButton(label: 'Change Password', onTap: _submit),
      ],
    );
  }
}
