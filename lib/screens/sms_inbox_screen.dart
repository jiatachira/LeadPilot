part of '../main.dart';

class SmsInboxScreen extends StatefulWidget {
  const SmsInboxScreen({super.key});

  @override
  State<SmsInboxScreen> createState() => _SmsInboxScreenState();
}

class _SmsInboxScreenState extends State<SmsInboxScreen> {
  List<_SmsMessage> _messages = const [];
  final _searchController = TextEditingController();
  String _query = '';
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMessages();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  List<_SmsConversation> get _visibleConversations {
    final query = _query.trim().toLowerCase();
    final conversations = _conversations;
    if (query.isEmpty) return conversations;
    return conversations.where((conversation) {
      final haystack = [
        conversation.address,
        conversation.latest.body,
      ].join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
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
    final isDark = theme.brightness == Brightness.dark;
    final visibleConversations = _visibleConversations;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Messages',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 21,
            letterSpacing: -0.4,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            onPressed: _isLoading ? null : _loadMessages,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'Search messages by number or text',
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear message search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.1)
                        : const Color(0xFFE5EAF0),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.1)
                        : const Color(0xFFE5EAF0),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: const BorderSide(color: _green, width: 1.5),
                ),
              ),
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _SmsInboxError(message: _error!, onRetry: _loadMessages)
          : _conversations.isEmpty
          ? const _SmsInboxEmptyState()
          : visibleConversations.isEmpty
          ? const _EmptyState(
              icon: Icons.search_off_rounded,
              title: 'No messages found',
              message: 'Try another number or a different word.',
            )
          : RefreshIndicator(
              onRefresh: _loadMessages,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                itemCount: visibleConversations.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final conversation = visibleConversations[index];
                  final address = conversation.address;
                  final digits = address.replaceAll(RegExp(r'\D'), '');
                  final initials = digits.length >= 2
                      ? digits.substring(digits.length - 2)
                      : (address.isNotEmpty
                            ? address.substring(0, 1).toUpperCase()
                            : '?');
                  final isUnread = conversation.unreadCount > 0;
                  return _SoftCard(
                    padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                    onTap: () => _openConversation(conversation),
                    child: Row(
                      children: [
                        _InitialsAvatar(initials: initials, radius: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                address,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: isUnread
                                      ? FontWeight.w800
                                      : FontWeight.w700,
                                  color: theme.colorScheme.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                conversation.latest.body,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: isUnread
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _formatSmsDate(conversation.latest.date),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.outline,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (isUnread) ...[
                              const SizedBox(height: 6),
                              Container(
                                constraints: const BoxConstraints(
                                  minWidth: 20,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _green,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${conversation.unreadCount}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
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
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            _InitialsAvatar(
              initials: widget.address.replaceAll(RegExp(r'\D'), '').length >= 2
                  ? widget.address
                        .replaceAll(RegExp(r'\D'), '')
                        .substring(
                          widget.address.replaceAll(RegExp(r'\D'), '').length -
                              2,
                        )
                  : '#',
              radius: 17,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.address,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? _SmsInboxError(message: _error!, onRetry: _loadMessages)
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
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
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                          decoration: BoxDecoration(
                            color: isOutgoing
                                ? (isDark
                                      ? const Color(0xFF1F8A70)
                                      : _green)
                                : theme.colorScheme.surface,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(18),
                              topRight: const Radius.circular(18),
                              bottomLeft: Radius.circular(isOutgoing ? 18 : 4),
                              bottomRight: Radius.circular(isOutgoing ? 4 : 18),
                            ),
                            border: isOutgoing
                                ? null
                                : Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : const Color(0xFFE8EDF3),
                                  ),
                            boxShadow: isDark
                                ? null
                                : [
                                    BoxShadow(
                                      color: const Color(0xFF142B4A)
                                          .withValues(alpha: 0.06),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  message.body,
                                  style: TextStyle(
                                    color: isOutgoing
                                        ? Colors.white
                                        : theme.colorScheme.onSurface,
                                    fontSize: 14.5,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatSmsDateTime(message.date),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: isOutgoing
                                      ? Colors.white.withValues(alpha: 0.75)
                                      : theme.colorScheme.outline,
                                ),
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
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Text message',
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : const Color(0xFFE5EAF0),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(
                            color: _green,
                            width: 1.5,
                          ),
                        ),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Send message',
                    onPressed: _isSending ? null : _sendMessage,
                    style: IconButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(48, 48),
                    ),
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
  Widget build(BuildContext context) => const _EmptyState(
    icon: Icons.mark_chat_unread_outlined,
    title: 'No SMS messages yet',
    message:
        'Messages received or sent while LeadPilot is your default SMS app will appear here.',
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
