/// The name to greet someone by: their first name, keeping a leading
/// abbreviation with the next word ("Ma. Elena B. Villanueva" → "Ma. Elena",
/// not "Ma."). Returns [fallback] for an empty name.
String greetingName(String? fullName, {required String fallback}) {
  final parts = (fullName ?? '')
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();

  if (parts.isEmpty) return fallback;
  if (parts.first.endsWith('.') && parts.length > 1) {
    return '${parts[0]} ${parts[1]}';
  }
  return parts.first;
}
