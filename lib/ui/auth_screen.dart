import 'package:flutter/material.dart';

import '../cloud/cloud_controller.dart';
import 'dialogs.dart';
import 'scope.dart';

/// Entrar, criar conta e recuperar a senha.
class AuthScreen extends StatefulWidget {
  final bool startWithSignUp;
  const AuthScreen({super.key, this.startWithSignUp = false});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late bool _signUp = widget.startWithSignUp;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final cloud = Scope.of(context).cloud;
    setState(() => _error = null);
    if (!_email.text.contains('@')) {
      setState(() => _error = 'Informe um e-mail válido.');
      return;
    }
    if (_signUp && _pass.text != _pass2.text) {
      setState(() => _error = 'As senhas não conferem.');
      return;
    }
    setState(() => _busy = true);
    try {
      if (_signUp) {
        await cloud.signUp(_name.text, _email.text, _pass.text);
      } else {
        await cloud.signIn(_email.text, _pass.text);
      }
      if (!mounted) return;
      if (_signUp) {
        showSnack(context, 'Conta criada! Enviamos um link de confirmação para o seu e-mail.');
      }
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = CloudController.describeAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final cloud = Scope.of(context).cloud;
    final email = await askText(
      context,
      title: 'Recuperar senha',
      initial: _email.text,
      hint: 'seu@email.com',
      ok: 'Enviar link',
    );
    if (email == null || !mounted) return;
    try {
      await cloud.sendPasswordReset(email);
      if (mounted) {
        showSnack(context, 'Se houver uma conta com este e-mail, o link de redefinição chegará em instantes.');
      }
    } catch (e) {
      if (mounted) showSnack(context, CloudController.describeAuthError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_signUp ? 'Criar conta' : 'Entrar')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Entrar')),
                  ButtonSegment(value: true, label: Text('Criar conta')),
                ],
                selected: {_signUp},
                onSelectionChanged: (s) => setState(() {
                  _signUp = s.first;
                  _error = null;
                }),
              ),
              const SizedBox(height: 20),
              if (_signUp)
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nome', prefixIcon: Icon(Icons.person_outline)),
                ),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline)),
              ),
              TextField(
                controller: _pass,
                obscureText: _hide,
                autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                decoration: InputDecoration(
                  labelText: 'Senha',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                onSubmitted: (_) {
                  if (!_signUp) _submit();
                },
              ),
              if (_signUp)
                TextField(
                  controller: _pass2,
                  obscureText: _hide,
                  decoration: const InputDecoration(labelText: 'Repita a senha', prefixIcon: Icon(Icons.lock_outline)),
                  onSubmitted: (_) => _submit(),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_signUp ? 'Criar conta' : 'Entrar'),
              ),
              if (!_signUp)
                TextButton(onPressed: _forgot, child: const Text('Esqueci minha senha')),
            ],
          ),
        ),
      ),
    );
  }
}
