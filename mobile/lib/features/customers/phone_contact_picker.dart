import 'package:flutter/services.dart';

class PhoneContactSelection {
  const PhoneContactSelection({required this.name, required this.phone});

  final String name;
  final String phone;
}

class PhoneContactPicker {
  static const _channel = MethodChannel('co.ke.lipatrack/phone_contacts');

  static Future<PhoneContactSelection?> pick() async {
    final contact =
        await _channel.invokeMapMethod<String, String>('pickPhoneContact');
    if (contact == null) return null;
    final name = contact['name']?.trim() ?? '';
    final phone = contact['phone']?.trim() ?? '';
    if (name.isEmpty && phone.isEmpty) {
      throw const FormatException('The selected contact has no name or phone.');
    }
    return PhoneContactSelection(name: name, phone: phone);
  }
}
