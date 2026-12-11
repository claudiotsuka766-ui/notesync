import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud/cloud_controller.dart';
import 'core/app_state.dart';
import 'core/notifications.dart';
import 'ui/home_screen.dart';
import 'ui/scope.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final app = await AppState.create(prefs);
  final cloud = CloudController(prefs, app);
  await cloud.init();
  final notifications = NotificationService(app);
  unawaited(notifications.start());
  runApp(NoteSyncApp(app: app, cloud: cloud, notifications: notifications));
}

class NoteSyncApp extends StatefulWidget {
  final AppState app;
  final CloudController cloud;
  final NotificationService? notifications;
  const NoteSyncApp({super.key, required this.app, required this.cloud, this.notifications});

  @override
  State<NoteSyncApp> createState() => _NoteSyncAppState();
}

class _NoteSyncAppState extends State<NoteSyncApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Cadernos com senha se fecham quando o app vai para segundo plano.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      widget.app.lockAll();
    }
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      widget.app.store.flush();
    }
    if (state == AppLifecycleState.resumed) widget.notifications?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF1F3A5F);
    return Scope(
      app: widget.app,
      cloud: widget.cloud,
      child: MaterialApp(
        title: 'NoteSync',
        debugShowCheckedModeBanner: false,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: seed),
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFFF3F1EC),
        ),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
          useMaterial3: true,
        ),
        home: const HomeScreen(),
      ),
    );
  }
}
