/// اعتبارسنجی شماره موبایل در قالب استاندارد بین‌المللی E.164.
bool isValidE164PhoneNumber(String value) {
  // Permit visual spaces in international numbers, but reject other whitespace.
  final normalized = value.trim().replaceAll(' ', '');
  return RegExp(r'^\\+[1-9]\\d{7,14}$').hasMatch(normalized);
}
