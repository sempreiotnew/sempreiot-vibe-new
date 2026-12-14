/// A moment as the screens say it, in the tablet's local time:
/// "14/12/2026 às 14:32". Used wherever a line says when the Central
/// confirmed something.
String dateTimeWords(DateTime at) {
  final t = at.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} às '
      '${two(t.hour)}:${two(t.minute)}';
}
