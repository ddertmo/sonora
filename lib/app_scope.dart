import 'package:flutter/widgets.dart';

import 'services.dart';

class SonoraScope extends InheritedWidget {
  const SonoraScope({
    super.key,
    required this.services,
    required super.child,
  });

  final SonoraServices services;

  static SonoraServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SonoraScope>();
    assert(scope != null, 'SonoraScope is missing above this context.');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(SonoraScope oldWidget) =>
      services != oldWidget.services;
}
