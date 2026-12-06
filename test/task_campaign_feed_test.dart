import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/task_campaign_feed.dart';

void main() {
  testWidgets('task refresh skips hidden routes and never overlaps requests', (
    tester,
  ) async {
    var visible = true;
    var requests = 0;
    final first = Completer<List<Map<String, dynamic>>>();
    final events = <List<Map<String, dynamic>>>[];
    final subscription = pollTaskCampaigns(
      isVisible: () => visible,
      load: () {
        requests++;
        if (requests == 1) return first.future;
        if (requests == 2) return Future.error(StateError('offline'));
        return Future.value([
          {'id': 'new'},
        ]);
      },
    ).listen(events.add);
    await tester.pump();
    expect(requests, 1);
    await tester.pump(const Duration(seconds: 10));
    expect(requests, 1);
    first.complete([
      {'id': 'old'},
    ]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(events.single.single['id'], 'old');
    visible = false;
    await tester.pump(const Duration(seconds: 10));
    expect(requests, 2);
    visible = true;
    await tester.pump(const Duration(seconds: 10));
    expect(events.last.single['id'], 'new');
    unawaited(subscription.cancel());
    await tester.pump(const Duration(seconds: 10));
    expect(requests, 3);
  });
}
