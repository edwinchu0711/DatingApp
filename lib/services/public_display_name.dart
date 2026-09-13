/// An unavailable label is UI state, never a person's cached identity.
String? usableContactName(Object? value, {String? userId}) {
  if (value is! String) return null;
  final name = value.trim();
  if (name.isEmpty ||
      const {'對方', '(對方)', '（對方）', '暱稱暫無法取得'}.contains(name) ||
      (userId != null && name.toLowerCase() == userId.toLowerCase())) {
    return null;
  }
  return name;
}

String contactNameForDisplay(
  Object? current, {
  Object? cached,
  String? userId,
  bool? nameAvailable,
}) {
  if (nameAvailable == false) return '暱稱暫無法取得';
  return usableContactName(current, userId: userId) ??
      usableContactName(cached, userId: userId) ??
      '暱稱暫無法取得';
}
