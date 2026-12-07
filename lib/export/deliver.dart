import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

/// Entrega o PDF: no Android abre o compartilhamento (salvar, Drive,
/// WhatsApp...); no Windows salva em Documentos\NoteSync e oferece
/// abrir a pasta ou imprimir.
Future<void> deliverPdf(BuildContext context, Uint8List bytes, String name) async {
  final clean = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
  final filename = '${clean.isEmpty ? 'NoteSync' : clean}.pdf';

  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    await Printing.sharePdf(bytes: bytes, filename: filename);
    return;
  }

  final sep = Platform.pathSeparator;
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}${sep}NoteSync');
  await dir.create(recursive: true);
  final file = File('${dir.path}$sep$filename');
  await file.writeAsBytes(bytes, flush: true);
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('PDF salvo'),
      content: SelectableText(file.path),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            Printing.layoutPdf(onLayout: (_) async => bytes, name: filename);
          },
          child: const Text('Imprimir'),
        ),
        if (Platform.isWindows)
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              Process.run('explorer.exe', ['/select,${file.path}']);
            },
            child: const Text('Abrir pasta'),
          ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
      ],
    ),
  );
}
