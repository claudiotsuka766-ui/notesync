import 'dart:convert';
import 'dart:typed_data';

/// Estilo do papel de uma página.
enum PaperStyle { lined, grid, dotted, blank }

PaperStyle paperFromName(String? name) => PaperStyle.values.firstWhere(
      (p) => p.name == name,
      orElse: () => PaperStyle.lined,
    );

/// Ponto de um traço. x e y são normalizados (0..1) pela largura e altura
/// da página; p é a pressão (0..1). Isso mantém a proporção em qualquer tela.
class InkPoint {
  final double x;
  final double y;
  final double p;
  const InkPoint(this.x, this.y, [this.p = 0.5]);
}

/// Traço de caneta ou marca-texto.
class Stroke {
  final List<InkPoint> points;
  final int color; // ARGB
  final double width; // fração da largura da página
  final bool highlighter;
  final bool pressure;

  const Stroke({
    required this.points,
    required this.color,
    required this.width,
    this.highlighter = false,
    this.pressure = false,
  });

  Map<String, dynamic> toJson() => {
        'c': color,
        'w': width,
        if (highlighter) 'h': true,
        if (pressure) 'q': true,
        'p': encodePoints(points),
      };

  factory Stroke.fromJson(Map<String, dynamic> j) => Stroke(
        points: decodePoints(j['p'] as String? ?? ''),
        color: (j['c'] as num?)?.toInt() ?? 0xFF1A1A1A,
        width: (j['w'] as num?)?.toDouble() ?? 0.004,
        highlighter: j['h'] == true,
        pressure: j['q'] == true,
      );
}

/// Codifica pontos em 5 bytes cada (x e y em 16 bits, pressão em 8 bits)
/// e devolve em base64. Uma página cheia continua pequena para a nuvem.
String encodePoints(List<InkPoint> pts) {
  final bytes = ByteData(pts.length * 5);
  for (var i = 0; i < pts.length; i++) {
    final pt = pts[i];
    bytes.setUint16(i * 5, (pt.x.clamp(0.0, 1.0) * 65535).round());
    bytes.setUint16(i * 5 + 2, (pt.y.clamp(0.0, 1.0) * 65535).round());
    bytes.setUint8(i * 5 + 4, (pt.p.clamp(0.0, 1.0) * 255).round());
  }
  return base64Encode(bytes.buffer.asUint8List());
}

List<InkPoint> decodePoints(String data) {
  if (data.isEmpty) return const [];
  final raw = base64Decode(data);
  final bytes = ByteData.sublistView(raw);
  final n = raw.length ~/ 5;
  return List.generate(n, (i) {
    return InkPoint(
      bytes.getUint16(i * 5) / 65535,
      bytes.getUint16(i * 5 + 2) / 65535,
      bytes.getUint8(i * 5 + 4) / 255,
    );
  }, growable: false);
}

/// Conteúdo de uma página (o que é cifrado quando o caderno tem senha).
class PageContent {
  String title;
  String text;
  List<Stroke> strokes;
  PaperStyle paper;

  PageContent({
    this.title = '',
    this.text = '',
    List<Stroke>? strokes,
    this.paper = PaperStyle.lined,
  }) : strokes = strokes ?? [];

  PageContent copy() => PageContent(
        title: title,
        text: text,
        strokes: List.of(strokes),
        paper: paper,
      );

  Map<String, dynamic> toJson() => {
        'title': title,
        'text': text,
        'paper': paper.name,
        'strokes': [for (final s in strokes) s.toJson()],
      };

  factory PageContent.fromJson(Map<String, dynamic> j) => PageContent(
        title: j['title'] as String? ?? '',
        text: j['text'] as String? ?? '',
        paper: paperFromName(j['paper'] as String?),
        strokes: [
          for (final s in (j['strokes'] as List? ?? const []))
            Stroke.fromJson(Map<String, dynamic>.from(s as Map)),
        ],
      );
}

/// Dados de proteção por senha de um caderno.
class LockInfo {
  final String salt; // base64
  final int iterations;
  final String check; // texto conhecido cifrado, para validar a senha

  const LockInfo({required this.salt, required this.iterations, required this.check});

  Map<String, dynamic> toJson() => {'salt': salt, 'it': iterations, 'check': check};

  static LockInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    return LockInfo(
      salt: j['salt'] as String,
      iterations: (j['it'] as num).toInt(),
      check: j['check'] as String,
    );
  }
}

class NotebookInfo {
  final String id;
  final String title;
  final int color;
  final int createdAt;
  final LockInfo? lock;
  final int lockAt;

  /// Pasta em que o caderno está guardado (null = solto, sem pasta).
  final String? folderId;

  const NotebookInfo({
    required this.id,
    required this.title,
    required this.color,
    required this.createdAt,
    this.lock,
    this.lockAt = 0,
    this.folderId,
  });

  bool get isProtected => lock != null;

  factory NotebookInfo.fromData(String id, Map<String, dynamic> d) => NotebookInfo(
        id: id,
        title: d['title'] as String? ?? 'Caderno',
        color: (d['color'] as num?)?.toInt() ?? 0xFF1F3A5F,
        createdAt: (d['createdAt'] as num?)?.toInt() ?? 0,
        lock: LockInfo.fromJson(d['lock']),
        lockAt: (d['lockAt'] as num?)?.toInt() ?? 0,
        folderId: d['folderId'] as String?,
      );
}

class PageInfo {
  final String id;
  final String notebookId;
  final double order;
  final int updatedAt;
  final bool encrypted;
  final String? conflictOf;

  const PageInfo({
    required this.id,
    required this.notebookId,
    required this.order,
    required this.updatedAt,
    required this.encrypted,
    this.conflictOf,
  });
}

/// Une duas versões do mesmo caderno sem perder a senha:
/// título e cor seguem a versão mais nova; a proteção segue a mudança de
/// senha mais recente (lockAt), para nunca deixar páginas cifradas sem chave.
Map<String, dynamic> mergeNotebookData(
  Map<String, dynamic> local,
  int localUpdatedAt,
  Map<String, dynamic> remote,
  int remoteUpdatedAt,
) {
  final newer = localUpdatedAt >= remoteUpdatedAt ? local : remote;
  final lLock = (local['lockAt'] as num?)?.toInt() ?? 0;
  final rLock = (remote['lockAt'] as num?)?.toInt() ?? 0;
  final lockSrc = lLock >= rLock ? local : remote;
  final merged = Map<String, dynamic>.from(newer);
  merged['lock'] = lockSrc['lock'];
  merged['lockAt'] = lockSrc['lockAt'] ?? 0;
  if (merged['lock'] == null) merged.remove('lock');
  merged['createdAt'] = local['createdAt'] ?? remote['createdAt'];
  return merged;
}
