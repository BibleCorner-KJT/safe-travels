// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

import 'dart:math' as math;
import 'dart:ui';

import 'geo.dart';
import 'world.dart';

const _r = math.pi / 180;

/// A direction or a point in the world around the person: east, north, up.
class Vec {
  final double e, n, u;
  const Vec(this.e, this.n, this.u);

  /// Towards a compass direction and a height above the horizon, in degrees.
  factory Vec.at(double azimuth, double height) => Vec(math.cos(height * _r) * math.sin(azimuth * _r),
      math.cos(height * _r) * math.cos(azimuth * _r), math.sin(height * _r));

  double dot(Vec o) => e * o.e + n * o.n + u * o.u;
  Vec cross(Vec o) => Vec(n * o.u - u * o.n, u * o.e - e * o.u, e * o.n - n * o.e);
  Vec get unit {
    final l = math.sqrt(dot(this));
    return l == 0 ? this : Vec(e / l, n / l, u / l);
  }

  /// Turned to the right, seen from above.
  Vec turned(double deg) {
    final c = math.cos(deg * _r), s = math.sin(deg * _r);
    return Vec(e * c + n * s, n * c - e * s, u);
  }

  Vec mix(Vec o, double f) => Vec(e + (o.e - e) * f, n + (o.n - n) * f, u + (o.u - u) * f);
  double get azimuth => (math.atan2(e, n) / _r + 360) % 360;
  double get height => math.asin(u.clamp(-1.0, 1.0)) / _r;
}

/// How the phone is held: its right side, its top, and where its back looks.
class Gaze {
  final Vec right, up, ahead;
  const Gaze(this.right, this.up, this.ahead);

  factory Gaze.to(double azimuth, double height) {
    final a = Vec.at(azimuth, height), r = Vec.at(azimuth + 90, 0);
    return Gaze(r, r.cross(a), a);
  }

  /// From Android's rotation matrix. [turn] leads from the compass needle to
  /// true north, and holds what the person corrected by hand.
  factory Gaze.phone(List<double> m, double turn) => Gaze(Vec(m[0], m[3], m[6]).turned(turn), Vec(m[1], m[4], m[7]).turned(turn),
      Vec(-m[2], -m[5], -m[8]).turned(turn));

  /// A little of the way to [o], which takes the trembling out of the hand.
  Gaze calmer(Gaze o, double f) {
    final a = ahead.mix(o.ahead, f).unit;
    final r = right.mix(o.right, f), x = a.cross(up.mix(o.up, f)).unit;
    return Gaze(x.dot(r) < 0 ? r.unit : x, x.cross(a), a);
  }

  /// Still when the hand only trembles, quick when the phone really turns.
  Gaze steady(Gaze o) {
    final d = math.acos(ahead.dot(o.ahead).clamp(-1.0, 1.0)) / _r;
    return calmer(o, (.07 + d * .07).clamp(.07, .65));
  }

  /// Where a direction stands on a screen with its middle at [mid]; null
  /// when it is behind the person.
  Offset? spot(Vec d, Offset mid, double focal) {
    final z = d.dot(ahead);
    if (z < .08) return null;
    return mid + Offset(d.dot(right) / z * focal, -d.dot(up) / z * focal);
  }
}

/// The direction in which something at [p], [altM] above the sea, is seen
/// from [me]. The earth is round: far planes stand lower than one thinks.
Vec towards(LatLon me, double myM, LatLon p, double altM) {
  final t = distanceKm(me, p) / earthKm;
  final h1 = earthKm + myM / 1000, h2 = earthKm + altM / 1000;
  return Vec.at(bearing(me, p), math.atan2(h2 * math.cos(t) - h1, h2 * math.sin(t)) / _r);
}

/// Finds what the person points at, and how far the compass has to be turned
/// for it. Heights can be trusted, so only what stands about as high counts.
(String, double)? lineUp(Vec ahead, List<(String, Vec)> l) {
  (String, double)? best;
  var cost = 90.0;
  for (final (name, v) in l) {
    final up = (v.height - ahead.height).abs(), side = (v.azimuth - ahead.azimuth + 540) % 360 - 180;
    if (up > 9 || side.abs() > 75 || v.height > 80) continue;
    final x = up * 4 + side.abs();
    if (x < cost) {
      cost = x;
      best = (name, side);
    }
  }
  return best;
}

/// How high a plane is taken to be when it does not say: fast ones fly high.
double guessedM(double? speedKt) => (speedKt ?? 0) > 300 ? 10000 : (speedKt ?? 0) > 160 ? 3000 : 900;

/// The distance through the air, in kilometres.
double slant(LatLon me, LatLon p, double altM) {
  final d = distanceKm(me, p), h = altM / 1000;
  return math.sqrt(d * d + h * h);
}

/// A light so far away that it only matters above which place it stands.
Vec lightOver(LatLon me, LatLon below) => Vec.at(bearing(me, below), 90 - distanceKm(me, below) / earthKm / _r);

double _days(DateTime t) => t.toUtc().difference(DateTime.utc(2000, 1, 1, 12)).inSeconds / 86400;

/// The place above which a star stands.
LatLon starOver(double raHours, double dec, DateTime t) {
  final gmst = (280.46061837 + 360.98564736629 * _days(t)) % 360;
  return LatLon(dec, wrapLon(raHours * 15 - gmst));
}

/// The place above which the moon stands, good to about half a degree.
LatLon moonOver(DateTime t) {
  final d = _days(t);
  final l = 218.316 + 13.176396 * d, m = (134.963 + 13.064993 * d) * _r, f = (93.272 + 13.229350 * d) * _r;
  final lon = (l + 6.289 * math.sin(m)) * _r, lat = 5.128 * math.sin(f) * _r;
  const e = 23.439 * _r;
  final ra = math.atan2(math.sin(lon) * math.cos(e) - math.tan(lat) * math.sin(e), math.cos(lon)) / _r;
  final dec = math.asin(math.sin(lat) * math.cos(e) + math.cos(lat) * math.sin(e) * math.sin(lon)) / _r;
  return starOver(ra / 15, dec, t);
}

/// How much of the moon is lit, from 0 to 1.
double moonLit(DateTime t) => (1 - math.cos(distanceKm(sunAt(t), moonOver(t)) / earthKm)) / 2;

/// The brightest stars: name, hours, degrees, brightness (small is bright).
const stars = <(String, double, double, double)>[
  ('Sirius', 6.752, -16.72, -1.46), ('Canopus', 6.399, -52.70, -.74), ('Arcturus', 14.261, 19.18, -.05),
  ('', 14.660, -60.84, -.27), ('Vega', 18.616, 38.78, .03), ('Capella', 5.278, 46.00, .08),
  ('Rigel', 5.242, -8.20, .13), ('Procyon', 7.655, 5.22, .34), ('', 1.629, -57.24, .46),
  ('Betelgeuse', 5.919, 7.41, .5), ('', 14.064, -60.37, .61), ('Altair', 19.846, 8.87, .77),
  ('', 12.443, -63.10, .77), ('Aldebaran', 4.599, 16.51, .85), ('Antares', 16.490, -26.43, .96),
  ('Spica', 13.420, -11.16, .97), ('', 7.755, 28.03, 1.14), ('', 22.961, -29.62, 1.16),
  ('Deneb', 20.690, 45.28, 1.25), ('', 12.795, -59.69, 1.25), ('Regulus', 10.140, 11.97, 1.35),
  ('', 7.577, 31.89, 1.58), ('', 12.519, -57.11, 1.63), ('', 5.419, 6.35, 1.64), ('', 5.604, -1.20, 1.69),
  ('', 5.679, -1.94, 1.77), ('', 5.533, -.30, 2.23), ('', 5.796, -9.67, 2.09), ('', 12.252, -58.75, 2.8),
  ('North Star', 2.530, 89.26, 1.4), ('', 11.062, 61.75, 1.79), ('', 11.031, 56.38, 2.37), ('', 11.897, 53.69, 2.44),
  ('', 12.257, 57.03, 3.31), ('', 12.900, 55.96, 1.77), ('', 13.399, 54.93, 2.27), ('', 13.792, 49.31, 1.86),
  ('', .153, 59.15, 2.27), ('', .675, 56.54, 2.23), ('', .945, 60.72, 2.47), ('', 1.430, 60.24, 2.68), ('', 1.907, 63.67, 3.37),
];

/// Lines between stars: the Great Bear, Cassiopeia, Orion, the Southern Cross.
const figures = <List<int>>[
  [30, 31, 32, 33, 30], [33, 34, 35, 36], [37, 38, 39, 40, 41], [9, 23, 26, 6, 27, 25, 9], [26, 24, 25], [12, 22], [19, 28],
];
