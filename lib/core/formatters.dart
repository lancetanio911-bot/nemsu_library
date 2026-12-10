// Shared value formatters used across screens.

DateTime? _parse(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}

/// Returns a `M/D/YYYY` date in local time, or [fallback] when invalid.
String formatDate(dynamic value, {String fallback = '-'}) {
  final date = _parse(value);
  if (date == null) return fallback;
  final local = date.toLocal();
  return '${local.month}/${local.day}/${local.year}';
}

/// Returns an ISO `YYYY-MM-DD` date, or [fallback] when invalid.
String formatIsoDate(dynamic value, {String fallback = '-'}) {
  final date = _parse(value);
  if (date == null) return fallback;
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// Returns a `M/D/YYYY h:mm AM/PM` date-time, or [fallback] when invalid.
String formatDateTime(dynamic value, {String fallback = '-'}) {
  final date = _parse(value);
  if (date == null) return fallback;
  final local = date.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '${local.month}/${local.day}/${local.year} $hour:$minute $period';
}

/// Wraps a value as a quoted, escaped CSV field.
String csvEscape(String value) {
  final escaped = value.replaceAll('"', '""');
  return '"$escaped"';
}
