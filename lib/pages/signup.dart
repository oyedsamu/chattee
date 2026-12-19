import 'package:flutter/material.dart';

import '../data/chat_store.dart';
import '../widgets/widgets.dart';

class SignUp extends StatefulWidget {
  const SignUp({super.key});

  @override
  State<SignUp> createState() => _SignUpState();
}

class _SignUpState extends State<SignUp> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final error = StoreScope.read(
      context,
    ).signUp(_name.text, _email.text, _password.text);
    if (error != null) {
      showMessage(context, error);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      formKey: _form,
      children: [
        AuthField(
          label: 'Name',
          controller: _name,
          validator: validateName,
          keyboardType: TextInputType.name,
          autofillHints: const [AutofillHints.name],
        ),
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
          validator: validateNewPassword,
          obscure: true,
          autofillHints: const [AutofillHints.newPassword],
          onSubmitted: _submit,
        ),
        const SizedBox(height: 16),
        const Text(
          'Your account and chats stay on this device.',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 32),
        GradientButton(label: 'Create Account', onTap: _submit),
      ],
    );
  }
}
