const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// How long ago [time] was, in words: "just now", "12 minutes ago",
/// "yesterday", "3 weeks ago". What is further back than a few weeks is
/// given by its day, "12 March", and what is further back than most of a
/// year by its month, "March 2025".
String ago(DateTime time, {DateTime? now}) {
  final passed = (now ?? DateTime.now()).difference(time);
  if (passed.inMinutes < 1) return 'just now';
  if (passed.inMinutes < 60) return passed.inMinutes == 1 ? 'a minute ago' : '${passed.inMinutes} minutes ago';
  if (passed.inHours < 24) return passed.inHours == 1 ? 'an hour ago' : '${passed.inHours} hours ago';
  if (passed.inDays < 7) return passed.inDays == 1 ? 'yesterday' : '${passed.inDays} days ago';
  if (passed.inDays < 35) return passed.inDays < 14 ? 'a week ago' : '${passed.inDays ~/ 7} weeks ago';
  final day = time.toLocal();
  final month = _months[day.month - 1];
  return passed.inDays < 300 ? '${day.day} $month' : '$month ${day.year}';
}
