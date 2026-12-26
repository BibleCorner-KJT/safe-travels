// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'i18n.dart';
import 'geo.dart';
import 'offline.dart';
import 'speed.dart';
import 'version.dart';

class Aircraft {
  final String hex;
  String callsign = '', reg = '', type = '', category = '', squawk = '';
  double lat = 0, lon = 0;
  int? altFt;

  /// The height measured by satellite, where the plane tells it.
  int? geomFt;
  bool onGround = false, military = false;
  double? speedKt, track, climbFpm;
  DateTime seen = DateTime.fromMillisecondsSinceEpoch(0);

  /// Seen by this app itself, so these are exact and not worked out.
  DateTime? leftGate, tookOff, landedAt;

  /// Airliner, cargo, private and so on; worked out when first needed.
  String? kind;
  final List<LatLon> trail = [];

  Aircraft(this.hex);

  LatLon get at => LatLon(lat, lon);

  /// Where it should be now, carried forward from its last radio message.
  LatLon atTime(DateTime now) {
    final s = now.difference(seen).inMilliseconds / 1000;
    if (onGround || speedKt == null || track == null || s <= 0) return at;
    return destination(at, track!, speedKt! * 1.852 / 3600 * math.min(s, (altFt ?? 0) > 25000 ? 300 : 60));
  }

  String? get emergency => switch (squawk) {
        '7500' => tr('Unlawful interference signal'),
        '7600' => tr('Radio failure signal'),
        '7700' => tr('Emergency signal'),
        _ => null
      };

  static double? _d(dynamic v) => v is num ? v.toDouble() : null;
  static String _s(dynamic v) => v is String ? v.trim() : '';

  /// Reads one record of the format shared by adsb.lol and adsb.fi. Returns false when there is no usable position.
  bool update(Map<String, dynamic> j, DateTime now) {
    final la = _d(j['lat']), lo = _d(j['lon']);
    if (la == null || lo == null || la.abs() > 90 || lo.abs() > 180) return false;
    final age = _d(j['seen_pos']) ?? _d(j['seen']) ?? 0;
    final t = now.subtract(Duration(milliseconds: (age * 1000).round()));
    if (t.isBefore(seen)) return true;
    seen = t;
    if (trail.isEmpty || distanceKm(trail.last, LatLon(la, lo)) > 0.3) {
      trail.add(LatLon(la, lo));
      if (trail.length > 400) trail.removeAt(0);
    }
    final before = lat == 0 && lon == 0 ? null : onGround;
    final was = (callsign, type, category, military);
    lat = la;
    lon = lo;
    final cs = _s(j['flight']).toUpperCase();
    if (cs.isNotEmpty) callsign = cs;
    if (_s(j['r']).isNotEmpty) reg = _s(j['r']);
    if (_s(j['t']).isNotEmpty) type = _s(j['t']);
    if (_s(j['category']).isNotEmpty) category = _s(j['category']);
    squawk = _s(j['squawk']);
    military = ((j['dbFlags'] is int ? j['dbFlags'] as int : 0) & 1) == 1;
    final alt = j['alt_baro'];
    onGround = alt == 'ground';
    altFt = onGround ? 0 : (_d(alt) ?? _d(j['alt_geom']))?.round();
    geomFt = onGround ? null : _d(j['alt_geom'])?.round();
    speedKt = _d(j['gs']);
    track = _d(j['track']) ?? _d(j['true_heading']) ?? track;
    climbFpm = _d(j['baro_rate']) ?? _d(j['geom_rate']);
    if (before == true && !onGround) tookOff = t;
    if (before == false && onGround) landedAt = t;
    if (before == true && onGround && (speedKt ?? 0) > 3 && landedAt == null) leftGate ??= t;
    if (was.$1 != callsign && was.$1.isNotEmpty) leftGate = tookOff = landedAt = null;
    if (was != (callsign, type, category, military)) kind = null;
    return true;
  }
}

class FlightRoute {
  final Airport from, to;

  /// False when the aircraft is not heading where the public list says.
  final bool sure;
  const FlightRoute(this.from, this.to, {this.sure = true});

  double get km => distanceKm(from.at, to.at);

  /// 0 at the departure airport, 1 at the destination.
  double progress(LatLon p) {
    final a = distanceKm(from.at, p), b = distanceKm(p, to.at);
    return a + b == 0 ? 0 : (a / (a + b)).clamp(0.0, 1.0);
  }

  /// Time left by phase of flight: while climbing the usual cruising speed is
  /// used, in the cruise its real speed, and the last 200 km are slower.
  Duration? timeLeft(Aircraft a, LatLon p) {
    final v = a.speedKt;
    if (!sure || a.onGround || v == null || v < 60) return null;
    final d = distanceKm(p, to.at);
    final kmh = climbing(a) ? math.max(v * 1.852, 780.0) : v * 1.852;
    return Duration(
        minutes: (math.max(0.0, d - 200) / kmh * 60 + math.min(d, 200.0) / 8 + 3).round());
  }

  static bool climbing(Aircraft a) =>
      (a.climbFpm ?? 0) > 400 && (a.altFt ?? 0) < 28000 && (a.speedKt ?? 0) > 180;

  /// Earliest and latest likely landing, to the nearest five minutes.
  (DateTime, DateTime)? landing(Aircraft a, LatLon p, DateTime now) {
    final left = timeLeft(a, p);
    if (left == null) return null;
    final give = math.max(3, (left.inMinutes * .04).round() + (climbing(a) ? 5 : 0));
    DateTime snap(int min, bool up) {
      const five = 5 * 60000;
      final t = now.add(Duration(minutes: min)).millisecondsSinceEpoch / five;
      return DateTime.fromMillisecondsSinceEpoch((up ? t.ceil() : t.floor()) * five);
    }

    return (snap(math.max(0, left.inMinutes - give), false), snap(left.inMinutes + give, true));
  }
}

/// Picks the leg of a (possibly multi-stop) route that fits where the
/// aircraft is and where it is heading, so the way home is not mistaken for
/// the way out. Returns null when no leg fits, because the public route list
/// is sometimes out of date.
FlightRoute? pickLeg(List<Airport> stops, LatLon p, [double? track]) {
  FlightRoute? best;
  var bestScore = double.infinity, bestExtra = 0.0;
  for (var i = 0; i + 1 < stops.length; i++) {
    final r = FlightRoute(stops[i], stops[i + 1]);
    final extra = distanceKm(r.from.at, p) + distanceKm(p, r.to.at) - r.km;
    final off = track == null ? 0.0 : turn(track, bearing(p, r.to.at));
    final score = extra + (off > 80 ? (off - 80) * 6 : 0);
    if (score < bestScore) {
      bestScore = score;
      bestExtra = extra;
      best = r;
    }
  }
  if (best == null || bestExtra > math.max(250, best.km * .25)) return null;
  // Turns close to an airport are normal; far from both they are telling.
  final far = distanceKm(p, best.from.at) > 150 && distanceKm(p, best.to.at) > 150;
  final off = track == null ? 0.0 : turn(track, bearing(p, best.to.at));
  return FlightRoute(best.from, best.to, sure: !(far && off > 100));
}

/// The network asks for a pause of [wait] seconds.
class TooMany implements Exception {
  final int wait;
  TooMany(this.wait);
}

class PlaneNetwork {
  final String name;
  final String Function(String lat, String lon, int nm) area;
  final String Function(String what, String v) find;
  DateTime restUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime last = DateTime.fromMillisecondsSinceEpoch(0);
  int open = 0, misses = 0;

  /// adsb.lol answers about a dozen questions a minute and then refuses for
  /// up to 40 seconds (measured in December 2026), so its answers are a
  /// purse: spent quickly on an empty map, and otherwise saved for the next
  /// one. adsb.fi asks for one question a second, all day long.
  bool get counted => name == 'adsb.lol';
  static const purse = 11.0;
  double _coins = purse;
  DateTime _filled = DateTime.now();

  double coins(DateTime now) {
    _coins = math.min(purse, _coins + now.difference(_filled).inMilliseconds / 5000);
    _filled = now;
    return _coins;
  }

  /// Whether a question may go out now. What is not [urgent] leaves enough
  /// in the purse for a new part of the map.
  bool may(DateTime now, {required bool urgent}) {
    if (now.isBefore(restUntil)) return false;
    if (!counted) return now.difference(last).inMilliseconds >= 1100;
    return now.difference(last).inMilliseconds >= (urgent ? 250 : 1100) && coins(now) >= (urgent ? 1 : 9);
  }

  void spend(DateTime now) {
    last = now;
    if (counted) _coins = math.max(0, coins(now) - 1);
  }

  /// "Too many questions" says itself how long to wait; that is no fault of
  /// the network. After a real fault the pause grows.
  void failed(Object e) {
    final now = DateTime.now();
    if (e is TooMany) {
      if (counted) _coins = 0;
      restUntil = now.add(Duration(seconds: counted ? e.wait.clamp(5, 45) : 2));
    } else {
      misses = math.min(misses + 1, 4);
      restUntil = now.add(Duration(seconds: 3 << misses));
    }
  }
  PlaneNetwork(this.name, this.area, this.find);
}

/// A round piece of the world that is asked for in one go.
class MapCell {
  final String key;
  final LatLon mid;
  final int nm;
  DateTime done = DateTime.fromMillisecondsSinceEpoch(0);
  bool busy = false;

  /// How many planes came with the last answer.
  int found = 9;

  /// Who is being asked for it, and since when. A slow answer is not waited
  /// for: after a moment another network is asked as well.
  final Set<String> asked = {};
  DateTime askedAt = DateTime.fromMillisecondsSinceEpoch(0);
  MapCell(this.key, this.mid, this.nm);
}

/// Runs on another processor core, so the map never stutters.
List<Map<String, dynamic>> _decode(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  return [
    for (final r in (j['ac'] ?? j['aircraft'] ?? const []) as List)
      r as Map<String, dynamic>
  ];
}

class Weather {
  final double? tempC, windKmh, gustKmh, pressure;
  final int? windDir;
  final String sky, raw, visibility;
  Weather(this.tempC, this.windDir, this.windKmh, this.gustKmh, this.pressure,
      this.sky, this.visibility, this.raw);

  static Weather? parse(String body) {
    final l = jsonDecode(body);
    return l is! List || l.isEmpty ? null : from(l.first as Map<String, dynamic>);
  }

  /// Name of the small picture that goes with it.
  String get icon => switch (sky) {
        'storm' => 'storm',
        'snow' => 'snow',
        'rain' => 'rain',
        'fog' => 'fog',
        'overcast' => 'cloud',
        'cloudy' => 'partly',
        'some cloud' => 'few',
        _ => 'sun'
      };

  static Weather from(Map<String, dynamic> m) {
    double? d(String k) => m[k] is num ? (m[k] as num).toDouble() : null;
    final wx = (m['wxString'] ?? '').toString();
    final covers = [
      for (final c in (m['clouds'] is List ? m['clouds'] as List : const []))
        (c as Map)['cover'].toString()
    ];
    final cover = m['cover']?.toString();
    if (cover != null) covers.add(cover);
    final sky = wx.contains('TS')
        ? 'storm'
        : wx.contains('SN')
            ? 'snow'
            : wx.contains('RA') || wx.contains('DZ')
                ? 'rain'
                : wx.contains('FG')
                    ? 'fog'
                    : covers.contains('OVC')
                        ? 'overcast'
                        : covers.contains('BKN')
                            ? 'cloudy'
                            : covers.contains('SCT') || covers.contains('FEW')
                                ? 'some cloud'
                                : 'clear';
    final v = m['visib'];
    final miles = v is num ? v.toDouble() : double.tryParse('$v'.replaceAll('+', ''));
    final vis = miles == null
        ? ''
        : '$v'.contains('+') || miles >= 6
            ? tr('10 km or more')
            : '${(miles * 1.609).toStringAsFixed(1)} km';
    final kt = d('wspd'), g = d('wgst');
    return Weather(
        d('temp'), m['wdir'] is num ? (m['wdir'] as num).round() : null,
        kt == null ? null : kt * 1.852, g == null ? null : g * 1.852,
        d('altim'), sky, vis, (m['rawOb'] ?? '').toString());
  }
}

/// Fetches live positions from volunteer networks. No account, no key and no
/// identifier is sent: only the area being looked at.
class Live extends ChangeNotifier {
  final Offline offline;
  final Map<String, Aircraft> planes = {};
  final Map<String, (DateTime, FlightRoute?)> _routes = {};
  final Map<String, (DateTime, Weather?)> _weather = {};
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..idleTimeout = const Duration(seconds: 60)
    ..userAgent = appAgent;
  String? problem;
  String sourceName = '';
  DateTime? lastUpdate;
  bool partial = false;

  /// With [paused] nothing is fetched; used to draw screens with sample data.
  final bool paused;
  Live(this.offline, {this.paused = false});

  /// Switches from the Privacy page.
  bool useBackup = true, useWeather = true;

  static const _maxNm = 250;
  final List<PlaneNetwork> _sources = [
    PlaneNetwork(
        'adsb.lol',
        (la, lo, r) => 'https://api.adsb.lol/v2/lat/$la/lon/$lo/dist/$r',
        (w, v) => 'https://api.adsb.lol/v2/$w/$v'),
    PlaneNetwork(
        'adsb.fi',
        (la, lo, r) => 'https://opendata.adsb.fi/api/v3/lat/$la/lon/$lo/dist/$r',
        (w, v) => 'https://opendata.adsb.fi/api/v2/${w == 'reg' ? 'registration' : w}/$v'),
  ];

  /// The sky view is open: every question goes to it, and the map waits.
  bool hold = false;

  /// Asks both networks at the same moment about the planes around a place.
  /// True as soon as the first has answered; the other adds what only it
  /// knows. False when nobody answered, null when nobody may be asked yet.
  Future<bool?> sky(LatLon p, int nm, {bool first = false}) async {
    if (paused) return null;
    final now = DateTime.now(), done = Completer<bool>();
    final l = [
      for (final s in _on)
        if (!now.isBefore(s.restUntil) &&
            now.difference(s.last).inMilliseconds >= (s.counted ? (first ? 300 : 9000) : 1100) &&
            (!s.counted || s.coins(now) >= 1))
          s
    ];
    if (l.isEmpty) return null;
    var open = l.length;
    for (final s in l) {
      s.spend(now);
      unawaited(() async {
        try {
          final a = await _answer(s.area(p.lat.toStringAsFixed(1), p.lon.toStringAsFixed(1), nm));
          _take(a.rows, a.at);
          s.misses = 0;
          sourceName = s.name;
          problem = null;
          lastUpdate = DateTime.now();
          notifyListeners();
          if (!done.isCompleted) done.complete(true);
        } catch (e) {
          s.failed(e);
        }
        if (--open == 0 && !done.isCompleted) done.complete(false);
      }());
    }
    return done.future;
  }

  /// The planes of one answer, and the moment they were true: an answer that
  /// a server kept for some seconds would put every plane behind its place.
  Future<({List<Map<String, dynamic>> rows, DateTime at, int net, int read, int size})> _answer(String url) async {
    final w = Stopwatch()..start();
    DateTime? sent, here;
    final body = await _get(url, (h) {
      here = DateTime.now();
      try {
        sent = HttpDate.parse(h.value(HttpHeaders.dateHeader) ?? '');
      } catch (_) {
        // Without a date the answer counts as fresh.
      }
    });
    final net = w.elapsedMilliseconds, rows = await compute(_decode, body);
    return (rows: rows, at: (here ?? DateTime.now()).subtract(kept(body, sent)), net: net, read: w.elapsedMilliseconds - net, size: body.length);
  }

  /// How long the server had kept its answer before it was sent.
  @visibleForTesting
  static Duration kept(String body, DateTime? sent) {
    final m = RegExp(r'"now" ?: ?(\d{10,13})(?:\.\d+)?').firstMatch(body);
    if (m == null || sent == null) return Duration.zero;
    final n = int.parse(m[1]!), ms = n > 100000000000 ? n : n * 1000;
    final d = sent.millisecondsSinceEpoch - ms;
    return Duration(milliseconds: d < 0 || d > 30000 ? 0 : d);
  }

  Future<String> _get(String url, [void Function(HttpHeaders)? head]) async {
    final req = await _http.getUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final res = await req.close().timeout(const Duration(seconds: 9));
    head?.call(res.headers);
    final body = await res
        .transform(const Utf8Decoder(allowMalformed: true))
        .join()
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 429) {
      throw TooMany(int.tryParse(res.headers.value('retry-after') ?? '') ?? 20);
    }
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    return body;
  }

  /// Asks the first source that is not resting. Every source is asked at
  /// most once a second, as they request.
  Iterable<PlaneNetwork> get _on => useBackup ? _sources : _sources.take(1);

  /// With [must], a network that knows nothing passes the question on.
  Future<List<Aircraft>?> _ask(String Function(PlaneNetwork) url, {bool must = false}) async {
    if (paused) return null;
    List<Aircraft>? none;
    await _afterMap();
    for (final s in _on) {
      if (DateTime.now().isBefore(s.restUntil)) continue;
      final slot = s.last.add(const Duration(milliseconds: 1100));
      final now = DateTime.now();
      s.spend(now);
      s.last = slot.isAfter(now) ? slot : now;
      if (slot.isAfter(now)) await Future<void>.delayed(slot.difference(now));
      try {
        final got = await _answer(url(s)), list = _take(got.rows, got.at);
        sourceName = s.name;
        problem = null;
        lastUpdate = DateTime.now();
        if (must && list.isEmpty) {
          none = list;
          continue;
        }
        return list;
      } catch (e) {
        s.failed(e);
      }
    }
    if (none != null) return none;
    // One missed answer is not worth a message while what is shown is fresh.
    final last = lastUpdate;
    if (last == null || DateTime.now().difference(last).inSeconds > 60) {
      problem = tr('No live data right now. Trying again.');
    }
    return null;
  }

  /// Followed flights, trips and alerts wait until the map on the screen has
  /// its planes, but never for long.
  Future<void> _afterMap() async {
    final end = DateTime.now().add(const Duration(seconds: 6));
    while (_beat != null && !hold && filling && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  @visibleForTesting
  List<Aircraft> ingest(String body) => _take(_decode(body));

  List<Aircraft> _take(List<Map<String, dynamic>> rows, [DateTime? at]) {
    final now = at ?? DateTime.now();
    final out = <Aircraft>[];
    for (final m in rows) {
      final hex = (m['hex'] ?? '').toString();
      if (hex.isEmpty) continue;
      final a = planes[hex] ?? Aircraft(hex);
      if (a.update(m, now)) {
        planes[hex] = a;
        out.add(a);
      }
    }
    return out;
  }

  static const maxCells = 14;
  static const _rKm = _maxNm * 1.852, _rowDeg = _rKm * 1.35 / 111.2;

  /// The pieces that cover the screen, nearest the middle first. Wide views
  /// use fixed pieces of the world, so moving the map keeps what is already
  /// loaded and asks only for what is new.
  static List<MapCell> cover(LatLon mid, double halfWkm, double halfHkm) {
    final whole = math.sqrt(halfWkm * halfWkm + halfHkm * halfHkm) / 1.852;
    if (whole <= _maxNm * .95) {
      final nm = math.min(_maxNm, math.max(60, (whole * 1.3).ceil()));
      return [MapCell('near', mid, nm)];
    }
    final out = <(double, MapCell)>[];
    final j0 = ((mid.lat - (halfHkm + _rKm) / 111.2) / _rowDeg).floor();
    final j1 = ((mid.lat + (halfHkm + _rKm) / 111.2) / _rowDeg).ceil();
    for (var j = j0; j <= j1; j++) {
      final lat = j * _rowDeg;
      if (lat.abs() > 80) continue;
      final perDeg = 111.2 * math.cos(lat * math.pi / 180);
      final n = (360 * perDeg / (_rKm * 1.45)).ceil();
      final step = 360 / n;
      for (var i = 0; i < n; i++) {
        final lon = wrapLon(-180 + (i + (j.isOdd ? .5 : 0)) * step);
        final dx = wrapLon(lon - mid.lon).abs() * perDeg;
        final dy = (lat - mid.lat).abs() * 111.2;
        // Leaves out circles that would only touch the edge of the screen.
        if (dx > halfWkm + _rKm * .75 || dy > halfHkm + _rKm * .75) continue;
        out.add((dx * dx + dy * dy, MapCell('$j:$i', LatLon(lat, lon), _maxNm)));
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final c in out) c.$2];
  }

  final Map<String, MapCell> _known = {};
  List<MapCell> _want = const [];

  /// The pieces around the screen. They are asked for when nothing else is to
  /// be done, so that moving the map or zooming out shows planes at once.
  List<MapCell> _ring = const [];
  Timer? _beat;
  DateTime _tidied = DateTime.now();
  DateTime? _since;

  /// Says what part of the world is on screen. Pieces are then fetched from
  /// both networks at once and refreshed for as long as they are in view.
  void watch(LatLon mid, double halfWkm, double halfHkm) {
    final all = cover(mid, halfWkm, halfHkm);
    partial = all.length > maxCells;
    final some = all.take(maxCells).toList();
    // Pieces with large airports come before empty sea and desert.
    if (some.length > 2) {
      final busy = [for (final c in some) if (_ports(c) > 0) c];
      some..removeWhere(busy.contains)..insertAll(0, busy);
    }
    _want = [
      for (final c in some)
        if (c.key == 'near') _near(c) else _known[c.key] ??= c
    ];
    _ring = [
      for (final c in cover(mid, math.max(halfWkm * 2.2, 620), math.max(halfHkm * 2.2, 620)).take(maxCells))
        if (_known[c.key] ??= c case final k when !_want.contains(k)) k
    ].take(6).toList();
    if (paused) return;
    _since ??= DateTime.now();
    _beat ??= Timer.periodic(const Duration(milliseconds: 150), (_) => _step());
    _step();
  }

  static final Map<String, int> _portsOf = {};
  int _ports(MapCell c) => _portsOf[c.key] ??= offline.airports
      .where((a) => a.size == 3 && (a.lat - c.mid.lat).abs() < 5 && distanceKm(a.at, c.mid) < _rKm)
      .length;

  /// A small move inside a piece that was just loaded needs no new question.
  MapCell _near(MapCell c) {
    final old = _known['near'];
    if (old != null &&
        distanceKm(old.mid, c.mid) / 1.852 + c.nm / 1.3 <= old.nm &&
        c.nm > old.nm * .5) {
      return old;
    }
    // Inside a large piece that came a moment ago nothing is missing either.
    for (final k in _known.values) {
      if (k.key != 'near' && k.done.isAfter(c.done) && distanceKm(k.mid, c.mid) / 1.852 + c.nm / 1.3 <= k.nm) c.done = k.done;
    }
    return _known['near'] = c;
  }

  /// Stops asking, for when the map is not being looked at.
  void rest() {
    _beat?.cancel();
    _beat = null;
    _since = null;
  }

  // --- One airline (or all military aircraft) all over the world ---

  Set<String> _lines = const {};
  List<String> _ask1 = const [];
  int _askAt = 0;
  DateTime _fullAt = DateTime(2000), _roundAt = DateTime(2000), _milAt = DateTime(2000);
  int fleetTotal = 0, fleetDone = 0;

  /// The networks answer for up to a thousand flight numbers at once.
  static const perAsk = 800;

  int get fleetFound => planes.values.where(_inFleet).length;
  bool _inFleet(Aircraft a) =>
      (_lines.contains('military') && a.military) ||
      (a.callsign.length > 3 && _lines.contains(a.callsign.substring(0, 3)));

  /// Follows every flight of these airlines, wherever it is. Give an empty
  /// set to stop.
  void fleet(Set<String> lines) {
    if (setEquals(lines, _lines)) return;
    _lines = {...lines};
    _ask1 = [
      for (final l in _lines)
        if (l != 'military') ...offline.routes.ofAirline(l)
    ];
    fleetTotal = _ask1.length;
    fleetDone = _askAt = 0;
    _fullAt = _roundAt = DateTime.now();
    _milAt = DateTime(2000);
  }

  /// The next question for the worldwide view, or nothing for now.
  String? _fleetAsk(PlaneNetwork s, DateTime now) {
    if (_lines.isEmpty) return null;
    if (_lines.contains('military') && now.difference(_milAt).inSeconds > 40) {
      _milAt = now;
      return s.name == 'adsb.fi'
          ? 'https://opendata.adsb.fi/api/v2/mil'
          : 'https://api.adsb.lol/v2/mil';
    }
    if (_askAt >= _ask1.length) {
      if (now.difference(_fullAt).inMinutes >= 8) {
        // From time to time all numbers again, for flights that just left.
        _ask1 = [
          for (final l in _lines)
            if (l != 'military') ...offline.routes.ofAirline(l)
        ];
        _fullAt = now;
      } else if (now.difference(_roundAt).inSeconds >= 45) {
        _ask1 = [for (final a in planes.values) if (_inFleet(a) && !a.military) a.callsign];
      } else {
        return null;
      }
      _roundAt = now;
      _askAt = 0;
      if (_ask1.isEmpty) return null;
    }
    final part = _ask1.skip(_askAt).take(perAsk).join(',');
    _askAt += perAsk;
    return s.find('callsign', part);
  }

  Future<void> _fetchFleet(PlaneNetwork s, String url) async {
    final lines = _lines, at = _askAt;
    s.open++;
    try {
      final got = await _answer(url);
      _take(got.rows, got.at);
      if (identical(lines, _lines)) fleetDone = math.min(fleetTotal, math.max(fleetDone, at));
      lastUpdate = DateTime.now();
      s.misses = 0;
      notifyListeners();
    } catch (e) {
      s.failed(e);
      // The same numbers are asked again by the next free network.
      if (identical(lines, _lines) && _askAt >= perAsk) _askAt -= perAsk;
    } finally {
      s.open--;
    }
  }

  /// A piece that somebody else was asked for and that takes too long. The
  /// very first planes are asked for everywhere at once: the fastest wins.
  MapCell? _late(PlaneNetwork s, DateTime now) {
    final patience = planes.isEmpty ? 0 : 1200;
    for (final c in _want) {
      if (c.busy && !c.asked.contains(s.name) && now.difference(c.done).inSeconds > 90 &&
          now.difference(c.askedAt).inMilliseconds >= patience) {
        return c;
      }
    }
    return null;
  }

  /// A piece just outside the screen, for later. Only the network that counts
  /// by the second is asked, and slowly.
  MapCell? _beyond(PlaneNetwork s, DateTime now) {
    if (s.counted || _lines.isNotEmpty || now.difference(s.last).inMilliseconds < 2500) return null;
    for (final c in _ring) {
      if (!c.busy && now.difference(c.done).inSeconds > 200) return c;
    }
    return null;
  }

  /// Whether a plane that was not heard of for a while is taken off the map.
  /// Where the map has just been asked for, it is gone; elsewhere it flies on
  /// for some minutes, so that coming back does not show an empty sky.
  bool _gone(Aircraft a, DateTime now) {
    final s = now.difference(a.seen).inSeconds;
    if (s < 120) return false;
    if (_lines.isNotEmpty && _inFleet(a) || filling) return s > 660;
    if (s > ((a.altFt ?? 0) > 25000 && !a.onGround ? 300 : 150)) return true;
    return _want.any((c) => now.difference(c.done).inSeconds < 60 && distanceKm(c.mid, a.at) < c.nm * 1.852);
  }

  @visibleForTesting
  void tidy(DateTime now) => planes.removeWhere((_, a) => _gone(a, now));

  MapCell? _next(DateTime now) {
    final every = Duration(seconds: 7 + _want.length * 2);
    MapCell? oldest;
    for (final c in _want) {
      if (c.busy) continue;
      // Never seen or long gone: nearest the middle first.
      if (now.difference(c.done).inSeconds > 90) return c;
      if (now.difference(c.done) > (c.found < 3 ? every * 3 : every) &&
          (oldest == null || c.done.isBefore(oldest.done))) {
        oldest = c;
      }
    }
    return oldest;
  }

  void _step() {
    final now = DateTime.now();
    for (final s in hold ? const <PlaneNetwork>[] : _on) {
      // Pieces of the map not seen yet come first, then the airline.
      final empty = _want.any((c) => !c.busy && now.difference(c.done).inSeconds > 90);
      if (s.open > 5 || !s.may(now, urgent: empty)) continue;
      final far = empty && _lines.isEmpty ? null : _fleetAsk(s, now);
      if (far != null) {
        s.spend(now);
        _fetchFleet(s, far);
        continue;
      }
      final c = _next(now) ?? _late(s, now) ?? _beyond(s, now);
      if (c == null) continue;
      s.spend(now);
      _fetch(s, c);
    }
    if (now.difference(_tidied).inSeconds > 10) {
      _tidied = now;
      tidy(now);
      final last = lastUpdate ?? _since;
      final silent = !hold && last != null && now.difference(last).inSeconds > 45;
      problem = silent && _want.isNotEmpty
          ? tr('No live data right now. Trying again.')
          : null;
      notifyListeners();
    }
  }

  Future<void> _fetch(PlaneNetwork s, MapCell c) async {
    if (!c.busy) c.asked.clear();
    c.busy = true;
    c.asked.add(s.name);
    c.askedAt = DateTime.now();
    s.open++;
    try {
      final got = await _answer(
          s.area(c.mid.lat.toStringAsFixed(3), c.mid.lon.toStringAsFixed(3), c.nm));
      c.found = _take(got.rows, got.at).length;
      speed.answer(s.name, got.net, got.read, got.size, c.found);
      c.done = lastUpdate = DateTime.now();
      s.misses = 0;
      sourceName = s.name;
      problem = null;
      notifyListeners();
    } catch (e) {
      // The other network takes this piece over straight away.
      s.failed(e);
    } finally {
      c.asked.remove(s.name);
      // Done, or nobody is left who could still answer.
      if (c.asked.isEmpty || DateTime.now().difference(c.done).inSeconds < 5) c.busy = false;
      s.open--;
    }
  }

  /// Asks for the planes around the place the map showed last, while the app
  /// is still opening its own files. By the time the map is drawn, they are
  /// here or nearly here.
  void ahead(Future<String?> body) => unawaited(() async {
        final b = await body;
        if (b == null || paused) return;
        try {
          final n = _take(await compute(_decode, b)).length;
          if (n > 0) speed.mark('planes');
          lastUpdate = DateTime.now();
          notifyListeners();
        } catch (_) {
          // The map asks again by itself.
        }
      }());

  static Future<String?> early(double lat, double lon, double zoom) async {
    final c = HttpClient()
      ..userAgent = appAgent
      ..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await c.getUrl(Uri.parse('https://api.adsb.lol/v2/lat/${lat.toStringAsFixed(3)}/lon/${lon.toStringAsFixed(3)}/dist/${zoom > 7 ? 100 : 250}'));
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return await res.transform(const Utf8Decoder(allowMalformed: true)).join().timeout(const Duration(seconds: 12));
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  /// The planes of a moment ago, to be drawn at once when the app opens again.
  String remember() => jsonEncode({
        'at': DateTime.now().millisecondsSinceEpoch,
        'ac': [
          for (final a in planes.values.take(1500))
            {
              'hex': a.hex, 'flight': a.callsign, 'r': a.reg, 't': a.type, 'category': a.category,
              'squawk': a.squawk, 'lat': a.lat, 'lon': a.lon, 'dbFlags': a.military ? 1 : 0,
              'alt_baro': a.onGround ? 'ground' : a.altFt, 'gs': a.speedKt, 'track': a.track,
              'baro_rate': a.climbFpm, 'seen_pos': DateTime.now().difference(a.seen).inMilliseconds / 1000,
            }
        ]
      });

  void recall(String s) {
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      final ago = (DateTime.now().millisecondsSinceEpoch - (j['at'] as int)) / 1000;
      if (ago < 0 || ago > 600) return;
      _take([
        for (final r in j['ac'] as List)
          {...r as Map<String, dynamic>, 'seen_pos': (r['seen_pos'] as num) + ago}
      ]);
      notifyListeners();
    } catch (_) {
      // Then the map simply starts empty.
    }
  }

  /// True while part of the view has not been loaded yet.
  bool get filling =>
      !paused && _want.any((c) => DateTime.now().difference(c.done).inSeconds > 120);

  Future<List<Aircraft>> around(LatLon p, int nm) async =>
      await _ask((s) => s.area(
          p.lat.toStringAsFixed(3), p.lon.toStringAsFixed(3), math.min(nm, _maxNm))) ??
      const [];

  /// Several flight numbers in one question, wherever they are.
  Future<List<Aircraft>> byCallsigns(Iterable<String> cs) async => cs.isEmpty
      ? const []
      : await _ask((s) => s.find('callsign', cs.take(perAsk).join(','))) ?? const [];
  Future<Aircraft?> byCallsign(String cs) async => _first('callsign', cs);
  Future<Aircraft?> byReg(String reg) async => _first('reg', reg);
  Future<Aircraft?> byHex(String hex) async => _first('hex', hex);

  Future<Aircraft?> _first(String what, String v) async {
    final clean = v.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9-]'), '');
    if (clean.isEmpty) return null;
    final l = await _ask((s) => s.find(what, clean), must: true);
    notifyListeners();
    return l == null || l.isEmpty ? null : l.first;
  }

  /// The likely route, from the built-in list. Nothing is sent anywhere.
  /// Looked at again every few minutes, for flights with several legs.
  FlightRoute? routeOf(Aircraft a) {
    final now = DateTime.now(), c = _routes[a.callsign];
    if (c != null && now.difference(c.$1).inSeconds < 40) return c.$2;
    final stops = <Airport>[];
    for (final code in offline.routes.find(a.callsign)) {
      final p = offline.airport(code);
      if (p != null) stops.add(p);
    }
    final r = pickLeg(stops, a.at, a.onGround ? null : a.track);
    _routes[a.callsign] = (now, r);
    return r;
  }

  Future<Weather?> weather(Airport a) async {
    if (paused) {
      return Weather(13, 10, 26, null, 1021, 'clear', tr('10 km or more'), 'Sample report');
    }
    if (!useWeather) return null;
    final c = _weather[a.icao];
    if (c != null && DateTime.now().difference(c.$1).inMinutes < 10) return c.$2;
    try {
      final body = await _get(
          'https://aviationweather.gov/api/data/metar?ids=${a.icao}&format=json');
      final w = body.trim().isEmpty ? null : Weather.parse(body);
      _weather[a.icao] = (DateTime.now(), w);
      return w;
    } catch (_) {
      return c?.$2;
    }
  }

  /// What is already known, without asking.
  Weather? knownWeather(Airport a) => _weather[a.icao]?.$2;

  /// Weather for several airports with one question.
  Future<void> weatherMany(Iterable<Airport> list) async {
    if (paused || !useWeather) return;
    final now = DateTime.now();
    final ask = [
      for (final a in list)
        if (a.icao.length == 4 &&
            (_weather[a.icao] == null ||
                now.difference(_weather[a.icao]!.$1).inMinutes >= 12))
          a.icao
    ].take(40).toList();
    if (ask.isEmpty) return;
    for (final k in ask) {
      _weather[k] = (now, _weather[k]?.$2);
    }
    try {
      final body = await _get(
          'https://aviationweather.gov/api/data/metar?ids=${ask.join(',')}&format=json');
      if (body.trim().isEmpty) return;
      for (final m in jsonDecode(body) as List) {
        final k = '${(m as Map)['icaoId']}';
        if (ask.contains(k)) _weather[k] = (now, Weather.from(m.cast<String, dynamic>()));
      }
      notifyListeners();
    } catch (_) {
      // Tried again in a few minutes.
    }
  }

  /// The nearest airport to a plane that reports its weather.
  Future<(Airport, Weather)?> weatherBelow(LatLon p) async {
    final near = [
      for (final a in offline.airports)
        if (a.size >= 2 && (a.lat - p.lat).abs() < 4 && distanceKm(a.at, p) < 350) a
    ]..sort((x, y) => distanceKm(x.at, p).compareTo(distanceKm(y.at, p)));
    final some = near.take(10).toList();
    await weatherMany(some);
    for (final a in some) {
      if (_weather[a.icao]?.$2 case final w?) return (a, w);
    }
    return null;
  }

  @visibleForTesting
  void putWeather(String icao, Weather w) => _weather[icao] = (DateTime.now(), w);

  @override
  void dispose() {
    rest();
    _http.close(force: true);
    super.dispose();
  }
}
