import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cloud/cloud_controller.dart';
import 'auth_screen.dart';
import 'cloud_setup_screen.dart';
import 'dialogs.dart';
import 'scope.dart';
import 'sync_badge.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    final cloud = scope.cloud;
    final app = scope.app;
    return Scaffold(
      appBar: AppBar(title: const Text('Conta e sincronização')),
      body: ListenableBuilder(
        listenable: Listenable.merge([cloud, app]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _cloudCard(context, cloud),
            const SizedBox(height: 16),
            Card(
              child: Column(children: [
                const ListTile(title: Text('Escrita', style: TextStyle(fontWeight: FontWeight.bold))),
                SwitchListTile(
                  title: const Text('Desenhar só com caneta'),
                  subtitle: const Text('O dedo e a palma da mão não riscam a página'),
                  value: app.stylusOnly,
                  onChanged: (v) => app.stylusOnly = v,
                ),
                SwitchListTile(
                  title: const Text('Espessura pela pressão'),
                  subtitle: const Text('Funciona com canetas que informam pressão'),
                  value: app.pressureEnabled,
                  onChanged: (v) => app.pressureEnabled = v,
                ),
              ]),
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(children: [
                const ListTile(title: Text('Nuvem', style: TextStyle(fontWeight: FontWeight.bold))),
                ListTile(
                  leading: const Icon(Icons.settings_suggest_outlined),
                  title: Text(cloud.configured ? 'Projeto: ${cloud.config!.projectId}' : 'Configurar a nuvem'),
                  subtitle: Text(cloud.configFromBuild
                      ? 'Configuração embutida no instalador'
                      : cloud.configured
                          ? 'Toque para trocar a configuração'
                          : 'Necessário para sincronizar entre celular e PC'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CloudSetupScreen()),
                  ),
                ),
                if (cloud.configured)
                  ListTile(
                    leading: const Icon(Icons.copy_outlined),
                    title: const Text('Copiar configuração para outro aparelho'),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: cloud.config!.export()));
                      showSnack(context, 'Configuração copiada.');
                    },
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                'NoteSync 1.1 · aparelho ${app.deviceId.substring(0, 8)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cloudCard(BuildContext context, CloudController cloud) {
    final (icon, label, color) = SyncBadge.describe(context, cloud);
    final user = cloud.user;
    final engine = cloud.engine;

    final children = <Widget>[
      ListTile(
        leading: Icon(icon, color: color, size: 32),
        title: Text(label),
        subtitle: engine?.lastSync != null
            ? Text('Última sincronização: ${TimeOfDay.fromDateTime(engine!.lastSync!).format(context)}')
            : null,
      ),
    ];

    if (cloud.initError != null) {
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text(cloud.initError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ));
    }

    if (cloud.ready && user == null) {
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Row(children: [
          Expanded(
            child: FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AuthScreen(startWithSignUp: false)),
              ),
              child: const Text('Entrar'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AuthScreen(startWithSignUp: true)),
              ),
              child: const Text('Criar conta'),
            ),
          ),
        ]),
      ));
    }

    if (user != null) {
      children.addAll([
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(user.displayName?.isNotEmpty == true ? user.displayName! : (user.email ?? '')),
          subtitle: Text(user.email ?? ''),
        ),
        if (!user.emailVerified)
          ListTile(
            leading: const Icon(Icons.mark_email_unread_outlined, color: Colors.orange),
            title: const Text('Confirme o seu e-mail'),
            subtitle: const Text('Enviamos um link de confirmação.'),
            trailing: Wrap(children: [
              TextButton(
                onPressed: () async {
                  await cloud.resendVerification();
                  if (context.mounted) showSnack(context, 'E-mail reenviado.');
                },
                child: const Text('Reenviar'),
              ),
              TextButton(onPressed: cloud.reloadUser, child: const Text('Já confirmei')),
            ]),
          ),
        if (engine != null && engine.conflictsResolved > 0)
          ListTile(
            leading: const Icon(Icons.call_split, color: Colors.orange),
            title: Text('${engine.conflictsResolved} conflito(s) resolvido(s) sem perda'),
            subtitle: const Text('Procure páginas marcadas como "cópia de conflito".'),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  await runBusy(context, cloud.syncNow, label: 'Sincronizando…');
                },
                icon: const Icon(Icons.sync),
                label: const Text('Sincronizar agora'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final ok = await confirm(
                    context,
                    title: 'Sair da conta?',
                    message: 'Os cadernos continuam salvos na nuvem e voltam quando você entrar de novo.',
                    ok: 'Sair',
                  );
                  if (ok && context.mounted) {
                    await runBusy(context, cloud.signOut, label: 'Enviando pendências…');
                  }
                },
                icon: const Icon(Icons.logout),
                label: const Text('Sair'),
              ),
            ),
          ]),
        ),
      ]);
    }
    return Card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
  }
}
