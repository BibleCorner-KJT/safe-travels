// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_travels/airline_colors.dart';
import 'package:safe_travels/app.dart';
import 'package:safe_travels/chess.dart';
import 'package:safe_travels/cities.dart';
import 'package:safe_travels/clash.dart';
import 'package:safe_travels/play.dart';
import 'package:safe_travels/road.dart';
import 'package:safe_travels/streets.dart';
import 'package:safe_travels/town.dart';
import 'package:safe_travels/facts.dart';
import 'package:safe_travels/screens/board.dart';
import 'package:safe_travels/screens/spot.dart';
import 'package:safe_travels/screens/way.dart';
import 'package:safe_travels/geo.dart';
import 'package:safe_travels/ground.dart';
import 'package:safe_travels/pilgrim.dart';
import 'package:safe_travels/screens/passport.dart';
import 'package:safe_travels/screens/timeline.dart';
import 'package:safe_travels/ticket.dart';
import 'package:safe_travels/mixer.dart';
import 'package:safe_travels/sound.dart';
import 'package:safe_travels/version.dart';
import 'package:safe_travels/i18n.dart';
import 'package:safe_travels/journey.dart';
import 'package:safe_travels/people.dart';
import 'package:safe_travels/share_trip.dart';
import 'package:safe_travels/shell.dart';
import 'package:safe_travels/screens/seats.dart';
import 'package:safe_travels/seat_plans.dart';
import 'package:safe_travels/live.dart';
import 'package:safe_travels/looks.dart';
import 'package:safe_travels/map_view.dart';
import 'package:safe_travels/official.dart';
import 'package:safe_travels/offline.dart';
import 'package:safe_travels/screens/airport.dart';
import 'package:safe_travels/screens/connect.dart';
import 'package:safe_travels/screens/family.dart';
import 'package:safe_travels/screens/history.dart';
import 'package:safe_travels/screens/onboard.dart';
import 'package:safe_travels/screens/lists.dart';
import 'package:safe_travels/screens/trips.dart';
import 'package:safe_travels/world.dart';
import 'package:flutter/material.dart' hide Step;
import 'package:safe_travels/names.dart';
import 'package:safe_travels/sky.dart';
import 'package:safe_travels/sync.dart';
import 'package:safe_travels/update.dart';
import 'package:safe_travels/tower.dart';
import 'package:safe_travels/voyage.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:safe_travels/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tzdata.initializeTimeZones();
    offline = await Offline.load();
    world = await World.load();
    await world.loadIndex();
    store = Store(testDir: Directory.systemTemp);
    live = Live(offline, paused: true);
  });

  test('distances and map positions', () {
    final ath = offline.airport('ATH')!, lhr = offline.airport('LHR')!;
    expect(distanceKm(ath.at, lhr.at), closeTo(2424, 15));
    final back = unproject(project(45.5, -73.7));
    expect(back.lat, closeTo(45.5, 1e-6));
    expect(back.lon, closeTo(-73.7, 1e-6));
    final d = destination(const LatLon(0, 0), 90, 111.19);
    expect(d.lon, closeTo(1, .01));
  });

  test('a route over the Pacific does not jump across the map', () {
    final p = greatCircle(offline.airport('NRT')!.at, offline.airport('LAX')!.at);
    for (var i = 1; i < p.length; i++) {
      expect((p[i].dx - p[i - 1].dx).abs(), lessThan(.1));
    }
  });

  test('flight numbers go both ways', () {
    expect(offline.flightLabel('AEE602'), 'A3 602');
    expect(offline.flightLabel('BAW9KL'), 'BAW9KL');
    expect(offline.callsignsFor('A3 602'), contains('AEE602'));
    expect(offline.callsignsFor('ac872'), contains('ACA872'));
  });

  test('airport search ignores accents and finds codes', () {
    expect(offline.searchAirports('montreal').map((a) => a.iata), contains('YUL'));
    expect(offline.searchAirports('ath').first.iata, 'ATH');
  });

  test('aircraft get their own outline', () {
    expect(offline.shapes.length, greaterThan(120));
    expect(offline.shapeFor('B77W', 'A5').id, 'b77w');
    expect(offline.shapeFor('A388', 'A5').id, 'a380');
    expect(offline.shapeFor('AT76', 'A2').id, 'at72');
    expect(offline.shapeFor('ZZZZ', 'A7').id, 'helicopter');
    expect(offline.kindOf('R44', 'A7'), 'heli');
    for (final s in offline.shapes.values) {
      expect(s.path.getBounds().longestSide, greaterThan(10), reason: s.id);
    }
  });

  const body = '{"ac":[{"hex":"4691e1","flight":"AEE602  ","r":"SX-NEB","t":"A20N",'
      '"alt_baro":37000,"gs":452.1,"track":308,"baro_rate":0,"squawk":"2041",'
      '"category":"A3","lat":45.0,"lon":13.0,"seen_pos":1.5},'
      '{"hex":"abc","alt_baro":"ground","lat":51.47,"lon":-0.45,"seen_pos":0},'
      '{"hex":"nopos"}]}';

  test('live data is read, and records without a position are skipped', () {
    final l = live.ingest(body);
    expect(l.length, 2);
    expect(l.first.callsign, 'AEE602');
    expect(l.first.altFt, 37000);
    expect(l.last.onGround, isTrue);
  });

  test('routes: right leg, and nothing when the plane is nowhere near', () {
    final a = live.ingest(body).first;
    final r = live.routeOf(a)!;
    expect(r.from.iata, 'ATH');
    expect(r.progress(a.at), inInclusiveRange(.3, .7));
    expect(r.timeLeft(a, a.at)!.inMinutes, inInclusiveRange(70, 130));
    expect(pickLeg([offline.airport('YUL')!, offline.airport('YVR')!], a.at), isNull);
  });

  test('the built-in route list', () {
    expect(offline.routes.find('BAW117'), ['EGLL', 'KJFK']);
    expect(offline.routes.find('AEE602').length, greaterThan(1));
    expect(offline.routes.find('ZZZ1'), isEmpty);
    expect(offline.routes.find('BAW99999'), isEmpty);
    final from = offline.routes.from('CYUL');
    expect(from.length, greaterThan(50));
    expect(from.map((e) => e.$1), contains('CYYZ'));
  });

  test('a wide map is covered by several circles, a close one by one', () {
    expect(Live.cover(const LatLon(45, 10), 100, 100).length, 1);
    expect(Live.cover(const LatLon(45, 10), 1500, 1500).length, greaterThan(9));
  });

  test('no gaps on a wide screen, anywhere on earth', () {
    for (final mid in const [LatLon(45, 10), LatLon(-33, 178), LatLon(62, -150), LatLon(2, 0)]) {
      final c = Live.cover(mid, 700, 900);
      for (final n in [-700.0, -400.0, 0.0, 450.0, 700.0]) {
        for (final e in [-500.0, -300.0, 0.0, 350.0, 500.0]) {
          final p = destination(destination(mid, 0, n), 90, e);
          final near = c.map((x) => distanceKm(x.mid, p) / 1.852).reduce((a, b) => a < b ? a : b);
          expect(near, lessThan(255), reason: '${mid.lat} $n $e');
        }
      }
    }
  });

  test('departures say when the flight left, not how far it is', () {
    expect(leftAgo(5, 180), 'Just left');
    expect(leftAgo(100, 380), 'left 13 min ago');
    expect(leftAgo(2000, 450), 'left 2 h 30 min ago');
    expect(flightTime(2424), '3 h 30 min');
  });

  test('sky view: lines up with what the person points at', () {
    final l = [('sun', Vec.at(200, 30)), ('plane', Vec.at(120, 42)), ('low', Vec.at(118, 9))];
    final (n, turn) = lineUp(Vec.at(188, 31), l)!;
    expect(n, 'sun');
    expect(turn, closeTo(12, .01));
    expect(lineUp(Vec.at(2, 41), [('p', Vec.at(355, 42))])!.$2, closeTo(-7, .01));
    expect(lineUp(Vec.at(188, 60), l), isNull);
    // After the turn the phone looks exactly there.
    final flat = [1.0, 0, 0, 0, 0, -1, 0, 1, 0].map((x) => x.toDouble()).toList();
    final g = Gaze.phone(flat, 0), h = Gaze.phone(flat, 12);
    expect((h.ahead.azimuth - g.ahead.azimuth + 360) % 360, closeTo(12, .01));
    // Trembling is calmed, a real turn is followed.
    expect(Gaze.to(0, 20).steady(Gaze.to(.4, 20)).ahead.azimuth, lessThan(.1));
    expect(Gaze.to(0, 20).steady(Gaze.to(30, 20)).ahead.azimuth, greaterThan(15));
    // From a mountain a low plane stands lower.
    const me = LatLon(34, 36);
    final p = destination(me, 90, 5);
    expect(towards(me, 2000, p, 3000).height, closeTo(11.3, .3));
    expect(towards(me, 0, p, 3000).height, closeTo(30.9, .3));
    expect(guessedM(450), 10000);
  });

  test('an answer that was kept on the way does not put planes behind', () {
    final sent = DateTime.utc(2026, 12, 26, 12, 0, 10);
    expect(Live.kept('{"now": ${DateTime.utc(2026, 12, 26, 12, 0, 4).millisecondsSinceEpoch}, "ac":[]}', sent).inSeconds, 6);
    expect(Live.kept('{"ac":[],"now":${DateTime.utc(2026, 12, 26, 12, 0, 4).millisecondsSinceEpoch ~/ 1000}.5}', sent).inSeconds, 6);
    expect(Live.kept('{"ac":[]}', sent), Duration.zero);
    expect(Live.kept('{"now":1000000000}', sent), Duration.zero);
  });

  test('planes stay a while where the map has not looked again', () {
    final l = Live(offline, paused: true);
    l.ingest(jsonEncode({'ac': [
      {'hex': 'a00001', 'lat': 45.0, 'lon': 10.0, 'gs': 450, 'track': 90, 'alt_baro': 35000, 'alt_geom': 36000, 'seen_pos': 200},
      {'hex': 'a00002', 'lat': 45.0, 'lon': 10.0, 'gs': 150, 'track': 90, 'alt_baro': 3000, 'seen_pos': 200},
      {'hex': 'a00003', 'lat': 45.0, 'lon': 10.0, 'gs': 450, 'track': 90, 'alt_baro': 35000, 'seen_pos': 20},
    ]}));
    expect(l.planes['a00001']!.geomFt, 36000);
    l.tidy(DateTime.now());
    expect(l.planes.keys, ['a00001', 'a00003']);
  });

  test('moving a wide map keeps most pieces', () {
    final a = Live.cover(const LatLon(45, 10), 700, 900).map((c) => c.key).toSet();
    final b = Live.cover(const LatLon(45, 13), 700, 900).map((c) => c.key).toSet();
    expect(a.intersection(b).length, greaterThan(a.length ~/ 2));
  });

  test('airline colours stay visible on a dark and a light map', () {
    for (final cs in ['DLH12', 'RYR12', 'UAL12', 'FIN12', 'NKS12', 'VLG12']) {
      expect(planeColor(cs, onDark: true)!.computeLuminance(), greaterThan(.29));
      expect(planeColor(cs, onDark: false)!.computeLuminance(), lessThan(.21));
    }
    expect(planeColor('N123AB', onDark: true), isNull);
    // No pink anywhere: nothing between purple and red, and no pale reds.
    for (final a in colouredAirlines) {
      final h = HSLColor.fromColor(planeColor('${a}12', onDark: true)!);
      if (h.saturation < .15) continue;
      expect(h.hue > 285 && h.hue < 352, isFalse, reason: a);
      if (h.hue >= 352 || h.hue < 12) expect(h.lightness, lessThan(.62), reason: a);
    }
  });

  test('groups of planes', () {
    String k(String cs, String t, [String cat = '', bool mil = false]) =>
        offline.classOf(cs, t, cat, mil);
    expect(k('ACA12', 'B789'), 'airliner');
    expect(k('JZA12', 'DH8D'), 'airliner');
    expect(k('FDX12', 'B763'), 'cargo');
    expect(k('NJE4AB', 'GLF6'), 'private');
    expect(k('CGABC', 'C172'), 'small');
    expect(k('CGABC', 'PC12'), 'small');
    expect(k('CGABC', 'R44'), 'heli');
    expect(k('RCH1', 'C17', 'A5', true), 'military');
    // Small planes no longer share one outline.
    expect({for (final t in ['C172', 'P28A', 'BE35', 'DA40', 'PC12', 'PA34', 'DHC6', 'C208']) offline.shapeFor(t, '').id}.length, 8);
    for (final c in planeClasses.values) {
      expect(offline.shapes[c.$2], isNotNull);
    }
    store.theme = 'dark';
    expect({for (final c in planeClasses.keys) classColor(c)}.length, 6);
  });

  test('countries, flags and airport maps', () {
    expect(world.country('LB'), 'Lebanon');
    expect(world.countryOfAirline(offline.airlines['MEA']), 'LB');
    expect(world.countryOfAirline(offline.airlines['QFA']), 'AU');
    for (final a in offline.airports) {
      expect(world.country(a.country).length, greaterThan(2), reason: a.country);
    }
    expect(world.mapped, contains('CYUL'));
    for (final h in world.hubs) {
      expect(offline.airport(h), isNotNull, reason: h);
    }
  });

  test('gates: found as people type them', () {
    final m = AirMap([
      ['t', 'Terminal 1', [[0, 0], [0, .002], [.001, .002], [.001, 0]]],
      ['t', 'Terminal 2', [[0, .01], [0, .012], [.001, .012], [.001, .01]]],
      ['g', 'B23', [[.0005, .001]]], ['g', 'A07', [[.0005, .0015]]],
      ['g', '4', [[.0005, .0005]]], ['g', '4', [[.0005, .011]]],
      ['s', 'wc', [[.0005, .0011]], '', '1'], ['s', 'wc', [[.0005, .0019]], '', ''],
      ['s', 'pray', [[.0005, .0112]], 'Chapel', '2'], ['s', 'unknown', [[0, 0]], '', ''],
    ]);
    expect(findGates(m, 'gate b 23').single.$1, 'B23');
    expect(findGates(m, 'a7').single.$1, 'A07');
    expect(findGates(m, '23').single.$1, 'B23');
    expect(findGates(m, 'B').single.$1, 'B23');
    expect(findGates(m, '4').length, 2);
    expect(findGates(m, 'Z9'), isEmpty);
    expect(findGates(m, ''), isEmpty);
    expect([for (final g in findGates(m, '4')) m.terminalAt(g.$2)], ['Terminal 1', 'Terminal 2']);
    final a = offline.airports.firstWhere((x) => x.lat.abs() < .6);
    final b23 = findGates(m, 'B23').single.$2, close = closestPlaces(a, m, b23);
    expect(m.places.length, 3);
    expect([for (final (p, _) in close) p.kind], ['wc', 'pray']);
    expect(close.first.$2, closeTo(11, 2));
    expect(walkBetween(a, m, b23, close.first.$1.pos), 1);
    expect(walkBetween(a, m, b23, close.last.$1.pos), greaterThan(20));
  });

  test('every airport map can be read, and has gates inside the airport', () async {
    var gates = 0, places = 0;
    for (final c in ['EGLL', 'LFPG', 'CYUL', 'OLBA', 'KJFK', 'EDDF', 'OMDB', 'LGAV']) {
      final a = offline.airport(c)!, m = (await world.readMap(c))!;
      gates += m.gates.length;
      places += m.places.length;
      for (final (n, at) in m.gates) {
        expect(groundMetres(a, a.pos, at), lessThan(9000), reason: '$c $n');
        expect(findGates(m, n), isNotEmpty, reason: '$c $n');
      }
    }
    expect(gates, greaterThan(300));
    expect(places, greaterThan(100));
    expect(world.mapsFrom, isNotNull);
  });

  test('changing planes', () {
    const a = Trip('BAW304', '2026-12-29', '08:00', '10:20', 'EGLL', 'LFPG');
    const b = Trip('MEA210', '2026-12-29', '11:55', '17:30', 'LFPG', 'OLBA');
    const mum = Trip('MEA210', '2026-12-29', '11:55', '17:30', 'LFPG', 'OLBA', who: 'Mum');
    expect(arrival(a)!.toUtc(), DateTime.utc(2026, 12, 29, 9, 20));
    expect(connectionsOf([b, a]).single, (a, b));
    expect(connectionsOf([a, mum]), isEmpty);
    // 95 minutes, less 10 to leave the plane and 15 before the door closes.
    final c = Change.of(a, b, DateTime.utc(2026, 12, 29, 7));
    expect(c.time!.inMinutes, 70);
    expect(c.isLive, isFalse);
    expect(changeAdvice(70, 12), startsWith('Comfortable'));
    expect(changeAdvice(30, 12), startsWith('Enough'));
    expect(changeAdvice(14, 12), startsWith('Very tight'));
    expect(changeAdvice(10, 12), startsWith('Too short'));
    expect(changeAdvice(-3, null), contains('Tell the crew'));
    const night = Trip('AAL1', '2026-12-29', '22:00', '11:15', 'KJFK', 'LFPG');
    expect(arrival(night)!.toUtc(), DateTime.utc(2026, 12, 30, 10, 15));
  });

  test('a late plane: only a real delay is worth a warning', () {
    final dep = DateTime(2026, 12, 29, 12);
    expect(lateBy(dep, DateTime(2026, 12, 29, 11)), isNull);
    expect(lateBy(dep, DateTime(2026, 12, 29, 11, 25)), isNull);
    expect(lateBy(dep, DateTime(2026, 12, 29, 12, 2))!.inMinutes, 50);
    expect(lateBy(dep, DateTime(2026, 12, 29, 11, 25), large: true)!.inMinutes, 45);
  });

  test('on board: the way, the land below and the right window', () {
    final a = offline.airport('LHR')!, b = offline.airport('BEY')!;
    final start = alongRoute(a, b, Duration.zero), end = alongRoute(a, b, const Duration(hours: 9));
    expect(distanceKm(start.at, a.at), lessThan(1));
    expect(distanceKm(end.at, b.at), lessThan(1));
    final mid = alongRoute(a, b, airTime(distanceKm(a.at, b.at)) ~/ 2);
    expect(distanceKm(mid.at, a.at), closeTo(distanceKm(mid.at, b.at), 60));
    expect(belowText(offline.airport('CDG')!.at), contains('France'));
    expect(belowText(const LatLon(-40, -120)), 'Over the sea or empty land');
    // South of Paris and flying east, the Eiffel Tower is on the left.
    final l = outside(const Here(LatLon(48.5, 2.29), track: 90));
    expect(l.firstWhere((e) => e.name == 'Eiffel Tower').side, Side.left);
    final r = outside(const Here(LatLon(48.5, 2.29), track: 270));
    expect(r.firstWhere((e) => e.name == 'Eiffel Tower').side, Side.right);
  });

  test('the plane of somebody else: live, then carried on along the way', () {
    final a = offline.airport('CDG')!, b = offline.airport('BEY')!, now = DateTime(2026, 12, 28, 12);
    final p = Aircraft('x')..lat = 45..lon = 15..altFt = 36000..speedKt = 480..track = 120..seen = now.subtract(const Duration(seconds: 5));
    final r = FlightRoute(a, b);
    expect(hereOf(p, r, now).measured, isTrue);
    p.seen = now.subtract(const Duration(minutes: 30));
    final h = hereOf(p, r, now);
    expect(h.measured, isFalse);
    expect(distanceKm(h.at, const LatLon(45, 15)), closeTo(480 * 1.852 / 2, 8));
    expect(distanceKm(h.at, b.at), lessThan(distanceKm(p.at, b.at)));
    // It never flies on beyond its destination.
    p.seen = now.subtract(const Duration(hours: 9));
    expect(hereOf(p, r, now).at.lat, closeTo(b.lat, .01));
    expect(seatSide('14A'), Side.left);
    expect(seatSide('14K'), Side.right);
    expect(seatSide('14C'), isNull);
    expect(seatSide('14D', planFor('A21N', 'MEA202')), Side.right);
  });

  test('every airport leads to its own page and to a board', () async {
    final m = await Boards.sites();
    for (final e in m.entries) {
      expect(offline.airport('${e.key}'), isNotNull);
      expect(Uri.parse('${e.value}').host, isNotEmpty);
    }
    expect('${m['OLBA']}', contains('beirutairport'));
    expect(Boards.board(offline.airport('BEY')!, true), endsWith('/departures/BEY'));
  });

  test('special planes say why', () {
    Aircraft plane(String type, {String cs = '', String reg = '', bool mil = false, String sq = ''}) =>
        Aircraft('x')..type = type..callsign = cs..reg = reg..military = mil..squawk = sq;
    expect(specialOf(plane('A388', cs: 'UAE1'))!.$1, Special.giant);
    expect(specialOf(plane('DC3'))!.$1, Special.old);
    expect(specialOf(plane('A3ST', cs: 'BGA1'))!.$1, Special.rare);
    expect(specialOf(plane('B789', reg: 'VH-ZND'))!.$1, Special.paint);
    expect(specialOf(plane('C17', cs: 'RCH4', mil: true))!.$1, Special.military);
    expect(specialOf(plane('B752', cs: 'AF2', mil: true))!.$1, Special.state);
    expect(specialOf(plane('A320', sq: '7700'))!.$1, Special.emergency);
    expect(specialOf(plane('A320', cs: 'SAMBA1')), isNull);
    expect(specialOf(plane('A320', cs: 'AFR22')), isNull);
  });

  test('facts: every picture on the map and every step has its words, in every language', () async {
    for (final l in languages.keys) {
      final f = await Facts.of(l);
      for (final s in world.landmarks) {
        expect(f.landmark(s.land).$2, isNotEmpty);
      }
      for (final s in world.emblems) {
        expect(f.emblem(s.emblem), isNotEmpty);
        expect(spotName(s, f), isNotEmpty, reason: '$l ${s.name}');
        expect(world.codeOf(s.name), isNotEmpty, reason: s.name);
      }
      for (final s in world.wildlife) {
        expect(f.animal(world.iconName(s.icon)), isNotEmpty);
        expect(spotName(s, f), isNotEmpty);
      }
      for (final w in ['pack', 'night', 'pass', 'home', 'port', 'desk', 'board', 'close', 'late', 'off', 'up', 'change', 'land', 'bags']) {
        expect(f.way(w).length, 2, reason: '$l $w');
        expect(f.wayPrayer(w), isNotEmpty);
        for (final x in f.way(w)) {
          expect([x.line, x.ref, x.verse, x.thought].every((s) => s.length > 5), isTrue, reason: '$l $w ${x.ref}');
        }
      }
      expect(f.prayer('for'), contains('{0}'));
      expect(f.plane('A21N'), isNotEmpty);
      expect(f.plane('B38M'), isNotEmpty);
      expect(f.airline('MEA202'), isNotEmpty);
      expect(f.cool.length, 20);
      expect(f.cool.every((c) => c.$1.isNotEmpty && c.$2.isNotEmpty), isTrue);
    }
    // The facts name what the picture shows.
    final en = await Facts.of('en');
    expect(en.emblem(world.emblems.firstWhere((s) => s.name == 'Syria').emblem), contains('Damask rose'));
    expect(en.emblem(world.emblems.firstWhere((s) => s.name == 'Czech Republic').emblem), contains('Czech'));
    expect(en.landmark(world.landmarks.firstWhere((s) => s.name == 'Prague Castle').land).$2, contains('castle'));
  });

  test('Pascha, and a church on the Sunday of a trip', () {
    expect([for (final y in [2024, 2025, 2026, 2027]) pascha(y)],
        [DateTime(2024, 5, 5), DateTime(2025, 4, 20), DateTime(2026, 4, 12), DateTime(2027, 5, 2)]);
    final was = store.trips;
    store.trips = const [Trip('MEA202', '2027-04-29', '13:45', '20:35', 'EGLL', 'OLBA')];
    expect(churchText(store.trips), contains('Pascha'));
    store.trips = const [
      Trip('MEA202', '2027-02-08', '13:45', '20:35', 'EGLL', 'OLBA'), Trip('MEA201', '2027-02-10', '08:00', '', 'OLBA', 'EGLL')
    ];
    expect(churchText([store.trips.first]), isEmpty);
    store.trips = was;
  });

  testWidgets('two fingers zoom a map, also inside a page that scrolls', (t) async {
    store.theme = 'dark';
    final cam = MapCamera(const LatLon(45, 10), 5), list = ScrollController();
    var opened = 0;
    await t.pumpWidget(MaterialApp(
        home: ListView(controller: list, children: [
      SizedBox(height: 300, child: MapView(cam, onlySelected: true, onEmpty: () => opened++)),
      const SizedBox(height: 2000),
    ])));
    final a = await t.startGesture(const Offset(300, 150));
    final b = await t.startGesture(const Offset(400, 150));
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(-10, -6));
      await b.moveBy(const Offset(10, 6));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(cam.zoom, closeTo(6.06, .03));
    expect(list.offset, 0);
    await a.up();
    await b.up();
    await t.pump(const Duration(milliseconds: 500));
    expect(opened, 0);
    await t.tapAt(const Offset(500, 200));
    await t.pump(const Duration(milliseconds: 500));
    expect(opened, 1);
  });

  test('history: finished flights move over, stay after a restart, and are not synced', () async {
    final d = Directory.systemTemp.createTempSync('past');
    final s = Store(testDir: d);
    await s.start();
    const old = Trip('MEA201', '2026-01-04', '08:00', '11:00', 'OLBA', 'EGLL');
    const next = Trip('MEA202', '2099-01-04', '13:00', '20:00', 'EGLL', 'OLBA', gate: 'B36');
    s.change(() => s.trips = [old, next]);
    s.archive((t) => t.day.compareTo('2026-06-01') < 0);
    expect(s.trips.single.key, next.key);
    expect(s.past.single.key, old.key);
    expect(s.syncDoc().keys.where((k) => k.startsWith('t:')).single, 't:${next.key}');
    s.setTrip(next.withGates(gate: 'C1'));
    s.change(() => s.past.add(const Trip('', '1999-05-01', '', '', 'LFPG', 'KJFK')));
    await s.save();
    final again = Store(testDir: d);
    await again.start();
    expect(again.trips.single.gate, 'C1');
    expect(again.past.length, 2);
    final f = Flown.of(again.past);
    expect((f.flights, f.airports.length, f.countries.length), (2, 4, 4));
    expect(f.km, closeTo(3470 + 5830, 120));
    // Entries of a newer version of the app survive, and another device that
    // tidied up first does not cost this one its history.
    s.change(() => s.trips.add(const Trip('AFR1', '2026-02-02', '08:00', '', 'LFPG', 'KJFK')));
    s.takeSync({'x:new': 1}, {'x:new': 1});
    expect(s.syncDoc()['x:new'], 1);
    expect([for (final t in s.past) t.callsign], contains('AFR1'));
  });

  test('the plane networks are never asked more than they allow', () {
    final lol = PlaneNetwork('adsb.lol', (a, b, c) => '', (a, b) => ''), fi = PlaneNetwork('adsb.fi', (a, b, c) => '', (a, b) => '');
    var now = DateTime.now();
    var quick = 0, slow = 0;
    for (var i = 0; i < 40; i++) {
      now = now.add(const Duration(milliseconds: 250));
      if (lol.may(now, urgent: true)) { lol.spend(now); quick++; }
      if (fi.may(now, urgent: true)) { fi.spend(now); slow++; }
    }
    expect(quick, inInclusiveRange(11, 13));
    expect(slow, inInclusiveRange(8, 10));
    expect(lol.may(now.add(const Duration(seconds: 20)), urgent: false), isFalse);
    expect(lol.may(now.add(const Duration(seconds: 20)), urgent: true), isTrue);
    lol.failed(TooMany(30));
    expect(lol.may(DateTime.now().add(const Duration(seconds: 28)), urgent: true), isFalse);
    expect(lol.may(DateTime.now().add(const Duration(seconds: 36)), urgent: true), isTrue);
  });

  test('one version number everywhere', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
    expect(File('flatpak/today.knowingjesus.SafeTravels.metainfo.xml').readAsStringSync(),
        contains('<releases><release version="$appVersion"'));
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      expect(f.readAsStringSync().contains(RegExp(r'SafeTravels/\d')), isFalse, reason: f.path);
    }
  });

  final buying = DateTime(2026, 12, 23);
  final codes = jsonDecode(File('test/tickets/codes.json').readAsStringSync()) as Map;

  test('boarding pass: one flight, two flights, and nonsense', () {
    final a = readPass(codes['one'], buying).single;
    expect((a.callsign, a.day, a.from, a.to, a.seat, a.dep), ('MEA202', '2026-12-28', 'EGLL', 'OLBA', '14A', ''));
    final b = readPass(codes['two'], buying);
    expect([for (final t in b) '${t.callsign} ${t.from} ${t.to} ${t.seat}'], ['BAW304 EGLL LFPG 7C', 'MEA210 LFPG OLBA 22F']);
    expect(readPass('https://example.org/a-link-that-is-long-enough-to-look-like-something-else', buying), isEmpty);
    expect(readPass('M1', buying), isEmpty);
    expect(readPass('${codes['one']}'.substring(0, 58), buying).length, 1);
    // Bought in December for January, and in January for the leap day.
    expect(dayKey(passDay(5, buying)!), '2027-01-05');
    expect(dayKey(passDay(60, DateTime(2028, 1, 10))!), '2028-02-29');
    expect(passDay(0, buying), isNull);
    expect(jsonEncode(b.first.toJson()), isNot(contains('HADDAD')));
    expect(b.first.ref, 'ABC123');
  });

  test('ticket text: several ways to write it', () {
    String one(String s) => [for (final t in readTicketText(s, buying)) '${t.callsign} ${t.day} ${t.from}-${t.to} ${t.dep}-${t.arr}'].join('; ');
    expect(one('Flight ME 202 28 Dec 2026 London LHR to Beirut BEY Boarding 13:00 Departure 13:45 Arrival 20:35'),
        'MEA202 2026-12-28 EGLL-OLBA 13:45-20:35');
    expect(one('Vol ME0202 du 28 décembre 2026, Londres LHR 13h45 - Beyrouth BEY 20h35'),
        'MEA202 2026-12-28 EGLL-OLBA 13:45-20:35');
    expect(one('ME202 | LHR-BEY | 2026-12-28 | 1:45 PM | 8:35 PM'), 'MEA202 2026-12-28 EGLL-OLBA 13:45-20:35');
    expect(one('Thank you for your order of 12 Dec 2026. AT 20 euros, ON 14 items. Call us at 15:00.'), '');
    expect(one(''), '');
  });

  test('a holiday booking: only cities, an unknown number, and a night flight back', () {
    String one(String s) => [for (final t in readTicketText(s, buying)) '${t.callsign} ${t.day} ${t.from}-${t.to} ${t.dep}-${t.arr}'].join('; ');
    // As a travel agency prints it; the people and numbers are made up.
    const page = 'NOTIFICATION OF REQUEST BOOKING 1234567-8 12-SEP-2015 ANNA KHOURY 1 EXAMPLE MONTREAL, QC, Canada '
        '26SEP2015 - 3OCT2015 VARADERO PACKAGE 1-2 ADT DBL price per person 400.00 CAD 800.00 CAD Itinerary / Itinéraire VARADERO PACKAGE '
        '26-SEP-2015-\n26-SEP-2015\n1-2 AC1820 Flight from Montreal to Varadero, ECONOMY CLASS, Dep: 16:05, Arr: 19:55\n'
        '26-SEP-2015-\n3-OCT-2015\n1-2 Some Hotel, Standard Oceanview - AI SUPERSAVER BW:Feb 28/15 - onward TW May 01/15 - Oct 31/15 '
        'Cuba Departure Tax Not Included .\n3-OCT-2015-\n4-OCT-2015\n1-2 AC1819 Flight from Varadero to Montreal, ECONOMY CLASS, Dep: 20:55, Arr: 00:35';
    expect(one(page), 'ACA1820 2015-09-26 CYUL-MUVR 16:05-19:55; ACA1819 2015-10-03 MUVR-CYUL 20:55-00:35');
    // And when neither number is known.
    expect(one(page.replaceAll('AC1820', 'AC9871').replaceAll('AC1819', 'AC9872')),
        'ACA9871 2015-09-26 CYUL-MUVR 16:05-19:55; ACA9872 2015-10-03 MUVR-CYUL 20:55-00:35');
    expect(one('Vol AC 9873 de Montréal à Paris, 3 mai 2027, 21:10 - 10:30'), 'ACA9873 2027-05-03 CYUL-LFPG 21:10-10:30');
    // An electronic ticket as airlines print it, with made-up people.
    const receipt = 'KHOURY/ANNA MRS 17JUL GVA IST\n"Some Voyages Sa " to: OFFICE 06.07.2012 10:10\nELECTRONIC TICKET\nPASSENGER ITINERARY RECEIPT\n'
        'SOME VOYAGES SA DATE: 06 JUL 2012\nROUTE DE EXEMPLE 150 AGENT: 1906\nCASE POSTALE 2100 NAME: KHOURY/ANNA MRS\n1211 GENEVA 2\nIATA : 812 46793\n'
        'ISSUING AIRLINE : TURKISH AIRLINES\nTICKET NUMBER : ETKT 235 1234567890\nBOOKING REF : AMADEUS: 45ABCD, AIRLINE: TK/SCABCQ\n'
        'FROM /TO FLIGHT CL DATE DEP FARE BASIS NVB\nNVA BAG ST\nGENEVA TK 1920 B 17JUL 1830 BNOW/FC12\n30K OK\nTERMINAL:M\nISTANBUL ARRIVAL TIME: 2235\n'
        'TERMINAL:I\nISTANBUL TK 828 B 18JUL 0040 BNOW/FC12\n30K OK\nTERMINAL:I\nBEIRUT ARRIVAL TIME: 0225\nAT CHECK-IN, PLEASE SHOW A PICTURE IDENTIFICATION\n'
        'FARE CALCULATION :GVA TK X/IST TK BEY M/IT END\nTAX : CHF 93.00YR 21.35CH\n6.50TR\nTOTAL : CHF IT IT';
    expect(one(receipt), 'THY1920 2012-07-17 LSGG-LTBA 18:30-22:35; THY828 2012-07-18 LTBA-OLBA 00:40-02:25');
    expect({for (final t in readTicketText(receipt, buying)) t.ref}, {'SCABCQ'});
    expect(readNames(const [], receipt), ['Anna Khoury']);
    expect(readNames(const [], receipt.replaceAll('KHOURY/ANNA MRS', '')), isEmpty);
    // The same two flights today, one with an unknown number and a time that looks like a year.
    expect(one(receipt.replaceAll('2012', '2026').replaceAll('JUL 1830', 'JUL 2030').replaceAll('TK 828', 'TK 9828')),
        'THY1920 2026-07-17 LSGG-LTFM 20:30-22:35; THY9828 2026-07-18 LTFM-OLBA 00:40-02:25');
    expect(readNames(const [], 'Passengers / Passagers\n001 KHOURY / ANNA / MRS 002 HADDAD / GEORGE / MR\nPurchase Details'), ['Anna Khoury', 'George Haddad']);
    expect(readNames(const [], 'Passenger\nCASE POSTALE 2100\nStation Road 15\nAnna Khoury'), ['Anna Khoury']);
    // A booking site: a list of people, headings in capitals, and only "Sat" for the second flight.
    const site = 'YOUR RESERVATION HAS BEEN BOOKED SUCCESSFULLY! Print\nQatar Airways Record Locator: 6ABCVW\nBooking Reference Number:\n001-002-003\n'
        'Date of transaction: May 31, 2015\nQatar Airways Baggage Policy\nINTINERARY\nTraveller(s)\nAnna Khoury (DOB - 01/21/1980)\nRosa Maria Haddad (DOB - 07/30/1950)\n'
        'IMPORTANT INFORMATION\nIt is required for each passenger to bring their itinerary and passport or government issued photo ID for airport check-in and\nsecurity.\n'
        'SEATING PREFERENCES\nPAYMENT & BILLING INFORMATION\nAnna Khoury Rosa Maria Haddad\nYUL ▻▻ DOH Any Any\nDOH ▻▻ BEY Any Any\n'
        'Departure: Fri, Jul 31, 2015 · 1 Stop Total flight time: 19h 20m\nQatar Airways\nFlight 764\n'
        'Take-Off Fri 9:50pm YUL Montreal, Canada 12 h 5 m Landing Sat 4:55pm DOH Doha, Qatar\n· Economy · Boeing 777-300ER\nLayover - 3h 40m\nQatar Airways\nFlight 418\n'
        'Take-Off Sat 8:35pm DOH Doha, Qatar 3 h 35 m Landing Sun 12:10am BEY Beirut, Lebanon\n· Economy · Airbus A320-100/200\nCard Number Card Type Exp. Date\n'
        'Visa - ************0000 visa November (11) - 2017\n1 of 2 2015-05-31, 23:44\nORIGINAL INVOICE INFORMATION\nInsurance - Trip Cancellation [ NO ]\n2 of 2 2015-05-31, 23:44';
    expect(one(site), 'QTR764 2015-07-31 CYUL-OTHH 21:50-16:55; QTR418 2015-08-01 OTHH-OLBA 20:35-00:10');
    expect({for (final t in readTicketText(site, buying)) t.ref}, {'6ABCVW'});
    expect(readNames(const [], site), ['Anna Khoury', 'Rosa Maria Haddad']);
    expect(readNames(const [], 'Traveller(s)\nSEATING PREFERENCES\nSpecial Assistance\nImportant Information'), isEmpty);
    expect(readNames(const [], 'PASSENGERS\nANNA KHOURY\nGEORGE HADDAD\nSEATING PREFERENCES'), ['Anna Khoury', 'George Haddad']);
    // Words that are no cities make no flight.
    expect(one('AC 9874 from Monday to Friday, 3 May 2027'), '');
  });

  test('tickets in the forms of many airlines and agencies', () {
    final l = File('test/tickets/forms.txt').readAsStringSync().split('\n#### ').skip(1).toList();
    expect(l.length, 40);
    for (final part in l) {
      final i = part.indexOf('\n'), j = part.indexOf('\n==>\n'), s = part.substring(i + 1, j);
      expect([
        for (final t in readTicketText(s, DateTime(2026, 12, 26))) '${t.callsign} ${t.day} ${t.from}-${t.to} ${t.dep}-${t.arr} ${t.ref}'.trim(),
        'names: ${readNames(const [], s).join(', ')}'.trim(),
      ].join('\n'), part.substring(j + 5).trim(), reason: part.substring(0, i));
    }
  });

  test('tickets as files: PDF, photo, screenshot, wallet and email', () async {
    Future<List<String>> read(String f) async => [
          for (final t in await readTicketFile(File('test/tickets/$f').readAsBytesSync(), now: buying))
            '${t.callsign} ${t.day} ${t.from}-${t.to} ${t.dep}-${t.arr} ${t.seat}'
        ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
    expect(await read('pass.pdf'), ['MEA202 2026-12-28 EGLL-OLBA 13:45-20:35 14A']);
    // Four pages as a booking site makes them, without any barcode.
    expect(await read('expedia.pdf'), ['BAW304 2026-12-28 EGLL-LFPG 08:00-10:20 ', 'MEA210 2026-12-28 LFPG-OLBA 12:05-17:30 ']);
    expect([for (final t in await readTicketFile(File('test/tickets/expedia.pdf').readAsBytesSync(), now: buying)) t.ref], ['K7XQ2M', 'ZP4R8T']);
    expect(await read('booking.pdf'), ['BAW304 2026-12-28 EGLL-LFPG 08:00-10:20 ', 'MEA210 2026-12-28 LFPG-OLBA 12:05-17:30 ']);
    expect(await read('wallet.pkpass'), ['MEA202 2026-12-28 EGLL-OLBA 13:45- 14A']);
    expect(await read('screenshot.png'), ['MEA202 2026-12-28 EGLL-OLBA - 14A']);
    expect(await read('photo.jpg'), ['BAW304 2026-12-28 EGLL-LFPG - 7C', 'MEA210 2026-12-28 LFPG-OLBA - 22F']);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('phases of a journey, and which one comes first', () {
    const t = Trip('MEA202', '2026-12-28', '13:45', '20:35', 'EGLL', 'OLBA');
    DateTime at(int d, int h, [int m = 0]) => DateTime.utc(2026, 12, d, h, m);
    expect(phaseOf(t, at(20, 12)), Phase.before);
    expect(phaseOf(t, at(27, 20)), Phase.soon);
    expect(phaseOf(t, at(28, 11)), Phase.airport);
    expect(phaseOf(t, at(28, 16)), Phase.air);
    expect(phaseOf(t, at(28, 19)), Phase.arrived);
    expect(phaseOf(t, at(29, 5)), Phase.over);
    final s = store.trips;
    addTearDown(() => store.trips = s);
    const mum = Trip('BAW304', '2026-12-27', '08:00', '10:20', 'EGLL', 'LFPG', who: 'Mum');
    store.trips = [mum, t];
    expect(nextTrip(at(20, 12))!.key, t.key);
    expect(nextTrip(at(27, 9))!.key, mum.key);
  });

  test('timeline of a whole journey runs in order', () {
    const a = Trip('BAW304', '2026-12-28', '08:00', '10:20', 'EGLL', 'LFPG', home: 40);
    const b = Trip('MEA210', '2026-12-28', '12:05', '17:30', 'LFPG', 'OLBA', seat: '22F');
    final s = store.trips;
    addTearDown(() => store.trips = s);
    store.trips = const [b, a];
    expect([for (final t in journeyOf(b)) t.key], [a.key, b.key]);
    final m = momentsOf(journeyOf(a), DateTime.utc(2026, 12, 27));
    for (var i = 1; i < m.length; i++) {
      expect(m[i].at.isBefore(m[i - 1].at), isFalse, reason: m[i].title);
    }
    expect(m.first.title, 'Leave home');
    expect(m.first.at.toUtc(), DateTime.utc(2026, 12, 28, 4));
    expect([for (final x in m) x.title], containsAll(['Change planes', 'ME 210 leaves Paris', 'Arrive in Beirut']));
  });

  test('passport stamps', () {
    const l = [
      Trip('', '2019-09-02', '', '', 'EGLL', 'LGAV'), Trip('', '2019-09-12', '', '', 'LGAV', 'EGLL'),
      Trip('', '2024-05-02', '', '', 'EGLL', 'LGTS'), Trip('', '2020-01-02', '', '', 'EGLL', 'OLBA', who: 'Dad'),
    ];
    final s = stampsOf(l.where((t) => t.who.isEmpty));
    expect([for (final x in s) '${x.country} ${x.airport} ${x.times}'], ['GR ATH 2', 'GB LHR 1']);
  });

  test('holy places and journeys', () {
    expect(pilgrim.places.length, greaterThan(120));
    expect(pilgrim.ways.length, 8);
    expect(pilgrim.near(offline.airport('SKG')!.at, 120).map((x) => x.$1.name), contains('Mount Athos'));
    expect({for (var d = 0; d < 60; d++) pilgrim.ofDay(DateTime(2026, 1, 1 + d)).name}.length, 60);
    for (final h in pilgrim.places) {
      expect(Holy.kinds.containsKey(h.kind), isTrue);
    }
  });

  test('how complete an airport map is', () async {
    Future<int> n(String c) async => mapLevel(offline.airport(c)!, await world.readMap(c)).$1;
    expect(await n('LFPG'), 3);
    expect(mapLevel(offline.airport('LFPG')!, null).$1, 0);
  });

  test('day and night', () {
    // Midsummer noon in Greenwich: the sun is over the tropic, near longitude 0.
    final s = sunAt(DateTime.utc(2026, 6, 21, 12));
    expect(s.lat, closeTo(23.4, .2));
    expect(s.lon, closeTo(0, 1.5));
    expect(sunHeight(const LatLon(45.5, -73.6), DateTime.utc(2026, 12, 22, 17)), greaterThan(15));
    expect(sunHeight(const LatLon(45.5, -73.6), DateTime.utc(2026, 12, 22, 4)), lessThan(-20));
  });

  test('flights between two cities', () {
    final l = offline.routes.between('EGLL', 'OLBA');
    expect(l.any((c) => c.startsWith('MEA')), isTrue);
    expect(l.any((c) => c.startsWith('RYR')), isFalse);
    for (final c in l.take(20)) {
      final s = offline.routes.find(c);
      expect(s.indexOf('OLBA'), greaterThan(-1), reason: c);
    }
  });

  test('ticket times', () {
    final bey = offline.airport('BEY')!;
    final at = airportMoment(bey, '2026-12-29', '20:35')!;
    expect(at.toUtc(), DateTime.utc(2026, 12, 29, 18, 35));
    expect(lateText(bey, '20:35', at.add(const Duration(minutes: 22))), startsWith('About 30 min late'));
    expect(lateText(bey, '20:35', at.subtract(const Duration(minutes: 28))), startsWith('About 20 min early'));
    expect(lateText(bey, '20:35', at.subtract(const Duration(minutes: 7))), startsWith('About on time'));
    // Just after midnight still belongs to the evening before.
    expect(ticketTime(bey, '23:50', airportMoment(bey, '2026-12-30', '00:20')!)!.day, 29);
  });

  test('a coming flight: saved, watched on its day, its plane guessed only away from home', () {
    const t = Trip('MEA202', '2026-12-29', '13:45', '20:35', 'EGLL', 'OLBA', who: 'Mum');
    expect(Trip.fromJson(t.toJson())!.toJson(), t.toJson());
    final d = departure(t)!;
    expect(d.toUtc(), DateTime.utc(2026, 12, 29, 13, 45));
    expect(activeTrip(t, d.subtract(const Duration(hours: 7))), isFalse);
    expect(activeTrip(t, d.subtract(const Duration(hours: 5))), isTrue);
    final inbound = inboundFor(t);
    expect(inbound, isNotEmpty);
    expect(inbound.every((c) => c.startsWith('MEA')), isTrue);
    const home = Trip('MEA201', '2026-12-29', '08:00', '', 'OLBA', 'EGLL');
    expect(inboundFor(home), isEmpty);
  });

  test('timeline runs in order and says what was seen', () {
    final a = live.ingest(body).first;
    final r = FlightRoute(offline.airport('ATH')!, offline.airport('LHR')!);
    final now = DateTime.now();
    var s = timeline(r, a, a.at, now);
    expect(s.map((e) => e.label).last, 'Lands');
    for (var i = 1; i < s.length; i++) {
      expect(s[i].at.isBefore(s[i - 1].at), isFalse);
    }
    expect(s[1].seen, isFalse);
    a.tookOff = now.subtract(const Duration(minutes: 95));
    s = timeline(r, a, a.at, now);
    expect(s[1].seen, isTrue);
    expect(s[1].time, isNot(contains('about')));
    expect(shareText(a), isNot(contains('Mum')));
    expect(shareText(a, who: 'Mum'), startsWith('Mum is on'));
  });

  test('aircraft to point out', () {
    final a = Aircraft('x')..type = 'A388';
    expect(Watcher.spotMatch('A388', a), isTrue);
    expect(Watcher.spotMatch('B74', a), isFalse);
    a.squawk = '7700';
    expect(Watcher.spotMatch('emergency', a), isTrue);
  });

  testWidgets('one-handed zoom: tap, touch again and slide', (t) async {
    store.theme = 'dark';
    final cam = MapCamera(const LatLon(45, 10), 6);
    var taps = 0;
    await t.pumpWidget(MaterialApp(home: MapView(cam, onlySelected: true, onEmpty: () => taps++)));
    const at = Offset(300, 300);
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 60));
    final g = await t.startGesture(at);
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 70));
    expect(cam.zoom, closeTo(7, .02));
    await g.moveBy(const Offset(0, -220));
    expect(cam.zoom, closeTo(5, .02));
    await g.up();
    await t.pump(const Duration(milliseconds: 500));
    expect(taps, 1);
    // A normal drag still moves the map and leaves the zoom alone.
    final z = cam.zoom, before = cam.mid;
    await t.dragFrom(at, const Offset(90, 0));
    expect(cam.zoom, closeTo(z, .001));
    expect(cam.mid.dx, isNot(closeTo(before.dx, 1e-6)));
    await t.pump(const Duration(seconds: 1));
    // Two quick taps zoom in one step.
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(at);
    expect(cam.zoom, closeTo(z + 1, .001));
    await t.pumpWidget(const SizedBox());
  });

  test('weather report', () {
    final w = Weather.parse('[{"icaoId":"LGAV","temp":13,"wdir":10,"wspd":14,'
        '"visib":"6+","altim":1021,"clouds":[{"cover":"CAVOK"}],"rawOb":"LGAV X"}]')!;
    expect(w.windKmh, closeTo(25.9, .1));
    expect(w.sky, 'clear');
    expect(w.visibility, '10 km or more');
    expect(Weather.parse('[{"wdir":"VRB","wspd":3}]')!.windDir, isNull);
  });

  group('private data', () {
    late Directory d;
    setUp(() => d = Directory.systemTemp.createTempSync('st'));
    tearDown(() => d.deleteSync(recursive: true));

    test('is encrypted, survives a restart and a password', () async {
      final s = Store(testDir: d);
      await s.start();
      s.toggle(FavKind.flight, 'AEE602');
      s.fav(FavKind.flight, 'AEE602')!.tags.add('Family');
      await s.save();
      final raw = File('${d.path}/data.json').readAsStringSync();
      expect(raw, isNot(contains('AEE602')));

      final again = Store(testDir: d);
      await again.start();
      expect(again.favs.single.tags, {'Family'});

      await again.setPassword('correct horse');
      final locked = Store(testDir: d);
      await locked.start();
      expect(locked.state, StoreState.locked);
      expect(locked.favs, isEmpty);
      expect(await locked.unlock('wrong one'), isFalse);
      expect(await locked.unlock('correct horse'), isTrue);
      expect(locked.favs.single.id, 'AEE602');
    }, timeout: const Timeout(Duration(minutes: 3)));

      test('a PIN: tied to this device, slower after wrong tries, and locked again', () async {
      final s = Store(testDir: d);
      await s.start();
      s.toggle(FavKind.flight, 'AEE602');
      await s.setPassword('4711', pin: true);
      final a = Store(testDir: d);
      await a.start();
      expect([a.state, a.lockKind], [StoreState.locked, 'pin']);
      for (var i = 0; i < 5; i++) {
        expect(await a.unlock('000$i'), isFalse);
      }
      // Now even the right one has to wait, also after a restart.
      expect(await a.waitLeft(), greaterThan(const Duration(seconds: 20)));
      expect(await a.unlock('4711'), isFalse);
      File('${d.path}/tries.json').deleteSync();
      expect(await a.unlock('4711'), isTrue);
      expect(a.favs.single.id, 'AEE602');
      a.toggle(FavKind.airport, 'CYUL');
      await a.lock();
      expect(a.state, StoreState.locked);
      a.favs = [];
      await a.save();
      expect(await a.unlock('4711'), isTrue);
      expect(a.favs.length, 2);
      // The files alone, without the key of the device, stay closed.
      File('${d.path}/device.key').writeAsBytesSync(List.filled(32, 7));
      final b = Store(testDir: d);
      await b.start();
      expect(await b.unlock('4711'), isFalse);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a damaged file is reported and kept', () async {
      File('${d.path}/data.json').writeAsStringSync('{"broken');
      final s = Store(testDir: d);
      await s.start();
      expect(s.state, StoreState.damaged);
      s.favs.add(Favourite(FavKind.plane, 'X'));
      await s.save();
      expect(File('${d.path}/data.json').readAsStringSync(), '{"broken');
      await s.startFresh();
      expect(d.listSync().where((f) => f.path.contains('data-old')).length, 1);
    });

    test('backup merges and refuses a wrong password', () async {
      final s = Store(testDir: d);
      await s.start();
      s.toggle(FavKind.airport, 'CYUL');
      final b = await s.makeBackup('secret1');
      s.toggle(FavKind.airport, 'CYUL');
      s.toggle(FavKind.plane, 'C-GITS');
      await expectLater(s.mergeBackup(b, 'nope12'), throwsA(isA<WrongPassword>()));
      expect(await s.mergeBackup(b, 'secret1'), 1);
      expect(s.favs.length, 2);
      await s.save();
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('several devices', () {
    // Behaves like the website: it keeps one closed box and its number.
    late Map<String, (String, int, String)> site;
    late List<Map<String, String>> sent;
    Future<(int, Map<String, dynamic>)> web(Map<String, String> f) async {
      sent.add(f);
      Map<String, dynamic> yes(int rev, [String d = '']) =>
          {'success': true, 'data': {'rev': rev, 'data': d}};
      final b = site[f['id']];
      final mine = b != null && b.$1 == f['token'];
      if (f['op'] == 'get') return (200, mine ? yes(b.$2, b.$3) : yes(0));
      if (f['op'] == 'del') {
        site.remove(f['id']);
        return (200, yes(0));
      }
      if ((b?.$2 ?? 0) != int.parse(f['rev']!)) return (409, <String, dynamic>{});
      site[f['id']!] = (f['token']!, (b?.$2 ?? 0) + 1, f['data']!);
      return (200, yes((b?.$2 ?? 0) + 1));
    }

    Future<Syncer> device() async {
      final d = Directory.systemTemp.createTempSync('sy');
      final s = Store(testDir: d);
      addTearDown(() async {
        await s.save();
        d.deleteSync(recursive: true);
      });
      await s.start();
      final y = Syncer(s, ask: web);
      addTearDown(y.turnOff);
      return y;
    }

    setUp(() {
      site = {};
      sent = [];
    });

    test('two devices end up the same, and removals are not undone', () async {
      final a = await device(), b = await device();
      a.store.favs = [Favourite(FavKind.flight, 'MEA202', who: 'Mum', tags: {'Family'}), Favourite(FavKind.airport, 'CYUL')];
      b.store.favs = [Favourite(FavKind.plane, 'C-GITS')];
      await a.turnOn(SyncKey.make(), fresh: true);
      await b.turnOn(SyncKey.read(a.key!.shown.toLowerCase())!, fresh: false);
      expect(b.store.favs.length, 3);
      await a.run();
      Set<String> ids(Syncer s) => {for (final f in s.store.favs) f.id};
      expect(ids(a), {'MEA202', 'CYUL', 'C-GITS'});
      // One removes, the other edits something else at the same time.
      a.store.favs.removeWhere((f) => f.id == 'CYUL');
      b.store.fav(FavKind.flight, 'MEA202')!.arr = '20:35';
      b.store.trips.add(const Trip('MEA201', '2026-12-29', '08:00', '', 'OLBA', 'EGLL'));
      await a.run();
      await b.run();
      await a.run();
      expect(ids(a), {'MEA202', 'C-GITS'});
      expect(ids(b), ids(a));
      expect(a.store.fav(FavKind.flight, 'MEA202')!.arr, '20:35');
      expect(a.store.fav(FavKind.flight, 'MEA202')!.who, 'Mum');
      expect(a.store.trips.single.callsign, 'MEA201');
    });

    test('the website never gets the key or anything readable', () async {
      final a = await device();
      a.store.favs = [Favourite(FavKind.flight, 'MEA202', who: 'Mum')];
      await a.turnOn(SyncKey.make(), fresh: true);
      final all = jsonEncode(sent);
      for (final s in ['MEA202', 'Mum', 'Family', a.key!.raw, a.key!.shown]) {
        expect(all, isNot(contains(s)));
      }
      final p = sent.firstWhere((f) => f['op'] == 'put')['data']!;
      expect(RegExp(r'^[A-Za-z0-9+/=.]+$').hasMatch(p), isTrue);
      await a.store.save();
      // The key is not in a backup, and not readable on the device either.
      final back = await Vault.openBackup(await a.store.makeBackup('secret1'), 'secret1');
      expect(back, isNot(contains(a.key!.raw)));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('past flights, travellers and passports come along too', () async {
      final a = await device(), b = await device();
      a.store.past = [const Trip('MEA202', '2026-01-02', '08:00', '', 'EGLL', 'OLBA', who: 'Anna')];
      a.store.people = [const Traveller('Me', 'me'), const Traveller('Anna', 'wife', number: 'LR1234567', until: '2031-04-30')];
      a.store.visited = {'x1'};
      a.store.packing = ['Icon'];
      a.store.packed = {'Icon'};
      b.store.past = [const Trip('ACA1', '2025-01-02', '08:00', '', 'CYYZ', 'RJTT')];
      await a.turnOn(SyncKey.make(), fresh: true);
      expect(jsonEncode(sent), isNot(contains('LR1234567')));
      await b.turnOn(a.key!, fresh: false);
      await a.run();
      for (final s in [a.store, b.store]) {
        expect({for (final t in s.past) t.callsign}, {'MEA202', 'ACA1'});
        expect(s.people.firstWhere((p) => p.name == 'Anna').number, 'LR1234567');
        expect(s.visited, {'x1'});
        expect(s.packed, {'Icon'});
      }
      // A finished flight moves on both, once; a traveller removed is gone.
      b.store.people.removeWhere((p) => p.name == 'Anna');
      const t = Trip('MEA210', '2026-02-03', '12:05', '17:30', 'LFPG', 'OLBA');
      a.store.trips = [t];
      await a.run();
      await b.run();
      a.store.trips = [];
      a.store.past = [...a.store.past, t];
      await a.run();
      await b.run();
      expect(b.store.trips, isEmpty);
      expect(b.store.past.where((x) => x.callsign == 'MEA210').length, 1);
      expect(a.store.people.any((p) => p.name == 'Anna'), isFalse);
      // An empty new device never empties the others.
      final c = await device();
      await c.turnOn(a.key!, fresh: false);
      await a.run();
      expect(a.store.past.length, 3);
      expect(c.store.past.length, 3);
    });

    test('many years of flights still fit', () async {
      final a = await device(), b = await device();
      a.store.past = [
        for (var i = 0; i < 2000; i++)
          Trip('MEA${100 + i % 800}', '20${10 + i ~/ 365}-0${1 + i % 9}-${10 + i % 19}', '12:05', '17:30', 'LFPG', 'OLBA', who: 'P${i % 5}')
      ];
      await a.turnOn(SyncKey.make(), fresh: true);
      expect(site.values.single.$3.length, lessThan(300000));
      await b.turnOn(a.key!, fresh: false);
      expect(b.store.past.length, {for (final t in a.store.past) t.key}.length);
    });

    test('what an older version only carried along is taken in', () async {
      final a = await device();
      const t = Trip('MEA202', '2026-01-02', '08:00', '', 'EGLL', 'OLBA');
      a.store.syncOther = {'h:${t.key}': t.toJson(), 'z:new': 1};
      a.store.syncKey = SyncKey.make().raw;
      a.store.syncBase = {...a.store.syncOther};
      await a.store.save();
      final s = Store(testDir: a.store.testFolder);
      await s.start();
      expect(s.past.single.callsign, 'MEA202');
      expect(s.syncOther.keys, ['z:new']);
    });

    test('wrong keys, a spoiled copy and a quiet website change nothing', () async {
      final a = await device();
      a.store.favs = [Favourite(FavKind.airport, 'CYUL')];
      expect(SyncKey.read('ST-1234'), isNull);
      await expectLater(a.turnOn(SyncKey.make(), fresh: false), throwsA(isA<SyncProblem>()));
      expect(a.on, isFalse);
      await a.turnOn(SyncKey.make(), fresh: true);
      final id = site.keys.single, b = site[id]!;
      site[id] = (b.$1, b.$2 + 1, 'QUJDREVGR0hJSktM.QUJD.QUJDREVGR0hJSktMTU5PUA==');
      await a.run();
      expect(a.problem, isNotEmpty);
      expect(a.store.favs.single.id, 'CYUL');
      final c = await device();
      c.ask = (_) async => throw const SocketException('off');
      await expectLater(c.turnOn(SyncKey.make(), fresh: true), throwsA(isA<SyncProblem>()));
      expect(c.on, isFalse);
    });

    test('deleting the copy stops every device, and no flight is lost', () async {
      final a = await device(), b = await device();
      a.store.favs = [Favourite(FavKind.airport, 'CYUL')];
      await a.turnOn(SyncKey.make(), fresh: true);
      await b.turnOn(a.key!, fresh: false);
      await a.erase();
      expect(a.on, isFalse);
      await b.run();
      expect(b.on, isFalse);
      expect(b.store.syncEnded, isTrue);
      expect(site, isEmpty);
      expect(b.store.favs.single.id, 'CYUL');
    });

    test('saving at the same moment loses nothing', () async {
      final a = await device(), b = await device();
      await a.turnOn(SyncKey.make(), fresh: true);
      await b.turnOn(a.key!, fresh: false);
      a.store.favs.add(Favourite(FavKind.airport, 'CYUL'));
      b.store.favs.add(Favourite(FavKind.airport, 'OLBA'));
      await Future.wait([a.run(), b.run()]);
      await a.run();
      await b.run();
      expect({for (final f in a.store.favs) f.id}, {'CYUL', 'OLBA'});
      expect({for (final f in b.store.favs) f.id}, {'CYUL', 'OLBA'});
    });
  });

  test('out-and-back flights: the leg follows the direction of travel', () {
    final doh = offline.airport('DOH')!, jed = offline.airport('JED')!;
    final mid = unproject(greatCircle(doh.at, jed.at)[24]);
    final stops = [doh, jed, doh];
    expect(pickLeg(stops, mid, bearing(mid, jed.at))!.to.iata, 'JED');
    expect(pickLeg(stops, mid, bearing(mid, doh.at))!.to.iata, 'DOH');
    // Heading the other way on a one-way route is shown as uncertain.
    expect(pickLeg([doh, jed], mid, bearing(mid, doh.at))!.sure, isFalse);
    expect(pickLeg([doh, jed], mid, bearing(mid, jed.at))!.sure, isTrue);
  });

  test('every airport has a clock that exists', () {
    tzdata.initializeTimeZones();
    for (final a in offline.airports) {
      expect(zoneTime(a, DateTime(2026, 7, 1)), isNotNull, reason: '${a.icao} ${a.tz}');
    }
    final t = DateTime.utc(2026, 7, 1, 12);
    expect(zoneTime(offline.airport('DOH')!, t)!.hour, 15);
    expect(zoneTime(offline.airport('LHR')!, t)!.hour, 13);
    expect(zoneTime(offline.airport('LHR')!, DateTime.utc(2026, 12, 1, 12))!.hour, 12);
  });

  test('landing times are an honest range', () {
    final a = live.ingest(body).first;
    final r = FlightRoute(offline.airport('ATH')!, offline.airport('LHR')!);
    final now = DateTime(2026, 7, 1, 12, 2), l = r.landing(a, a.at, now)!;
    expect(l.$2.difference(l.$1).inMinutes, inInclusiveRange(10, 20));
    expect(l.$1.minute % 5, 0);
    final mid = now.add(r.timeLeft(a, a.at)!);
    expect(mid.isAfter(l.$1) && mid.isBefore(l.$2), isTrue);
    expect(leaveHomeAt(DateTime(2026, 1, 1, 19, 20), 40, 60), DateTime(2026, 1, 1, 19, 0));
  });

  test('updates: only a higher number counts', () {
    expect(Updater.newer('0.2.1', '0.2.0'), isTrue);
    expect(Updater.newer('0.10.0', '0.9.9'), isTrue);
    expect(Updater.newer('0.2.0', '0.2.0'), isFalse);
    expect(Updater.newer('0.1.9', '0.2.0'), isFalse);
  });

  test('a landing needs two signals, and a lost signal is never a landing', () {
    store = Store(testDir: Directory.systemTemp);
    final w = Watcher(), f = Favourite(FavKind.plane, 'SX-NEB', alert: true, who: 'Mum');
    final a = Aircraft('x1');
    void at(bool ground, int s) {
      a.onGround = ground;
      a.seen = DateTime.now().add(Duration(seconds: s));
      w.take(f, a);
    }

    at(false, 0);
    at(true, 10);
    w.take(f, a);
    at(false, 20);
    w.take(f, null);
    expect(w.said, isEmpty);
    at(true, 30);
    at(true, 40);
    at(true, 50);
    expect(w.said, ['Mum has landed']);
    final again = Favourite.fromJson(f.toJson())!;
    expect((again.who, again.drive, again.wait), ('Mum', null, 45));
  });

  test('booking sites: airline names, a reference and several pages', () {
    String one(String s) => [for (final t in readTicketText(s, buying)) '${t.callsign} ${t.day} ${t.from}-${t.to} ${t.dep}-${t.arr} ${t.ref}'].join('; ');
    // The order in which Expedia prints a trip.
    const expedia = 'Trip to Beirut Expedia itinerary: 72700000000000 Flight to London Dec 28, 2026 Air France '
        'Confirmation: K7XQ2M London to Paris 8:00 a.m. Departs Mon, Dec 28 London, England, United Kingdom (LHR-Heathrow) '
        '10:20 a.m. Arrives Mon, Dec 28 Paris, France (CDG-Roissy-Charles de Gaulle) Terminal 2E 1h 20m duration Air France 1681 Economy / Coach (Q) '
        'Paris to Beirut 12:05 p.m. Departs Mon, Dec 28 Paris, France (CDG-Roissy-Charles de Gaulle) '
        '5:30 p.m. Arrives Mon, Dec 28 Beirut, Lebanon (BEY-Rafic Hariri Intl.) 4h 25m duration Middle East Airlines 210 Economy '
        'Traveller info Ticket # 0570000000000 Taxes and fees CA \$165.16 Groß Gerau ﬁne print';
    expect(one(expedia), 'AFR1681 2026-12-28 EGLL-LFPG 08:00-10:20 K7XQ2M; MEA210 2026-12-28 LFPG-OLBA 12:05-17:30 K7XQ2M');
  });

  test('every page of the app speaks the language that was chosen', () async {
    await loadLanguages();
    useLanguage('de');
    expect(tr('Trips'), 'Reisen');
    expect(tr('{0} to {1}', ['A', 'B']), 'A nach B');
    expect(tripWhen(const Trip('', '2026-12-28', '08:00', '', 'EGLL', 'LFPG')), 'Mo. 28 Dez., 08:00');
    expect([for (final p in tabPages.values) p.$4], contains('Trips'));
    useLanguage('en');
    expect(tr('Trips'), 'Trips');
  });

  test('doubles and flights that cannot both be true', () {
    const a = Trip('MEA202', '2025-09-05', '13:45', '20:35', 'EGLL', 'OLBA', seat: '14A');
    // The same flight: once more, without a number, or under another airline.
    expect(clashOf(a, a), Clash.same);
    expect(clashOf(a, const Trip('', '2025-09-05', '', '', 'EGLL', 'OLBA')), Clash.same);
    expect(clashOf(a, const Trip('AFR9', '2025-09-05', '13:45', '', 'EGLL', 'OLBA')), Clash.same);
    // Somebody else may sit in it, and it goes every week.
    expect(clashOf(a, a.copy(who: 'Anna')), isNull);
    expect(clashOf(a, a.copy(day: '2025-09-12')), isNull);
    // In the air at the same time, also from another airport.
    expect(clashOf(a, const Trip('BAW304', '2025-09-05', '14:00', '16:20', 'EGLL', 'LFPG')), Clash.both);
    expect(clashOf(a, const Trip('AFR1', '2025-09-05', '15:00', '18:00', 'LFPG', 'LGAV')), Clash.both);
    expect(clashOf(a, const Trip('', '2025-09-05', '', '', 'EGLL', 'LFPG')), Clash.both);
    // A change of planes, and there and back on one day, are fine.
    const one = Trip('SXS807', '2025-09-05', '10:45', '12:30', 'OLBA', 'LTBJ'), two = Trip('SXS920', '2025-09-05', '15:20', '18:45', 'LTBJ', 'LEMD');
    expect(clashOf(one, two), isNull);
    expect(clashOf(const Trip('', '2025-09-05', '', '', 'OLBA', 'LTBJ'), const Trip('', '2025-09-05', '', '', 'LTBJ', 'LEMD')), isNull);
    expect(clashOf(const Trip('A', '2025-09-05', '08:00', '09:00', 'OLBA', 'LCLK'), const Trip('B', '2025-09-05', '18:00', '19:00', 'LCLK', 'OLBA')), isNull);
    // Reading a ticket again adds nothing and keeps what was typed.
    final again = fitIn([a.copy(seat: '', ref: 'K7XQ2M')], [a]);
    expect([again.doubles, again.add.length, again.add.single.seat, again.add.single.ref, again.drop.length, again.against.length], [1, 1, '14A', 'K7XQ2M', 1, 0]);
    expect(fitIn([one, two], [a]).against.length, 1);
    expect(clashes([one, two, a, a.copy(who: 'Anna')]).length, 1);
  });

  test('the year of an old trip', () {
    String days(String s) => [for (final t in readTicketText(s, buying)) t.day].join(' ');
    String trip(String head, String day) => '$head London to Beirut 1:45 p.m. Departs $day London (LHR-Heathrow) '
        '8:35 p.m. Arrives $day Beirut, Lebanon (BEY-Rafic Hariri Intl.) Middle East Airlines 202 Economy';
    // A change of planes with flight numbers that no list knows. Made up.
    final change = readTicketText('Flight to Rome Oct 4, 2024 SunExpress Confirmation: QX7PLM Expedia itinerary: 72700000000000 '
        'Larnaca to Rome 10:45 a.m. Departs Fri, Oct 4 Larnaca, Cyprus (LCA-Larnaca Intl.) 12:30 p.m. Arrives Fri, Oct 4 '
        'Izmir, Türkiye (ADB-Adnan Menderes) 1h 45m duration SunExpress 8071 Economy / Coach (Y) Layover: 2h 50m '
        '3:20 p.m. Departs Fri, Oct 4 Izmir, Türkiye (ADB-Adnan Menderes) 6:45 p.m. Arrives Fri, Oct 4 '
        'Rome, Italy (FCO-Fiumicino - Leonardo da Vinci Intl., all terminals) 4h 25m duration SunExpress 9201 Economy / Coach (Y) '
        'Total duration: 9h Payment details CA \$726.86 Stay in Rome Oct 4, 2024 - Oct 5, 2024 Check in Fri, Oct 4 3:00 PM', buying);
    expect([for (final t in change) '${t.callsign} ${t.day} ${t.from}-${t.to} ${t.dep}-${t.arr} ${t.ref}'],
        ['SXS8071 2024-10-04 LCLK-LTBJ 10:45-12:30 QX7PLM', 'SXS9201 2024-10-04 LTBJ-LIRF 15:20-18:45 QX7PLM']);
    // Printed today, the year only at the top, beside the payment, or nowhere.
    expect(days(trip('12/23/2026 Expedia Flight to Beirut Dec 28, 2023', 'Thu, Dec 28')), '2023-12-28');
    expect(days(trip('Expedia Booked on Oct 3, 2022', 'Wed, Dec 28')), '2022-12-28');
    expect(days(trip('Booked on Nov 20, 2021', 'Jan 3')), '2022-01-03');
    expect(days(trip('Expedia itinerary: 72700000000000', 'Tue, Mar 5')), '2024-03-05');
    expect(days(trip('Expedia', 'jeudi 28 déc.')), '2023-12-28');
    expect(days(trip('Expedia', 'Mon, Dec 28')), '2026-12-28');
    expect(days(trip('Expedia', 'Sun, Jan 3')), '2027-01-03');
    expect(days(trip('Date of birth: May 4, 1961 Expedia', 'Dec 28, 2019')), '2019-12-28');
    final before = store.past, coming = store.trips;
    store.past = [];
    store.trips = [];
    store.saveTrips(const [Trip('MEA202', '2020-12-28', '', '', 'EGLL', 'OLBA')]);
    expect([store.past.length, store.trips.length], [1, 0]);
    store.past = before;
    store.trips = coming;
    // A boarding pass that says when it was made.
    const p = 'M1DOE/JOHN            EK7XQ2M LHRBEYME 0202 362Y014A0012 147>5180  3362BME ';
    expect(readPass(p, buying).single.day, '2023-12-28');
  });

  test('words that were read from a photo', () {
    final t = readTicketText('Your booking is confirmed\nBooking reference: K7XQ2M\n\nMonday, 28 December 2026\nME 202\n\n13:45 London Heathrow (LHR)\n20:35 Beirut (BEY)\n\nMiddle East Airlines, Airbus A321neo\nSeat 14A, Economy\nBags: 1 x 23 kg included', buying).single;
    expect([t.callsign, t.day, t.dep, t.arr, t.seat, t.ref], ['MEA202', '2026-12-28', '13:45', '20:35', '14A', 'K7XQ2M']);
  });

  test('names on a ticket, however it is written', () async {
    expect(airlineName('KHOURY/ANNA MARIA MRS'), 'Anna Maria Khoury');
    expect(airlineName('HADDAD/GEORGEMR'), 'George Haddad');
    expect(airlineName('SAAB/AMR'), 'Amr Saab');
    expect(readNames(const [], 'Passenger name: KHOURY/ANNA MRS\nTicket 076 1234567890\nHADDAD/GEORGE MR'), ['Anna Khoury', 'George Haddad']);
    expect(readNames(const [], 'Traveler(s)\nGeorge Haddad\nAdult\nMaya Haddad\nChild\nMiddle East Airlines\nBeirut'), ['George Haddad', 'Maya Haddad']);
    expect(readNames(const [], 'Reisende: Karl Müller, Eva Müller'), ['Karl Müller', 'Eva Müller']);
    expect(readNames(const [], 'Dear Mr John Smith Adult 1\nBaggage 23 KG/50 LB, PDF/HTML'), ['John Smith']);
    expect(readNames(const [], 'New York to London Heathrow. British Airways. Price Summary Total'), isEmpty);
    expect(readNames([codes['one']], ''), hasLength(1));
    expect([fits('Marcus John', 'MJ'), fits('Marcus John', 'M.J.'), fits('Marcus John', 'Marcus'), fits('Marcus John', 'Marc'), fits('Marcus John', 'Anna')], [2, 2, 3, 1, 0]);
    expect(fits('Marcus John', 'Junior', const ['Marcus John']), 3);
    final mj = Traveller.fromJson(jsonDecode(jsonEncode(const Traveller('MJ', 'friend', until: '2031-01-01').onTicket('Marcus John').toJson())))!;
    expect([mj.name, mj.until, ...mj.tickets], ['MJ', '2031-01-01', 'Marcus John']);
    expect(shortName('Anna Khoury', const ['Mum']), 'Anna');
    expect(shortName('Anna Khoury', const ['anna']), 'Anna Khoury');
    final (l, n) = await readTicket(utf8.encode('Passenger: KHOURY/ANNA MRS\nFlight ME 202 28 Dec 2026 London LHR to Beirut BEY Departure 13:45 Arrival 20:35'), now: buying);
    expect([l.length, ...n], [1, 'Anna Khoury']);
    expect(jsonEncode(l.first.toJson()), isNot(contains('KHOURY')));
  });

  test('directions in the sky', () {
    const beirut = LatLon(33.89, 35.5);
    final over = towards(beirut, 0, beirut, 10000), east = towards(beirut, 0, destination(beirut, 90, 100), 10000);
    expect(over.height, closeTo(90, .1));
    expect(east.azimuth, closeTo(90, .5));
    // Ten kilometres high and a hundred away, a little less for the round earth.
    expect(east.height, closeTo(5.2, .15));
    final g = Gaze.to(90, 5);
    expect((g.spot(east, Offset.zero, 800)!).distance, lessThan(8));
    expect(g.spot(Vec.at(100, 5), Offset.zero, 800)!.dx, greaterThan(100));
    expect(g.spot(Vec.at(90, 15), Offset.zero, 800)!.dy, lessThan(-100));
    expect(g.spot(Vec.at(270, 0), Offset.zero, 800), isNull);
    // A phone held upright, its back to the north: right is east, top is up.
    final p = Gaze.phone(const [1, 0, 0, 0, 0, -1, 0, 1, 0], 0);
    expect(p.ahead.azimuth, closeTo(0, .01));
    expect(p.right.azimuth, closeTo(90, .01));
    expect(p.up.height, closeTo(90, .01));
    expect(Gaze.phone(const [1, 0, 0, 0, 0, -1, 0, 1, 0], 5).ahead.azimuth, closeTo(5, .01));
    // The North Star stands as high as the place lies north; new and full moon of January 2000.
    final t = DateTime.utc(2026, 12, 24, 20);
    expect(lightOver(beirut, starOver(2.53, 89.26, t)).height, closeTo(33.9, 1));
    expect(moonLit(DateTime.utc(2000, 1, 6, 18)), lessThan(.02));
    expect(moonLit(DateTime.utc(2000, 1, 21, 5)), greaterThan(.98));
  });

  test('the holy places in every language', () {
    for (final l in languages.keys) {
      useLanguage(l);
      for (final h in pilgrim.places) {
        expect(h.title.isNotEmpty && h.words.length > 15, isTrue, reason: '$l ${h.name}');
        if (l != 'en') expect(h.words, isNot(h.text), reason: '$l ${h.name}');
      }
    }
    useLanguage('de');
    expect(passageText('Acts 27:39-28:10'), 'Apostelgeschichte 27,39-28,10');
    expect(passageText('Exodus 12-19, Joshua 3-4'), '2. Mose 12-19; Josua 3-4');
    expect(HolyWay.stop('Malta'), 'Malta');
    useLanguage('en');
    expect(passageText('Acts 27:39-28:10'), 'Acts 27:39-28:10');
  });

  test('a shared trip can be read again, without private things', () {
    const t = Trip('MEA210', '2026-12-28', '12:05', '17:30', 'LFPG', 'OLBA', who: 'Anna', seat: '14A', ref: 'K7XQ2M', gate: 'M28');
    final plainCode = readTripCode('Hello!\n${tripMessage([t])}\nbye').single;
    expect([plainCode.callsign, plainCode.day, plainCode.dep, plainCode.arr, plainCode.from, plainCode.to], ['MEA210', '2026-12-28', '12:05', '17:30', 'LFPG', 'OLBA']);
    expect([plainCode.who, plainCode.seat, plainCode.ref, plainCode.gate], ['', '', '', '']);
    expect(tripMessage([t]), isNot(contains('Anna')));
    expect(tripMessage([t]), isNot(contains('K7XQ2M')));
    final full = readTripCode(tripMessage([t], details: true)).single;
    expect([full.seat, full.ref, full.who], ['14A', 'K7XQ2M', '']);
    expect(readTripCode('SAFETRAVELS1.not-a-real-code'), isEmpty);
  });

  test('passports are checked in time', () {
    final now = DateTime(2026, 12, 23);
    expect(passportState('2026-12-01', now), PassportState.expired);
    expect(passportState('2027-06-22', now), PassportState.short);
    expect(passportState('2027-06-23', now), PassportState.renew);
    expect(passportState('2027-12-23', now), PassportState.good);
    expect(passportState('', now), PassportState.unknown);
    expect(addMonths(DateTime(2027, 8, 31), 6), DateTime(2028, 2, 29));
    expect(lastsFor('2028-01-10', '2027-08-01'), isFalse);
  });

  test('a flight is stamped as soon as it has landed', () {
    final z = DateTime.now().toUtc();
    String day(DateTime d) => d.toIso8601String().substring(0, 10);
    String at(DateTime d) => d.toIso8601String().substring(11, 16);
    final out = z.subtract(const Duration(hours: 7)), on = z.add(const Duration(hours: 5));
    final before = store.trips, past = store.past;
    store.trips = [
      Trip('BAW304', day(out), at(out), '', 'EGLL', 'LFPG'),
      Trip('BAW304', day(out), at(out), '', 'EGLL', 'LFPG', who: 'Anna'),
      Trip('MEA210', day(on), at(on), '', 'LFPG', 'OLBA'),
    ];
    store.past = [];
    expect([for (final t in flown(DateTime.now(), who: '')) t.callsign], ['BAW304']);
    expect(stampsOf(flown(DateTime.now(), who: 'Anna')).single.airport, 'CDG');
    expect(together(store.trips).first.$2.length, 2);
    expect(journeyOf(store.trips.last).length, 2);
    store.trips = before;
    store.past = past;
  });

  test('seats', () {
    final mea = planFor('A21N', 'MEA202')!, usual = planFor('A21N', 'DLH1')!;
    expect(mea.own, isTrue);
    expect(usual.own, isFalse);
    expect(planFor('B38M', 'ACA1')!.airline, 'ACA');
    expect(planFor('B38M', 'ROU1')!.own, isFalse);
    expect(planFor('B350'), isNull);
    expect(mea.find('14A')!.$1.kind('A'), SeatKind.window);
    expect(mea.find('14C')!.$1.kind('C'), SeatKind.aisle);
    expect(mea.find('14E')!.$1.kind('E'), SeatKind.middle);
    expect(mea.find('3E')!.$1.kind('E'), SeatKind.window);
    expect(mea.find('3C'), isNull);
    expect(mea.find('40A'), isNull);
    // Every class adds up to what the airline says it has.
    Map<String, int> n(String line, String type) {
      final out = <String, int>{};
      for (final s in planFor(type, line)!.sections) {
        out[s.cls] = (out[s.cls] ?? 0) + s.seats;
      }
      return out;
    }
    expect(n('MEA', 'A320'), {'J': 24, 'Y': 102});
    expect(n('MEA', 'A21N'), {'J': 28, 'Y': 132});
    expect(n('MEA', 'A332'), {'J': 44, 'Y': 200});
    expect(n('ACA', 'BCS3'), {'J': 12, 'Y': 125});
    expect(n('ACA', 'A320'), {'J': 12, 'Y': 156});
    expect(n('ACA', 'A321'), {'J': 16, 'Y': 180});
    expect(n('ACA', 'A21N'), {'J': 14, 'Y': 168});
    expect(n('ACA', 'B38M'), {'J': 16, 'Y': 153});
    expect(n('ACA', 'A333'), {'J': 32, 'P': 24, 'Y': 241});
    expect(n('ACA', 'B789'), {'J': 30, 'P': 21, 'Y': 247});
    expect(n('ACA', 'B77W'), {'J': 40, 'P': 24, 'Y': 336});
    for (final p in seatPlans) {
      final l = CabinLayout(p, 350);
      for (final s in p.sections) {
        expect(s.seats, lessThanOrEqualTo(s.drawn), reason: p.id);
        for (final x in s.exits) {
          expect(x >= s.from && x <= s.to, isTrue, reason: '${p.id} $x');
        }
      }
      // No seat stands on another one, and each can be touched.
      final r = l.seats.values.toList();
      for (var i = 1; i < r.length; i++) {
        expect(r[i].overlaps(r[i - 1]), isFalse, reason: p.id);
      }
      for (final e in l.seats.entries) {
        expect(l.seatAt(e.value.center), e.key);
        expect(e.value.left > l.left && e.value.right < l.left + l.inner, isTrue, reason: '${p.id} ${e.key}');
      }
      expect(p.parts.any((x) => x.door) && p.parts.any((x) => x.toilets > 0), isTrue, reason: p.id);
    }
  });

  test('every measurement has its own unit', () {
    store.units = {'speed': 'km/h', 'height': 'ft', 'distance': 'mi', 'temperature': '°C'};
    expect(speedText(450), '833 km/h');
    expect(altText(37000), '37,000 ft');
    expect(distText(1609.344), '1,000 mi');
    store.units = {...Store.metricUnits};
  });

  test('the languages know the same words and keep what is filled in', () async {
    await loadLanguages();
    final marks = RegExp(r'\{\d\}');
    final all = {for (final l in languages.keys) if (l != 'en') l: jsonDecode(File('assets/lang/$l.json').readAsStringSync()) as Map};
    for (final e in all.entries) {
      expect(e.value.keys.toSet().difference(all['es']!.keys.toSet()), isEmpty, reason: e.key);
      expect(all['es']!.keys.toSet().difference(e.value.keys.toSet()), isEmpty, reason: e.key);
      for (final w in e.value.entries) {
        expect({for (final m in marks.allMatches('${w.value}')) m[0]}, {for (final m in marks.allMatches('${w.key}')) m[0]}, reason: '${e.key}: ${w.key}');
      }
    }
  });

  test('chess knows every move', () {
    int count(Chess c, int depth) {
      if (depth == 0) return 1;
      var n = 0;
      for (final (f, t) in c.legal()) {
        for (final p in c.arrives(f, t) ? ['q', 'r', 'b', 'n'] : ['']) {
          final d = Chess.replay(c.moves);
          expect(d.play('${Chess.name(f)}${Chess.name(t)}$p'), true);
          n += count(d, depth - 1);
        }
      }
      return n;
    }

    // Numbers that every correct chess program agrees on.
    expect(count(Chess(), 1), 20);
    expect(count(Chess(), 2), 400);
    expect(count(Chess(), 3), 8902);
    final mate = Chess.replay('f2f3 e7e5 g2g4 d8h4'.split(' '));
    expect(mate.end, 'mate');
    final castle = Chess.replay('e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 e1g1'.split(' '));
    expect((castle.b[62], castle.b[61], castle.moves.length), (6, 4, 7));
    final passing = Chess.replay('e2e4 a7a6 e4e5 d7d5 e5d6'.split(' '));
    expect((passing.b[Chess.square('d5')], passing.taken.length), (0, 1));
    final queen = Chess.replay('a2a4 b7b5 a4b5 a7a6 b5a6 g8f6 a6a7 f6g8 a7b8n'.split(' '));
    expect(queen.b[1], 2);
    expect(Chess.replay('g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8'.split(' ')).end, 'repeat');
    // The fastest known stalemate.
    expect(Chess.replay('e2e3 a7a5 d1h5 a8a6 h5a5 h7h5 h2h4 a6h6 a5c7 f7f6 c7d7 e8f7 d7b7 d8d3 b7b8 d3h7 b8c8 f7g6 c8e6'.split(' ')).end, 'stale');
    expect(Chess().play('e2e5'), false);
    expect(Chess().play('nonsense'), false);
  });

  test('the route service sees the area only', () {
    final u = Roads.question(const LatLon(33.98127, 35.61749), const LatLon(33.82093, 35.48839), 'car');
    expect('$u', 'https://routing.openstreetmap.de/routed-car/route/v1/driving/35.62,33.98;35.49,33.82?overview=false');
    expect(Roads.read('{"code":"Ok","routes":[{"duration":1481.5,"distance":31000}]}'), (25, 31.0));
    expect(Roads.read('{"code":"NoRoute"}'), null);
    expect(Store().roads, false);
  });

  test('towns are found without internet', () async {
    expect((await Roads.towns('joun')).first.country, 'LB');
    expect((await Roads.towns('beir')).first.name, 'Beirut');
    expect((await Roads.towns('بيروت')).first.name, 'Beirut');
    expect((await Roads.towns('Zurich')).first.country, 'CH');
    expect(await Roads.towns('x'), isEmpty);
  });

  test('games', () async {
    final a = await Art.load();
    expect(a.mosaics.length, 8);
    for (final m in a.mosaics) {
      expect(m.colour.every((c) => c < m.colours.length), true);
      for (var c = 0; c < m.colours.length; c++) {
        expect(m.colour.contains(c), true, reason: '${m.name} $c');
      }
    }
    final l = [for (var i = 0; i < 900; i++) i % 3 == 0];
    expect(Mosaic.unpack(Mosaic.pack(l), 900), l);
    expect(Mosaic.unpack('broken', 9), List.filled(9, false));
  });

  test('control tower: every airfield can be won, and nothing leaves its place', () async {
    for (final (i, f0) in airfields.indexed) {
      expect(offline.airport(f0.airport), isNotNull, reason: f0.airport);
      for (final f in [f0, f0.wide]) {
        final sky = f == f0 ? const Rect.fromLTWH(-20, -40, 460, 860) : const Rect.fromLTWH(-40, -20, 860, 460);
        for (final s in f.strips) {
          expect(sky.deflate(20).contains(s.a) && sky.deflate(20).contains(s.b), true, reason: '${f.airport} strip');
        }
        for (var c = 0; c < 4; c++) {
          expect(f.mix[c] == 0 || f.strips.any((s) => s.takes(Craft.values[c])), true, reason: '${f.airport} ${Craft.values[c]}');
        }
        var won = 0, best = 0;
        for (var seed = 0; seed < 12; seed++) {
          final t = Tower(f, sky, seed);
          for (var k = 0; k < 30 * 600 && t.state == Shift.going; k++) {
            if (k % 20 == 0) t.helper();
            t.step(1 / 30);
          }
          if (t.state == Shift.won) won++;
          best = math.max(best, t.landed);
        }
        // ignore: avoid_print
        print('tower ${f.airport} ${f == f0 ? 'tall' : 'wide'}: won $won of 12, best $best of ${f.goal}');
        if (i < 2) expect(won, greaterThan(0), reason: f.airport);
      }
    }
    // Left alone, planes stay above the field, and two of them end the round without harm.
    final t = Tower(airfields.first, const Rect.fromLTWH(0, 0, 420, 780), 3);
    for (var k = 0; k < 30 * 900 && t.state == Shift.going; k++) {
      t.step(1 / 30);
      for (final m in t.movers) {
        expect(const Rect.fromLTWH(-60, -60, 540, 900).contains(m.pos), true);
      }
    }
    expect(t.state, Shift.close);
    expect(t.stars, 0);
    for (final c in Craft.values) {
      for (final x in c.shapes) {
        expect(offline.shapes[x], isNotNull, reason: x);
      }
    }
  });

  test('places in airports: a name, a sign and a colour for each, and gates in order', () {
    expect(groundColours.keys.toSet(), groundKinds.keys.toSet());
    expect(groundColours.values.toSet().length, greaterThan(9));
    final l = ['B10', 'A2', 'B9', 'A10']..sort(gateOrder);
    expect(l, ['A2', 'A10', 'B9', 'B10']);
    var n = <String, int>{};
    for (final c in ['LFPG', 'EGLL', 'CYUL', 'OLBA']) {
      final m = AirMap(jsonDecode(utf8.decode(gzip.decode(File('assets/air/$c.gz').readAsBytesSync()))) as List);
      for (final p in m.places) {
        n[p.kind] = (n[p.kind] ?? 0) + 1;
      }
    }
    // ignore: avoid_print
    print('places $n');
    expect(n['wc'], greaterThan(20));
  });

  test('every way of Saint Paul can be sailed', () async {
    final sea = await Sea.load();
    expect(sea.legs.length, 19);
    for (final l in sea.legs) {
      final v = Voyage(sea, l);
      expect(sea.isLand(l.a) || sea.isLand(l.b), false, reason: l.to);
      expect([for (final f in l.food) sea.isLand(f)], [false, false, false], reason: l.to);
      var i = 0;
      while (v.state == Sail.going && v.time < 240) {
        // A player who simply follows the sea, a little ahead of the ship.
        for (var k = i; k < math.min(i + 6, l.way.length); k++) {
          if ((l.way[k] - v.at).distance < math.max(7, l.length / 40)) i = k + 1;
        }
        final goal = i < l.way.length ? l.way[i] : l.b;
        v.want = (goal - v.at).direction;
        if (l.storm && v.time > 5) v.throwCargo();
        v.step(1 / 60);
      }
      printOnFailure('${l.from} ${l.to}: ${v.time.round()} s, hull ${v.hull}');
      expect(v.state, Sail.arrived, reason: '${l.from} to ${l.to}, ${v.time.round()} s, ${v.left.round()} left, hull ${v.hull}');
      expect(v.time, inInclusiveRange(12, 130), reason: '${l.from} to ${l.to}');
    }
  });

  test('a ship against the rocks', () async {
    final sea = await Sea.load(), v = Voyage(sea, sea.legs[0]);
    while (v.state == Sail.going && v.time < 90) {
      v.want = v.time.floor() % 6 < 4 ? 0 : 3.1;
      v.step(1 / 60);
      expect(sea.isLand(v.at), false);
    }
    expect(v.hull, lessThan(3));
  });

  test('official flight data', () {
    const body = '[{"departure":{"airport":{"icao":"OLBA"},"scheduledTime":{"utc":"2026-12-28 07:00Z"}}},'
        '{"departure":{"airport":{"icao":"EGLL","iata":"LHR"},"scheduledTime":{"utc":"2026-12-28 13:45Z","local":"2026-12-28 13:45+00:00"},'
        '"revisedTime":{"utc":"2026-12-28 14:20Z"},"terminal":"3","gate":"B32","quality":["Basic","Live"]},'
        '"arrival":{"airport":{"icao":"OLBA"},"scheduledTime":{"utc":"2026-12-28 18:35Z"},"baggageBelt":"<b>4</b>","terminal":"1"},'
        '"number":"ME 202","status":"Delayed"}]';
    final o = Official.read(body, 'EGLL', DateTime(2026))!;
    expect((o.late, o.gate, o.terminal, o.terminalIn), (const Duration(minutes: 35), 'B32', '3', '1'));
    expect(o.belt, '', reason: 'nothing but plain words is taken');
    expect(o.lands, DateTime.utc(2026, 12, 28, 18, 35));
    expect(Official.read(body, 'LFPG', DateTime(2026)), null);
    expect(Official.read('', 'EGLL', DateTime(2026)), null);
    expect('${Officials.question('MEA202', 'ME 202', '2026-12-28', 'market')}',
        'https://prod.api.market/api/v1/aedbx/aerodatabox/flights/number/ME202/2026-12-28?dateLocalRole=Departure&withAircraftImage=false&withLocation=false');
    expect(Officials.question('ABC12', 'ABC12', '2026-12-28', 'rapid').path, '/flights/callsign/ABC12/2026-12-28');
    expect(Store().dataKey, '');
  });

  test('the real app: one certificate everywhere, and a notice in every file', () {
    for (final f in ['TRADEMARK.md', 'SECURITY.md', '.github/workflows/build.yml']) {
      expect(File(f).readAsStringSync(), contains(realSigner), reason: f);
    }
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      expect(f.readAsStringSync(), startsWith('// SPDX-FileCopyrightText: 2026 The KJT team'), reason: f.path);
    }
    // Tools of others are fixed to one exact state, so that nobody can slip something in.
    for (final f in Directory('.github/workflows').listSync().whereType<File>()) {
      for (final m in RegExp(r'uses: (\S+)').allMatches(f.readAsStringSync())) {
        expect(m[1], matches(r'@[0-9a-f]{40}$'), reason: f.path);
      }
    }
  });

  test('photographs of cities', () {
    expect(Cities.all.length, greaterThan(200));
    for (final MapEntry(key: k, value: v) in Cities.all.entries) {
      expect(offline.airport(k)?.iata, k, reason: k);
      expect(File('assets/city/${v.$1}.webp').existsSync(), true, reason: k);
      expect(v.$2.isNotEmpty && v.$3.isNotEmpty && v.$4.startsWith('File:'), true, reason: k);
    }
    expect(Cities.photo(offline.airport('EGKK')), 'assets/city/LHR.webp');
    // Masks fail on some phones, so the app must not use them.
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      expect(f.readAsStringSync().contains('ShaderMask('), false, reason: f.path);
    }
  });

  test('every Scripture on the Prayers page is there in every language', () {
    final j = jsonDecode(File('assets/prayers.json').readAsStringSync()) as Map;
    final src = File('lib/screens/family.dart').readAsStringSync();
    final refs = RegExp(r"^      \('([A-Z][a-z]+ [0-9][^']*)', \[", multiLine: true).allMatches(src).map((m) => m[1]!).toList();
    expect(refs.length, 13);
    expect(File('assets/prayers.json').readAsStringSync().contains(RegExp('[\\u0080-\\u009f]')), isFalse);
    for (final l in j.entries) {
      for (final r in refs) {
        expect((l.value as Map)[r], isA<List>(), reason: '${l.key} $r');
      }
    }
  });

  test('every sound is there, and the mixer plays it to its end', () {
    for (final n in Sound.names) {
      final wav = File('assets/sound/$n.wav').readAsBytesSync();
      final b = Blend()..load(n, wav);
      b.play(n, 1, 1);
      expect(b.busy, isTrue, reason: n);
      final out = Int16List(Blend.block);
      var loud = 0, blocks = 0;
      while (b.busy && blocks < 900) {
        b.fill(out);
        blocks++;
        for (final v in out) {
          if (v.abs() > loud) loud = v.abs();
        }
      }
      expect(loud, greaterThan(3000), reason: n);
      expect(loud, lessThan(32767), reason: n);
      expect(blocks, lessThan(900), reason: n);
    }
  });

  test('a loop has no seam, and ends when it is asked to', () {
    final b = Blend()..load('sea', File('assets/sound/sea.wav').readAsBytesSync());
    b.loop('sea', 1);
    final out = Int16List(Blend.block);
    var before = 0, jump = 0;
    for (var k = 0; k < 1300; k++) {
      b.fill(out);
      for (final v in out) {
        if ((v - before).abs() > jump) jump = (v - before).abs();
        before = v;
      }
    }
    expect(b.busy, isTrue);
    expect(jump, lessThan(4000));
    b.loop('sea', 0);
    b.fill(out);
    expect(b.busy, isFalse);
  });

  test('the year is asked for only when the ticket hides it', () async {
    Future<Vague> ask(String s) async {
      final Vague v = {};
      expect((await readTicket(utf8.encode(s), now: buying, vague: v)).$1, isNotEmpty, reason: s);
      return v;
    }

    String t(String day) => 'Flight ME 202 $day London LHR to Beirut BEY Departure 13:45 Arrival 20:35';
    expect(await ask(t('28 Dec 2026')), isEmpty);
    expect(await ask(t('28 Dec 2019')), isEmpty);
    expect(await ask('Booked on Oct 3, 2022 ${t('28 Dec')}'), isEmpty);
    // A Monday, two days from now or some years ago: the coming one is meant.
    expect(await ask(t('Mon, 28 Dec')), isEmpty);
    // A Thursday: 2023, 2017 or before, and nobody can know which.
    final thu = (await ask(t('Thu, 28 Dec'))).values.single;
    expect(thu.take(2), [2023, 2017]);
    final any = (await ask(t('28 Dec'))).values.single;
    expect(any.length, 8);
    expect(any, containsAll([2026, 2025, 2024]));
    // A boarding pass that was made for these days is clear; an old one is not.
    final Vague v = {};
    readPass('M1DOE/JOHN            EK7XQ2M LHRBEYME 0202 362Y014A0012 100', buying, vague: v);
    expect(v, isEmpty);
    readPass('M1DOE/JOHN            EK7XQ2M LHRBEYME 0202 200Y014A0012 100', buying, vague: v);
    expect(v.values.single, contains(2025));
  });

  test('names on the street map, in letters that can be read', () {
    const hamra = {'name': 'شارع الحمرا', 'name:nonlatin': 'شارع الحمرا', 'name:en': 'Hamra Street', 'name:fr': 'Rue Hamra', 'name_int': 'Hamra Street'};
    expect([for (final l in ['en', 'fr', 'de', 'ar', 'local']) nameIn(hamra, l)], ['Hamra Street', 'Rue Hamra', 'Hamra Street', 'شارع الحمرا', 'شارع الحمرا']);
    const greek = {'name': 'Οδός Αγίου Παύλου'};
    expect(nameIn(greek, 'en'), 'Odos Agiou Pavlou');
    expect(nameIn(greek, 'el'), 'Οδός Αγίου Παύλου');
    expect(toLatin('ΘΕΑΤΡΟ Чехова'), 'THEATRO Chekhova');
    expect(nameIn(const {'name': 'Rue Sainte-Catherine'}, 'en'), 'Rue Sainte-Catherine');
    for (final f in ['beirut-14-9807-6550', 'athens-13-4636-3160']) {
      final p = readTown(File('test/streets/$f.pbf').readAsBytesSync());
      expect(p.lines['motorway'] ?? p.lines['primary'], isNotEmpty);
      final n = [for (final l in p.labels) nameIn(l.names, 'en')];
      expect(n.length, greaterThan(20), reason: f);
      expect(n.where(inLatin).length / n.length, greaterThan(.9), reason: '$f ${n.where((s) => !inLatin(s)).take(9)}');
    }
    expect(() => readTown(Uint8List.fromList([0x1a, 0xff, 0x01, 3])), throwsFormatException);
  });

  test('the street map never comes closer than promised', () {
    expect(Streets.closest, 14);
    final e = Streets.edition('{"tiles":["https://tiles.openfreemap.org/planet/20261223_001001_pt/{z}/{x}/{y}.pbf"]}')!;
    expect('${Streets.address(e, 14, 4842, 5861)}', 'https://tiles.openfreemap.org/planet/20261223_001001_pt/14/4842/5861.pbf');
    // Nobody can send the app to another place.
    expect(Streets.edition('{"tiles":["https://example.org/planet/20261223_001001_pt/{z}/{x}/{y}.pbf"]}'), isNull);
    expect(Streets.edition('{}'), isNull);
    final b = Roads.blur(const LatLon(45.53254, -73.61127));
    expect([b.lat, b.lon], [45.53, -73.61]);
    expect(Roads.question(b, const LatLon(45.47, -73.74), 'car').path, Roads.question(const LatLon(45.53254, -73.61127), const LatLon(45.47, -73.74), 'car').path);
    expect(Store().streets, isFalse);
  });
}
