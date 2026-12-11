// Notificações do sistema (Android): agenda os lembretes de atividades e
// provas planejados em reminders.dart. No Windows não faz nada; lá os avisos
// continuam dentro do app (faixa de alertas e aba Agenda).

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'app_state.dart';
import 'reminders.dart';

class NotificationService {
  NotificationService(this.app);

  final AppState app;
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _askedPermission = false;
  Timer? _debounce;
  String _lastPlan = '';

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'prazos',
      'Atividades e provas',
      channelDescription: 'Lembretes de prazos de atividades e datas de provas',
      importance: Importance.high,
      priority: Priority.high,
      styleInformation: BigTextStyleInformation(''),
    ),
  );

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Prepara o plugin e passa a reagendar sempre que as atividades mudarem.
  /// Nunca lança erro: sem notificações, o app segue normalmente.
  Future<void> start() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      _ready = true;
      app.addListener(_schedule);
      await _reschedule();
    } catch (e) {
      debugPrint('Notificações indisponíveis: $e');
    }
  }

  void dispose() {
    _debounce?.cancel();
    if (_ready) app.removeListener(_schedule);
  }

  /// Chamado quando o app volta ao primeiro plano: os horários "no dia" e o
  /// limite de lembretes dependem da hora atual.
  void refresh() => _schedule();

  // Várias mudanças seguidas (digitação, sincronização) viram um só ajuste.
  void _schedule() {
    if (!_ready) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => _reschedule());
  }

  Future<void> _reschedule() async {
    final plan = planReminders(
      app.items,
      DateTime.now(),
      folderName: (id) => app.folder(id)?.title ?? '',
    );
    final signature = plan.map((r) => r.key).join('\n');
    if (signature == _lastPlan) return;
    try {
      // Pede a permissão (Android 13+) só quando houver algo para avisar.
      if (plan.isNotEmpty && !_askedPermission) {
        _askedPermission = true;
        await _android?.requestNotificationsPermission();
      }
      // Só os agendados: avisos já exibidos continuam na barra.
      await _plugin.cancelAllPendingNotifications();
      for (var i = 0; i < plan.length; i++) {
        final r = plan[i];
        await _plugin.zonedSchedule(
          id: i + 1,
          title: r.title,
          body: r.body,
          scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
          notificationDetails: _details,
          // Sem alarme exato: não exige permissão especial; o Android pode
          // atrasar alguns minutos para economizar bateria.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: r.itemId,
        );
      }
      _lastPlan = signature;
    } catch (e) {
      debugPrint('Falha ao agendar lembretes: $e');
    }
  }
}
