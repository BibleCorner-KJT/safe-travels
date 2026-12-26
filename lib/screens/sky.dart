// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../geo.dart';
import '../i18n.dart';
import '../live.dart';
import '../looks.dart';
import '../offline.dart';
import '../pilgrim.dart';
import '../sky.dart';
import '../store.dart';
import '../widgets.dart';
import '../world.dart';
import 'find.dart';
import 'map_screen.dart';
import 'flight.dart';

/// A plane in the sky around the person.
class _Seen {
  final Aircraft a;
  final Vec dir, nose, wing;
  final double km;
  Offset? at;
  _Seen(this.a, this.dir, this.nose, this.wing, this.km);
}

/// Something that never moves, on the horizon.
typedef _Far = (String, Vec, double, bool);

/// Hold the phone up and see which plane that is, and where it goes: through
/// the camera, or on a painted sky that can be turned with the finger.
class SkyScreen extends StatefulWidget {
  /// The plane to look for, when opened from a flight.
  final Aircraft? plane;

  /// Another moment than now, to draw the sky of a given hour.
  final DateTime? when;
  final LatLon? from;

  /// The compass direction to look at first.
  final double? toward;
  const SkyScreen({super.key, this.plane, this.when, this.from, this.toward});
  @override
  State<SkyScreen> createState() => _SkyScreenState();
}

class _SkyScreenState extends State<SkyScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final frame = ValueNotifier(0);
  late final Ticker _tick = createTicker((_) => _draw());
  StreamSubscription<List<double>>? _held;
  Timer? _ask, _search;
  late LatLon me = widget.from ?? mainCamera.centre;
  bool mine = false, searching = false;
  double needle = 0, byHand = 0, sure = 3, off = -1;

  /// How high the person stands, in metres above the sea.
  double myM = 0;
  bool lining = false, _busy = false;
  int _rounds = 0, _fails = 0;
  DateTime _asked = DateTime(2000);
  DateTime? _answered;

  /// Only in memory, for opening the page again a moment later.
  static (LatLon, double, DateTime)? _here;
  Gaze gaze = Gaze.to(0, 24);
  late double az = widget.toward ?? 0;
  double up = 24;
  late bool aimed = widget.toward != null;
  bool phone = false, wantCamera = false;
  Map<String, dynamic>? camera;
  String note = '';
  Aircraft? chosen;
  List<_Seen> seen = const [];
  List<_Far> far = const [];
  DateTime _sorted = DateTime(2000);
  DateTime get now => widget.when ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    chosen = widget.plane;
    if (Platform.isAndroid) SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    _held = Native.held().listen((m) {
      if (m.length < 10) return;
      final g = Gaze.phone(m, needle + byHand);
      gaze = phone ? gaze.steady(g) : g;
      sure = m[9];
      if (m.length > 10) off = m[10];
      if (!phone && mounted) setState(() => phone = true);
    }, onError: (_) {});
    _moved();
    _tick.start();
    live.hold = true;
    _find();
    _around();
    _ask = Timer.periodic(const Duration(milliseconds: 400), (_) => _around());
  }

  /// Uses the place that the phone knows already, and searches for a better
  /// one by itself once the person has allowed it.
  Future<void> _find() async {
    if (widget.from != null || widget.when != null) return;
    if (_here case (final p, final m, final t)? when DateTime.now().difference(t).inMinutes < 10) _stand(p, m);
    final l = await Native.lastPlace();
    if (l == null || !mounted) return;
    if (l.length > 2 && !mine) _stand(LatLon(l[0], l[1]), l[2]);
    unawaited(_locate());
  }

  void _stand(LatLon p, double alt) {
    me = p;
    myM = alt.isFinite ? alt.clamp(-400.0, 9000.0) : 0;
    _here = (p, myM, DateTime.now());
    _rounds = 0;
    _answered = null;
    _asked = DateTime(2000);
    _moved();
    _around();
    if (mounted) setState(() => mine = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick.dispose();
    _held?.cancel();
    _ask?.cancel();
    _search?.cancel();
    live.hold = false;
    Native.locateStop();
    Native.skyClose();
    if (Platform.isAndroid) SystemChrome.setPreferredOrientations(const []);
    frame.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // The camera is off whenever the app is not on the screen.
    if (s == AppLifecycleState.paused) {
      _search?.cancel();
      searching = false;
      Native.skyClose();
      if (mounted) setState(() => camera = null);
    }
    if (s == AppLifecycleState.resumed && wantCamera && camera == null) _camera();
  }

  /// Planes around here. The networks get the place rounded to a tenth of a
  /// degree, about ten kilometres, never the place itself.
  ///
  /// First the near ones, for a quick answer, then as far as one can see. An
  /// unanswered question is asked again after a second, not after ten.
  Future<void> _around() async {
    final t = DateTime.now(), fresh = _answered != null && _fails == 0;
    if (_busy || widget.when != null || t.difference(_asked).inMilliseconds < (_rounds > 1 && fresh ? 4000 : 1000)) return;
    _busy = true;
    final from = me;
    double r(double v) => (v * 10).round() / 10;
    try {
      final ok = await live.sky(LatLon(r(me.lat), r(me.lon)), _rounds == 0 ? 35 : 65, first: _rounds < 2);
      if (!mounted) return;
      if (ok == null || from != me) return;
      _asked = DateTime.now();
      if (ok) {
        _rounds++;
        _fails = 0;
        _answered = DateTime.now();
        _sorted = DateTime(2000);
      } else {
        _fails++;
      }
      setState(() {});
    } finally {
      _busy = false;
    }
  }

  void _moved() {
    Native.skyNorth(me.lat, me.lon).then((v) => needle = v).catchError((_) => 0.0);
    const jerusalem = LatLon(31.7785, 35.2297);
    _Far to(String name, LatLon p, bool holy) => (name, Vec.at(bearing(me, p), 0), distanceKm(me, p), holy);
    const places = {
      'sinai': ('Mount Sinai', LatLon(28.5559, 33.9760)),
      'athos': ('Mount Athos', LatLon(40.2572, 24.2453)),
      'city': ('Constantinople', LatLon(41.0086, 28.9802)),
    };
    final home = store.skyPlaces.contains('home') ? offline.airport(store.homePort) : null;
    final ports = [
      for (final a in offline.airports)
        if (a.size == 3 && a != home && (a.lat - me.lat).abs() < 1.2) to(a.code, a.at, false)
    ]..sort((a, b) => a.$3.compareTo(b.$3));
    far = [
      if (distanceKm(me, jerusalem) > 3) to(tr('Jerusalem'), jerusalem, true),
      for (final MapEntry(key: k, value: (name, p)) in places.entries)
        if (store.skyPlaces.contains(k) && distanceKm(me, p) > 1) to(tr(name), p, true),
      if (home != null && distanceKm(me, home.at) > 1) to(tr('My home'), home.at, false),
      for (final p in ports.take(4)) if (p.$3 < 110) p,
    ];
    _sorted = DateTime(2000);
  }

  void _sort() {
    final t = now, l = <_Seen>[];
    for (final a in live.planes.values) {
      // Some send "on the ground" while they fly; their speed tells better.
      if (a.onGround && (a.speedKt ?? 0) < 90 || (a.lat - me.lat).abs() > 2.2) continue;
      if (widget.when == null && t.difference(a.seen).inSeconds > 100) continue;
      final ft = a.onGround ? null : a.geomFt ?? a.altFt;
      final p = widget.when == null ? a.atTime(t) : a.at, m = ft == null ? guessedM(a.speedKt) : ft * .3048;
      final d = towards(me, myM, p, m);
      // Lower or farther than this nobody can see it with the naked eye.
      final km = slant(me, p, m - myM);
      if ((d.height < 2.5 || km > 110) && a != chosen) continue;
      final track = a.track ?? 0;
      l.add(_Seen(a, d, towards(me, myM, destination(p, track, 1), m), towards(me, myM, destination(p, track + 90, 1), m), km));
    }
    l.sort((a, b) => a.km.compareTo(b.km));
    final aim = l.where((s) => s.a == chosen).firstOrNull ?? l.where((s) => s.dir.height > 6).firstOrNull;
    if (!aimed && !phone && aim != null) {
      aimed = true;
      az = aim.dir.azimuth;
      final z = MediaQuery.sizeOf(context);
      up = z.width > z.height ? (aim.dir.height + 2).clamp(12.0, 70.0) : (aim.dir.height + 9).clamp(21.0, 70.0);
    }
    final n = seen.length;
    seen = l.take(60).toList();
    if (n != seen.length && mounted) setState(() {});
  }

  void _draw() {
    if (!mounted) return;
    final t = DateTime.now();
    if (t.difference(_sorted).inMilliseconds > 250) {
      _sorted = t;
      _sort();
    }
    if (!phone) gaze = Gaze.to(az, up);
    frame.value++;
  }

  Future<void> _camera() async {
    if (camera != null) {
      wantCamera = false;
      setState(() => camera = null);
      await Native.skyClose();
      return;
    }
    wantCamera = true;
    try {
      final c = await Native.skyOpen();
      if (!mounted || !wantCamera) {
        await Native.skyClose();
        return;
      }
      setState(() { camera = c; note = ''; });
    } catch (e) {
      wantCamera = false;
      if (mounted) {
        setState(() => note = e == 'denied'
            ? tr('Without the camera you still have the painted sky.')
            : tr('The camera could not be opened.'));
      }
    }
  }

  Future<void> _locate() async {
    _search?.cancel();
    setState(() { searching = true; note = tr('Looking for satellites. It is quickest outside.'); });
    Future<void> once() async {
      try {
        final l = await Native.locate();
        if (l == null || !mounted || !searching) return;
        _search?.cancel();
        await Native.locateStop();
        final p = LatLon(l[0], l[1]);
        searching = false;
        note = '';
        // Only a real difference starts the search for planes again.
        if (mine && distanceKm(p, me) < 3) {
          me = p;
          myM = l[2].isFinite ? l[2].clamp(-400.0, 9000.0) : myM;
          _here = (p, myM, DateTime.now());
          _moved();
          setState(() {});
        } else {
          _stand(p, l[2]);
        }
      } catch (e) {
        _search?.cancel();
        if (mounted) {
          setState(() {
            searching = false;
            note = e == 'off'
                ? tr('Location is switched off on this phone. Switch it on in the phone\'s settings; it also works in flight mode.')
                : tr('No permission for the location. You can choose an airport close to you.');
          });
        }
      }
    }

    _search = Timer.periodic(const Duration(seconds: 2), (_) => once());
    await once();
  }

  Future<void> _pick() async {
    final a = await Navigator.of(context).push(MaterialPageRoute<Airport>(builder: (_) => PickAirport(tr('Where are you?'))));
    if (a == null || !mounted) return;
    _search?.cancel();
    Native.locateStop();
    _stand(a.at, 0);
    aimed = false;
    _here = null;
    setState(() { mine = searching = false; note = ''; });
  }

  double _focal(Size s) {
    final c = camera;
    if (c == null) return s.longestSide * .92;
    final (w, h) = _upright(c);
    return (c['focal'] as num) * math.max(s.width / w, s.height / h);
  }

  (double, double) _upright(Map<String, dynamic> c) {
    final w = (c['w'] as num).toDouble(), h = (c['h'] as num).toDouble();
    return (c['turn'] as int) % 180 == 90 ? (h, w) : (w, h);
  }

  Widget _picture(Map<String, dynamic> c) {
    final (w, h) = _upright(c);
    final t = Texture(textureId: c['id'] as int);
    return ClipRect(
        child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
                width: w,
                height: h,
                child: c['upright'] == true ? t : RotatedBox(quarterTurns: (c['turn'] as int) ~/ 90, child: t))));
  }

  void _drag(Offset d, Size s) {
    final k = 57.3 / _focal(s);
    if (phone) {
      // Corrects a compass that is a little off.
      byHand = (byHand - d.dx * k + 540) % 360 - 180;
    } else {
      aimed = true;
      az = (az - d.dx * k) % 360;
      up = (up + d.dy * k).clamp(-25.0, 88.0);
    }
  }

  /// Turns the painted sky until the sun, the moon or a plane stands where the
  /// person sees it.
  void _line() {
    final t = now, sun = lightOver(me, sunAt(t)), moon = lightOver(me, moonOver(t));
    final hit = lineUp(gaze.ahead, [
      if (sun.height > 1) (tr('the sun'), sun),
      if (moon.height > 3 && moonLit(t) > .1) (tr('the moon'), moon),
      for (final s in seen)
        if (s.km < 45 && s.dir.height > 8) (_name(s.a), s.dir),
    ]);
    if (hit == null) return say(tr('Nothing known stands there. Try the sun, the moon or a plane.'));
    setState(() {
      byHand = (byHand + hit.$2 + 540) % 360 - 180;
      lining = false;
    });
    say(tr('Lined up with {0}', [hit.$1]));
  }

  /// Which places are shown besides Jerusalem.
  void _places() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.surface,
      builder: (c) => StatefulBuilder(
          builder: (c, again) => SafeArea(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(tr('Places in the sky view'), style: txt(22, w: 700)),
                    const SizedBox(height: 4),
                    Text(tr('Jerusalem is always shown. Which others would you like?'), style: txt(15, c: pal.muted)),
                    const SizedBox(height: 8),
                    for (final (id, name, more) in [
                      ('sinai', tr('Mount Sinai'), tr("Saint Catherine's Monastery")),
                      ('athos', tr('Mount Athos'), tr('The holy mountain in Greece')),
                      ('city', tr('Constantinople'), tr('Hagia Sophia, in Istanbul')),
                      ('home', tr('My home'), offline.airport(store.homePort)?.place ?? tr('Choose the airport of your home')),
                    ])
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: pal.accent,
                          title: Text(name, style: txt(17, w: 600)),
                          subtitle: Text(more, style: txt(14, c: pal.muted)),
                          value: store.skyPlaces.contains(id),
                          onChanged: (v) async {
                            if (v && id == 'home') {
                              final a = await Navigator.of(c).push(MaterialPageRoute<Airport>(builder: (_) => PickAirport(tr('Choose the airport of your home'))));
                              if (a == null) return;
                              store.homePort = a.iata.isEmpty ? a.icao : a.iata;
                            }
                            store.change(() => v ? store.skyPlaces.add(id) : store.skyPlaces.remove(id));
                            _moved();
                            if (c.mounted) again(() {});
                          }),
                  ])))));

  void _tap(Offset p) {
    _Seen? best;
    var near = 46.0;
    for (final s in seen) {
      final d = s.at == null ? 999.0 : (s.at! - p).distance;
      if (d < near) {
        near = d;
        best = s;
      }
    }
    setState(() => chosen = best?.a);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: const Color(0xFF0B1A26),
      body: LayoutBuilder(builder: (context, b) {
        final size = b.biggest, side = MediaQuery.paddingOf(context);
        return Stack(fit: StackFit.expand, children: [
          if (camera case final c?) _picture(c),
          Semantics(
              label: tr('Sky view'),
              child: GestureDetector(
                  onPanUpdate: (d) => _drag(d.delta, size),
                  onTapUp: (d) => _tap(d.localPosition),
                  child: CustomPaint(painter: _SkyPainter(this, _focal(size)), size: size))),
          Positioned(
              left: 14, right: 14, top: side.top + 12,
              child: Row(children: [
                SquareButton(Icons.arrow_back_rounded, 'Back', () => Navigator.of(context).pop()),
                const SizedBox(width: 10),
                Expanded(child: _where()),
                if (Platform.isAndroid) ...[
                  const SizedBox(width: 10),
                  SquareButton(camera == null ? Icons.photo_camera_outlined : Icons.landscape_outlined,
                      camera == null ? 'Look through the camera' : 'Painted sky', _camera, on: camera != null),
                ],
              ])),
          PositionedDirectional(
              end: 14, top: side.top + 72,
              child: Column(children: [
                SquareButton(Icons.church_outlined, tr('Places in the sky view'), _places),
                if (phone) ...[
                  const SizedBox(height: 8),
                  SquareButton(Icons.filter_center_focus_rounded, tr('Line up'), () => setState(() => lining = !lining), on: lining),
                ],
              ])),
          Positioned(left: 14, right: 14, bottom: 14, child: _below()),
        ]);
      }));

  Widget _where() => Material(
      color: pal.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: Platform.isAndroid && !mine && !searching ? _locate : _pick,
          child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(children: [
                Icon(mine ? Icons.my_location_rounded : Icons.place_outlined, size: 20, color: pal.accent),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(mine ? tr('From where you are') : tr('Seen from {0}', [offline.cityNear(me) ?? tr('the middle of your map')]),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: txt(15, w: 700, h: 1.2)),
                  Text(searching ? tr('Searching') : Platform.isAndroid && !mine ? tr('Use my location') : tr('Choose another place'),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: txt(13, c: pal.accent, h: 1.2)),
                ])),
              ]))));

  Widget _below() {
    final a = chosen, s = seen.where((x) => x.a == a).firstOrNull;
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Material(
                color: pal.surface,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: lining ? _lineCard() : a != null ? _plane(a, s) : _sum()))));
  }

  Widget _plane(Aircraft a, _Seen? s) {
    final r = live.routeOf(a);
    return Row(children: [
      if (hasBadge(a.callsign)) ...[AirlineFin(a.callsign, size: 34), const SizedBox(width: 12)],
      Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(_name(a), style: txt(19, w: 700, h: 1.2)),
        if (r != null) Text(tr('{0} to {1}', [r.from.place, r.to.place]), style: txt(15, w: 600)),
        Text(
            s == null
                ? tr('Not in your sky now')
                : [offline.typeName(a.type), a.altFt == null || a.onGround ? tr('height unknown') : altText(a.altFt), distText(s.km)].where((x) => x.isNotEmpty).join(', '),
            style: txt(14, c: pal.muted)),
      ])),
      const SizedBox(width: 10),
      Chip2(tr('Details'), true, () => go(FlightScreen(a))),
      IconButton(tooltip: tr('Close'), onPressed: () => setState(() => chosen = null), icon: Icon(Icons.close_rounded, color: pal.muted)),
    ]);
  }

  Widget _lineCard() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Put the cross on something you really see'), style: txt(17, w: 700)),
        Text(tr('The sun, the moon or a plane. Then tap Line up, and everything stands in its right place. Never look straight into the sun.'), style: txt(14, c: pal.muted)),
        const SizedBox(height: 10),
        BigButton('Line up', _line, icon: Icons.filter_center_focus_rounded),
      ]);

  /// Never says that the sky is empty before somebody has answered.
  String get _state {
    if (seen.isNotEmpty) {
      return Platform.isAndroid && !mine && widget.when == null
          ? tr('{0} planes over {1}', [seen.length, offline.cityNear(me) ?? tr('the middle of your map')])
          : tr('{0} planes in your sky', [seen.length]);
    }
    final a = _answered;
    if (widget.when != null || a != null && DateTime.now().difference(a).inSeconds < 25) return tr('No plane in your sky right now');
    return _fails > 1 || a != null ? tr('No answer yet. Trying again.') : tr('Looking for planes');
  }

  Widget _sum() => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(_state, style: txt(17, w: 700)),
        Text(
            note.isNotEmpty
                ? note
                : phone && !mine && !searching
                    ? tr('This is the sky over {0}. Tap Use my location above for your own.', [offline.cityNear(me) ?? tr('the middle of your map')])
                    : phone && off > 20
                        ? tr('The compass may be {0} degrees off. Tap Line up to correct it.', [off.round()])
                : phone && sure < 2
                    ? tr('The compass is not sure. Move the phone in the shape of an 8.')
                    : phone
                        ? tr('Hold the phone up and turn around. If a plane stands beside its place, tap Line up.')
                        : tr('Drag to look around. Tap a plane to see where it goes.'),
            style: txt(14, c: note.isNotEmpty ? pal.accent : pal.muted)),
        if (camera != null) Text(tr('The camera picture stays on this screen. It is never saved or sent.'), style: txt(13, c: pal.muted)),
      ]);
}

String _name(Aircraft a) =>
    a.callsign.isEmpty ? (a.reg.isEmpty ? a.hex.toUpperCase() : a.reg) : offline.flightLabel(a.callsign);

class _SkyPainter extends CustomPainter {
  final _SkyScreenState s;
  final double f;
  _SkyPainter(this.s, this.f) : super(repaint: s.frame);

  static final Map<String, TextPainter> _texts = {};
  static TextPainter _text(String t, double size, int w, Color c) {
    if (_texts.length > 300) _texts.clear();
    return _texts['$t|$size|$w|${c.toARGB32()}|$lang'] ??= TextPainter(
        text: TextSpan(text: t, style: txt(size, w: w, c: c, h: 1.2)),
        textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
      ..layout(maxWidth: 190);
  }

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;

  /// Night, dawn or day, at a height above the horizon.
  static Color _air(double h, double sun) {
    final day = ((sun + 3) / 14).clamp(0.0, 1.0), dusk = (1 - (sun + 2).abs() / 11).clamp(0.0, 1.0);
    final k = math.pow((h / 75).clamp(0.0, 1.0), .6).toDouble();
    final night = _mix(const Color(0xFF16324A), const Color(0xFF050B16), k);
    final blue = _mix(const Color(0xFFB9DDF0), const Color(0xFF2468A6), k);
    final gold = _mix(const Color(0xFFF2A65A), const Color(0xFF22406B), math.min(1, k * 1.7));
    return _mix(_mix(night, blue, day), gold, dusk * .85);
  }

  static double _hill(double az) {
    final a = az * math.pi / 180;
    return 1.6 + .9 * math.sin(3 * a + .4) + .7 * math.sin(7 * a + 1.3) + .4 * math.sin(17 * a) + .2 * math.sin(41 * a + 2);
  }

  @override
  void paint(Canvas canvas, Size z) {
    final g = s.gaze, mid = z.center(Offset.zero), t = s.now, painted = s.camera == null;
    canvas.clipRect(Offset.zero & z);
    final sunDir = lightOver(s.me, sunAt(t)), sun = sunDir.height;
    final dark = ((-sun - 3) / 9).clamp(0.0, 1.0);
    Offset? spot(Vec v) => g.spot(v, mid, f);
    bool on(Offset p, [double m = 0]) => (Offset.zero & z).inflate(m).contains(p);

    if (painted) {
      // The way up on the screen, and the colours of the air along it.
      var u = Offset(g.right.u, -g.up.u);
      u = u.distance < .01 ? const Offset(0, -1) : u / u.distance;
      final half = z.longestSide * .8, look = g.ahead.height;
      const n = 14;
      final pts = <Offset>[], cols = <Color>[], wide = Offset(-u.dy, u.dx) * z.longestSide;
      for (var i = 0; i <= n; i++) {
        final x = -half + 2 * half * i / n, c = _air(look + math.atan(x / f) * 57.3, sun);
        pts.addAll([mid + u * x - wide, mid + u * x + wide]);
        cols.addAll([c, c]);
      }
      // Bands of colour that run into each other. A gradient with many steps draws black lines on some phones.
      canvas.drawVertices(ui.Vertices(ui.VertexMode.triangleStrip, pts, colors: cols), BlendMode.dst, Paint());
    } else {
      // The camera picture is kept a little darker, so that writing is easy to read.
      canvas.drawRect(Offset.zero & z, Paint()..color = const Color(0x22000000));
    }

    if (dark > 0) _night(canvas, spot, on, t, dark * (painted ? 1 : .7), painted);
    if (spot(sunDir) case final p? when on(p, 200) && sun > -4 && painted) {
      canvas.drawCircle(p, 190, Paint()..shader = RadialGradient(colors: [
        _mix(const Color(0xCCFFB45E), const Color(0xCCFFF6D8), sun / 15), const Color(0x00FFE9B0)
      ]).createShader(Rect.fromCircle(center: p, radius: 190)));
      canvas.drawCircle(p, 17, Paint()..color = _mix(const Color(0xFFFFC98A), const Color(0xFFFFFBEA), sun / 15));
    }
    final moon = lightOver(s.me, moonOver(t));
    if (spot(moon) case final p? when on(p, 60) && moon.height > -2 && (painted || dark > 0)) {
      _moon(canvas, p, moonLit(t), spot(sunDir), g, sunDir, dark);
    }
    _horizon(canvas, z, spot, on, painted, sun);
    _planes(canvas, z, mid, spot, on, painted);
    _jerusalem(canvas, z, mid, spot, on, painted);
    if (s.lining) {
      final p = Paint()..color = Colors.white..strokeWidth = 2.4..style = PaintingStyle.stroke;
      canvas.drawCircle(mid, 30, Paint()..color = const Color(0x55000000)..strokeWidth = 6..style = PaintingStyle.stroke);
      canvas.drawCircle(mid, 30, p);
      for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
        canvas.drawLine(mid + d * 12, mid + d * 44, p);
      }
    }
  }

  /// Always there: an arrow at the edge towards Jerusalem, until one faces it.
  void _jerusalem(Canvas canvas, Size z, Offset mid, Offset? Function(Vec) spot, bool Function(Offset, [double]) on, bool painted) {
    final j = s.far.firstOrNull;
    if (j == null || !j.$4) return;
    final (name, d, km, _) = j;
    final p0 = spot(Vec.at(d.azimuth, painted ? 4.6 : 1.5));
    if (p0 != null && Rect.fromLTRB(20, 130, z.width - 20, z.height - 110).contains(p0)) return;
    var to = Offset(d.dot(s.gaze.right), -d.dot(s.gaze.up));
    // Behind the person the shortest way would lead over the head; people turn.
    final side = (d.azimuth - s.gaze.ahead.azimuth + 540) % 360 - 180;
    if (side.abs() > 60 && s.gaze.up.u > .5) to = Offset(side.sign, 0);
    to = to.distance < .01 ? const Offset(1, 0) : to / to.distance;
    const gold = Color(0xFFFFD27A);
    final l = _text('$name, ${distText(km)}', 14, 700, gold);
    // Below the row of buttons and above the card, whichever way it points.
    final area = Rect.fromLTRB(44, 260, math.max(45, z.width - 44), math.max(261, z.height - 215));
    final c = area.center, k = math.min(area.width / 2 / math.max(to.dx.abs(), .001), area.height / 2 / math.max(to.dy.abs(), .001));
    var p = c + to * k;
    if (_arrow != null && (_arrow! - p).distance < 76) p += Offset(0, p.dy > c.dy ? -84 : 84);
    canvas.drawCircle(p, 25, Paint()..color = const Color(0xD9061018));
    canvas.drawCircle(p, 25, Paint()..color = gold..style = PaintingStyle.stroke..strokeWidth = 1.6);
    paintCross(canvas, p, 27, gold);
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate(to.direction);
    canvas.drawPath(Path()..moveTo(40, 0)..lineTo(28, -8)..lineTo(28, 8)..close(), Paint()..color = gold);
    canvas.restore();
    final q = Offset((p.dx - l.width / 2).clamp(8.0, math.max(8.0, z.width - l.width - 8)), p.dy + 34);
    canvas.drawRRect(RRect.fromRectAndRadius((q & l.size).inflate(5), const Radius.circular(9)), Paint()..color = const Color(0xD9061018));
    l.paint(canvas, q);
  }

  /// Where the arrow to a plane was drawn, so that the two never cover each other.
  static Offset? _arrow;

  static Shader _line(Offset a, Offset b, List<Color> c, List<double> st) => ui.Gradient.linear(a, b, c, st);

  /// Faint stars without a name, only for the painting, turning with the rest.
  static final _dust = () {
    final r = math.Random(7);
    return [for (var i = 0; i < 420; i++) (r.nextDouble() * 24, math.asin(r.nextDouble() * 2 - 1) * 57.3, r.nextDouble())];
  }();

  void _night(Canvas canvas, Offset? Function(Vec) spot, bool Function(Offset, [double]) on, DateTime t, double k, bool painted) {
    if (painted) {
      for (final (h, d, b) in _dust) {
        final v = lightOver(s.me, starOver(h, d, t));
        final p = v.height < 0 ? null : spot(v);
        if (p != null && on(p)) canvas.drawCircle(p, .5 + b * .8, Paint()..color = const Color(0xFFDCE8FF).withValues(alpha: (.18 + b * .4) * k));
      }
    }
    final at = <Offset?>[];
    for (final (i, x) in stars.indexed) {
      final d = lightOver(s.me, starOver(x.$2, x.$3, t));
      final p = d.height < -3 ? null : spot(d);
      at.add(p);
      if (p == null || !on(p, 20)) continue;
      final wink = .85 + .15 * math.sin(s.frame.value * .07 + i * 2.1);
      final r = (3.2 - x.$4 * .62).clamp(.9, 4.0);
      canvas.drawCircle(p, r * 3, Paint()..color = Colors.white.withValues(alpha: .10 * k * wink));
      canvas.drawCircle(p, r, Paint()..color = const Color(0xFFF3F7FF).withValues(alpha: k * wink));
      if (x.$1.isNotEmpty) {
        final l = _text(tr(x.$1), 12, 500, const Color(0xFFB9CBDD));
        l.paint(canvas, p + Offset(8, -l.height / 2));
      }
    }
    final line = Paint()..color = const Color(0xFF9FC4E8).withValues(alpha: .28 * k)..strokeWidth = 1.2;
    for (final fig in figures) {
      for (var i = 1; i < fig.length; i++) {
        final a = at[fig[i - 1]], b = at[fig[i]];
        if (a != null && b != null) canvas.drawLine(a, b, line);
      }
    }
  }

  void _moon(Canvas canvas, Offset p, double lit, Offset? sunAt, Gaze g, Vec sunDir, double dark) {
    const r = 15.0;
    // The bright side looks towards the sun, also when the sun is behind us.
    var to = Offset(sunDir.dot(g.right), -sunDir.dot(g.up));
    to = to.distance < .01 ? const Offset(1, 0) : to / to.distance;
    if (dark > 0) canvas.drawCircle(p, r * 3, Paint()..shader = RadialGradient(
        colors: [Color.fromRGBO(230, 238, 255, .28 * dark * lit), const Color(0x00E6EEFF)]).createShader(Rect.fromCircle(center: p, radius: r * 3)));
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate(to.direction);
    canvas.drawCircle(Offset.zero, r, Paint()..color = const Color(0x3B7F93AB));
    final x = (1 - 2 * lit) * r, half = Path()..addArc(Rect.fromCircle(center: Offset.zero, radius: r), -math.pi / 2, math.pi);
    final oval = Path()..addOval(Rect.fromCenter(center: Offset.zero, width: 2 * x.abs(), height: 2 * r));
    canvas.drawPath(Path.combine(x > 0 ? PathOperation.difference : PathOperation.union, half..close(), oval),
        Paint()..color = const Color(0xFFF4F1E2));
    canvas.restore();
  }

  void _horizon(Canvas canvas, Size z, Offset? Function(Vec) spot, bool Function(Offset, [double]) on, bool painted, double sun) {
    final g = s.gaze, c = g.ahead.azimuth, day = ((sun + 5) / 16).clamp(0.0, 1.0);
    if (g.ahead.height.abs() < 70) {
      for (final (lift, near, far) in [if (painted) ...const [(1.5, Color(0xFF14303A), Color(0xFF6F98A0)), (0.0, Color(0xFF08161B), Color(0xFF2E5A4C))]]) {
        final top = <Offset>[];
        final reach = math.min(62.0, math.atan(z.longestSide * .75 / f) * 57.3 + 6);
        for (var a = -reach; a <= reach; a += 1) {
          final p = spot(Vec.at(c + a, _hill(c + a + lift * 40) * (1 + lift) + lift));
          if (p != null) top.add(p);
        }
        if (top.length < 3) continue;
        // Everything below the hills, whichever way the phone is held.
        var down = Offset(-g.right.u, g.up.u);
        down = down.distance < .01 ? const Offset(0, 1) : down / down.distance;
        // A strip of triangles: filling the outline as one shape left thin lines in the sky on some phones.
        final deep = down * z.longestSide * 1.6, ink = Paint()..color = _mix(near, far, day);
        canvas.drawVertices(
            ui.Vertices(ui.VertexMode.triangleStrip, [for (final p in top) ...[p, p + deep]]), BlendMode.srcOver, ink);
        canvas.drawPoints(ui.PointMode.polygon, top, ink..strokeWidth = 2);
      }
    }
    final ink = painted ? const Color(0xFFDCE9F2) : Colors.white;
    for (var a = 0; a < 360; a += 15) {
      final p = spot(Vec.at(a.toDouble(), painted ? -3.2 : 0));
      if (p == null || !on(p, 30)) continue;
      final big = a % 45 == 0;
      if (big) {
        final l = _text(compass(a), a % 90 == 0 ? 19 : 14, 700, ink);
        if (!painted) canvas.drawCircle(p, 17, Paint()..color = const Color(0x88000000));
        l.paint(canvas, p - Offset(l.width / 2, l.height / 2));
      } else {
        canvas.drawCircle(p, 1.8, Paint()..color = ink.withValues(alpha: .6));
      }
    }
    final taken = <Rect>[];
    for (final (name, d, km, holy) in s.far) {
      final p = spot(Vec.at(d.azimuth, painted ? 4.6 : 1.5));
      if (p == null || !on(p, 80)) continue;
      final gold = holy ? const Color(0xFFFFD27A) : const Color(0xFFBFE3FF);
      final l = _text(name, holy ? 15 : 13, 700, gold), m = _text(distText(km), 12, 500, ink);
      final w = math.max(l.width, m.width) + 18, h = l.height + m.height + 8;
      final top = p - Offset(0, h + (holy ? 44 : 26));
      final box = Rect.fromLTRB(p.dx - w / 2, top.dy, p.dx + w / 2, p.dy);
      if (taken.any((o) => o.overlaps(box))) continue;
      taken.add(box.inflate(4));
      canvas.drawLine(p, Offset(p.dx, top.dy + h), Paint()..color = gold.withValues(alpha: .7)..strokeWidth = 1.5);
      if (holy) paintCross(canvas, Offset(p.dx, top.dy + h + 20), 28, gold);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(p.dx - w / 2, top.dy, w, h), const Radius.circular(10)), Paint()..color = const Color(0xB3061018));
      l.paint(canvas, Offset(p.dx - l.width / 2, top.dy + 4));
      m.paint(canvas, Offset(p.dx - m.width / 2, top.dy + 4 + l.height));
    }
  }

  void _planes(Canvas canvas, Size z, Offset mid, Offset? Function(Vec) spot, bool Function(Offset, [double]) on, bool painted) {
    final boxes = <Rect>[];
    final bar = Rect.fromLTWH(0, 0, z.width, 84), low = Rect.fromLTWH(0, z.height - 96, z.width, 96);
    var inView = false;
    // The farthest first, so that close ones lie on top.
    for (final x in s.seen.reversed) {
      final p = x.at = spot(x.dir);
      if (p == null || !on(p, 60)) {
        x.at = null;
        continue;
      }
      inView = inView || on(p, -10);
      final a = x.a, sel = a == s.chosen, shape = offline.shapeFor(a.type, a.category);
      final n = spot(x.nose), w = spot(x.wing);
      var fwd = n == null ? const Offset(0, -1) : n - p, side = w == null ? const Offset(1, 0) : w - p;
      final m = math.max(fwd.distance, side.distance);
      if (m < .01) continue;
      fwd /= m;
      side /= m;
      // Seen flat from the side a plane would be a line; it keeps some of its shape.
      if (fwd.distance < .4) fwd = fwd.distance < .01 ? Offset(-side.dy, side.dx) * .4 : fwd / fwd.distance * .4;
      if (side.distance < .4) side = side.distance < .01 ? Offset(-fwd.dy, fwd.dx) * .4 : side / side.distance * .4;
      if ((fwd.dx * side.dy - fwd.dy * side.dx).abs() < .16) {
        final q = Offset(-fwd.dy, fwd.dx) / fwd.distance * .3;
        side += (q.dx * side.dx + q.dy * side.dy) < 0 ? -q : q;
      }
      final big = (92 - 28 * math.log(x.km / 8 + 1)).clamp(32.0, 88.0) * (sel ? 1.2 : 1);
      final c = colorOf(a), tail = fwd / math.max(fwd.distance, .01);
      // Its white line in the sky.
      final end = p - tail * big * 2.6;
      canvas.drawLine(p - tail * big * .4, end, Paint()
        ..strokeWidth = big * .09
        ..strokeCap = StrokeCap.round
        ..shader = _line(p, end, const [Color(0xAAFFFFFF), Color(0x00FFFFFF)], const [0, 1]));
      if (sel) canvas.drawCircle(p, big * .8, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = c);
      final k = big / shape.size;
      canvas.save();
      canvas.transform(Matrix4(side.dx * k, side.dy * k, 0, 0, -fwd.dx * k, -fwd.dy * k, 0, 0, 0, 0, 1, 0, p.dx, p.dy, 0, 1).storage);
      canvas.drawPath(shape.path, Paint()..color = const Color(0xCC04090D)..style = PaintingStyle.stroke..strokeWidth = 2.4..strokeJoin = StrokeJoin.round);
      canvas.drawPath(shape.path, Paint()..color = c);
      canvas.restore();
    }
    for (final x in s.seen) {
      final p = x.at;
      if (p == null || !on(p)) continue;
      final a = x.a, sel = a == s.chosen, r = live.routeOf(a);
      final l = _text(_name(a), sel ? 17 : 15, 700, Colors.white);
      final m = _text([if (r != null && r.sure) r.to.place, distText(x.km)].join(', '), 13, 500, const Color(0xFFD3E2EC));
      final w = math.max(l.width, m.width) + 18, h = l.height + m.height + 8;
      final box = Rect.fromLTWH((p.dx - w / 2).clamp(6.0, math.max(6.0, z.width - w - 6)), p.dy + 34, w, h);
      if (!sel && (boxes.length > 11 || boxes.any((o) => o.overlaps(box)))) continue;
      if (box.overlaps(bar) || box.overlaps(low)) continue;
      boxes.add(box.inflate(3));
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(10)), Paint()..color = const Color(0xC4061018));
      l.paint(canvas, box.topLeft + Offset((w - l.width) / 2, 4));
      m.paint(canvas, box.topLeft + Offset((w - m.width) / 2, 4 + l.height));
    }
    // The way to the plane that is looked for, or to the closest one.
    final aim = s.seen.where((x) => x.a == s.chosen).firstOrNull ?? (inView ? null : s.seen.firstOrNull);
    _arrow = null;
    if (aim == null || aim.at != null && on(aim.at!, -20)) return;
    var to = Offset(aim.dir.dot(s.gaze.right), -aim.dir.dot(s.gaze.up));
    to = to.distance < .01 ? const Offset(1, 0) : to / to.distance;
    final e = Offset(z.width / 2 - 46, z.height / 2 - 150);
    final p = mid + to * math.min(e.dx / math.max(to.dx.abs(), .001), e.dy / math.max(to.dy.abs(), .001));
    _arrow = p;
    canvas.drawCircle(p, 27, Paint()..color = const Color(0xD9061018));
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate(to.direction);
    canvas.drawPath(Path()..moveTo(15, 0)..lineTo(-7, -11)..lineTo(-2, 0)..lineTo(-7, 11)..close(), Paint()..color = const Color(0xFF7CC4FF));
    canvas.restore();
    final l = _text(_name(aim.a), 14, 700, Colors.white);
    final q = Offset((p.dx - l.width / 2).clamp(8.0, math.max(8.0, z.width - l.width - 8)), p.dy + 32);
    canvas.drawRRect(RRect.fromRectAndRadius((q & l.size).inflate(5), const Radius.circular(9)), Paint()..color = const Color(0xD9061018));
    l.paint(canvas, q);
  }

  @override
  bool shouldRepaint(_SkyPainter o) => true;
}
