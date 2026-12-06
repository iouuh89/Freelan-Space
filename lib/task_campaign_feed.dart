import 'dart:async';

/// Checks for published campaigns without reconnecting a realtime subscription.
/// Keep the last successful list visible during a temporary refresh error.
Stream<List<Map<String, dynamic>>> pollTaskCampaigns({
  required Future<List<Map<String, dynamic>>> Function() load,
  required bool Function() isVisible,
  Duration interval = const Duration(seconds: 10),
}) {
  late final StreamController<List<Map<String, dynamic>>> controller;
  Timer? timer;
  var loading = false;
  var hasData = false;
  var cancelled = false;

  Future<void> refresh() async {
    if (loading || cancelled || !isVisible()) return;
    loading = true;
    try {
      final rows = await load();
      if (cancelled) return;
      hasData = true;
      controller.add(rows);
    } catch (error, stackTrace) {
      if (!cancelled && !hasData) controller.addError(error, stackTrace);
    } finally {
      loading = false;
    }
  }

  controller = StreamController(
    onListen: () {
      timer = Timer.periodic(interval, (_) => unawaited(refresh()));
      unawaited(refresh());
    },
    onCancel: () {
      cancelled = true;
      timer?.cancel();
    },
  );
  return controller.stream;
}
