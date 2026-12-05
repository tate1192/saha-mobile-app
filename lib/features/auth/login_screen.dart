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

  /// Databases reported by the server for `_dbServer`; empty until asked.
  List<String> _dbs = const [];
  String? _dbServer;
  String? _db;

  /// Server refused to resolve a database (`list_db = False`, several
  /// databases): the name is typed by hand, nothing else works.
  bool _dbManual = false;
  final _dbName = TextEditingController();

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
    _dbName.dispose();
    super.dispose();
  }

  /// Resolves the database before a login attempt: one database is picked
  /// silently, several turn into a dropdown, a server that hides its list
  /// (`list_db = False`) is left to Odoo's own default.
  Future<bool> _resolveDatabase() async {
    if (_dbManual) return true; // the user typed the name already
    final server = _server.text.trim();
    if (_dbServer == server) return true; // already answered for this server
    final dbs = await widget.auth.databases(server);
    if (!mounted) return false;
    setState(() {
      _dbs = dbs;
      _dbServer = server;
      _db = dbs.length == 1 ? dbs.single : '';
    });
    return dbs.length < 2;
  }

  /// Under the server field once the server reported exactly one database:
  /// the single-database case must not need a tap.
  String? get _singleDatabaseHint {
    final db = _db;
    if (_dbs.length == 1 && db != null && db.isNotEmpty) {
      return 'Veritabanı: $db';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (!await _resolveDatabase()) return; // multiple: let him pick first
    if (!mounted) return;
    final ok = await widget.auth.signIn(
      server: _server.text,
      login: _login.text.trim(),
      password: _password.text,
      database: _dbManual ? _dbName.text.trim() : (_db ?? ''),
    );
    if (!ok && mounted) {
      // "No database selected" is the one error the form can fix itself:
      // open a field for the name instead of just printing the message.
      setState(() {
        if (widget.auth.errorCode == 'NO_DATABASE') _dbManual = true;
      });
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
                          onChanged: (value) {
                            // A different server is a different set of databases.
                            if (_dbServer != null &&
                                value.trim() != _dbServer) {
                              setState(() {
                                _dbServer = null;
                                _dbs = const [];
                                _db = null;
                              });
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'Sunucu adresi',
                            hintText: 'test.uzmantem.com',
                            helperText: _singleDatabaseHint,
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'Sunucu adresi zorunlu.'
                              : null,
                        ),
                        if (_dbManual) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _dbName,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Veritabanı',
                              hintText: 'saha_demo',
                            ),
                          ),
                        ] else if (_dbs.length > 1) ...[
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                            initialValue: _db?.isEmpty ?? true ? null : _db,
                            decoration: const InputDecoration(
                              labelText: 'Veritabanı',
                            ),
                            items: [
                              for (final name in _dbs)
                                DropdownMenuItem(
                                  value: name,
                                  child: Text(name),
                                ),
                            ],
                            onChanged: (value) => setState(() => _db = value),
                            validator: (value) =>
                                (value == null || value.isEmpty)
                                ? 'Veritabanı seç.'
                                : null,
                          ),
                        ],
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
