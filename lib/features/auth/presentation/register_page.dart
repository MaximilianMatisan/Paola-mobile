import 'package:flutter/material.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/auth/util/auth_layout.dart';
import 'package:paola_mobile/features/auth/presentation/widgets/register_form.dart';

class RegisterPage extends StatelessWidget {
  const RegisterPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Check if we're in initial login flow (passed from LoginForm)
    final isInitialLogin = ModalRoute.of(context)?.settings.arguments as bool? ?? false;
    
    return Scaffold(
      appBar: isInitialLogin
          ? null
          : AppBar(backgroundColor: context.colors.background),
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AuthLayout.pagePadding),
          child: RegisterForm(isInitialLogin: isInitialLogin),
        ),
      ),
    );
  }
}
