import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cloud/cloud_config.dart';
import 'dialogs.dart';
import 'scope.dart';

/// Liga o NoteSync a um projeto Firebase colando a configuração,
/// sem precisar recompilar o aplicativo.
class CloudSetupScreen extends StatefulWidget {
  const CloudSetupScreen({super.key});

  @override
  State<CloudSetupScreen> createState() => _CloudSetupScreenState();
}

class _CloudSetupScreenState extends State<CloudSetupScreen> {
  final _ctrl = TextEditingController();
  String? _error;

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) setState(() => _ctrl.text = data!.text!);
  }

  Future<void> _save() async {
    final cloud = Scope.of(context).cloud;
    final parsed = CloudConfig.parse(_ctrl.text);
    if (parsed == null) {
      setState(() => _error = 'Não reconheci a configuração. Confira se colou o trecho completo.');
      return;
    }
    await cloud.saveConfig(_ctrl.text);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Configuração salva'),
        content: Text(
          'Projeto: ${parsed.projectId}\n\n'
          'Feche o NoteSync por completo e abra de novo para ligar a nuvem.',
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendi'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cloud = Scope.of(context).cloud;
    final isWindows = Platform.isWindows;
    return Scaffold(
      appBar: AppBar(title: const Text('Configurar a nuvem')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'A sincronização usa um projeto gratuito do Firebase que pertence a você.',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Text(isWindows
              ? 'No console do Firebase: Configurações do projeto › Seus apps › app da Web › '
                  '"Configuração do SDK" › copie o bloco "firebaseConfig" e cole abaixo.'
              : 'No console do Firebase: Configurações do projeto › Seus apps › app Android › '
                  'baixe o google-services.json, abra e copie todo o conteúdo. '
                  'Também serve o bloco "firebaseConfig" do app da Web, ou a configuração '
                  'copiada de outro aparelho com o NoteSync.'),
          const SizedBox(height: 16),
          TextField(
            controller: _ctrl,
            minLines: 8,
            maxLines: 14,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: 'const firebaseConfig = {\n  apiKey: "...",\n  projectId: "...",\n  ...\n};',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            OutlinedButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.content_paste),
              label: const Text('Colar'),
            ),
            const Spacer(),
            FilledButton(onPressed: _save, child: const Text('Salvar')),
          ]),
          if (cloud.configured && !cloud.configFromBuild) ...[
            const SizedBox(height: 32),
            TextButton.icon(
              onPressed: () async {
                final ok = await confirm(
                  context,
                  title: 'Remover configuração?',
                  message: 'O aplicativo voltará a funcionar só neste aparelho após reiniciar. '
                      'Nada é apagado da nuvem.',
                  ok: 'Remover',
                );
                if (ok) {
                  await cloud.clearConfig();
                  if (context.mounted) showSnack(context, 'Removida. Reinicie o NoteSync.');
                }
              },
              icon: const Icon(Icons.link_off),
              label: const Text('Remover configuração da nuvem'),
            ),
          ],
        ],
      ),
    );
  }
}
