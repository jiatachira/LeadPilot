part of '../../main.dart';

Future<void> showContactCallHistorySheet(
  BuildContext context, {
  required String displayName,
  required String phone,
  Student? student,
  Future<void> Function(String phone)? onCallNumber,
  VoidCallback? onOpenStudent,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => ContactCallHistorySheet(
      displayName: displayName,
      phone: phone,
      student: student,
      onCallNumber: onCallNumber,
      onOpenStudent: onOpenStudent,
    ),
  );
}

class ContactCallHistorySheet extends StatefulWidget {
  const ContactCallHistorySheet({
    required this.displayName,
    required this.phone,
    this.student,
    this.onCallNumber,
    this.onOpenStudent,
    super.key,
  });

  final String displayName;
  final String phone;
  final Student? student;
  final Future<void> Function(String phone)? onCallNumber;
  final VoidCallback? onOpenStudent;

  @override
  State<ContactCallHistorySheet> createState() =>
      _ContactCallHistorySheetState();
}

enum _ContactHistoryFilter { all, recorded }

class _ContactCallHistorySheetState extends State<ContactCallHistorySheet> {
  List<Map<String, dynamic>> _calls = [];
  List<Map<String, dynamic>> _contactRecordings = [];
  final Map<int, Map<String, dynamic>> _matchedRecordingsByCallIndex = {};
  List<Map<String, dynamic>> _unpairedRecordings = [];
  bool _isLoading = true;
  _ContactHistoryFilter _filter = _ContactHistoryFilter.all;
  String? _playingPath;
  bool _isPlaying = false;
  Timer? _playbackPollTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _playbackPollTimer?.cancel();
    CallerIdService.stopPlayback();
    super.dispose();
  }

  String _digitsOnly(String phone) => phone.replaceAll(RegExp(r'[^\d]'), '');

  bool _phonesMatch(String a, String b) {
    final da = _digitsOnly(a);
    final db = _digitsOnly(b);
    if (da.isEmpty || db.isEmpty) return false;
    if (da == db) return true;
    final tailA = da.length >= 9 ? da.substring(da.length - 9) : da;
    final tailB = db.length >= 9 ? db.substring(db.length - 9) : db;
    if (tailA.length >= 7 && tailB.length >= 7 && tailA == tailB) return true;
    return (da.length >= 7 && db.endsWith(da)) ||
        (db.length >= 7 && da.endsWith(db));
  }

  bool _matchesTargetContact(String candidatePhone) {
    if (candidatePhone.isEmpty) return false;
    if (widget.phone.isNotEmpty && _phonesMatch(candidatePhone, widget.phone)) {
      return true;
    }
    final stu = widget.student;
    if (stu != null) {
      if (stu.phone.isNotEmpty && _phonesMatch(candidatePhone, stu.phone)) {
        return true;
      }
      if (stu.whatsappNumber.isNotEmpty &&
          _phonesMatch(candidatePhone, stu.whatsappNumber)) {
        return true;
      }
    }
    return false;
  }

  String _initialsFromName(String name) {
    final stu = widget.student;
    if (stu != null && stu.initials.isNotEmpty) return stu.initials;
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      final word = parts.first;
      return word.length >= 2
          ? word.substring(0, 2).toUpperCase()
          : word.toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      final systemLogs = await CallerIdService.getSystemCallLogs(limit: 500);
      List<Map<String, dynamic>> rawLogs;
      if (systemLogs.isNotEmpty) {
        rawLogs = systemLogs;
      } else {
        rawLogs = await CallerIdService.getCallHistory();
      }

      // Filter for this contact and deduplicate within 2 minutes
      final contactCalls = <Map<String, dynamic>>[];
      for (final log in rawLogs) {
        final phone = log['phone'] as String? ?? '';
        if (!_matchesTargetContact(phone)) continue;
        final ts = (log['timestamp'] as num?)?.toInt() ?? 0;
        final type = log['type'] as String? ?? '';
        final isDuplicate = contactCalls.any((existing) {
          final eTs = (existing['timestamp'] as num?)?.toInt() ?? 0;
          final eType = existing['type'] as String? ?? '';
          return type == eType && (ts - eTs).abs() < 120000;
        });
        if (!isDuplicate) {
          contactCalls.add(log);
        }
      }

      contactCalls.sort((a, b) {
        final tsA = (a['timestamp'] as num?)?.toInt() ?? 0;
        final tsB = (b['timestamp'] as num?)?.toInt() ?? 0;
        return tsB.compareTo(tsA);
      });

      final allRecordings = await CallerIdService.listRecordings();
      final contactRecs = allRecordings
          .where((r) => _matchesTargetContact(r['phone'] as String? ?? ''))
          .toList();

      // Match each call to its closest recording without reusing the same recording twice
      final pairedMap = <int, Map<String, dynamic>>{};
      final usedPaths = <String>{};

      for (int i = 0; i < contactCalls.length; i++) {
        final call = contactCalls[i];
        final callTs = (call['timestamp'] as num?)?.toInt() ?? 0;
        final durSec = (call['duration'] as num?)?.toInt() ?? 0;
        if (callTs <= 0) continue;

        final maxWindowMs = (durSec * 1000) + 120000;
        Map<String, dynamic>? bestRec;
        int bestDelta = maxWindowMs + 1;

        for (final r in contactRecs) {
          final path = r['path'] as String? ?? '';
          if (path.isEmpty || usedPaths.contains(path)) continue;
          final recTs = (r['timestampMs'] as num?)?.toInt() ?? 0;
          if (recTs <= 0) continue;
          final delta = (callTs - recTs).abs();
          if (delta <= maxWindowMs && delta < bestDelta) {
            bestDelta = delta;
            bestRec = r;
          }
        }

        if (bestRec != null) {
          final path = bestRec['path'] as String? ?? '';
          usedPaths.add(path);
          pairedMap[i] = bestRec;
        }
      }

      final unpaired = contactRecs
          .where((r) => !usedPaths.contains(r['path'] as String? ?? ''))
          .toList();

      if (!mounted) return;
      setState(() {
        _calls = contactCalls;
        _contactRecordings = contactRecs;
        _matchedRecordingsByCallIndex
          ..clear()
          ..addAll(pairedMap);
        _unpairedRecordings = unpaired;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _togglePlayback(String path) async {
    if (path.isEmpty) return;
    if (_playingPath == path && _isPlaying) {
      _playbackPollTimer?.cancel();
      await CallerIdService.stopPlayback();
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _playingPath = null;
        });
      }
    } else {
      _playbackPollTimer?.cancel();
      if (_playingPath != null) await CallerIdService.stopPlayback();
      final ok = await CallerIdService.playRecording(path);
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not play recording or file is unavailable'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      setState(() {
        _playingPath = ok ? path : null;
        _isPlaying = ok;
      });
      if (ok) {
        _playbackPollTimer = Timer.periodic(
          const Duration(milliseconds: 500),
          (_) async {
            final status = await CallerIdService.getPlaybackStatus();
            final playing = status['isPlaying'] as bool? ?? false;
            if (!playing && mounted) {
              _playbackPollTimer?.cancel();
              setState(() {
                _isPlaying = false;
                _playingPath = null;
              });
            }
          },
        );
      }
    }
  }

  Future<void> _deleteRecording(Map<String, dynamic> rec) async {
    final path = rec['path'] as String? ?? '';
    if (path.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Recording?'),
        content: const Text('This recording will be permanently deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (_playingPath == path) {
      _playbackPollTimer?.cancel();
      await CallerIdService.stopPlayback();
      _playingPath = null;
      _isPlaying = false;
    }
    await CallerIdService.deleteRecording(path);
    await _load();
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _formatTimestamp(int timestampMs) {
    if (timestampMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(target).inDays;

    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final timeStr = '$h:$min $ampm';

    if (diffDays == 0) return 'Today, $timeStr';
    if (diffDays == 1) return 'Yesterday, $timeStr';
    return '${dt.day}/${dt.month}/${dt.year} • $timeStr';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final stu = widget.student;
    final title = widget.displayName.isNotEmpty
        ? widget.displayName
        : (widget.phone.isNotEmpty ? widget.phone : 'Unknown');
    final initials = _initialsFromName(title);
    final hasLetterInitials = RegExp(r'[A-Za-z]').hasMatch(initials);

    final visibleIndices = <int>[];
    for (int i = 0; i < _calls.length; i++) {
      if (_filter == _ContactHistoryFilter.recorded &&
          !_matchedRecordingsByCallIndex.containsKey(i)) {
        continue;
      }
      visibleIndices.add(i);
    }

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: isDark
                        ? const Color(0xFF17382F)
                        : const Color(0xFFEAF3F1),
                    child: hasLetterInitials
                        ? Text(
                            initials,
                            style: const TextStyle(
                              color: _green,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          )
                        : const Icon(Icons.person_rounded, color: _green),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (widget.phone.isNotEmpty)
                          Text(
                            widget.phone,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _HistoryBadge(
                              label:
                                  '${_calls.length} ${_calls.length == 1 ? 'Call' : 'Calls'}',
                              color: theme.colorScheme.primary,
                            ),
                            if (_contactRecordings.isNotEmpty)
                              _HistoryBadge(
                                label:
                                    '${_contactRecordings.length} ${_contactRecordings.length == 1 ? 'Recording' : 'Recordings'}',
                                color: Colors.deepOrange,
                              ),
                            if (stu != null && stu.callStatus.isNotEmpty)
                              _HistoryBadge(
                                label: stu.callStatus,
                                color: _green,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (widget.onOpenStudent != null)
                    IconButton(
                      tooltip: 'Open lead profile',
                      icon: const Icon(Icons.open_in_new_rounded),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onOpenStudent!();
                      },
                    ),
                  if (widget.onCallNumber != null && widget.phone.isNotEmpty)
                    IconButton.filled(
                      tooltip: 'Call ${widget.phone}',
                      style: IconButton.styleFrom(
                        backgroundColor: _green,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.call_rounded, size: 20),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onCallNumber!(widget.phone);
                      },
                    ),
                ],
              ),
            ),
            if (!_isLoading && (_calls.isNotEmpty || _contactRecordings.isNotEmpty))
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    FilterChip(
                      label: Text('All Calls (${_calls.length})'),
                      selected: _filter == _ContactHistoryFilter.all,
                      onSelected: (_) =>
                          setState(() => _filter = _ContactHistoryFilter.all),
                      visualDensity: VisualDensity.compact,
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text(
                        'Recorded (${_matchedRecordingsByCallIndex.length})',
                      ),
                      selected: _filter == _ContactHistoryFilter.recorded,
                      onSelected: (_) => setState(
                        () => _filter = _ContactHistoryFilter.recorded,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : (visibleIndices.isEmpty &&
                          (_filter == _ContactHistoryFilter.recorded ||
                              _unpairedRecordings.isEmpty))
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.history_toggle_off_rounded,
                                  size: 52,
                                  color: theme.colorScheme.outlineVariant,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _filter == _ContactHistoryFilter.recorded
                                      ? 'No call recordings for this contact yet'
                                      : 'No calls recorded for this contact yet',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.outline,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            for (int k = 0; k < visibleIndices.length; k++) ...[
                              _buildCallRow(
                                theme,
                                visibleIndices[k],
                                _calls[visibleIndices[k]],
                              ),
                              if (k < visibleIndices.length - 1)
                                Divider(
                                  height: 1,
                                  indent: 48,
                                  color: theme.colorScheme.outlineVariant
                                      .withValues(alpha: 0.5),
                                ),
                            ],
                            if (_filter == _ContactHistoryFilter.all &&
                                _unpairedRecordings.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Text(
                                'Other Recordings for This Number',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (final rec in _unpairedRecordings)
                                _buildStandaloneRecordingTile(theme, rec),
                            ],
                          ],
                        ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCallRow(
    ThemeData theme,
    int callIndex,
    Map<String, dynamic> call,
  ) {
    final type = call['type'] as String? ?? 'unknown';
    final durationSec = (call['duration'] as num?)?.toInt() ?? 0;
    final timestampMs = (call['timestamp'] as num?)?.toInt() ?? 0;
    final recording = _matchedRecordingsByCallIndex[callIndex];
    final recPath = recording?['path'] as String? ?? '';
    final isThisPlaying =
        recPath.isNotEmpty && _playingPath == recPath && _isPlaying;

    final (dirIcon, dirColor, dirLabel) = switch (type) {
      'incoming' => (Icons.call_received_rounded, Colors.green, 'Incoming'),
      'outgoing' => (Icons.call_made_rounded, Colors.blue, 'Outgoing'),
      'missed' => (Icons.call_missed_rounded, Colors.red, 'Missed call'),
      'rejected' => (Icons.call_missed_rounded, Colors.red, 'Declined'),
      _ => (Icons.call_rounded, theme.colorScheme.onSurface, 'Call'),
    };

    final durStr = durationSec > 0
        ? _formatDuration(durationSec)
        : (type == 'outgoing' ? 'Unanswered' : dirLabel);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: dirColor.withValues(alpha: 0.12),
            child: Icon(dirIcon, color: dirColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      dirLabel,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: (type == 'missed' || type == 'rejected')
                            ? Colors.red
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '• $durStr',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _formatTimestamp(timestampMs),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
                if (recording != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      SizedBox(
                        height: 30,
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _togglePlayback(recPath),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isThisPlaying
                                    ? Icons.stop_rounded
                                    : Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isThisPlaying ? 'Stop' : 'Play Recording',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        height: 30,
                        width: 30,
                        child: IconButton.outlined(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                          ),
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red, width: 0.5),
                            padding: const EdgeInsets.all(4),
                          ),
                          onPressed: () => _deleteRecording(recording),
                          tooltip: 'Delete recording',
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStandaloneRecordingTile(
    ThemeData theme,
    Map<String, dynamic> rec,
  ) {
    final recPath = rec['path'] as String? ?? '';
    final recTs = (rec['timestampMs'] as num?)?.toInt() ?? 0;
    final isThisPlaying =
        recPath.isNotEmpty && _playingPath == recPath && _isPlaying;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: theme.colorScheme.onSurface.withValues(alpha: 0.035),
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.graphic_eq_rounded, color: _green),
        title: Text(_formatTimestamp(recTs)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.tonal(
              onPressed: () => _togglePlayback(recPath),
              child: Text(isThisPlaying ? 'Stop' : 'Play'),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
              onPressed: () => _deleteRecording(rec),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryBadge extends StatelessWidget {
  const _HistoryBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
