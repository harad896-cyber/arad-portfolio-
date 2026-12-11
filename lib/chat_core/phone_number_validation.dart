/// اعتبارسنجی شماره موبایل در قالب استاندارد بین‌المللی E.164.
bool isValidE164PhoneNumber(String value) {
  // Allow ordinary visual spaces between digits, but reject other whitespace
  // and punctuation so the accepted format remains predictable.
  final normalized = value.trim().replaceAll(' ', '');
  return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(normalized);
}
