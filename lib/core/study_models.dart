/// Modelos de estudo: pastas (disciplinas), materiais, atividades e provas.
/// Tudo aqui é Dart puro (sem Flutter), para ser fácil de testar.
library;

/// Pasta criada pelo usuário (uma disciplina, um curso, um projeto...).
class FolderInfo {
  final String id;
  final String title;
  final int color;
  final int createdAt;

  const FolderInfo({
    required this.id,
    required this.title,
    required this.color,
    required this.createdAt,
  });

  factory FolderInfo.fromData(String id, Map<String, dynamic> d) => FolderInfo(
        id: id,
        title: d['title'] as String? ?? 'Pasta',
        color: (d['color'] as num?)?.toInt() ?? 0xFF1F3A5F,
        createdAt: (d['createdAt'] as num?)?.toInt() ?? 0,
      );
}

/// O que um item da pasta representa.
enum ItemKind { material, activity, exam }

ItemKind itemKindFromName(String? name) => ItemKind.values.firstWhere(
      (k) => k.name == name,
      orElse: () => ItemKind.material,
    );

/// Tipo de conteúdo de um material.
enum MediaType { video, pdf, slides, document, image, link, other }

MediaType mediaTypeFromName(String? name) => MediaType.values.firstWhere(
      (m) => m.name == name,
      orElse: () => MediaType.other,
    );

/// Descobre o tipo do material pela extensão do arquivo.
MediaType mediaTypeForFile(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  switch (ext) {
    case 'mp4':
    case 'mkv':
    case 'mov':
    case 'avi':
    case 'webm':
    case 'm4v':
    case 'wmv':
      return MediaType.video;
    case 'pdf':
      return MediaType.pdf;
    case 'ppt':
    case 'pptx':
    case 'pps':
    case 'ppsx':
    case 'odp':
    case 'key':
      return MediaType.slides;
    case 'doc':
    case 'docx':
    case 'odt':
    case 'txt':
    case 'rtf':
    case 'xls':
    case 'xlsx':
    case 'csv':
      return MediaType.document;
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'gif':
    case 'webp':
    case 'bmp':
      return MediaType.image;
    default:
      return MediaType.other;
  }
}

/// Material de aula, atividade ou prova guardados numa pasta.
class StudyItem {
  final String id;
  final String folderId;
  final ItemKind kind;
  final String title;
  final String notes;

  /// Prazo da atividade ou data da prova (milissegundos); 0 = sem data.
  final int dueAt;
  final bool done;

  // Só para materiais.
  final MediaType media;
  final String? url;
  final String? fileName;
  final int fileSize;
  final int createdAt;

  const StudyItem({
    required this.id,
    required this.folderId,
    required this.kind,
    required this.title,
    this.notes = '',
    this.dueAt = 0,
    this.done = false,
    this.media = MediaType.other,
    this.url,
    this.fileName,
    this.fileSize = 0,
    this.createdAt = 0,
  });

  bool get isMaterial => kind == ItemKind.material;
  bool get hasDate => dueAt > 0;
  DateTime? get due => hasDate ? DateTime.fromMillisecondsSinceEpoch(dueAt) : null;

  factory StudyItem.fromData(String id, Map<String, dynamic> d) => StudyItem(
        id: id,
        folderId: d['folderId'] as String? ?? '',
        kind: itemKindFromName(d['kind'] as String?),
        title: d['title'] as String? ?? 'Sem título',
        notes: d['notes'] as String? ?? '',
        dueAt: (d['dueAt'] as num?)?.toInt() ?? 0,
        done: d['done'] == true,
        media: mediaTypeFromName(d['media'] as String?),
        url: d['url'] as String?,
        fileName: d['fileName'] as String?,
        fileSize: (d['fileSize'] as num?)?.toInt() ?? 0,
        createdAt: (d['createdAt'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toData() => {
        'folderId': folderId,
        'kind': kind.name,
        'title': title,
        if (notes.isNotEmpty) 'notes': notes,
        if (dueAt > 0) 'dueAt': dueAt,
        if (done) 'done': true,
        if (isMaterial) 'media': media.name,
        if (url != null) 'url': url,
        if (fileName != null) 'fileName': fileName,
        if (fileSize > 0) 'fileSize': fileSize,
        'createdAt': createdAt,
      };
}

/// Pastas e itens não têm mesclagem fina: vale a alteração mais recente.
Map<String, dynamic> mergeNewest(
  Map<String, dynamic> local,
  int localUpdatedAt,
  Map<String, dynamic> remote,
  int remoteUpdatedAt,
) =>
    localUpdatedAt >= remoteUpdatedAt ? local : remote;

// ---------- Avisos ----------

enum AlertLevel { overdue, today, soon }

class StudyAlert {
  final StudyItem item;
  final AlertLevel level;
  const StudyAlert(this.item, this.level);
}

DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Diferença em dias de calendário entre [d] e [now] (positivo = futuro).
int calendarDaysFrom(DateTime now, DateTime d) => _day(d).difference(_day(now)).inDays;

/// Atividades atrasadas, que vencem hoje ou nos próximos [activityDays] dias,
/// e provas de hoje até [examDays] dias à frente. Concluídas e materiais
/// nunca geram aviso.
List<StudyAlert> computeAlerts(
  Iterable<StudyItem> items,
  DateTime now, {
  int activityDays = 3,
  int examDays = 7,
}) {
  final out = <StudyAlert>[];
  for (final it in items) {
    if (it.isMaterial || it.done || !it.hasDate) continue;
    final due = it.due!;
    final days = calendarDaysFrom(now, due);
    if (it.kind == ItemKind.exam) {
      if (due.isBefore(now) && days < 0) continue; // prova de dias passados
      if (days == 0) {
        out.add(StudyAlert(it, AlertLevel.today));
      } else if (days <= examDays) {
        out.add(StudyAlert(it, AlertLevel.soon));
      }
    } else {
      if (due.isBefore(now)) {
        out.add(StudyAlert(it, AlertLevel.overdue));
      } else if (days == 0) {
        out.add(StudyAlert(it, AlertLevel.today));
      } else if (days <= activityDays) {
        out.add(StudyAlert(it, AlertLevel.soon));
      }
    }
  }
  out.sort((a, b) {
    final c = a.level.index.compareTo(b.level.index);
    return c != 0 ? c : a.item.dueAt.compareTo(b.item.dueAt);
  });
  return out;
}

// ---------- Datas em português ----------

String two(int n) => n.toString().padLeft(2, '0');

String formatDate(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';
String formatTime(DateTime d) => '${two(d.hour)}:${two(d.minute)}';

const _weekdays = ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];

String weekdayName(DateTime d) => _weekdays[d.weekday - 1];

/// "Hoje", "Amanhã", "Ontem", "em 3 dias", "há 2 dias".
String relativeDay(DateTime now, DateTime d) {
  final n = calendarDaysFrom(now, d);
  if (n == 0) return 'hoje';
  if (n == 1) return 'amanhã';
  if (n == -1) return 'ontem';
  if (n > 1) return 'em $n dias';
  return 'há ${-n} dias';
}

String formatSize(int bytes) {
  if (bytes <= 0) return '';
  const k = 1024;
  if (bytes < k * k) return '${(bytes / k).ceil()} KB';
  if (bytes < k * k * k) return '${(bytes / (k * k)).toStringAsFixed(1)} MB';
  return '${(bytes / (k * k * k)).toStringAsFixed(2)} GB';
}
