import 'package:flutter/material.dart';

/// Keeps Flutter painting the live route during Android system-back animation.
///
/// The visual transition still comes from the active [PageTransitionsTheme].
class AppPageRoute<T> extends MaterialPageRoute<T> {
  AppPageRoute({
    required super.builder,
    super.settings,
    super.maintainState,
    super.fullscreenDialog,
  }) : super(allowSnapshotting: false);
}
