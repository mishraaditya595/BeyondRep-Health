/// "40 m" below 1000 m, "1 km" and "1.5 km" from 1000 m: the one place a
/// set's metres become text. Whole metres are stored, so the kilometres keep
/// every digit they need and drop trailing zeros. Metric only.
String formatSetDistance(int meters) {
  if (meters < 1000) return '$meters m';
  var km = (meters / 1000).toStringAsFixed(3);
  km = km.replaceFirst(RegExp(r'\.?0+$'), '');
  return '$km km';
}
