import 'dart:async';

import 'package:aironludi/services/record/track_location.dart';
import 'package:aironludi/services/routing/location_source.dart';
import 'package:coach_core/coach_core.dart';

/// Ortung für Tests: Messungen kommen aus [send], Fehler aus [fail].
final class FakeTrackLocation implements TrackLocationSource {
  StreamController<TrackFix>? _controller;

  /// Je Anmeldung, ob auch im Hintergrund geortet wird.
  final watches = <bool>[];
  bool precise = true;

  bool get isListening => _controller?.hasListener ?? false;

  void send(TrackFix fix) => _controller?.add(fix);

  void fail(LocationProblem problem) => _controller?.addError(problem);

  @override
  Stream<TrackFix> watch({required bool background}) {
    watches.add(background);
    return (_controller = StreamController<TrackFix>()).stream;
  }

  @override
  Future<bool> isPrecise() async => precise;
}
