/// اعتبارسنجی شماره موبایل در قالب استاندارد بین‌المللی E.164.
bool isValidE164PhoneNumber(String value) {
  // Only surrounding whitespace is tolerated; internal whitespace is invalid.
  final normalized = value.trim();
  return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(normalized);
}
