import 'package:material_ui/material_ui.dart';

import '../../theme/theme_button.dart';
import '../../theme/theme_controller.dart';
import 'auth_controller.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth, this.theme});

  final AuthController auth;
  final ThemeController? theme;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _server;
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _server = TextEditingController(text: widget.auth.lastServer);
  }

  @override
  void dispose() {
    _server.dispose();
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final ok = await widget.auth.signIn(
      server: _server.text,
      login: _login.text.trim(),
      password: _password.text,
    );
    if (!ok && mounted) {
      // The error text is rendered from the controller; just rebuild.
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = widget.auth.error;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Saha', style: theme.textTheme.headlineLarge),
                        const SizedBox(height: 4),
                        Text(
                          'Softteknik saha operasyon',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 32),
                        TextFormField(
                          controller: _server,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Sunucu adresi',
                            hintText: 'test.uzmantem.com',
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'Sunucu adresi zorunlu.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _login,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'E-posta',
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'E-posta zorunlu.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _password,
                          obscureText: _obscure,
                          decoration: InputDecoration(
                            labelText: 'Şifre',
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscure
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                            ),
                          ),
                          validator: (value) => (value == null || value.isEmpty)
                              ? 'Şifre zorunlu.'
                              : null,
                          onFieldSubmitted: (_) => _submit(),
                        ),
                        if (error != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            error,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ],
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: widget.auth.busy ? null : _submit,
                          child: widget.auth.busy
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Giriş yap'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (widget.theme != null)
              Positioned(
                top: 8,
                right: 8,
                child: ThemeButton(controller: widget.theme!),
              ),
          ],
        ),
      ),
    );
  }
}
