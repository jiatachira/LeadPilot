part of '../main.dart';

class SmsService {
  static const channel = MethodChannel('com.example.call_dial/sms');

  static Future<void> sendSms({
    required String phoneNumber,
    required String message,
  }) async {
    final digits = normalizeContactPhone(phoneNumber);
    if (digits.isEmpty) {
      throw ArgumentError.value(phoneNumber, 'phoneNumber', 'Invalid number');
    }
    if (message.trim().isEmpty) {
      throw ArgumentError.value(message, 'message', 'Message cannot be empty');
    }

    await channel.invokeMethod<void>('sendSms', {
      'phone': '+$digits',
      'message': message.trim(),
    });
  }
}
