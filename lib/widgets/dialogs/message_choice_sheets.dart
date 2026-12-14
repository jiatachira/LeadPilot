part of '../../main.dart';

class WhatsAppChoiceSheet extends StatelessWidget {
  const WhatsAppChoiceSheet({super.key, required this.student});

  final Student student;

  @override
  Widget build(BuildContext context) {
    return MessageChoiceSheet(student: student, isSms: false);
  }
}

class SmsChoiceSheet extends StatelessWidget {
  const SmsChoiceSheet({super.key, required this.student});

  final Student student;

  @override
  Widget build(BuildContext context) {
    return MessageChoiceSheet(student: student, isSms: true);
  }
}

class MessageChoiceSheet extends StatelessWidget {
  const MessageChoiceSheet({
    super.key,
    required this.student,
    this.isSms = false,
  });

  final Student student;
  final bool isSms;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.fromLTRB(
        22,
        12,
        22,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  height: 4,
                  width: 40,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF526170)
                        : const Color(0xFFDDE3E9),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isSms ? 'Send SMS Message' : 'Send WhatsApp Message',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isSms ? 'SMS to ${student.name}' : 'Message to ${student.name}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Card(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.035),
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        isSms ? Icons.sms_outlined : Icons.chat_bubble_outline,
                        color: isSms ? const Color(0xFF2E6FA3) : null,
                      ),
                      title: const Text('Custom'),
                      subtitle: Text(
                        isSms
                            ? 'Write and send an SMS in LeadPilot'
                            : 'Open WhatsApp with a blank chat',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () =>
                          Navigator.pop(context, _MessageChoice.custom),
                    ),
                    Divider(
                      height: 1,
                      indent: 56,
                      color: theme.colorScheme.outlineVariant,
                    ),
                    ListTile(
                      leading: const Icon(Icons.text_snippet_outlined),
                      title: const Text('Template'),
                      subtitle:
                          const Text('Choose a pre-written message template'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () =>
                          Navigator.pop(context, _MessageChoice.template),
                    ),
                    Divider(
                      height: 1,
                      indent: 56,
                      color: theme.colorScheme.outlineVariant,
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Color(0xFF8B5CF6),
                      ),
                      title: Row(
                        children: [
                          const Text('Generate with AI'),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF8B5CF6)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Gemini',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF8B5CF6),
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: const Text(
                        'Personalized message based on call notes',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.pop(context, _MessageChoice.ai),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SmsComposerSheet extends StatefulWidget {
  const SmsComposerSheet({
    super.key,
    required this.initialPhone,
    required this.initialMessage,
    required this.onSend,
  });

  final String initialPhone;
  final String initialMessage;
  final Future<void> Function(String phone, String message) onSend;

  @override
  State<SmsComposerSheet> createState() => _SmsComposerSheetState();
}

class _SmsComposerSheetState extends State<SmsComposerSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _phoneController = TextEditingController(text: widget.initialPhone);
  late final _messageController =
      TextEditingController(text: widget.initialMessage);
  bool _isSending = false;
  String? _errorMessage;

  @override
  void dispose() {
    _phoneController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_isSending || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSending = true;
      _errorMessage = null;
    });

    try {
      await widget.onSend(
        _phoneController.text.trim(),
        _messageController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = switch (error.code) {
          'SMS_PERMISSION_DENIED' =>
            'SMS permission was not granted. Enable it in app settings to send messages.',
          'SMS_SEND_FAILED' =>
            'The phone could not send this SMS. Check your SIM and mobile network. ${error.message ?? ''}',
          _ => 'Could not send SMS: ${error.message ?? error.code}',
        };
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Could not send SMS: $error');
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(
        22,
        12,
        22,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    height: 4,
                    width: 40,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'New SMS',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('sms-recipient'),
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Recipient number',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: (value) => normalizeContactPhone(value ?? '').isEmpty
                      ? 'Enter a valid phone number.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('sms-message'),
                  controller: _messageController,
                  minLines: 4,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Message',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.sms_outlined),
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Enter a message to send.'
                      : null,
                ),
                const SizedBox(height: 8),
                Text(
                  'Sent from LeadPilot using your SIM. Your carrier may charge for SMS.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSending
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isSending ? null : _send,
                        icon: _isSending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send_rounded),
                        label: Text(_isSending ? 'Sending…' : 'Send SMS'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

