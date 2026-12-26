// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

// Draws the main screens with sample flights into shots/ so the look can be
// checked without a phone. Run with --update-goldens.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_travels/app.dart';
import 'package:safe_travels/cities.dart';
import 'package:safe_travels/geo.dart';
import 'package:safe_travels/i18n.dart';
import 'package:safe_travels/live.dart';
import 'package:safe_travels/main.dart';
import 'package:safe_travels/map_view.dart';
import 'package:safe_travels/offline.dart';
import 'package:safe_travels/screens/airport.dart';
import 'package:safe_travels/screens/city.dart';
import 'package:safe_travels/screens/connect.dart';
import 'package:safe_travels/screens/devices.dart';
import 'package:safe_travels/screens/games.dart';
import 'package:safe_travels/screens/official.dart';
import 'package:safe_travels/official.dart';
import 'package:safe_travels/screens/tower.dart';
import 'package:safe_travels/screens/voyage.dart';
import 'package:safe_travels/voyage.dart';
import 'package:safe_travels/screens/gate.dart';
import 'package:safe_travels/screens/road.dart';
import 'package:safe_travels/play.dart';
import 'package:safe_travels/road.dart';
import 'package:safe_travels/streets.dart';
import 'package:safe_travels/update.dart';
import 'package:safe_travels/screens/onboard.dart';
import 'package:safe_travels/ground.dart';
import 'package:safe_travels/pilgrim.dart';
import 'package:safe_travels/screens/passport.dart';
import 'package:safe_travels/screens/pilgrim.dart';
import 'package:safe_travels/screens/ticket.dart';
import 'package:safe_travels/screens/timeline.dart';
import 'package:safe_travels/screens/family.dart';
import 'package:safe_travels/screens/find.dart';
import 'package:safe_travels/screens/privacy.dart';
import 'package:safe_travels/screens/real.dart';
import 'package:safe_travels/version.dart';
import 'package:safe_travels/screens/flight.dart';
import 'package:safe_travels/screens/lists.dart';
import 'package:safe_travels/screens/map_screen.dart';
import 'package:safe_travels/screens/menu.dart';
import 'package:safe_travels/screens/people.dart';
import 'package:safe_travels/screens/planes.dart';
import 'package:safe_travels/screens/seats.dart';
import 'package:safe_travels/screens/share.dart';
import 'package:safe_travels/screens/trips.dart';
import 'package:safe_travels/widgets.dart';
import 'package:safe_travels/world.dart';
import 'package:safe_travels/screens/facts.dart';
import 'package:safe_travels/screens/lock.dart';
import 'package:safe_travels/screens/spot.dart';
import 'package:safe_travels/screens/way.dart';
import 'package:safe_travels/screens/settings.dart';
import 'package:safe_travels/facts.dart';
import 'package:safe_travels/screens/sky.dart';
import 'package:safe_travels/store.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

const _f = [
  ['AEE602', 'A20N', 'ATH', 'LHR', .56], ['DLH1284', 'A321', 'FRA', 'ATH', .72],
  ['AFR1204', 'BCS3', 'CDG', 'FCO', .45], ['IBE3230', 'A320', 'MAD', 'FCO', .5],
  ['AUA641', 'E195', 'VIE', 'BCN', .7], ['LOT331', 'B38M', 'WAW', 'CDG', .6],
  ['ROT391', 'AT76', 'OTP', 'VIE', .3], ['KLM1575', 'B77W', 'AMS', 'ATH', .6],
  ['SWR1842', 'BCS1', 'ZRH', 'ATH', .9], ['UAE45', 'A388', 'DXB', 'FRA', .8],
  ['BAW162', 'B789', 'TLV', 'LHR', .55], ['EZY81', 'A20N', 'LGW', 'NAP', .5],
  ['MEA201', 'A21N', 'BEY', 'LHR', .5], ['NJE12AB', 'GLF6', 'GVA', 'NAP', .5],
  ['FDX5', 'B763', 'CDG', 'BUD', .5], ['HBABC', 'C172', 'ZRH', 'MXP', .6],
  ['IFALP', 'EC35', 'MXP', 'VCE', .5], ['RCH4', 'C17', 'NAP', 'MUC', .55],
];

Future<void> _fonts() async {
  Future<void> add(String fam, List<String> files) async {
    final l = FontLoader(fam);
    for (final f in files) {
      l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer)));
    }
    await l.load();
  }

  await add('B612', ['fonts/B612-Regular.ttf', 'fonts/B612-Bold.ttf']);
  await add('NotoArabic', ['fonts/NotoSansArabic-Regular.ttf', 'fonts/NotoSansArabic-Bold.ttf']);
  await add('NotoSans', ['fonts/NotoSans-Regular.ttf', 'fonts/NotoSans-Bold.ttf']);
  await add('Hanken', ['fonts/HankenGrotesk.ttf']);
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await add('MaterialIcons', [icons.path]);
}

/// Real pieces of Beirut and Athens, because the tests have no internet.
Uint8List? _block(int z, int x, int y) {
  final l = [for (final f in Directory('test/streets').listSync()) if (f.path.endsWith('-$z-$x-$y.pbf')) f as File];
  return l.isEmpty ? null : l.first.readAsBytesSync();
}

void main() {
  late Directory d;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _fonts();
    await loadLanguages();
    for (final l in languages.keys) {
      await Facts.of(l);
    }
    tzdata.initializeTimeZones();
    d = Directory.systemTemp.createTempSync('shots');
    offline = await Offline.load();
    world = await World.load();
    await world.loadIndex();
    for (final c in ['LFPG', 'EGLL']) {
      await world.readMap(c);
    }
  });

  Future<void> shoot(WidgetTester t, String name, {Widget? page, int at = 0,
      Size size = const Size(390, 844), String theme = 'dark', bool pick = false,
      LatLon at0 = const LatLon(44, 12), double zoom = 5.1, String? port,
      Future<void> Function()? after, void Function()? before}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      store = Store(testDir: Directory('${d.path}/$name'));
      await store.start();
      for (final c in ['LHR', 'BEY', 'DOH', 'YUL', 'CDG']) {
        await Cities.picture('assets/city/$c.webp');
      }
    });
    live = Live(offline, paused: true);
    final ac = <Map<String, dynamic>>[
      for (final (i, f) in _f.indexed)
        () {
          final a = offline.airport(f[2] as String)!, b = offline.airport(f[3] as String)!;
          final g = greatCircle(a.at, b.at, steps: 100);
          final k = ((f[4] as double) * 100).round();
          final p = unproject(g[k]), q = unproject(g[k + 1]);
          final dir = (g[k + 1] - g[k]).direction * 57.29578 + 90;
          return {
            'hex': '40000${i.toRadixString(16)}', 'flight': f[0], 't': f[1], 'r': 'SX-NE$i',
            'lat': p.lat, 'lon': p.lon, 'track': (dir + 360) % 360, 'gs': 440 + i,
            'alt_baro': 33000 + i * 500, 'category': 'A3', 'seen_pos': 0, 'squawk': '1000',
            'q': q.lat, 'dbFlags': f[0] == 'RCH4' ? 1 : 0
          };
        }()
    ];
    live.ingest(jsonEncode({'ac': ac}));
    live.lastUpdate = DateTime.now();
    store.theme = theme;
    store.language = 'en';
    pastTrips.value = false;
    store.people = const [Traveller('George', 'me', until: '2031-05-01'), Traveller('Mum', 'parent', until: '2027-04-01'), Traveller('Anna', 'child')];
    store.viewLat = at0.lat;
    store.viewLon = at0.lon;
    store.viewZoom = zoom;
    final soon = DateTime(2026, 12, 29);
    store.trips = [
      Trip('MEA202', soon.toIso8601String().substring(0, 10), '13:45', '20:35', 'EGLL', 'OLBA', who: 'Mum'),
      if (name.startsWith('4')) ...const [
        Trip('BAW304', '2026-12-28', '08:00', '10:20', 'EGLL', 'LFPG', gate: 'A10', gateIn: 'K41'),
        Trip('MEA210', '2026-12-28', '12:05', '17:30', 'LFPG', 'OLBA', gate: 'M28'),
      ],
    ];
    store.past = const [
      Trip('MEA201', '2026-01-04', '08:00', '11:00', 'OLBA', 'EGLL'),
      Trip('AFR344', '2025-06-14', '13:00', '', 'LFPG', 'CYUL'),
      Trip('', '2019-09-02', '', '', 'EGLL', 'LGAV'),
      Trip('UAE1', '2018-03-02', '08:00', '', 'OMDB', 'EGLL', who: 'Dad'),
      Trip('SIA317', '2017-03-02', '08:00', '', 'EGLL', 'WSSS'),
    ];
    mapExtra.value = null;
    if (name.contains('weather')) {
      store.layers.add('weather');
      for (final (c, sky) in const [('LFPG', 'rain'), ('LIRF', 'clear'), ('EDDF', 'overcast'), ('LSZH', 'snow'), ('LEMD', 'some cloud')]) {
        live.putWeather(c, Weather(11, 200, 20, null, 1012, sky, '', ''));
      }
    }
    before?.call();
    chosenAirport.value = port == null ? null : offline.airport(port);
    filter.clear();
    store.favs = [
      Favourite(FavKind.flight, 'AEE602', tags: {'Family'}, alert: true, who: 'Mum', drive: 40),
      Favourite(FavKind.plane, 'SX-NE7', tags: {'Spotted'}),
      Favourite(FavKind.airport, 'LGAV'), Favourite(FavKind.airport, 'CYUL'),
    ];
    final first = live.planes.values.first;
    watcher.take(store.favs[0], first);
    tab.value = at;
    selected.value = pick ? first : null;
    await t.pumpWidget(SafeTravels(key: UniqueKey()));
    // Drawing the outlines onto one picture takes real time.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1500)));
    await t.pump(const Duration(milliseconds: 300));
    if (page != null) {
      go(page);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }
    if (after != null) await after();
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await t.pump(const Duration(milliseconds: 200));
    expect(t.takeException(), isNull);
    if (page == null && at == 0) {
      // The map must fill the screen above the menu bar.
      expect(t.getSize(find.byType(MapView)).height, greaterThan(size.height * .8));
    }
    debugDisableShadows = false;
    await t.pump();
    void redraw(Element e) {
      e.renderObject?.markNeedsPaint();
      e.visitChildren(redraw);
    }

    redraw(t.element(find.byType(SafeTravels)));
    await t.pump();
    await expectLater(find.byType(SafeTravels), matchesGoldenFile('../shots/$name.png'));
    debugDisableShadows = true;
    watcher.stop();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  }

  testWidgets('map', (t) => shoot(t, '01-map', pick: true));
  testWidgets('map light', (t) => shoot(t, '02-map-light', theme: 'light', pick: true));
  testWidgets('flight', (t) async {
    late FlightScreen p;
    offline.airport('ATH');
    p = FlightScreen(Aircraft('400000'));
    live = Live(offline, paused: true);
    p.a.update({'flight': 'AEE602', 't': 'A20N', 'r': 'SX-NEB', 'lat': 46.1, 'lon': 12.5,
        'track': 309, 'gs': 452, 'alt_baro': 37000, 'category': 'A3', 'squawk': '2041'}, DateTime.now());
    await shoot(t, '03-flight', page: p, size: const Size(390, 1650));
  });
  testWidgets('airport', (t) => shoot(t, '04-airport', page: AirportScreen(offline.airport('ATH')!)));
  testWidgets('privacy', (t) => shoot(t, '15-privacy', page: const PrivacyScreen(), size: const Size(390, 1150)));
  testWidgets('prayer', (t) => shoot(t, '16-prayer', page: const PrayerScreen(''), size: const Size(390, 1300)));
  testWidgets('airport leaving', (t) => shoot(t, '14-airport-leaving', page: AirportScreen(offline.airport('ATH')!, startSide: 1)));
  testWidgets('airport yul', (t) => shoot(t, '05-airport-yul', page: AirportScreen(offline.airport('YUL')!), theme: 'light'));
  testWidgets('filters', (t) => shoot(t, '06-filters', page: const FilterScreen()));
  testWidgets('find', (t) => shoot(t, '07-find', page: const FindScreen()));
  testWidgets('favourites', (t) => shoot(t, '08-favourites', at: 2));
  testWidgets('settings', (t) => shoot(t, '09-settings', page: const SettingsScreen(), size: const Size(390, 1150)));
  testWidgets('airports', (t) => shoot(t, '10-airports', at: 1));
  testWidgets('colourful map', (t) => shoot(t, '20-colour', theme: 'colour'));
  testWidgets('colourful weather', (t) => shoot(t, '21-colour-weather', theme: 'colour', zoom: 5.8, at0: const LatLon(46, 8), port: 'CDG'));
  testWidgets('world', (t) => shoot(t, '22-colour-world', theme: 'colour', zoom: 3.4, at0: const LatLon(15, 60), size: const Size(1280, 800)));
  testWidgets('africa', (t) => shoot(t, '23-colour-africa', theme: 'colour', zoom: 4.2, at0: const LatLon(5, 32)));
  testWidgets('asia dark', (t) => shoot(t, '24-dark-asia', zoom: 4.2, at0: const LatLon(30, 110)));
  testWidgets('airport map', (t) => shoot(t, '25-airport-map', zoom: 13.4, at0: offline.airport('CDG')!.at));
  testWidgets('airport gates', (t) => shoot(t, '26-airport-gates', theme: 'colour', zoom: 15, at0: offline.airport('LHR')!.at));
  testWidgets('places inside an airport', (t) => shoot(t, '40-places', theme: 'colour', zoom: 16.5, at0: LatLon(offline.airport('CDG')!.lat - .005, offline.airport('CDG')!.lon + .02)));
  testWidgets('gate', (t) => shoot(t, '41-gate', page: GateScreen(offline.airport('CDG')!, gate: 'K41'), size: const Size(390, 1150)));
  testWidgets('gate from the entrance', (t) => shoot(t, '41-gate-trip', page: GateScreen(offline.airport('YUL')!, gate: '53', keep: (_) {}), size: const Size(390, 1150)));
  testWidgets('choose where you are', (t) async {
    final a = offline.airport('CDG')!, m = world.airMap('LFPG', () {})!;
    await shoot(t, '41-pick', page: PickStop(a, m, 'Where are you?', null, start: true), size: const Size(390, 1150));
  });
  testWidgets('only the toilets', (t) => shoot(t, '40-places-wc', theme: 'light', zoom: 15.4, at0: LatLon(offline.airport('CDG')!.lat - .005, offline.airport('CDG')!.lon + .02), before: () => groundOnly.value = {'wc'}));
  testWidgets('no filter again', (t) async => groundOnly.value = const {});
  testWidgets('a gate can be taken away, and brought back', (t) async {
    final kept = <String>[];
    store.language = 'en';
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: GateScreen(offline.airport('CDG')!, gate: 'K41', keep: kept.add)));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Remove gate K41 from my trip'));
    await t.pumpAndSettle();
    expect(kept, ['']);
    expect(find.text('Remove gate K41 from my trip'), findsNothing);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(kept, ['', 'K41']);
    expect(find.text('Remove gate K41 from my trip'), findsOneWidget);
  });
  testWidgets('the word at the bottom leaves after five seconds, or by its X', (t) async {
    store.language = 'en';
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold(body: SizedBox.expand())));
    var back = 0;
    sayUndo('Removed', () => back++);
    await t.pumpAndSettle();
    expect(find.text('Removed'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.text('Removed'), findsNothing);
    sayUndo('Removed', () => back++);
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(find.text('Removed'), findsNothing);
    expect(back, 0);
    sayUndo('Removed', () => back++);
    await t.pumpAndSettle();
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(back, 1);
  });
  testWidgets('a wide window scrolls wherever the mouse is', (t) async {
    await t.binding.setSurfaceSize(const Size(1600, 700));
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: Page2('More', [for (var i = 0; i < 60; i++) SizedBox(height: 40, child: Text('row $i'))])));
    await t.pump();
    expect(t.getTopLeft(find.text('row 0')).dx, closeTo(480, 1));
    final p = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(20, 400));
    await t.sendEventToBinding(p.scroll(const Offset(0, 300)));
    await t.pumpAndSettle();
    expect(find.text('row 0'), findsNothing);
    await t.binding.setSurfaceSize(null);
  });
  testWidgets('the star of a trip, with and without a flight number', (t) async {
    store.language = 'en';
    final before = [...store.favs];
    store.favs.clear();
    var edits = 0;
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: Scaffold(body: Column(children: [
      TripStar(const [Trip('MEA202', '2026-12-28', '', '', 'EGLL', 'OLBA'), Trip('MEA306', '2026-12-29', '', '', 'OLBA', 'HECA')], () => edits++),
      TripStar(const [Trip('', '2019-09-02', '', '', 'EGLL', 'LGAV')], () => edits++),
    ]))));
    await t.tap(find.byIcon(Icons.star_outline_rounded).first);
    await t.pumpAndSettle();
    expect([for (final f in store.favs) f.id], ['MEA202', 'MEA306']);
    await t.tap(find.byIcon(Icons.star_rounded));
    await t.pumpAndSettle();
    expect(store.favs, isEmpty);
    await t.tap(find.byIcon(Icons.star_outline_rounded).last);
    await t.pumpAndSettle();
    expect(edits, 1);
    store.favs.addAll(before);
  });
  testWidgets('search in More finds the games', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: const MoreScreen())));
    await t.enterText(find.byType(TextField).first, 'chess');
    await t.pump();
    expect(find.text('Games'), findsOneWidget);
    expect(find.text('Family'), findsNothing);
  });
  testWidgets('from passport control, which the map does not show', (t) async {
    store.language = 'en';
    await t.binding.setSurfaceSize(const Size(500, 1400));
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: GateScreen(offline.airport('CDG')!, gate: 'K41')));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Where are you?'));
    await t.pumpAndSettle();
    await t.tap(find.text('Passport control'));
    await t.pumpAndSettle();
    if (find.text('Where are you?').evaluate().isNotEmpty) {
      await t.tap(find.text('The closest one'));
      await t.pumpAndSettle();
    }
    expect(find.textContaining('min on foot'), findsOneWidget);
    expect(find.textContaining('00:00:00'), findsNothing);
    await t.binding.setSurfaceSize(null);
  });
  testWidgets('gate on the map', (t) => shoot(t, '42-gate-map', theme: 'light', after: () async {
    final a = offline.airport('CDG')!, m = world.airMap('LFPG', () {})!;
    final g = findGates(m, 'K41').first, h = findGates(m, 'M28').first;
    showGround(a, [MapPin(g.$2, 'Gate ${g.$1}', Icons.flight_land_rounded), MapPin(h.$2, 'Gate ${h.$1}', Icons.flight_takeoff_rounded)]);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }));
  testWidgets('change', (t) => shoot(t, '43-change', page: const ConnectionScreen('BAW304 2026-12-28', 'MEA210 2026-12-28')));
  testWidgets('trips with a change', (t) => shoot(t, '44-trips-change', page: const TripsScreen()));
  testWidgets('on board', (t) async {
    // Two hours after the take-off of a flight to Beirut.
    final z = DateTime.now().toUtc().subtract(const Duration(minutes: 135));
    String p(int n) => '$n'.padLeft(2, '0');
    await shoot(t, '45-onboard', size: const Size(390, 1500), theme: 'colour', page: OnboardScreen(
        trip: Trip('MEA202', '${z.year}-${p(z.month)}-${p(z.day)}', '${p(z.hour)}:${p(z.minute)}', '', 'EGLL', 'OLBA')));
  });
  testWidgets('history', (t) => shoot(t, '46-history', at: 3, before: () => pastTrips.value = true, size: const Size(390, 1300)));
  String p2(int n) => '$n'.padLeft(2, '0');
  Trip soon(Duration d, {String gate = '', String seat = '14A', String who = ''}) {
    final z = DateTime.now().toUtc().add(d);
    return Trip('MEA202', '${z.year}-${p2(z.month)}-${p2(z.day)}', '${p2(z.hour)}:${p2(z.minute)}', '', 'EGLL', 'OLBA', gate: gate, seat: seat, who: who, home: 45);
  }
  testWidgets('home, no trip', (t) => shoot(t, '50-home', at: 4, size: const Size(390, 1250), before: () => store.trips = []));
  testWidgets('home, tomorrow', (t) => shoot(t, '51-home-soon', at: 4, theme: 'royal', size: const Size(390, 1000), before: () => store.trips = [soon(const Duration(hours: 20))]));
  testWidgets('home, at the airport', (t) => shoot(t, '52-home-airport', at: 4, theme: 'light', size: const Size(390, 1000), before: () => store.trips = [soon(const Duration(minutes: 95), gate: 'B36')]));
  testWidgets('home, in the air', (t) => shoot(t, '53-home-air', at: 4, theme: 'midnight', size: const Size(390, 1000), before: () => store.trips = [soon(const Duration(hours: -2))]));
  void busySky() => live.ingest(jsonEncode({'ac': [
        for (final (i, x) in const [('MEA202', 'A21N', 40.0, 14.0, 210.0, 9000), ('SIA317', 'A388', 62.0, 32.0, 300.0, 36000), ('BAW304', 'A320', 25.0, 22.0, 90.0, 16000),
              ('UAE1', 'B77W', 48.0, 55.0, 130.0, 38000), ('N123AB', 'C172', 33.0, 9.0, 20.0, 4000), ('DLH4', 'B748', 71.0, 48.0, 250.0, 34000)].indexed)
          if (destination(const LatLon(33.89, 35.5), x.$3, x.$4) case final p)
            {'hex': 'ab000$i', 'flight': x.$1, 't': x.$2, 'lat': p.lat, 'lon': p.lon, 'track': x.$5, 'gs': 420, 'alt_baro': x.$6, 'category': 'A3', 'seen_pos': 0}
      ]}));
  for (final (n, h) in const [('day', 10), ('dusk', 15), ('night', 20)]) {
    testWidgets('sky by $n', (t) => shoot(t, '90-sky-$n', before: busySky,
        page: SkyScreen(from: const LatLon(33.89, 35.5), when: DateTime.utc(2026, 12, 24, h, 5))));
  }
  testWidgets('sky to Jerusalem', (t) => shoot(t, '90-sky-south', before: busySky,
      page: SkyScreen(from: const LatLon(33.89, 35.5), when: DateTime.utc(2026, 12, 24, 19, 5), toward: 176)));
  testWidgets('sky away from Jerusalem', (t) => shoot(t, '90-sky-north', before: () { busySky(); store.skyPlaces = {'athos', 'city', 'sinai'}; },
      page: SkyScreen(from: const LatLon(45.5, -73.6), when: DateTime.utc(2026, 12, 24, 17, 5), toward: 300)));
  testWidgets('sky towards Jerusalem from Montreal', (t) => shoot(t, '90-sky-far', before: busySky,
      page: SkyScreen(from: const LatLon(45.5, -73.6), when: DateTime.utc(2026, 12, 24, 17, 5), toward: 55)));
  testWidgets('places of the sky view', (t) => shoot(t, '90-sky-places', before: busySky,
      page: SkyScreen(from: const LatLon(45.5, -73.6), when: DateTime.utc(2026, 12, 24, 17, 5)), after: () async {
    await t.tap(find.byIcon(Icons.church_outlined));
    await t.pump(); await t.pump(const Duration(seconds: 1));
  }));
  testWidgets('the sky is not called empty before an answer came', (t) async {
    store.language = 'en';
    store.skyPlaces = {};
    live.planes.clear();
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const SkyScreen(from: LatLon(45.5, -73.6))));
    await t.pump(const Duration(seconds: 3));
    expect(find.text('No plane in your sky right now'), findsNothing);
    expect(find.text('Looking for planes'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    expect(live.hold, false);
  });
  testWidgets('sky to the moon', (t) => shoot(t, '90-sky-moon', before: busySky,
      page: SkyScreen(from: const LatLon(33.89, 35.5), when: DateTime.utc(2026, 12, 24, 17, 0), toward: 80)));
  testWidgets('sky wide', (t) => shoot(t, '91-sky-wide', before: busySky, size: const Size(1100, 700),
      page: SkyScreen(from: const LatLon(33.89, 35.5), when: DateTime.utc(2026, 12, 24, 14, 50))));
  testWidgets('names on a ticket', (t) => shoot(t, '92-names', size: const Size(390, 1900),
      before: () => store.people = [...store.people, const Traveller('MJ', 'friend')],
      page: TicketScreen(files: [Uint8List.fromList(utf8.encode('Passengers\nGeorge Haddad\nMaya Haddad\nMarcus John\nFlight ME 202 28 Dec 2026 London LHR to Beirut BEY Departure 13:45 Arrival 20:35'))]),
      after: () async { await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2))); await t.pump(); }));
  testWidgets('the year is asked for', (t) => shoot(t, '92-year', size: const Size(390, 900),
      page: TicketScreen(files: [for (var i = 0; i < 3; i++) Uint8List.fromList(utf8.encode('Passenger George Haddad Flight ME 202 28 Dec London LHR to Beirut BEY Departure 13:45 Arrival 20:35'))]),
      after: () async { await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2))); await t.pump(); }));
  testWidgets('timeline', (t) => shoot(t, '44-timeline', page: const TimelineScreen('BAW304 2026-12-28'), size: const Size(390, 1750)));
  testWidgets('ticket', (t) => shoot(t, '54-ticket', page: const TicketScreen()));
  testWidgets('passport', (t) => shoot(t, '55-passport', page: const PassportScreen()));
  testWidgets('stamps', (t) => shoot(t, '56-stamps', page: const PassportScreen(), before: () => store.visited = {'Mount Athos', 'Balamand'}, after: () async {
    await t.drag(find.byType(PageView), const Offset(-300, 0));
    await t.pump(); await t.pump(const Duration(seconds: 1));
    await t.drag(find.byType(PageView), const Offset(-300, 0));
    await t.pump(); await t.pump(const Duration(seconds: 1));
  }));
  testWidgets('holy stamps', (t) => shoot(t, '57-holy-stamps', page: const PassportScreen(), before: () => store.visited = {'Mount Athos', 'Balamand', 'Patmos, Cave of the Apocalypse'}, after: () async {
    for (var i = 0; i < 3; i++) {
      await t.drag(find.byType(PageView), const Offset(-300, 0));
      await t.pump(); await t.pump(const Duration(seconds: 1));
    }
  }));
  testWidgets('story', (t) => shoot(t, '58-story', page: const StoryScreen(''), size: const Size(390, 1000)));
  testWidgets('royal', (t) => shoot(t, '60-royal', theme: 'royal', zoom: 4.6, at0: const LatLon(42, 18)));
  testWidgets('midnight', (t) => shoot(t, '61-midnight', theme: 'midnight', zoom: 4.6, at0: const LatLon(42, 18)));
  testWidgets('pilgrim map', (t) => shoot(t, '62-pilgrim-map', theme: 'colour', zoom: 6.6, at0: const LatLon(39.2, 24.5), before: () => store.layers.add('pilgrim')));
  testWidgets('saint paul', (t) => shoot(t, '63-paul', theme: 'royal', after: () async {
    showWay(pilgrim.ways[1]);
    await t.pump(); await t.pump(const Duration(seconds: 1));
  }));
  testWidgets('pilgrim list', (t) => shoot(t, '64-pilgrim', page: const PilgrimScreen()));
  testWidgets('holy place', (t) => shoot(t, '65-holy', page: HolyScreen(pilgrim.places.firstWhere((h) => h.name.startsWith('Ephesus')))));
  testWidgets('credits', (t) => shoot(t, '47-credits', page: const CreditsScreen()));
  testWidgets('menu', (t) => shoot(t, '27-menu', at: 5, size: const Size(390, 1500)));
  testWidgets('look', (t) => shoot(t, '28-look', page: const LookScreen(), size: const Size(390, 1350)));
  testWidgets('a new theme reaches every word on the screen', (t) async {
    await shoot(t, '34-theme-change', page: const LookScreen(), size: const Size(390, 1500), after: () async {
      store.change(() => store.theme = 'colour');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      for (final w in ['Theme', 'On the map', 'Plane colours', 'Dark']) {
        expect(t.widget<Text>(find.text(w).last).style!.color, Pal.colour.ink, reason: w);
      }
    });
  });
  testWidgets('trips', (t) => shoot(t, '29-trips', page: const TripsScreen()));
  testWidgets('trip', (t) => shoot(t, '30-trip-edit', page: TripEdit(trip: store.trips.isEmpty ? null : store.trips.first)));
  testWidgets('route', (t) => shoot(t, '31-route', page: RouteScreen(from: offline.airport('LHR'), to: offline.airport('BEY'))));
  testWidgets('devices', (t) => shoot(t, '33-devices', page: const DevicesScreen()));
  testWidgets('planes', (t) => shoot(t, '32-planes', page: const PlanesScreen()));
  testWidgets('shapes', (t) => shoot(t, '11-shapes', page: const ShapesScreen()));
  testWidgets('computer', (t) => shoot(t, '12-computer', size: const Size(1280, 800), pick: true));
  testWidgets('small phone, large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await shoot(t, '13-large-text', size: const Size(360, 720), pick: true);
  });
  testWidgets('which airport', (t) => shoot(t, '75-which', page: const PickAirport('Which airport?', gates: true)));
  testWidgets('people', (t) => shoot(t, '70-people', page: const PeopleScreen()));
  testWidgets('share', (t) => shoot(t, '71-share', page: const ShareTrips([Trip('MEA210', '2026-12-28', '12:05', '17:30', 'LFPG', 'OLBA', seat: '14A', ref: 'K7XQ2M')]), size: const Size(390, 1000)));
  testWidgets('seats', (t) => shoot(t, '72-seats', page: const SeatScreen(type: 'A21N', callsign: 'MEA202'), size: const Size(390, 2050)));
  testWidgets('doubles', (t) => shoot(t, '78-doubles', page: const Scaffold(body: SingleChildScrollView(padding: EdgeInsets.all(20), child: ClashCard([
        Trip('MEA202', '2025-09-05', '13:45', '20:35', 'EGLL', 'OLBA'), Trip('', '2025-09-05', '', '', 'EGLL', 'OLBA'),
        Trip('BAW304', '2025-09-12', '08:00', '10:20', 'EGLL', 'LFPG'), Trip('MEA210', '2025-09-12', '09:05', '14:30', 'LFPG', 'OLBA')])))));
  testWidgets('a picture explained', (t) => shoot(t, '80-spot', page: Builder(builder: (_) => Scaffold(body: ListView(padding: const EdgeInsets.only(top: 30), children: [
        for (final n in ['Syria', 'China', 'Ghana']) SpotCard(world.emblems.firstWhere((s) => s.name == n)), SpotCard(world.landmarks[24])]))), size: const Size(390, 1300)));
  testWidgets('facts', (t) => shoot(t, '81-facts', page: const CoolFacts(), size: const Size(390, 1500)));
  testWidgets('pin', (t) => shoot(t, '82-pin', page: Scaffold(body: Center(child: PinPad('Type your PIN', (_) async {}, finger: () {})))));
  testWidgets('on board, somebody else', (t) => shoot(t, '83-other', page: Builder(builder: (_) => OnboardScreen(plane: live.planes.values.firstWhere((a) => a.callsign == 'AFR1204'))), size: const Size(390, 1900)));
  testWidgets('large map', (t) => shoot(t, '84-big', page: BigMap(MapCamera(const LatLon(41, 14), 5.2), 'My history')));
  testWidgets('a step explained', (t) => shoot(t, '85-way', page: Scaffold(body: ListView(padding: const EdgeInsets.all(20), children: const [
        WayLine('pack'), WayLine('port'), WayLine('board'), WayLine('off'), WayLine('up'), PrayFor()]))));
  testWidgets('chooser', (t) => shoot(t, '86-lock', page: Scaffold(body: ListView(padding: const EdgeInsets.all(20), children: const [LockSettings()]))));
  testWidgets('seats, wide', (t) => shoot(t, '76-seats', page: const SeatScreen(type: 'B77W', callsign: 'ACA850'), size: const Size(390, 2700)));
  testWidgets('seats, usual', (t) => shoot(t, '77-seats', page: const SeatScreen(), size: const Size(390, 2300)));
  testWidgets('journey, on the way', (t) => shoot(t, '48-way', page: const TimelineScreen('BAW304 2026-12-28'), size: const Size(390, 1500), after: () async {
    await t.tap(find.text('Step by Step'));
    await t.pump(); await t.pump(const Duration(seconds: 1));
  }));
  const town = Town('Jounieh', 'LB', LatLon(33.98, 35.62), []);
  Future<void> art(WidgetTester t) async => t.runAsync(Art.load);
  testWidgets('games', (t) async { await art(t); await shoot(t, '90-games', page: const GamesScreen(), size: const Size(390, 900)); });
  testWidgets('mosaics', (t) async { await art(t); await shoot(t, '90-mosaics', page: const MosaicList(), size: const Size(390, 1500)); });
  testWidgets('mosaic', (t) async { await art(t); await shoot(t, '91-mosaic', page: MosaicScreen(Art.now!.mosaics[5], done: .6)); });
  testWidgets('mosaic finished', (t) async { await art(t); await shoot(t, '91-mosaic-done', page: MosaicScreen(Art.now!.mosaics[4], done: 1)); });
  testWidgets('tower list', (t) => shoot(t, '92-towers', page: const TowerScreen(), size: const Size(390, 1150)));
  testWidgets('tower Beirut', (t) => shoot(t, '92-tower-bey', page: const TowerPlay(0, still: 26)));
  testWidgets('tower Athens', (t) => shoot(t, '92-tower-ath', page: const TowerPlay(1, still: 30)));
  testWidgets('tower Cairo', (t) => shoot(t, '92-tower-cai', page: const TowerPlay(2, still: 34)));
  testWidgets('tower Montreal', (t) => shoot(t, '92-tower-yul', page: const TowerPlay(3, still: 34)));
  testWidgets('tower Sydney', (t) => shoot(t, '92-tower-syd', page: const TowerPlay(4, still: 30)));
  testWidgets('tower London', (t) => shoot(t, '92-tower-lhr', page: const TowerPlay(5, still: 30)));
  testWidgets('tower Iceland', (t) => shoot(t, '92-tower-kef', page: const TowerPlay(6, still: 30)));
  testWidgets('tower New York', (t) => shoot(t, '92-tower-jfk', page: const TowerPlay(7, still: 24)));
  testWidgets('tower wide', (t) => shoot(t, '92-tower-wide', page: const TowerPlay(1, still: 30), size: const Size(1100, 640)));
  testWidgets('a tap opens an airfield, a finger leads a plane, and pause holds it', (t) async {
    store.language = 'en';
    store.games.remove('tower');
    await t.binding.setSurfaceSize(const Size(420, 900));
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const TowerScreen()));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Athens'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(TowerPlay), findsNothing);
    await t.tap(find.text('Beirut'));
    for (var i = 0; i < 90; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(TowerPlay), findsOneWidget);
    expect(find.text('0/6'), findsOneWidget);
    await t.tap(find.byIcon(Icons.pause_rounded));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Go on'), findsOneWidget);
    await t.tap(find.text('Go on'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Go on'), findsNothing);
    await t.binding.setSurfaceSize(null);
  });
  testWidgets('tower won', (t) => shoot(t, '92-tower-end', page: const TowerPlay(0, still: 400)));
  testWidgets('chess', (t) async { await art(t); await shoot(t, '93-chess', page: ChessScreen(moves: 'e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 f3g5 d7d5 e4d5 f6d5 g5f7 e8f7 d1f3 f7e6'.split(' '))); });
  testWidgets('road, allowed?', (t) => shoot(t, '94-road-ask', page: const RoadScreen('MEA202 2026-12-29 Mum'), size: const Size(390, 900)));
  for (final (n, at, close, names, l) in [
    ('beirut', const LatLon(33.893, 35.503), true, 'app', 'en'), ('beirut-far', const LatLon(33.893, 35.503), false, 'app', 'fr'),
    ('beirut-ar', const LatLon(33.893, 35.503), true, 'app', 'ar'), ('athens', const LatLon(37.975, 23.735), true, 'app', 'en'),
    ('athens-local', const LatLon(37.975, 23.735), true, 'local', 'en'),
  ]) {
    testWidgets('street map $n', (t) => shoot(t, '94-street-$n', size: const Size(390, 844),
        before: () { store.roads = true; store.mapNames = names; store.language = l; Streets.pretend = _block; },
        page: Builder(builder: (_) => StreetScreen(at, offline.airport('BEY')!, close: close, known: (31, 18.4))),
        after: () async { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300))); await t.pump(); await t.pump(); }));
  }
  testWidgets('street map, close', (t) => shoot(t, '94-street-close', size: const Size(390, 844), before: () { store.roads = true; Streets.pretend = _block; },
      page: Scaffold(body: StreetMap(start: const LatLon(33.893, 35.503), zoom: 15.6, onMove: (_, __) {}, blur: (p) => p)),
      after: () async { await t.pump(); await t.pump(); }));
  testWidgets('road before', (t) => shoot(t, '94-road-map', page: const RoadScreen('MEA202 2026-12-29 Mum', town: town), size: const Size(390, 1250), before: () { store.roads = true; store.streets = true; }));
  testWidgets('road', (t) => shoot(t, '94-road', page: const RoadScreen('MEA202 2026-12-29 Mum', town: town), size: const Size(390, 1150), before: () => store.roads = true));
  testWidgets('new version', (t) async {
    addTearDown(() => updater.version = null);
    await shoot(t, '95-update', at: 4, size: const Size(390, 1500), before: () => updater.version = '0.11.0');
  });
  Future<void> seaArt(WidgetTester t) async => t.runAsync(() => Future.wait([Art.load(), Sea.load()]));
  void crowd() {
    final all = offline.airports.where((a) => a.size == 3).toList(), r = math.Random(8), l = <Map<String, dynamic>>[];
    const types = ['A320', 'B738', 'A20N', 'A21N', 'B77W', 'A359', 'B789', 'E195', 'BCS3', 'AT76', 'A388', 'B763'];
    const lines = ['AEE', 'DLH', 'AFR', 'BAW', 'KLM', 'SWR', 'UAE', 'MEA', 'THY', 'RYR', 'EZY', 'ITY', 'IBE', 'AUA', 'LOT', 'QTR'];
    for (var i = 0; l.length < 420 && i < 60000; i++) {
      final a = all[r.nextInt(all.length)], b = all[r.nextInt(all.length)], d = distanceKm(a.at, b.at);
      if (d < 500 || d > 3500 || a.at.lat < 28 || a.at.lat > 62 || a.at.lon < -12 || a.at.lon > 42) continue;
      final g = greatCircle(a.at, b.at, steps: 100), k = 8 + r.nextInt(84), p = unproject(g[k]);
      final dir = (g[k + 1] - g[k]).direction * 57.29578 + 90;
      l.add({'hex': '50${i.toRadixString(16).padLeft(4, '0')}', 'flight': '${lines[r.nextInt(lines.length)]}${100 + r.nextInt(800)}', 't': types[r.nextInt(types.length)], 'r': 'T$i',
        'lat': p.lat, 'lon': p.lon, 'track': (dir + 360) % 360, 'gs': 440, 'alt_baro': 31000 + r.nextInt(8) * 1000, 'category': 'A3', 'seen_pos': 0, 'squawk': '1000'});
    }
    live.ingest(jsonEncode({'ac': l}));
  }
  const wide = Size(1280, 800);
  testWidgets('store map', (t) => shoot(t, '00-store-1-map', size: wide, zoom: 5.35, at0: const LatLon(42, 17), before: crowd));
  testWidgets('store home', (t) => shoot(t, '00-store-2-home', size: wide, at: 4, before: () { crowd(); store.people = const [Traveller('George', 'me', until: '2031-05-01')]; store.trips = [Trip('MEA202', DateTime.now().add(const Duration(days: 9)).toIso8601String().substring(0, 10), '13:45', '20:35', 'EGLL', 'OLBA', gate: 'B32', seat: '14A', home: 45)]; }));
  testWidgets('store sail', (t) async { await seaArt(t); await shoot(t, '00-store-4-sail', size: wide, page: Builder(builder: (_) => SailScreen(Sea.now!.legs[8], at: .62))); });
  testWidgets('store tower', (t) => shoot(t, '00-store-8-tower', size: wide, page: const TowerPlay(4, still: 47)));
  testWidgets('store gate', (t) => shoot(t, '00-store-3-gate', size: wide, zoom: 15.6, theme: 'light', at0: LatLon(offline.airport('CDG')!.lat - .004, offline.airport('CDG')!.lon + .028), after: () async {
    final a = offline.airport('CDG')!, m = world.airMap('LFPG', () {})!;
    final g = findGates(m, 'K41').first, h = findGates(m, 'M28').first;
    showGround(a, [MapPin(g.$2, 'Gate ${g.$1}', Icons.flight_land_rounded), MapPin(h.$2, 'Gate ${h.$1}', Icons.flight_takeoff_rounded)]);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }));
  testWidgets('store sky', (t) => shoot(t, '00-store-5-sky', before: busySky, size: wide,
      page: SkyScreen(from: const LatLon(33.89, 35.5), when: DateTime.utc(2026, 12, 24, 14, 50))));
  testWidgets('store way', (t) => shoot(t, '00-store-6-holy', size: wide, theme: 'colour', after: () async {
    showWay(pilgrim.ways[2]);
    await t.pump(); await t.pump(const Duration(seconds: 1));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await t.pump(const Duration(milliseconds: 300));
  }));
  testWidgets('store mosaic', (t) async { await art(t); await shoot(t, '00-store-7-mosaic', size: wide, page: const MosaicList(), before: () => store.games['mosaic'] = {for (final m in Art.now!.mosaics.take(4)) m.name: Mosaic.pack(List.filled(m.n, true))}); });
  testWidgets('paul', (t) async { await seaArt(t); await shoot(t, '98-paul', page: const PaulScreen(), size: const Size(390, 1500), before: () => store.games['paul'] = {'0': 3, '1': 2, '3': 3, '4': 1}); });
  testWidgets('sail', (t) async { await seaArt(t); await shoot(t, '98-sail', page: Builder(builder: (_) => SailScreen(Sea.now!.legs[4], at: .45))); });
  testWidgets('sail short', (t) async { await seaArt(t); await shoot(t, '98-sail-short', page: Builder(builder: (_) => SailScreen(Sea.now!.legs[17], at: .2))); });
  testWidgets('sail storm', (t) async { await seaArt(t); await shoot(t, '98-sail-storm', page: Builder(builder: (_) => SailScreen(Sea.now!.legs[15], at: .7))); });
  testWidgets('sail end', (t) async { await seaArt(t); await shoot(t, '98-sail-end', page: Builder(builder: (_) => SailScreen(Sea.now!.legs[15], at: 1))); });
  testWidgets('official key', (t) => shoot(t, '99-key', page: const OfficialScreen(), size: const Size(390, 1150)));
  testWidgets('official', (t) async {
    addTearDown(officials.known.clear);
    await shoot(t, '99-official', page: Scaffold(body: ListView(padding: const EdgeInsets.all(20), children: const [OfficialCard(Trip('MEA202', '2026-12-28', '13:45', '20:35', 'EGLL', 'OLBA'))])), size: const Size(390, 420), before: () {
      store.dataKey = 'x';
      officials.known['MEA202 2026-12-28 EGLL'] = Official(DateTime.utc(2026, 12, 28, 14, 20), DateTime.utc(2026, 12, 28, 13, 45), DateTime.utc(2026, 12, 28, 19, 5), DateTime.utc(2026, 12, 28, 18, 35), 'B32', '3', '', '', '1', '4', 'Delayed', DateTime(2026, 12, 28, 11, 5));
    });
  });
  testWidgets('real', (t) => shoot(t, '99-real', page: Scaffold(body: ListView(padding: const EdgeInsets.all(20), children: const [RealApp(signer: realSigner), SizedBox(height: 40), RealApp(signer: 'other')]))));
  testWidgets('real in Arabic', (t) => shoot(t, '99-real-ar', page: Scaffold(body: ListView(padding: const EdgeInsets.all(20), children: const [RealApp(signer: realSigner), SizedBox(height: 40), RealApp(signer: 'other')])), before: () => store.language = 'ar'));
  testWidgets('city credits', (t) => shoot(t, '99-photos', page: const CityCredits()));
  testWidgets('home royal', (t) => shoot(t, '99-home-royal', at: 4, theme: 'royal', before: () => store.trips = [Trip('QTR763', DateTime.now().add(const Duration(days: 5)).toIso8601String().substring(0, 10), '08:35', '14:05', 'OTHH', 'CYUL', ref: 'ABC123')]));
  testWidgets('home one photo', (t) => shoot(t, '99-home-one', at: 4, before: () => store.trips = [Trip('BAW1', DateTime.now().add(const Duration(days: 5)).toIso8601String().substring(0, 10), '08:35', '14:05', 'EGLL', 'EGPD')]));
  testWidgets('trips page', (t) => shoot(t, '74-trips', at: 3));
  for (final l in ['es', 'fr', 'it', 'de', 'ar', 'el']) {
    testWidgets('holy in $l', (t) => shoot(t, '89-holy-$l', page: HolyScreen(pilgrim.places.firstWhere((h) => h.name.startsWith('Malta'))), before: () => store.language = l));
    testWidgets('spots in $l', (t) => shoot(t, '87-facts-$l', page: const CoolFacts(), size: const Size(390, 1500), before: () => store.language = l));
    testWidgets('way in $l', (t) => shoot(t, '88-way-$l', page: const TimelineScreen('BAW304 2026-12-28'), size: const Size(390, 1500), before: () { store.language = l; store.trips = [Trip('BAW304', '2026-12-28', '08:00', '10:20', 'EGLL', 'LFPG'), Trip('MEA210', '2026-12-28', '12:05', '17:30', 'LFPG', 'OLBA')]; }));
    testWidgets('sail end in $l', (t) async { await seaArt(t); await shoot(t, '98-end-$l', page: Builder(builder: (_) => SailScreen(Sea.now!.legs[15], at: 1)), before: () => store.language = l); });
    testWidgets('key in $l', (t) => shoot(t, '99-key-$l', page: const OfficialScreen(), size: const Size(390, 1150), before: () => store.language = l));
    testWidgets('games in $l', (t) async { await art(t); await shoot(t, '96-games-$l', page: const GamesScreen(), size: const Size(390, 900), before: () => store.language = l); });
    testWidgets('road in $l', (t) => shoot(t, '97-road-$l', page: const RoadScreen('MEA202 2026-12-29 Mum', town: town), size: const Size(390, 1150), before: () { store.language = l; store.roads = true; }));
    testWidgets('home in $l', (t) => shoot(t, '80-home-$l', at: 4, size: const Size(390, 1000), before: () { store.language = l; store.trips = [soon(const Duration(hours: 20)), ...store.trips.where((t) => t.day == '2026-12-28')]; }));
    testWidgets('more in $l', (t) => shoot(t, '81-more-$l', at: 5, size: const Size(390, 1500), before: () => store.language = l));
    testWidgets('settings in $l', (t) => shoot(t, '82-settings-$l', page: const SettingsScreen(), size: const Size(390, 1700), before: () => store.language = l));
  }
}
