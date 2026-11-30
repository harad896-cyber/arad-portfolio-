/// اعتبارسنجی شماره موبایل در قالب استاندارد بین‌المللی E.164.
bool isValidE164PhoneNumber(String value) {
  final normalized = value.trim().replaceAll(RegExp(r'\s+'), '');
  return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(normalized);
}
