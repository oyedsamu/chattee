import 'package:flutter/material.dart';

import '../data/models.dart';

const brandBlue = Color(0xff145c9e);
const accentBlue = Color(0xff007ef4);
const softBlue = Color(0xff2a75bc);
const background = Color(0xff1f1f1f);
const surface = Color(0xff2c2c2e);

ThemeData chatteeTheme() {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: accentBlue,
      brightness: Brightness.dark,
      surface: background,
    ),
    scaffoldBackgroundColor: background,
    appBarTheme: const AppBarTheme(
      backgroundColor: brandBlue,
      foregroundColor: Colors.white,
      titleSpacing: 12,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

PreferredSizeWidget appBarMain({List<Widget>? actions}) {
  return AppBar(title: const Text('Chattee'), actions: actions);
}

InputDecoration textFieldInputDecor(String label) {
  return InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: Colors.lightBlueAccent),
    focusedBorder: const UnderlineInputBorder(
      borderSide: BorderSide(color: Colors.white),
    ),
  );
}

const textWhite = TextStyle(color: Colors.white, fontSize: 16);

/// The shared frame of the sign in, register and reset pages: content sits at
/// the bottom of the screen and scrolls when the keyboard needs the room.
class AuthPage extends StatelessWidget {
  const AuthPage({super.key, required this.formKey, required this.children});

  final GlobalKey<FormState> formKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarMain(),
      body: SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: Form(
                  key: formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.controller,
    required this.validator,
    this.obscure = false,
    this.keyboardType,
    this.autofillHints,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final String? Function(String?) validator;
  final bool obscure;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;

  /// Set on the last field of a form, so the keyboard can submit it.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      validator: validator,
      obscureText: obscure,
      keyboardType: keyboardType,
      autofillHints: autofillHints,
      textInputAction: onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
      style: textWhite,
      decoration: textFieldInputDecor(label),
    );
  }
}

class GradientButton extends StatelessWidget {
  const GradientButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(30);
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: const LinearGradient(colors: [accentBlue, softBlue]),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PartnerAvatar extends StatelessWidget {
  const PartnerAvatar(
    this.partner, {
    super.key,
    this.radius = 26,
    this.inRange = false,
  });

  final ChatPartner partner;
  final double radius;

  /// Adds a green dot.
  final bool inRange;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Stack(
        children: [
          CircleAvatar(
            radius: radius,
            backgroundColor: partner.color,
            child: Text(
              partner.avatar,
              style: TextStyle(fontSize: radius * 0.9, color: Colors.white),
            ),
          ),
          if (inRange)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: radius * 0.6,
                height: radius * 0.6,
                decoration: BoxDecoration(
                  color: const Color(0xff3ddc84),
                  shape: BoxShape.circle,
                  border: Border.all(color: background, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String? validateEmail(String? value) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value?.trim() ?? '')
    ? null
    : 'Enter a valid email address';

String? validateName(String? value) =>
    (value?.trim().isEmpty ?? true) ? 'Enter your name' : null;

String? validateNewPassword(String? value) =>
    (value?.length ?? 0) < 6 ? 'Use at least 6 characters' : null;

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String clockTime(BuildContext context, DateTime at) =>
    TimeOfDay.fromDateTime(at).format(context);

/// "Today", "Yesterday", or a short date.
String dayLabel(BuildContext context, DateTime at) {
  final now = DateTime.now();
  if (isSameDay(at, now)) return 'Today';
  if (isSameDay(at, DateTime(now.year, now.month, now.day - 1))) {
    return 'Yesterday';
  }
  return MaterialLocalizations.of(context).formatShortDate(at);
}
