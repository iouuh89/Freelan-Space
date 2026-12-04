import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/admin_home_slides.dart';
import 'package:growth_circle/home_slides.dart';
import 'package:growth_circle/slide_image_editor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class StudioGateway extends HomeSlidesGateway {
  StudioGateway(super.client);
  final rows = <HomeSlide>[
    const HomeSlide(
      id: 'one',
      kind: 'image',
      title: 'Summer',
      destination: 'wallet',
    ),
  ];
  final events = <String>[];
  @override
  Future<List<HomeSlide>> load({bool admin = false}) async => List.of(rows);
  int duplicated = 0;
  @override
  Future<void> duplicate(HomeSlide slide) async {
    duplicated++;
  }

  @override
  Future<Map<String, Map<String, dynamic>>> report(int days) async => {
    'one': {'viewers': 4, 'clickers': 1},
  };
  @override
  Future<List<Map<String, dynamic>>> recycled() async => [];
  @override
  Future<void> record(HomeSlide slide, String event) async =>
      events.add('${slide.id}:$event');
  @override
  Future<void> update(
    HomeSlide slide, {
    required String title,
    Uint8List? image,
    String? mime,
    required bool draft,
    required bool enabled,
    DateTime? startsAt,
    DateTime? endsAt,
    required String destination,
  }) async {
    rows[0] = HomeSlide(
      id: slide.id,
      kind: slide.kind,
      title: title,
      image: image ?? slide.image,
      mime: mime ?? slide.mime,
      enabled: enabled,
      isDraft: draft,
      startsAt: startsAt,
      endsAt: endsAt,
      destination: destination,
    );
  }
}

void main() {
  testWidgets('custom slide navigates and records views and taps', (
    tester,
  ) async {
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(() {
      client.dispose();
    });
    final gateway = StudioGateway(client);
    gateway.rows[0] = HomeSlide(
      id: 'one',
      kind: 'image',
      title: 'Summer',
      destination: 'wallet',
      image: (await rootBundle.load('assets/design/brand_logo.png')).buffer
          .asUint8List(),
    );
    String? action;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeSlideshow(gateway: gateway, onAction: (v) => action = v),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(gateway.events, contains('one:view'));
    await tester.tap(find.byType(HomeSlideArt));
    await tester.pump();
    expect(action, 'wallet');
    expect(gateway.events, contains('one:click'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('editor updates status and destination and supports search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(() {
      client.dispose();
    });
    final gateway = StudioGateway(client);
    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomeSlidesPage(
          client: client,
          canEdit: true,
          gateway: gateway,
          verifyChange: () async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Edit'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Edit').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Slide title').last,
      'Winter',
    );
    await tester.tap(find.text('Published').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draft').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(gateway.rows.single.title, 'Winter');
    expect(gateway.rows.single.isDraft, true);
    expect(gateway.rows.single.enabled, false);
    expect(gateway.rows.single.destination, 'wallet');
    await tester.enterText(
      find.widgetWithText(TextField, 'Search slides'),
      'absent',
    );
    await tester.pumpAndSettle();
    expect(find.text('No slides match these filters.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview, duplicate and report operate on the slideshow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(() {
      client.dispose();
    });
    final gateway = StudioGateway(client);
    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomeSlidesPage(
          client: client,
          canEdit: true,
          gateway: gateway,
          verifyChange: () async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slideshow preview'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 1 · Summer'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Performance report'));
    await tester.pumpAndSettle();
    expect(find.text('25.0%'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Duplicate'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(gateway.duplicated, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Malayalam artwork and targeted campaign action are used', (
    tester,
  ) async {
    final image = (await rootBundle.load('assets/design/brand_logo.png')).buffer
        .asUint8List();
    final localized = Uint8List.fromList(image);
    String? target;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ml'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('ml')],
        home: Scaffold(
          body: HomeSlideshow(
            load: () async => [
              HomeSlide(
                id: 'x',
                kind: 'image',
                title: 'Test',
                image: image,
                imageMl: localized,
                destination: 'tasks',
                campaignId: 'campaign',
              ),
            ],
            onCampaignTarget: (v) => target = v,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final artwork = tester.widget<Image>(find.byType(Image));
    expect((artwork.image as MemoryImage).bytes, same(localized));
    await tester.tap(find.byType(HomeSlideArt));
    expect(target, 'campaign');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('crop generates a bounded PNG with home aspect ratio', (
    tester,
  ) async {
    final data = await rootBundle.load('assets/design/brand_logo.png');
    final original = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    Uint8List? cropped;
    await tester.runAsync(() async {
      cropped = await cropSlideImage(original, 0);
    });
    expect(cropped, isNotNull);
    expect(cropped!.length, lessThanOrEqualTo(524288));
    final header = ByteData.sublistView(cropped!);
    expect(header.getUint32(16) / header.getUint32(20), closeTo(2.25, 0.01));
  });
}
