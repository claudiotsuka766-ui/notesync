import 'dart:convert';

/// Credenciais públicas de um projeto Firebase.
///
/// Podem ser coladas no próprio aplicativo (sem recompilar) em qualquer
/// um destes formatos:
///  - o trecho `const firebaseConfig = { apiKey: "...", ... }` do console
///    (app da Web — usado no Windows);
///  - o conteúdo do arquivo `google-services.json` (app Android);
///  - o JSON exportado pelo próprio NoteSync.
class CloudConfig {
  final String apiKey;
  final String appId;
  final String projectId;
  final String messagingSenderId;
  final String? authDomain;
  final String? storageBucket;

  const CloudConfig({
    required this.apiKey,
    required this.appId,
    required this.projectId,
    required this.messagingSenderId,
    this.authDomain,
    this.storageBucket,
  });

  Map<String, dynamic> toJson() => {
        'apiKey': apiKey,
        'appId': appId,
        'projectId': projectId,
        'messagingSenderId': messagingSenderId,
        if (authDomain != null) 'authDomain': authDomain,
        if (storageBucket != null) 'storageBucket': storageBucket,
      };

  String export() => const JsonEncoder.withIndent('  ').convert(toJson());

  static CloudConfig? _fromMap(Map<String, dynamic> m) {
    String? s(String k) {
      final v = m[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final apiKey = s('apiKey');
    final appId = s('appId');
    final projectId = s('projectId');
    var sender = s('messagingSenderId');
    // O número do remetente também aparece dentro do appId: 1:<numero>:...
    if (sender == null && appId != null) {
      final parts = appId.split(':');
      if (parts.length > 2) sender = parts[1];
    }
    if (apiKey == null || appId == null || projectId == null || sender == null) return null;
    return CloudConfig(
      apiKey: apiKey,
      appId: appId,
      projectId: projectId,
      messagingSenderId: sender,
      authDomain: s('authDomain') ?? '$projectId.firebaseapp.com',
      storageBucket: s('storageBucket'),
    );
  }

  /// Reconhece o formato colado. Devolve null se faltar algo essencial.
  static CloudConfig? parse(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;

    // JSON (google-services.json ou exportação do NoteSync)
    if (text.startsWith('{')) {
      try {
        final j = jsonDecode(text) as Map<String, dynamic>;
        if (j.containsKey('project_info')) return _fromGoogleServices(j);
        return _fromMap(j);
      } catch (_) {
        // pode ser o objeto JavaScript do console; tenta abaixo
      }
    }

    // Objeto JavaScript do console: chave: "valor"
    final re = RegExp(r'''["']?(\w+)["']?\s*:\s*["']([^"']+)["']''');
    final map = <String, dynamic>{};
    for (final m in re.allMatches(text)) {
      map[m.group(1)!] = m.group(2)!;
    }
    return _fromMap(map);
  }

  static CloudConfig? _fromGoogleServices(Map<String, dynamic> j) {
    final info = j['project_info'] as Map<String, dynamic>? ?? {};
    final clients = (j['client'] as List?) ?? const [];
    if (clients.isEmpty) return null;
    final client = clients.first as Map<String, dynamic>;
    final clientInfo = client['client_info'] as Map<String, dynamic>? ?? {};
    final keys = (client['api_key'] as List?) ?? const [];
    final apiKey = keys.isEmpty ? null : (keys.first as Map)['current_key'];
    return _fromMap({
      'apiKey': apiKey,
      'appId': clientInfo['mobilesdk_app_id'],
      'projectId': info['project_id'],
      'messagingSenderId': info['project_number'],
      'storageBucket': info['storage_bucket'],
    });
  }
}
