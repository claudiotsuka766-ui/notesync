import 'package:flutter/widgets.dart';

import '../cloud/cloud_controller.dart';
import '../core/app_state.dart';

/// Dá acesso ao estado em qualquer tela.
class Scope extends InheritedWidget {
  final AppState app;
  final CloudController cloud;

  const Scope({super.key, required this.app, required this.cloud, required super.child});

  static Scope of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<Scope>()!;

  @override
  bool updateShouldNotify(Scope old) => false;
}
