part of '../main.dart';

class SmsService {
  static const channel = MethodChannel('com.example.call_dial/sms');

  static Future<bool> isDefaultSmsApp() async =>
      await channel.invokeMethod<bool>('isDefaultSmsApp') ?? false;

  static Future<bool> requestDefaultSmsApp() async =>
      await channel.invokeMethod<bool>('requestDefaultSmsApp') ?? false;

  static Future<List<Map<String, dynamic>>> getMessages() async {
    final rows = await channel.invokeListMethod<dynamic>('getSmsMessages');
    return (rows ?? const <dynamic>[])
        .whereType<Map>()
        .map((row) => row.map((key, value) => MapEntry(key.toString(), value)))
        .toList();
  }

  static Future<void> markRead(int id) async {
    await channel.invokeMethod<bool>('markSmsRead', {'id': id});
  }

  static Future<Map<String, dynamic>> consumeLaunchRequest() async {
    final request = await channel.invokeMapMethod<String, dynamic>(
      'consumeSmsLaunchRequest',
    );
    return request ?? const {};
  }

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
