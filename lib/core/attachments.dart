import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Arquivo escolhido pelo usuário.
class PickedFile {
  final String path;
  final String name;
  final int size;
  const PickedFile(this.path, this.name, this.size);
}

/// Abre o seletor de arquivos do sistema (vídeo, PDF, slides, etc.).
Future<PickedFile?> pickStudyFile() async {
  final r = await FilePicker.platform.pickFiles(allowMultiple: false);
  if (r == null || r.files.isEmpty) return null;
  final f = r.files.first;
  final path = f.path;
  if (path == null) return null;
  return PickedFile(path, f.name, f.size);
}

/// No Android o seletor entrega uma cópia temporária, que o sistema pode
/// limpar; por isso ela é copiada para a pasta do app. No Windows o arquivo
/// original é só referenciado (copiar um vídeo grande seria desperdício).
Future<String> keepAttachment(PickedFile f, String itemId) async {
  if (!Platform.isAndroid) return f.path;
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}${Platform.pathSeparator}anexos');
  await dir.create(recursive: true);
  final dest = '${dir.path}${Platform.pathSeparator}${itemId}_${f.name}';
  await File(f.path).copy(dest);
  return dest;
}

/// Abre um arquivo no aplicativo padrão do sistema ou um link no navegador.
/// Devolve uma mensagem de erro, ou null se deu certo.
Future<String?> openStudyContent({String? path, String? url}) async {
  try {
    if (path != null) {
      if (!await File(path).exists()) {
        return 'O arquivo não está mais neste aparelho. Anexe-o novamente.';
      }
      final res = await OpenFilex.open(path);
      if (res.type != ResultType.done) {
        return res.message.isEmpty ? 'Nenhum aplicativo consegue abrir este arquivo.' : res.message;
      }
      return null;
    }
    if (url != null) {
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      return ok ? null : 'Não consegui abrir o link.';
    }
    return 'Este material não tem arquivo nem link.';
  } catch (e) {
    return 'Não consegui abrir: $e';
  }
}

/// Garante que o link tenha https:// na frente.
String normalizeUrl(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return t;
  return t.contains('://') ? t : 'https://$t';
}
