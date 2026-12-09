part of '../main.dart';

class SmsInboxScreen extends StatefulWidget {
  const SmsInboxScreen({super.key});

  @override
  State<SmsInboxScreen> createState() => _SmsInboxScreenState();
}

class _SmsInboxScreenState extends State<SmsInboxScreen> {
  List<_SmsMessage> _messages = const [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMessages();
  }

  Future<void> _loadMessages() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final rows = await SmsService.getMessages();
      if (!mounted) return;
      setState(() {
        _messages = rows.map(_SmsMessage.fromMap).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        _isLoading = false;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message ?? error.code;
        _isLoading = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _isLoading = false;
      });
    }
  }

  List<_SmsConversation> get _conversations {
    final grouped = <String, List<_SmsMessage>>{};
    for (final message in _messages) {
      final key = message.threadId > 0
          ? 'thread:${message.threadId}'
          : normalizeContactPhone(message.address);
      grouped.putIfAbsent(key, () => []).add(message);
    }

    return grouped.entries.map((entry) {
      final items = entry.value;
      return _SmsConversation(
        address: items.first.address,
        latest: items.first,
        unreadCount: items.where((message) => !message.isRead).length,
      );
    }).toList()..sort((a, b) => b.latest.date.compareTo(a.latest.date));
  }

  Future<void> _openConversation(_SmsConversation conversation) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SmsConversationScreen(address: conversation.address),
      ),
    );
    if (mounted) await _loadMessages();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('SMS Inbox'),
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            onPressed: _isLoading ? null : _loadMessages,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _SmsInboxError(message: _error!, onRetry: _loadMessages)
          : _conversations.isEmpty
          ? const _SmsInboxEmptyState()
          : RefreshIndicator(
              onRefresh: _loadMessages,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: _conversations.length,
                separatorBuilder: (context, index) =>
                    const Divider(height: 1, indent: 76),
                itemBuilder: (context, index) {
                  final conversation = _conversations[index];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      foregroundColor: theme.colorScheme.onPrimaryContainer,
                      child: const Icon(Icons.person_outline_rounded),
                    ),
                    title: Text(
                      conversation.address,
                      style: TextStyle(
                        fontWeight: conversation.unreadCount > 0
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      conversation.latest.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _formatSmsDate(conversation.latest.date),
                          style: theme.textTheme.labelSmall,
                        ),
                        if (conversation.unreadCount > 0) ...[
                          const SizedBox(height: 5),
                          CircleAvatar(
                            radius: 9,
                            backgroundColor: theme.colorScheme.primary,
                            child: Text(
                              '${conversation.unreadCount}',
                              style: TextStyle(
                                color: theme.colorScheme.onPrimary,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    onTap: () => _openConversation(conversation),
                  );
                },
              ),
            ),
    );
  }
}

class SmsConversationScreen extends StatefulWidget {
  const SmsConversationScreen({
    required this.address,
    this.initialMessage = '',
    super.key,
  });

  final String address;
  final String initialMessage;

  @override
  State<SmsConversationScreen> createState() => _SmsConversationScreenState();
}

class _SmsConversationScreenState extends State<SmsConversationScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  List<_SmsMessage> _messages = const [];
  bool _isLoading = true;
  bool _isSending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _messageController.text = widget.initialMessage;
    _loadMessages();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadMessages() async {
    try {
      final rows = await SmsService.getMessages();
      final messages =
          rows
              .map(_SmsMessage.fromMap)
              .where(
                (message) =>
                    normalizeContactPhone(message.address) ==
                    normalizeContactPhone(widget.address),
              )
              .toList()
            ..sort((a, b) => a.date.compareTo(b.date));
      for (final message in messages.where((message) => !message.isRead)) {
        await SmsService.markRead(message.id);
      }
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _isLoading = false;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message ?? error.code;
        _isLoading = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _sendMessage() async {
    final body = _messageController.text.trim();
    if (body.isEmpty || _isSending) return;

    setState(() => _isSending = true);
    try {
      await SmsService.sendSms(phoneNumber: widget.address, message: body);
      _messageController.clear();
      await _loadMessages();
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not send SMS: $error')));
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.address)),
      body: Column(
        children: [
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? _SmsInboxError(message: _error!, onRetry: _loadMessages)
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      final isOutgoing = !message.isIncoming;
                      return Align(
                        alignment: isOutgoing
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                          ),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isOutgoing
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(message.body),
                              const SizedBox(height: 4),
                              Text(
                                _formatSmsDateTime(message.date),
                                style: theme.textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Text message',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(24)),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Send message',
                    onPressed: _isSending ? null : _sendMessage,
                    icon: _isSending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SmsInboxError extends StatelessWidget {
  const _SmsInboxError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sms_failed_outlined, size: 40),
          const SizedBox(height: 12),
          const Text(
            'Could not load messages',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}

class _SmsInboxEmptyState extends StatelessWidget {
  const _SmsInboxEmptyState();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.mark_chat_unread_outlined,
            size: 52,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          const Text(
            'No SMS messages yet',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Messages received or sent while LeadPilot is your default SMS app will appear here.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

class _SmsMessage {
  const _SmsMessage({
    required this.id,
    required this.address,
    required this.body,
    required this.date,
    required this.isIncoming,
    required this.isRead,
    required this.threadId,
  });

  final int id;
  final String address;
  final String body;
  final DateTime date;
  final bool isIncoming;
  final bool isRead;
  final int threadId;

  factory _SmsMessage.fromMap(Map<String, dynamic> row) => _SmsMessage(
    id: (row['id'] as num?)?.toInt() ?? 0,
    address: row['address']?.toString() ?? '',
    body: row['body']?.toString() ?? '',
    date: DateTime.fromMillisecondsSinceEpoch(
      (row['date'] as num?)?.toInt() ?? 0,
    ),
    isIncoming: (row['type'] as num?)?.toInt() == 1,
    isRead: row['read'] == true,
    threadId: (row['threadId'] as num?)?.toInt() ?? 0,
  );
}

class _SmsConversation {
  const _SmsConversation({
    required this.address,
    required this.latest,
    required this.unreadCount,
  });

  final String address;
  final _SmsMessage latest;
  final int unreadCount;
}

String _formatSmsDate(DateTime value) {
  final local = value.toLocal();
  final now = DateTime.now();
  if (local.year == now.year &&
      local.month == now.month &&
      local.day == now.day) {
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    return '$hour:${local.minute.toString().padLeft(2, '0')} '
        '${local.hour < 12 ? 'AM' : 'PM'}';
  }
  return '${local.day}/${local.month}/${local.year}';
}

String _formatSmsDateTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  return '${local.day}/${local.month}/${local.year} · $hour:'
      '${local.minute.toString().padLeft(2, '0')} '
      '${local.hour < 12 ? 'AM' : 'PM'}';
}
