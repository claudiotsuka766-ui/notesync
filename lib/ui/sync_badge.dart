import 'package:flutter/material.dart';

import '../cloud/cloud_controller.dart';
import '../core/sync_engine.dart';
import 'scope.dart';

/// Ícone de estado da nuvem na barra superior.
class SyncBadge extends StatelessWidget {
  final VoidCallback onTap;
  const SyncBadge({super.key, required this.onTap});

  static (IconData, String, Color?) describe(BuildContext context, CloudController cloud) {
    final scheme = Theme.of(context).colorScheme;
    if (!cloud.configured) return (Icons.cloud_off_outlined, 'Nuvem não configurada', null);
    if (!cloud.ready) return (Icons.error_outline, 'Erro ao ligar a nuvem', scheme.error);
    if (!cloud.signedIn) return (Icons.cloud_outlined, 'Entre na sua conta', null);
    final e = cloud.engine;
    switch (e?.state ?? SyncState.idle) {
      case SyncState.syncing:
        return (Icons.cloud_sync_outlined, 'Sincronizando…', null);
      case SyncState.synced:
        return (Icons.cloud_done_outlined, 'Tudo sincronizado', Colors.green.shade700);
      case SyncState.offline:
        return (Icons.cloud_off_outlined, 'Sem conexão — salvo no aparelho', Colors.orange.shade800);
      case SyncState.error:
        return (Icons.error_outline, e?.message ?? 'Erro de sincronização', scheme.error);
      case SyncState.idle:
        return (Icons.cloud_outlined, 'Conectando…', null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cloud = Scope.of(context).cloud;
    return ListenableBuilder(
      listenable: cloud,
      builder: (context, _) {
        final (icon, label, color) = describe(context, cloud);
        return IconButton(
          tooltip: label,
          icon: Icon(icon, color: color),
          onPressed: onTap,
        );
      },
    );
  }
}
