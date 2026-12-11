import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/study_models.dart';
import '../core/sync_engine.dart';
import 'cloud_config.dart';
import 'firestore_remote.dart';

/// Conta, login e sincronização com a nuvem.
class CloudController extends ChangeNotifier {
  CloudController(this.prefs, this.app);

  final SharedPreferences prefs;
  final AppState app;

  static const _prefsKey = 'cloudConfig';

  CloudConfig? config;
  bool configFromBuild = false;
  bool ready = false;
  String? initError;
  User? user;
  SyncEngine? engine;
  StreamSubscription<User?>? _authSub;

  bool get configured => config != null;
  bool get signedIn => user != null;

  /// Lê a configuração salva (ou embutida na compilação) e liga o Firebase.
  Future<void> init() async {
    var raw = prefs.getString(_prefsKey);
    if (raw == null || raw.trim().isEmpty) {
      try {
        raw = await rootBundle.loadString('assets/cloud/firebase_config.txt');
        configFromBuild = raw.trim().isNotEmpty;
      } catch (_) {
        raw = null;
      }
    }
    config = raw == null ? null : CloudConfig.parse(raw);
    if (config == null) return;
    try {
      final c = config!;
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: c.apiKey,
          appId: c.appId,
          messagingSenderId: c.messagingSenderId,
          projectId: c.projectId,
          authDomain: c.authDomain,
          storageBucket: c.storageBucket,
        ),
      );
      ready = true;
      try {
        await FirebaseAuth.instance.setLanguageCode('pt');
      } catch (_) {}
      _authSub = FirebaseAuth.instance.authStateChanges().listen(_onUser);
    } catch (e) {
      initError = 'Não foi possível ligar a nuvem: $e';
    }
    notifyListeners();
  }

  /// Guarda a configuração colada pelo usuário. Vale após reiniciar.
  Future<bool> saveConfig(String raw) async {
    final parsed = CloudConfig.parse(raw);
    if (parsed == null) return false;
    await prefs.setString(_prefsKey, parsed.export());
    return true;
  }

  Future<void> clearConfig() async {
    await prefs.remove(_prefsKey);
  }

  Future<void> _onUser(User? u) async {
    final previous = user?.uid;
    user = u;
    if (previous == u?.uid && engine != null) {
      notifyListeners();
      return;
    }
    final old = engine;
    engine = null;
    if (old != null) {
      old.removeListener(notifyListeners);
      await old.stop();
      old.dispose();
    }
    await app.switchNamespace(u?.uid);
    if (u != null) {
      final e = SyncEngine(
        local: app.store,
        remote: FirestoreRemote(FirebaseFirestore.instance, u.uid),
        deviceId: app.deviceId,
        mergers: const {
          'notebooks': mergeNotebookData,
          'folders': mergeNewest,
          'items': mergeNewest,
        },
      );
      e.addListener(notifyListeners);
      engine = e;
      e.start();
    }
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async {
    await FirebaseAuth.instance.signInWithEmailAndPassword(email: email.trim(), password: password);
  }

  Future<void> signUp(String name, String email, String password) async {
    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    if (name.trim().isNotEmpty) await cred.user?.updateDisplayName(name.trim());
    await cred.user?.sendEmailVerification();
  }

  Future<void> sendPasswordReset(String email) =>
      FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());

  Future<void> resendVerification() async => user?.sendEmailVerification();

  Future<void> reloadUser() async {
    await user?.reload();
    user = FirebaseAuth.instance.currentUser;
    notifyListeners();
  }

  Future<void> signOut() async {
    await engine?.syncNow();
    await FirebaseAuth.instance.signOut();
  }

  Future<void> syncNow() async => engine?.syncNow();

  /// Mensagens de erro do Firebase em português.
  static String describeAuthError(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-email':
          return 'E-mail inválido.';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'E-mail ou senha incorretos.';
        case 'email-already-in-use':
          return 'Já existe uma conta com este e-mail.';
        case 'weak-password':
          return 'Senha fraca: use pelo menos 6 caracteres.';
        case 'too-many-requests':
          return 'Muitas tentativas. Aguarde alguns minutos.';
        case 'network-request-failed':
          return 'Sem conexão com a internet.';
        case 'operation-not-allowed':
          return 'Ative "E-mail/senha" em Authentication no console do Firebase.';
        case 'user-disabled':
          return 'Esta conta foi desativada.';
      }
      return e.message ?? e.code;
    }
    return e.toString();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    engine?.dispose();
    super.dispose();
  }
}
