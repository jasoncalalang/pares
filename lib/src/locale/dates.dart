const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// `27 Dec`, or `27 Dec 2025` when [day] is not in [now]'s year. Reads the
/// fields of [day] as they are, so pass a local time.
String formatDay(DateTime day, {required DateTime now}) =>
    '${day.day} ${_months[day.month - 1]}'
    '${day.year == now.year ? '' : ' ${day.year}'}';

/// `4:05 PM`.
String formatTime(DateTime at) {
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '$hour:${at.minute.toString().padLeft(2, '0')} '
      '${at.hour < 12 ? 'AM' : 'PM'}';
}
