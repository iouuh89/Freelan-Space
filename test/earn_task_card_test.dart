import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/earn_design.dart';
import 'package:growth_circle/main.dart' show growthTheme;

void main() {
  testWidgets(
    'task photo loads with a safe fallback and actions fit large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final photo = Completer<Uint8List?>();
      final artwork = await rootBundle.load('assets/design/brand_logo.png');
      const taskIcon = Icons.person_add_alt_1;
      var saved = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: growthTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              children: [
                EarnTaskCard(
                  icon: taskIcon,
                  avatar: TaskCampaignAvatar(
                    icon: taskIcon,
                    load: () => photo.future,
                  ),
                  title: 'Follow',
                  reward: '+1 coins',
                  link: 'https://www.instagram.com/example.creator/',
                  saveTooltip: 'Save task',
                  saved: false,
                  onSave: () => saved++,
                  status: const Text('Approved'),
                  actions: Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {},
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Open Instagram'),
                      ),
                      TextButton(onPressed: () {}, child: const Text('Report')),
                      const FilledButton(
                        onPressed: null,
                        child: Text('Submit for review'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byIcon(taskIcon), findsOneWidget);
      photo.complete(
        artwork.buffer.asUint8List(
          artwork.offsetInBytes,
          artwork.lengthInBytes,
        ),
      );
      await tester.pump();
      expect(
        find.bySemanticsLabel('Campaign owner profile photo'),
        findsOneWidget,
      );
      expect(find.byIcon(taskIcon), findsNothing);
      await tester.tap(find.byTooltip('Save task'));
      expect(saved, 1);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Submit for review'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
