// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum FavKind { flight, plane, airport }

class Favourite {
  final FavKind kind;

  /// Callsign, registration or airport code.
  final String id;
  final Set<String> tags;
  bool alert;

  /// The person travelling, minutes to drive to the airport (when collecting
  /// them) and minutes from landing to the exit.
  String who;
  int? drive;
  int wait;

  /// Arrival time on the ticket, "18:35" on the clock of the destination.
  String arr;

  /// For airports: which aircraft to point out when they come near.
  final Set<String> spot;
  Favourite(this.kind, this.id,
      {Set<String>? tags, this.alert = false, this.who = '', this.drive, this.wait = 45,
      this.arr = '', Set<String>? spot})
      : tags = tags ?? {},
        spot = spot ?? {};

  Map<String, dynamic> toJson() =>
      {
        'k': kind.name,
        'id': id,
        't': tags.toList(),
        'a': alert,
        if (who.isNotEmpty) 'w': who,
        if (drive != null) 'd': drive,
        if (arr.isNotEmpty) 'r': arr,
        if (spot.isNotEmpty) 's': spot.toList(),
        'm': wait
      };

  static Favourite? fromJson(dynamic j) {
    if (j is! Map || j['id'] is! String) return null;
    final k = FavKind.values.where((e) => e.name == j['k']);
    if (k.isEmpty) return null;
    return Favourite(k.first, j['id'] as String,
        tags: {
          for (final t in (j['t'] is List ? j['t'] as List : const []))
            if (t is String) t
        },
        alert: j['a'] == true,
        who: j['w'] is String ? j['w'] as String : '',
        drive: j['d'] is int ? j['d'] as int : null,
        wait: j['m'] is int ? j['m'] as int : 45,
        arr: j['r'] is String ? j['r'] as String : '',
        spot: {
          for (final t in (j['s'] is List ? j['s'] as List : const []))
            if (t is String) t
        });
  }
}

/// A flight in the coming days, typed in from a ticket.
class Trip {
  /// The flight as it is heard on the radio, such as MEA212.
  final String callsign;

  /// Date and time of departure on the clock of the airport it leaves from.
  final String day, dep;

  /// Arrival time on the destination's clock; may be empty.
  final String arr;

  /// ICAO codes.
  final String from, to;
  final String who;
  final bool alert;

  /// The gate it leaves from and the one it arrives at, once known.
  final String gate, gateIn;

  /// The seat, such as 14A, and the minutes it takes to get to the airport.
  final String seat;
  final int? home;

  /// The airline's booking reference, as printed on the ticket.
  final String ref;
  const Trip(this.callsign, this.day, this.dep, this.arr, this.from, this.to,
      {this.who = '', this.alert = true, this.gate = '', this.gateIn = '',
      this.seat = '', this.home, this.ref = ''});

  Trip copy({String? day, String? dep, String? arr, String? gate, String? gateIn, int? home, String? ref,
          String? who, String? seat}) =>
      Trip(callsign, day ?? this.day, dep ?? this.dep, arr ?? this.arr, from, to,
          who: who ?? this.who, alert: alert, gate: gate ?? this.gate, gateIn: gateIn ?? this.gateIn,
          seat: seat ?? this.seat, home: home ?? this.home, ref: ref ?? this.ref);
  /// The same flight on the same day, whoever sits in it.
  bool together(Trip o) => callsign == o.callsign && day == o.day && from == o.from && to == o.to;
  Trip withGates({String? gate, String? gateIn}) => copy(gate: gate, gateIn: gateIn);

  /// Two people on the same flight are two entries.
  String get key => '${callsign.isEmpty ? '$from-$to' : callsign} $day${who.isEmpty ? '' : ' $who'}';
  Map<String, dynamic> toJson() => {
        'c': callsign, 'd': day, 'p': dep, 'r': arr, 'f': from, 't': to, 'w': who, 'a': alert,
        if (gate.isNotEmpty) 'g': gate,
        if (gateIn.isNotEmpty) 'h': gateIn,
        if (seat.isNotEmpty) 'e': seat,
        if (home != null) 'v': home,
        if (ref.isNotEmpty) 'b': ref,
      };
  static Trip? fromJson(dynamic j) {
    if (j is! Map) return null;
    String s(String k) => j[k] is String ? j[k] as String : '';
    if (s('c').isEmpty && s('f').isEmpty || DateTime.tryParse('${s('d')} ${s('p')}'.trim()) == null) return null;
    return Trip(s('c'), s('d'), s('p'), s('r'), s('f'), s('t'),
        who: s('w'), alert: j['a'] != false, gate: s('g'), gateIn: s('h'),
        seat: s('e'), home: j['v'] is int ? j['v'] as int : null, ref: s('b'));
  }
}

/// Somebody the person travels with. Kept on this device only: never synced
/// and never part of a shared trip.
class Traveller {
  final String name;

  /// 'me' or one of [kinds]. An older version shows the new ones as family.
  final String kind;

  /// Passport number and its last day, "2031-04-30"; both may be empty.
  final String number, until;

  /// How tickets write the name: "Marcus John" for somebody called MJ here.
  final List<String> tickets;
  const Traveller(this.name, this.kind, {this.number = '', this.until = '', this.tickets = const []});

  Traveller onTicket(String full, {String? name}) =>
      Traveller(name ?? this.name, kind, number: number, until: until, tickets: {full, ...tickets}.take(6).toList());

  static const kinds = ['wife', 'husband', 'child', 'parent', 'sibling', 'grandparent', 'family', 'friend', 'colleague', 'church'];

  /// Who belongs to "Whole family".
  static const notFamily = {'me', 'friend', 'colleague', 'church'};
  Map<String, dynamic> toJson() => {'n': name, 'k': kind, 'p': number, 'u': until, if (tickets.isNotEmpty) 'a': tickets};
  static Traveller? fromJson(dynamic j) => j is Map && j['n'] is String && j['k'] is String
      ? Traveller(j['n'] as String, j['k'] as String, number: '${j['p'] ?? ''}', until: '${j['u'] ?? ''}',
          tickets: [for (final t in (j['a'] is List ? j['a'] as List : const [])) '$t'])
      : null;
}

class WrongPassword implements Exception {}

class DamagedFile implements Exception {}

/// AES-256-GCM. A password is stretched with Argon2id first, so guessing it
/// is slow even with the file in hand.
class Vault {
  static final _aes = AesGcm.with256bits();
  static const _kdfMemory = 19456, _kdfRounds = 2;

  static List<int> random(int n) {
    final r = math.Random.secure();
    return List.generate(n, (_) => r.nextInt(256));
  }

  static Future<List<int>> stretch(String password, List<int> salt) async {
    final k = await Argon2id(
            parallelism: 1, memory: _kdfMemory, iterations: _kdfRounds, hashLength: 32)
        .deriveKeyFromPassword(password: password, nonce: salt);
    return k.extractBytes();
  }

  static Future<Map<String, dynamic>> seal(String text, List<int> key) async {
    final b = await _aes.encrypt(utf8.encode(text), secretKey: SecretKey(key));
    return {
      'n': base64Encode(b.nonce),
      'c': base64Encode(b.cipherText),
      'm': base64Encode(b.mac.bytes)
    };
  }

  static Future<String> open(Map<String, dynamic> j, List<int> key) async {
    final clear = await _aes.decrypt(
        SecretBox(base64Decode(j['c']),
            nonce: base64Decode(j['n']), mac: Mac(base64Decode(j['m']))),
        secretKey: SecretKey(key));
    return utf8.decode(clear);
  }

  static Future<String> backup(String text, String password) async {
    final salt = random(16);
    return jsonEncode({
      'app': 'safe-travels',
      'v': 1,
      's': base64Encode(salt),
      ...await seal(text, await stretch(password, salt))
    });
  }

  static Future<String> openBackup(String file, String password) async {
    final Map<String, dynamic> j;
    final List<int> salt;
    try {
      j = jsonDecode(file) as Map<String, dynamic>;
      if (j['app'] != 'safe-travels') throw DamagedFile();
      salt = base64Decode(j['s'] as String);
    } catch (_) {
      throw DamagedFile();
    }
    try {
      return await open(j, await stretch(password, salt));
    } on SecretBoxAuthenticationError {
      throw WrongPassword();
    }
  }
}

/// Small bridge to Android for what Flutter does not offer itself.
class Native {
  static const _ch = MethodChannel('safe_travels/native');

  /// Android wraps the key with its hardware-backed keystore.
  static Future<Uint8List?> wrap(List<int> key) =>
      _ch.invokeMethod<Uint8List>('wrap', Uint8List.fromList(key));
  static Future<Uint8List?> unwrap(List<int> blob) =>
      _ch.invokeMethod<Uint8List>('unwrap', Uint8List.fromList(blob));

  static Future<bool> saveFile(String name, String text) async =>
      await _ch.invokeMethod<bool>('save', {'name': name, 'text': text}) ?? false;

  /// Opens the phone's own share menu; elsewhere the text is copied.
  static Future<bool> share(String text) async {
    if (Platform.isAndroid) {
      await _ch.invokeMethod<void>('share', text);
      return true;
    }
    await Clipboard.setData(ClipboardData(text: text));
    return false;
  }

  /// Hands Android the moments at which to remind or to start watching.
  static Future<void> plan(List<Map<String, dynamic>> items, bool backup) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<void>('plan', {'items': jsonEncode(items), 'backup': backup});
    } catch (_) {
      // Asked again the next time the app opens.
    }
  }

  /// How the phone is held: nine numbers of a rotation matrix, and how sure
  /// the compass is. Ends at once on a device without such sensors.
  static Stream<List<double>> held() => !Platform.isAndroid
      ? const Stream.empty()
      : const EventChannel('safe_travels/sky')
          .receiveBroadcastStream()
          .map((l) => [for (final v in l as List) (v as num).toDouble()]);

  /// Shows what the camera sees on the page "Sky view", and nowhere else.
  /// Throws "denied", "none" or "failed".
  static Future<Map<String, dynamic>> skyOpen() async {
    try {
      return Map<String, dynamic>.from((await _ch.invokeMethod<Map<dynamic, dynamic>>('skyOpen'))!);
    } on PlatformException catch (e) {
      throw e.code;
    }
  }

  static Future<void> skyClose() async {
    if (Platform.isAndroid) await _ch.invokeMethod<void>('skyClose');
  }

  /// Degrees from the compass needle to true north.
  static Future<double> skyNorth(double lat, double lon) async =>
      Platform.isAndroid ? await _ch.invokeMethod<double>('skyNorth', {'lat': lat, 'lon': lon}) ?? 0 : 0;

  /// Opens the phone's own camera app and gives the picture back.
  static Future<Uint8List?> photo() => _ch.invokeMethod<Uint8List>('photo');

  /// Whether this phone has a fingerprint (or face) that Android trusts.
  static Future<bool> fingerThere() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('fingerThere') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Locks [key] so that only the fingerprint opens it again. Android's own
  /// chip does this; the app never sees the finger.
  static Future<Uint8List?> fingerLock(List<int> key, String title, String no) => _ch.invokeMethod<Uint8List>(
      'fingerLock', {'data': Uint8List.fromList(key), 'title': title, 'no': no});

  /// Throws 'changed' when the fingerprints of the phone were changed.
  static Future<Uint8List?> fingerOpen(List<int> blob, String title, String no) async {
    try {
      return await _ch.invokeMethod<Uint8List>(
          'fingerOpen', {'data': Uint8List.fromList(blob), 'title': title, 'no': no});
    } on PlatformException catch (e) {
      throw e.code;
    }
  }

  /// Keeps the app's picture out of the list of recent apps while it is locked.
  static Future<void> hideRecent(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<void>('hideRecent', on);
    } catch (_) {
      // Older versions of Android cannot.
    }
  }

  /// The sentences of Android's own notifications.
  static Future<void> language(Map<String, String> words) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<void>('language', jsonEncode(words));
    } catch (_) {
      // They stay in the language they were.
    }
  }

  /// Printed words in a picture, read by Tesseract inside the app.
  static Future<String> words(Uint8List png, String data) async =>
      await _ch.invokeMethod<String>('words', {'png': png, 'data': data}) ?? '';

  /// Files or a text that another app shared with PilgrimWings, once.
  static Future<List<Uint8List>> shared() async => !Platform.isAndroid
      ? const []
      : [for (final b in await _ch.invokeMethod<List<dynamic>>('shared') ?? const <dynamic>[]) if (b is Uint8List && b.isNotEmpty) b];

  static Future<void> sharePicture(Uint8List png) => _ch.invokeMethod<void>('sharePicture', png);

  static Future<void> install(String path) => _ch.invokeMethod<void>('install', path);

  /// Hands the flights to watch to Android; an empty list stops it.
  static Future<void> watch(List<Map<String, dynamic>> items, bool backup) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<void>('watch', {'items': jsonEncode(items), 'backup': backup});
    } catch (_) {
      // Android may refuse while the app is in the background; it is asked
      // again the next time the app opens.
    }
  }

  /// The phone's own position from its satellite receiver, asked for only in
  /// "On board" and "Sky view". Null while it is still searching; throws "denied" or "off".
  static Future<List<double>?> locate() async {
    try {
      final l = await _ch.invokeMethod<List<dynamic>>('locate');
      return l == null ? null : [for (final v in l) (v as num).toDouble()];
    } on PlatformException catch (e) {
      throw e.code;
    }
  }

  /// Who signed this app; empty where that cannot be told.
  static Future<String> signer() async {
    if (!Platform.isAndroid) return '';
    try {
      return await _ch.invokeMethod<String>('signer') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Where the phone already knows it is, without searching or asking for
  /// permission: null when it is not allowed, empty when it does not know.
  static Future<List<double>?> lastPlace() async {
    if (!Platform.isAndroid) return null;
    try {
      final l = await _ch.invokeMethod<List<dynamic>>('lastPlace');
      return l == null ? null : [for (final v in l) (v as num).toDouble()];
    } catch (_) {
      return null;
    }
  }

  static Future<void> locateStop() async {
    if (Platform.isAndroid) await _ch.invokeMethod<void>('locateStop');
  }

  static Future<void> askNotify() async {
    if (Platform.isAndroid) await _ch.invokeMethod<void>('askNotify');
  }

  static Future<void> notify(String title, String body) async {
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod<void>('notify', {'title': title, 'body': body});
      } else if (Platform.isLinux) {
        String q(String s) =>
            "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";
        await Process.run('gdbus', [
          'call', '--session',
          '--dest', 'org.freedesktop.portal.Desktop',
          '--object-path', '/org/freedesktop/portal/desktop',
          '--method', 'org.freedesktop.portal.Notification.AddNotification',
          'safe-travels',
          "{'title': <${q(title)}>, 'body': <${q(body)}>}"
        ]);
      }
    } catch (_) {
      // The alert is also shown inside the app.
    }
  }
}

enum StoreState { loading, locked, ready, damaged }

/// The person's own data. It is only ever written encrypted, only on this
/// device.
class Store extends ChangeNotifier {
  StoreState state = StoreState.loading;
  final Directory? _testDir;
  late Directory _dir;
  List<int>? _key;
  String? _salt;

  String theme = 'dark';

  /// What each kind of measurement is shown in.
  Map<String, String> units = {...metricUnits};
  static const metricUnits = {'speed': 'km/h', 'height': 'm', 'distance': 'km', 'temperature': '°C'};
  static const flyingUnits = {'speed': 'kt', 'height': 'ft', 'distance': 'nm', 'temperature': '°F'};
  static const unitChoices = {
    'speed': ['km/h', 'mph', 'kt'], 'height': ['m', 'ft'],
    'distance': ['km', 'mi', 'nm'], 'temperature': ['°C', '°F'],
  };
  String unit(String k) => units[k] ?? metricUnits[k]!;

  /// 'auto' follows the device.
  String language = 'auto';

  /// The three pages in the middle of the bar below.
  List<String> bar = [...firstBar];
  static const firstBar = ['map', 'trips', 'favourites'];
  static const barChoices = ['map', 'trips', 'favourites', 'airports', 'passport', 'pilgrim', 'search'];

  /// The person first, then family and friends.
  List<Traveller> people = [];

  /// Planes on the map in their airline's colour.
  bool liveries = true;

  /// Fetch aircraft photos without asking each time.
  bool photos = false;

  /// Alerts while the app is closed; prayers for named travellers; and the
  /// outside services from the Privacy page.
  bool background = true, prayers = true;
  bool backup = true, weather = true, updates = true;

  /// May the route service be asked for the way to the airport? Off until the
  /// person says yes. How they travel, and the minutes added to be safe.
  bool roads = false;

  /// May the street map be shown, to choose the place where one starts?
  bool streets = false;

  /// The language of the names on the street map: 'app', 'local' or a language.
  String mapNames = 'app';

  /// What the sky view shows besides Jerusalem, and the airport of home.
  Set<String> skyPlaces = {};
  String homePort = '';
  String travelBy = 'car';
  int margin = 20;

  /// The person's own key for official flight data, and where it is from.
  String dataKey = '', dataFrom = 'market';

  /// The games are silent until somebody wants to hear them.
  bool sounds = false;

  /// Games that wait to be continued. They stay on this device.
  Map<String, dynamic> games = {};
  Set<String> labels = {'Flight'};

  /// What is drawn on the map besides planes.
  static const themes = ['dark', 'light', 'contrast', 'colour', 'royal', 'midnight'];
  static const allLayers = ['pilgrim', 'landmarks', 'emblems', 'wildlife', 'hubs', 'night', 'weather'];
  Set<String> layers = {'landmarks', 'emblems', 'wildlife', 'hubs', 'night'};
  List<Trip> trips = [];

  /// Flights that are over. They stay on this device and are never synced.
  List<Trip> past = [];

  /// Changes one coming flight, wherever it is in the list.
  void setTrip(Trip t) {
    final i = trips.indexWhere((x) => x.key == t.key);
    if (i < 0 || jsonEncode(trips[i].toJson()) == jsonEncode(t.toJson())) return;
    change(() {
      // Times and gates are the same for everybody on that flight.
      trips = [
        for (final x in trips)
          x.key == t.key
              ? t
              : x.together(t)
                  ? x.copy(dep: t.dep, arr: t.arr, gate: t.gate, gateIn: t.gateIn, home: t.home)
                  : x
      ];
    });
  }

  /// Saves one flight for each of [names]; '' is the person themselves.
  /// [instead] are entries that the new ones replace; [over] says that they
  /// belong to the history whatever their day.
  void saveTrips(Iterable<Trip> l, {Set<String> instead = const {}, bool over = false}) => change(() {
        trips.removeWhere((x) => instead.contains(x.key));
        past.removeWhere((x) => instead.contains(x.key));
        // A flight of long ago goes straight to the history, without a time too.
        final old = DateTime.now().subtract(const Duration(days: 3)).toIso8601String().substring(0, 10);
        for (final t in l) {
          trips.removeWhere((x) => x.key == t.key);
          past.removeWhere((x) => x.key == t.key);
          (over || t.day.compareTo(old) < 0 ? past : trips).add(t);
        }
      });

  /// Everybody's name that is known, the family first.
  List<String> get names => {
        for (final p in people) if (p.kind != 'me') p.name,
        for (final t in [...trips, ...past]) if (t.who.isNotEmpty) t.who,
      }.toList();

  void _toPast(Trip t) {
    if (!past.any((x) => x.key == t.key)) past.add(t);
  }

  /// Moves flights that are over to the history.
  void archive(bool Function(Trip) over) {
    final l = [for (final t in trips) if (over(t)) t];
    if (l.isEmpty) return;
    change(() {
      l.forEach(_toPast);
      trips.removeWhere(l.contains);
    });
  }
  List<String> tagNames = ['Family', 'My trip', 'Work', 'Spotted'];
  List<Favourite> favs = [];
  double? viewLat, viewLon, viewZoom;

  /// Empty while sync is off. [syncBase] is what all devices had last time.
  String syncKey = '';
  Map<String, dynamic> syncBase = {};

  /// Set when another device deleted the copy on the website, until it is read.
  bool syncEnded = false;

  /// What to take along, and what is packed for which journey.
  List<String> packing = [...firstPacking];
  static const firstPacking = [
    'Passport or identity card', 'Visa, if you need one', 'Boarding pass', 'Phone and charger',
    'Medicines', 'Keys and wallet',
  ];
  Set<String> packed = {};

  /// Holy places the person has been to, and the colour of the passport.
  Set<String> visited = {};
  int passport = 0;

  /// Entries of a newer version of the app, kept as they are.
  Map<String, dynamic> syncOther = {};

  /// Favourites, coming flights and tags as one flat list of named entries.
  static String _person(Traveller p) => p.kind == 'me' ? 'p:me' : 'p:${p.name}';

  /// Everything that belongs to the person. How the app looks, its language
  /// and its password stay with each device.
  Map<String, dynamic> syncDoc() => {
        for (final f in favs) 'f:${f.kind.name}:${f.id}': f.toJson(),
        for (final t in trips) 't:${t.key}': t.toJson(),
        for (final t in tagNames) 'g:$t': 1,
        for (final t in past) 'h:${t.key}': t.toJson(),
        for (final p in people) _person(p): p.toJson(),
        for (final v in visited) 'v:$v': 1,
        for (final k in packing) 'k:$k': 1,
        for (final k in packed) 'c:$k': 1,
        's:cover': passport,
        's:all': 1,
        ...syncOther,
      };
  static final _known = RegExp('^[ftghpvkcs]:');

  /// The same words for the same contents, in whatever order they were added.
  static String docText(Map<String, dynamic> d) =>
      jsonEncode({for (final k in d.keys.toList()..sort()) k: d[k]});

  void takeSync(Map<String, dynamic> shared, Map<String, dynamic> d) => change(() {
        final now = syncDoc();
        syncBase = jsonDecode(jsonEncode(shared)) as Map<String, dynamic>;
        if (docText(now) == docText(d)) return;
        syncOther = {
          for (final e in d.entries)
            if (!_known.hasMatch(e.key)) e.key: e.value
        };
        // Before 0.7.0 a finished flight just vanished from the shared copy.
        final today = DateTime.now().toIso8601String().substring(0, 10);
        final gone = [
          if (!d.containsKey('s:all'))
            for (final t in trips)
              if (t.day.compareTo(today) < 0 && !d.containsKey('t:${t.key}')) t
        ];
        _takeDoc(d, now);
        gone.forEach(_toPast);
      });

  /// Things that did not change stay in the order they had.
  static List<T> _merged<T>(Map<String, dynamic> d, String p, List<T> mine, String Function(T) key,
          dynamic Function(T) json, T? Function(dynamic) read) =>
      [
        for (final x in mine)
          if (d[key(x)] case final j?) jsonEncode(j) == jsonEncode(json(x)) ? x : read(j) ?? x,
        for (final e in d.entries)
          if (e.key.startsWith(p) && !mine.any((x) => key(x) == e.key))
            if (read(e.value) case final v?) v
      ];
  static List<String> _words(Map<String, dynamic> d, String p, Iterable<String> mine) => [
        for (final t in mine) if (d.containsKey('$p$t')) t,
        for (final k in d.keys) if (k.startsWith(p) && !mine.contains(k.substring(p.length))) k.substring(p.length)
      ];

  void _takeDoc(Map<String, dynamic> d, Map<String, dynamic> now) {
    favs = _merged(d, 'f:', favs, (f) => 'f:${f.kind.name}:${f.id}', (f) => f.toJson(), Favourite.fromJson);
    trips = _merged(d, 't:', trips, (t) => 't:${t.key}', (t) => t.toJson(), Trip.fromJson);
    past = _merged(d, 'h:', past, (t) => 'h:${t.key}', (t) => t.toJson(), Trip.fromJson);
    people = _merged(d, 'p:', people, _person, (p) => p.toJson(), Traveller.fromJson);
    tagNames = _words(d, 'g:', tagNames);
    packing = _words(d, 'k:', packing);
    visited = _words(d, 'v:', visited).toSet();
    packed = _words(d, 'c:', packed).toSet();
    if (d['s:cover'] is int) passport = d['s:cover'] as int;
  }

  // --- Small things beside the main file, locked with the same key ---

  Future<String?> aside(String name) async {
    try {
      if (_key == null) return null;
      final f = File('${_dir.path}/$name.box');
      return await f.exists()
          ? await Vault.open(jsonDecode(await f.readAsString()) as Map<String, dynamic>, _key!)
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setAside(String name, String text) async {
    try {
      if (_key == null || state != StoreState.ready) return;
      await File('${_dir.path}/$name.box').writeAsString(jsonEncode(await Vault.seal(text, _key!)));
    } catch (_) {
      // Only a convenience.
    }
  }

  Store({Directory? testDir}) : _testDir = testDir;
  @visibleForTesting
  Directory? get testFolder => _testDir;

  File get _file => File('${_dir.path}/data.json');
  File get _keyFile => File('${_dir.path}/device.key');
  File get _fingerFile => File('${_dir.path}/finger.key');
  File get _triesFile => File('${_dir.path}/tries.json');

  /// 'pin' or 'password'; empty without a lock.
  String lockKind = '';

  /// Whether a fingerprint opens it too.
  bool finger = false;

  /// Minutes in the background after which it locks again.
  int lockAfter = 1;

  /// Until when the app knowingly waits for the camera or a file.
  DateTime awayUntil = DateTime(2000);
  bool _mixed = false;
  bool get hasPassword => _salt != null;

  Future<void> start() async {
    _dir = _testDir ?? await getApplicationSupportDirectory();
    await _dir.create(recursive: true);
    if (!await _file.exists()) {
      _key = await _deviceKey(create: true);
      state = StoreState.ready;
      await save();
      notifyListeners();
      return;
    }
    try {
      final j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      if (j['s'] is String) {
        _salt = j['s'] as String;
        lockKind = j['k'] == 'pin' ? 'pin' : 'password';
        _mixed = j['d'] == 1;
        finger = Platform.isAndroid && await _fingerFile.exists();
        state = StoreState.locked;
      } else {
        _key = await _deviceKey(create: false);
        _read(await Vault.open(j, _key!));
        state = StoreState.ready;
      }
    } catch (_) {
      state = StoreState.damaged;
    }
    notifyListeners();
  }

  Future<List<int>> _deviceKey({required bool create}) async {
    if (await _keyFile.exists()) {
      final b = await _keyFile.readAsBytes();
      if (!Platform.isAndroid) return b;
      return (await Native.unwrap(b))!;
    }
    if (!create) throw DamagedFile();
    final k = Vault.random(32);
    await _keyFile.writeAsBytes(Platform.isAndroid ? (await Native.wrap(k))! : k,
        flush: true);
    if (Platform.isLinux) await Process.run('chmod', ['600', _keyFile.path]);
    return k;
  }

  /// The PIN or password, stretched, and mixed with the key of this device.
  /// A copy of the files is then useless without the phone itself.
  Future<List<int>> _lockKey(String secret, String salt, bool mixed) async {
    final k = await compute(_stretch, (secret, salt));
    if (!mixed) return k;
    return (await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
            secretKey: SecretKey([...k, ...await _deviceKey(create: false)]),
            nonce: base64Decode(salt), info: utf8.encode('safe-travels lock')))
        .extractBytes();
  }

  static Future<List<int>> _stretch((String, String) x) => Vault.stretch(x.$1, base64Decode(x.$2));

  /// After five wrong tries each further one has to wait, longer every time.
  /// Kept in a file, so that closing the app does not help.
  Future<Duration> waitLeft() async {
    try {
      final j = jsonDecode(await _triesFile.readAsString()) as Map;
      final d = DateTime.fromMillisecondsSinceEpoch(j['until'] as int).difference(DateTime.now());
      // A clock that was set back does not lock the person out for years.
      return d.isNegative ? Duration.zero : d > const Duration(hours: 1) ? const Duration(hours: 1) : d;
    } catch (_) {
      return Duration.zero;
    }
  }

  Future<void> _wrong() async {
    var n = 1;
    try {
      n = ((jsonDecode(await _triesFile.readAsString()) as Map)['n'] as int) + 1;
    } catch (_) {
      // The first wrong try.
    }
    final wait = n < 5 ? 0 : math.min(3600, 30 * math.pow(2, n - 5).toInt());
    await _triesFile.writeAsString(
        jsonEncode({'n': n, 'until': DateTime.now().add(Duration(seconds: wait)).millisecondsSinceEpoch}), flush: true);
  }

  Future<bool> unlock(String secret) async {
    if (await waitLeft() > Duration.zero) return false;
    if (await _openWith(await _lockKey(secret, _salt!, _mixed))) return true;
    await _wrong();
    return false;
  }

  Future<bool> _openWith(List<int> k) async {
    try {
      _read(await Vault.open(jsonDecode(await _file.readAsString()) as Map<String, dynamic>, k));
      _key = k;
      state = StoreState.ready;
      if (await _triesFile.exists()) await _triesFile.delete();
      notifyListeners();
      return true;
    } on SecretBoxAuthenticationError {
      return false;
    }
  }

  /// Opens with the fingerprint. False when the person turned it away.
  Future<bool> unlockFinger(String title, String no) async {
    if (!finger || state != StoreState.locked) return false;
    try {
      final k = await Native.fingerOpen(await _fingerFile.readAsBytes(), title, no);
      return k != null && await _openWith(k);
    } catch (e) {
      // New fingerprints on the phone: the old key is worthless on purpose.
      if (e == 'changed') await _dropFinger();
      return false;
    }
  }

  Future<void> _dropFinger() async {
    finger = false;
    if (await _fingerFile.exists()) await _fingerFile.delete();
    notifyListeners();
  }

  Future<bool> setFinger(bool on, String title, String no) async {
    if (!on) {
      await _dropFinger();
      return true;
    }
    if (_key == null || !hasPassword) return false;
    try {
      final b = await Native.fingerLock(_key!, title, no);
      if (b == null) return false;
      await _fingerFile.writeAsBytes(b, flush: true);
      finger = true;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Checks a PIN or password without changing anything.
  Future<bool> isRight(String secret) async {
    if (_salt == null) return true;
    if (await waitLeft() > Duration.zero) return false;
    try {
      await Vault.open(jsonDecode(await _file.readAsString()) as Map<String, dynamic>, await _lockKey(secret, _salt!, _mixed));
      return true;
    } on SecretBoxAuthenticationError {
      await _wrong();
      return false;
    }
  }

  /// Locks again. What was changed is written first.
  Future<void> lock() async {
    if (!hasPassword || state != StoreState.ready) return;
    await save();
    _key = null;
    state = StoreState.locked;
    notifyListeners();
  }

  Future<void> setPassword(String? password, {bool pin = false}) async {
    await _dropFinger();
    if (password == null) {
      _key = await _deviceKey(create: true);
      _salt = null;
      _mixed = false;
      lockKind = '';
    } else {
      final s = base64Encode(Vault.random(16));
      await _deviceKey(create: true);
      _key = await _lockKey(password, s, true);
      _salt = s;
      _mixed = true;
      lockKind = pin ? 'pin' : 'password';
    }
    await save();
    notifyListeners();
  }

  /// Keeps the unreadable file beside the new one instead of deleting it.
  Future<void> startFresh() async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    if (await _file.exists()) await _file.rename('${_dir.path}/data-old-$stamp.json');
    if (await _keyFile.exists()) {
      await _keyFile.rename('${_dir.path}/device-old-$stamp.key');
    }
    _salt = null;
    _mixed = false;
    lockKind = '';
    await _dropFinger();
    _key = await _deviceKey(create: true);
    state = StoreState.ready;
    await save();
    notifyListeners();
  }

  /// A backup leaves out the sync key: it opens the copy of every device.
  String _write({bool backup = false}) => jsonEncode({
        if (!backup && syncKey.isNotEmpty) ...{'sync': syncKey, 'base': syncBase, 'other': syncOther},
        if (!backup && dataKey.isNotEmpty) 'dataKey': dataKey,
        'dataFrom': dataFrom,
        'v': 1,
        'theme': theme,
        'metric': unit('distance') == 'km',
        'units': units,
        'language': language,
        'bar': bar,
        'people': [for (final p in people) p.toJson()],
        'liveries': liveries,
        'photos': photos,
        'background': background,
        'prayers': prayers,
        'backup': backup,
        'lockAfter': lockAfter,
        'weather': weather,
        'updates': updates,
        'roads': roads,
        'streets': streets,
        'mapNames': mapNames,
        'skyPlaces': skyPlaces.toList(),
        'homePort': homePort,
        'by': travelBy,
        'margin': margin,
        'sounds': sounds,
        'games': games,
        'labels': labels.toList(),
        'tags': tagNames,
        'favs': [for (final f in favs) f.toJson()],
        'layers': layers.toList(),
        'trips': [for (final t in trips) t.toJson()],
        'past': [for (final t in past) t.toJson()],
        'packing': packing,
        'packed': packed.toList(),
        'visited': visited.toList(),
        'passport': passport,
        if (syncEnded) 'ended': true,
        'view': [viewLat, viewLon, viewZoom],
      });

  void _read(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    theme = themes.contains(j['theme'])
        ? j['theme'] as String
        : 'dark';
    units = {...j['metric'] == false ? flyingUnits : metricUnits};
    if (j['units'] is Map) {
      for (final e in unitChoices.entries) {
        final v = (j['units'] as Map)[e.key];
        if (e.value.contains(v)) units[e.key] = '$v';
      }
    }
    language = j['language'] is String ? j['language'] as String : 'auto';
    final b = [for (final v in (j['bar'] is List ? j['bar'] as List : const [])) if (barChoices.contains(v)) '$v'];
    bar = b.toSet().length == 3 ? b : [...firstBar];
    people = [
      for (final p in (j['people'] is List ? j['people'] as List : const []))
        if (Traveller.fromJson(p) case final v?) v
    ];
    liveries = j['liveries'] != false;
    photos = j['photos'] == true;
    background = j['background'] != false;
    prayers = j['prayers'] != false;
    backup = j['backup'] != false;
    lockAfter = j['lockAfter'] is int ? j['lockAfter'] as int : 1;
    weather = j['weather'] != false;
    updates = j['updates'] != false;
    roads = j['roads'] == true;
    streets = j['streets'] == true;
    mapNames = const ['app', 'local', 'en', 'fr', 'es', 'it', 'de', 'ar', 'el'].contains(j['mapNames']) ? j['mapNames'] as String : 'app';
    skyPlaces = {for (final x in j['skyPlaces'] is List ? j['skyPlaces'] as List : const []) '$x'};
    homePort = j['homePort'] is String ? j['homePort'] as String : '';
    dataKey = j['dataKey'] is String ? j['dataKey'] as String : '';
    dataFrom = j['dataFrom'] == 'rapid' ? 'rapid' : 'market';
    travelBy = const ['car', 'bike', 'foot'].contains(j['by']) ? j['by'] as String : 'car';
    margin = j['margin'] is int ? (j['margin'] as int).clamp(0, 120) : 20;
    sounds = j['sounds'] == true;
    games = j['games'] is Map ? Map<String, dynamic>.from(j['games'] as Map) : {};
    labels = {for (final l in (j['labels'] ?? const []) as List) '$l'};
    tagNames = [for (final t in (j['tags'] ?? const []) as List) '$t'];
    favs = [
      for (final f in (j['favs'] ?? const []) as List)
        if (Favourite.fromJson(f) case final v?) v
    ];
    if (j['layers'] is List) {
      layers = {for (final l in j['layers'] as List) if (allLayers.contains(l)) '$l'};
    }
    trips = [
      for (final t in (j['trips'] ?? const []) as List)
        if (Trip.fromJson(t) case final v?) v
    ];
    past = [
      for (final t in (j['past'] ?? const []) as List)
        if (Trip.fromJson(t) case final v?) v
    ];
    Set<String> set(String k) => {for (final v in (j[k] is List ? j[k] as List : const [])) '$v'};
    if (j['packing'] is List) packing = set('packing').toList();
    packed = set('packed');
    visited = set('visited');
    passport = j['passport'] is int ? j['passport'] as int : 0;
    syncEnded = j['ended'] == true;
    syncOther = j['other'] is Map ? (j['other'] as Map).cast<String, dynamic>() : {};
    syncKey = j['sync'] is String ? j['sync'] as String : '';
    syncBase = j['base'] is Map ? (j['base'] as Map).cast<String, dynamic>() : {};
    // What a newer version on another device had already shared, and this one
    // only carried along until now, is taken in instead of looking removed.
    final carried = {for (final e in syncOther.entries) if (_known.hasMatch(e.key)) e.key: e.value};
    if (carried.isNotEmpty) {
      syncOther.removeWhere((k, _) => carried.containsKey(k));
      final mine = syncDoc();
      _takeDoc({...mine, ...carried}, mine);
    }
    final v = j['view'];
    if (v is List && v.length == 3 && v.every((e) => e is num)) {
      viewLat = (v[0] as num).toDouble();
      viewLon = (v[1] as num).toDouble();
      viewZoom = (v[2] as num).toDouble();
    }
  }

  Future<void> _queue = Future.value();

  /// Writes a new file first and swaps it in, so a crash cannot leave half a
  /// file behind.
  Future<void> save() {
    if (state != StoreState.ready) return Future.value();
    return _queue = _queue.catchError((_) {}).then((_) async {
      if (_key == null) return;
      final j = {
        'v': 1,
        if (_salt != null) ...{'s': _salt, 'k': lockKind, if (_mixed) 'd': 1},
        ...await Vault.seal(_write(), _key!)
      };
      final tmp = File('${_file.path}.new');
      await tmp.writeAsString(jsonEncode(j), flush: true);
      await tmp.rename(_file.path);
    });
  }

  void change(void Function() f) {
    f();
    notifyListeners();
    save();
  }

  Favourite? fav(FavKind k, String id) {
    for (final f in favs) {
      if (f.kind == k && f.id == id) return f;
    }
    return null;
  }

  void toggle(FavKind k, String id) => change(() {
        final f = fav(k, id);
        f == null ? favs.add(Favourite(k, id)) : favs.remove(f);
      });

  Future<String> makeBackup(String password) => Vault.backup(_write(backup: true), password);

  /// Adds what the backup has to what is already here; nothing is removed.
  Future<int> mergeBackup(String file, String password) async {
    final text = await Vault.openBackup(file, password);
    final j = jsonDecode(text) as Map<String, dynamic>;
    var added = 0;
    change(() {
      for (final t in (j['tags'] ?? const []) as List) {
        if (!tagNames.contains(t)) tagNames.add('$t');
      }
      for (final r in (j['favs'] ?? const []) as List) {
        final f = Favourite.fromJson(r);
        if (f == null) continue;
        final have = fav(f.kind, f.id);
        if (have == null) {
          favs.add(f);
          added++;
        } else {
          have.tags.addAll(f.tags);
        }
      }
      for (final r in (j['trips'] ?? const []) as List) {
        final t = Trip.fromJson(r);
        if (t == null || trips.any((x) => x.key == t.key)) continue;
        trips.add(t);
        added++;
      }
      for (final r in (j['past'] ?? const []) as List) {
        final t = Trip.fromJson(r);
        if (t == null || past.any((x) => x.key == t.key)) continue;
        past.add(t);
        added++;
      }
      for (final p in (j['people'] is List ? j['people'] as List : const [])) {
        final v = Traveller.fromJson(p);
        if (v == null || people.any((x) => x.name == v.name && x.kind == v.kind)) continue;
        people.add(v);
        added++;
      }
      visited.addAll([for (final v in (j['visited'] is List ? j['visited'] as List : const [])) '$v']);
    });
    return added;
  }
}
