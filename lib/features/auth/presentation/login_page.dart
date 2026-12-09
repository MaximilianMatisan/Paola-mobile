import 'package:flutter/material.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/auth/util/auth_layout.dart';
import 'package:paola_mobile/features/auth/presentation/widgets/login_form.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Check if this is the initial login screen (first route in navigator)
    // or opened from settings (pushed route). AuthWrapper uses isFirst to
    // distinguish between initial app login and settings-initiated login.
    final isInitialLogin = ModalRoute.of(context)?.isFirst ?? false;
    
    return Scaffold(
      appBar: isInitialLogin
          ? null
          : AppBar(backgroundColor: context.colors.background),
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AuthLayout.pagePadding,
          ),
          child: LoginForm(isInitialLogin: isInitialLogin),
        ),
      ),
    );
  }
}
