part of '../main.dart';

// ─────────────────────────────────────────────────────────────────────────────
// RecentsScreen — shows call history with recording playback
// ─────────────────────────────────────────────────────────────────────────────

enum _RecentsFilter { all, missed, recorded }

class RecentsScreen extends StatefulWidget {
  const RecentsScreen({
    required this.students,
    required this.onOpenStudent,
    required this.onCallNumber,
    required this.onOpenDialpad,
    this.onAddStudentWithPhone,
    super.key,
  });

  final List<Student> students;
  final void Function(Student) onOpenStudent;
  final Future<void> Function(String phone) onCallNumber;
  final VoidCallback onOpenDialpad;
  final void Function(String phone)? onAddStudentWithPhone;

  @override
  State<RecentsScreen> createState() => _RecentsScreenState();
}

class _RecentsScreenState extends State<RecentsScreen> {
  List<Map<String, dynamic>> _callLogs = [];
  List<Map<String, dynamic>> _recordings = [];
  _RecentsFilter _filter = _RecentsFilter.all;
  final _searchController = TextEditingController();
  String _query = '';
  bool _isLoading = true;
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
    _searchController.dispose();
    CallerIdService.stopPlayback();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      // Use system call log as the SOLE source of truth for call history.
      // Internal logs are only used as a fallback when system log permission is denied.
      final systemLogs = await CallerIdService.getSystemCallLogs(limit: 200);

      List<Map<String, dynamic>> sourceLogs;
      if (systemLogs.isNotEmpty) {
        // System log available — deduplicate within 2 minutes for same number
        sourceLogs = [];
        for (final log in systemLogs) {
          final phone = _digitsOnly(log['phone'] as String? ?? '');
          final ts = (log['timestamp'] as num?)?.toInt() ?? 0;
          final type = log['type'] as String? ?? '';
          final isDuplicate = sourceLogs.any((existing) {
            final ePhone = _digitsOnly(existing['phone'] as String? ?? '');
            final eTs = (existing['timestamp'] as num?)?.toInt() ?? 0;
            final eType = existing['type'] as String? ?? '';
            final sameNum = phone.isNotEmpty &&
                ePhone.isNotEmpty &&
                (phone == ePhone ||
                    (phone.length >= 7 && ePhone.endsWith(phone)) ||
                    (ePhone.length >= 7 && phone.endsWith(ePhone)));
            return sameNum && type == eType && (ts - eTs).abs() < 120000;
          });
          if (!isDuplicate) sourceLogs.add(log);
        }
      } else {
        // Fallback: internal logs when system log not accessible
        final internalLogs = await CallerIdService.getCallHistory();
        sourceLogs = [];
        for (final log in internalLogs) {
          final phone = _digitsOnly(log['phone'] as String? ?? '');
          final ts = (log['timestamp'] as num?)?.toInt() ?? 0;
          final isDuplicate = sourceLogs.any((existing) {
            final ePhone = _digitsOnly(existing['phone'] as String? ?? '');
            final eTs = (existing['timestamp'] as num?)?.toInt() ?? 0;
            final sameNum = phone.isNotEmpty &&
                ePhone.isNotEmpty &&
                (phone == ePhone ||
                    (phone.length >= 7 && ePhone.endsWith(phone)) ||
                    (ePhone.length >= 7 && phone.endsWith(ePhone)));
            return sameNum && (ts - eTs).abs() < 120000;
          });
          if (!isDuplicate) sourceLogs.add(log);
        }
        sourceLogs.sort((a, b) {
          final tsA = (a['timestamp'] as num?)?.toInt() ?? 0;
          final tsB = (b['timestamp'] as num?)?.toInt() ?? 0;
          return tsB.compareTo(tsA);
        });
      }

      final recordings = await CallerIdService.listRecordings();
      if (!mounted) return;
      setState(() {
        _callLogs = sourceLogs;
        _recordings = recordings;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _digitsOnly(String phone) => phone.replaceAll(RegExp(r'[^\d]'), '');

  bool _phonesMatch(String a, String b) {
    final da = _digitsOnly(a);
    final db = _digitsOnly(b);
    if (da.isEmpty || db.isEmpty) return false;
    return da == db || da.endsWith(db) || db.endsWith(da);
  }

  Student? _matchStudent(String phone) {
    for (final s in widget.students) {
      if (_phonesMatch(s.phone, phone) ||
          (s.whatsappNumber.isNotEmpty &&
              _phonesMatch(s.whatsappNumber, phone))) {
        return s;
      }
    }
    return null;
  }

  Map<String, dynamic>? _recordingForCall(
    String phone,
    int callTimestampMs,
    int durationSec,
  ) {
    final matching = _recordings.where((r) {
      final rp = r['phone'] as String? ?? '';
      return _phonesMatch(rp, phone);
    }).toList();
    if (matching.isEmpty) return null;
    if (callTimestampMs <= 0) return matching.first;

    final maxWindowMs =
        (durationSec * 1000) + 120000; // duration + 2 min buffer
    Map<String, dynamic>? best;
    int bestDelta = maxWindowMs + 1;
    for (final r in matching) {
      final recTs = (r['timestampMs'] as num?)?.toInt() ?? 0;
      if (recTs > 0) {
        final delta = (callTimestampMs - recTs).abs();
        if (delta <= maxWindowMs && delta < bestDelta) {
          bestDelta = delta;
          best = r;
        }
      }
    }
    return best;
  }

  Future<void> _openContactHistorySheet(
    BuildContext context, {
    required String displayName,
    required String phone,
    Student? student,
  }) async {
    _playbackPollTimer?.cancel();
    if (_isPlaying) {
      await CallerIdService.stopPlayback();
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _playingPath = null;
        });
      }
    }
    if (!context.mounted) return;
    await showContactCallHistorySheet(
      context,
      displayName: displayName,
      phone: phone,
      student: student,
      onCallNumber: widget.onCallNumber,
      onOpenStudent: student != null ? () => widget.onOpenStudent(student) : null,
    );
    await _load();
  }

  List<Map<String, dynamic>> get _filtered {
    final List<Map<String, dynamic>> matches;
    switch (_filter) {
      case _RecentsFilter.missed:
        matches = _callLogs
            .where((l) => l['type'] == 'missed' || l['type'] == 'rejected')
            .toList();
        break;
      case _RecentsFilter.recorded:
        matches = _callLogs.where((l) {
          final phone = l['phone'] as String? ?? '';
          final ts = (l['timestamp'] as num?)?.toInt() ?? 0;
          final dur = (l['duration'] as num?)?.toInt() ?? 0;
          return _recordingForCall(phone, ts, dur) != null;
        }).toList();
        break;
      case _RecentsFilter.all:
        matches = _callLogs;
        break;
    }
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return matches;
    return matches.where((log) {
      final phone = log['phone'] as String? ?? '';
      final student = _matchStudent(phone);
      final haystack = [
        phone,
        student?.name ?? '',
        student?.callStatus ?? '',
        log['type'] as String? ?? '',
      ].join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _relativeTime(int timestampMs) {
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(timestampMs),
    );
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    return '${dt.day}/${dt.month}/${dt.year}';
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
        _playbackPollTimer = Timer.periodic(const Duration(milliseconds: 500), (
          _,
        ) async {
          final status = await CallerIdService.getPlaybackStatus();
          final playing = status['isPlaying'] as bool? ?? false;
          if (!playing && mounted) {
            _playbackPollTimer?.cancel();
            setState(() {
              _isPlaying = false;
              _playingPath = null;
            });
          }
        });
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filtered;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              floating: true,
              title: const Text(
                'Recent Calls',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 21,
                  letterSpacing: -0.4,
                ),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: 'Refresh call history',
                  onPressed: _load,
                ),
              ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(116),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: (value) => setState(() => _query = value),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search calls by name, number or status',
                          isDense: true,
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear call search',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(
                              color: theme.brightness == Brightness.dark
                                  ? Colors.white.withValues(alpha: 0.1)
                                  : const Color(0xFFE5EAF0),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(
                              color: theme.brightness == Brightness.dark
                                  ? Colors.white.withValues(alpha: 0.1)
                                  : const Color(0xFFE5EAF0),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: const BorderSide(
                              color: _green,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final f in _RecentsFilter.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            label: Text(switch (f) {
                              _RecentsFilter.all => 'All',
                              _RecentsFilter.missed => 'Missed',
                              _RecentsFilter.recorded => 'Recorded',
                            }),
                            selected: _filter == f,
                            onSelected: (_) => setState(() => _filter = f),
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            selectedColor: _green,
                            labelStyle: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: _filter == f
                                  ? Colors.white
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                            side: BorderSide(
                              color: _filter == f
                                  ? _green
                                  : (theme.brightness == Brightness.dark
                                        ? Colors.white.withValues(alpha: 0.12)
                                        : const Color(0xFFE5EAF0)),
                            ),
                            backgroundColor:
                                theme.brightness == Brightness.dark
                                ? const Color(0xFF182430)
                                : Colors.white,
                          ),
                        ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_isLoading)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (filtered.isEmpty)
              SliverFillRemaining(
                child: _EmptyState(
                  icon: Icons.phone_missed_rounded,
                  title: _query.trim().isNotEmpty
                      ? 'No calls match your search'
                      : (_filter == _RecentsFilter.all
                            ? 'No recent calls'
                            : 'No calls match this filter'),
                  message: 'Your call history and recordings will appear here.',
                ),
              )
            else ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                sliver: SliverList.builder(
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) =>
                      _buildCallTile(ctx, filtered[i], theme),
                ),
              ),
              const SliverToBoxAdapter(
                child: SizedBox(height: 120),
              ),
            ],
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab_recents_dialpad',
        onPressed: widget.onOpenDialpad,
        backgroundColor: theme.brightness == Brightness.dark
            ? const Color(0xFF23364A)
            : _navyTint,
        foregroundColor: theme.brightness == Brightness.dark
            ? const Color(0xFFB7C9E0)
            : _navy,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.dialpad_rounded),
      ),
    );
  }

  Widget _buildCallTile(
    BuildContext context,
    Map<String, dynamic> log,
    ThemeData theme,
  ) {
    final phone = log['phone'] as String? ?? '';
    final type = log['type'] as String? ?? 'unknown';
    final durationSec = (log['duration'] as num?)?.toInt() ?? 0;
    final timestampMs = (log['timestamp'] as num?)?.toInt() ?? 0;
    final student = _matchStudent(phone);
    final recording = _recordingForCall(phone, timestampMs, durationSec);

    final (dirIcon, dirColor) = switch (type) {
      'incoming' => (Icons.call_received_rounded, const Color(0xFF159A76)),
      'outgoing' => (Icons.call_made_rounded, _smsBlue),
      'missed' || 'rejected' =>
        (Icons.call_missed_rounded, const Color(0xFFD64545)),
      _ => (Icons.call_rounded, theme.colorScheme.onSurface),
    };

    final title = student != null && student.name.isNotEmpty
        ? student.name
        : (phone.isNotEmpty ? phone : 'Unknown');
    final dur = durationSec > 0
        ? _formatDuration(durationSec)
        : (type == 'outgoing'
              ? 'Unanswered'
              : (type == 'missed'
                    ? 'Missed call'
                    : (type == 'rejected' ? 'Declined' : '')));
    final subtitleParts = <String>[
      if (student != null) phone,
      if (student != null && student.callStatus.isNotEmpty) student.callStatus,
      if (dur.isNotEmpty) dur,
    ];
    final subtitle = subtitleParts.isNotEmpty
        ? subtitleParts.join(' • ')
        : type;
    final relTime = timestampMs > 0 ? _relativeTime(timestampMs) : '';
    final recPath = recording?['path'] as String? ?? '';
    final isThisPlaying =
        recPath.isNotEmpty && _playingPath == recPath && _isPlaying;

    final isDark = theme.brightness == Brightness.dark;
    final hasInitials =
        student != null && RegExp(r'[A-Za-z]').hasMatch(student.initials);
    final isMissed = type == 'missed' || type == 'rejected';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _SoftCard(
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        onTap: () {
          if (student != null) {
            widget.onOpenStudent(student);
          } else if (phone.isNotEmpty) {
            showModalBottomSheet<void>(
              context: context,
              builder: (ctx) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SheetHeader(
                        title: phone,
                        icon: Icons.phone_rounded,
                      ),
                      ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        tileColor: _green.withValues(alpha: 0.08),
                        leading: const Icon(
                          Icons.call_rounded,
                          color: _green,
                        ),
                        title: Text(
                          'Call $phone',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          widget.onCallNumber(phone);
                        },
                      ),
                      if (widget.onAddStudentWithPhone != null) ...[
                        const SizedBox(height: 6),
                        ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          leading: const Icon(Icons.person_add_alt_1_rounded),
                          title: const Text(
                            'Add to Leads',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            widget.onAddStudentWithPhone!(phone);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tooltip(
              message: 'View call history & recordings',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: phone.isNotEmpty || student != null
                      ? () => _openContactHistorySheet(
                          context,
                          displayName: title,
                          phone:
                              phone.isNotEmpty ? phone : (student?.phone ?? ''),
                          student: student,
                        )
                      : null,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      CircleAvatar(
                        radius: 21,
                        backgroundColor: hasInitials
                            ? (isDark
                                  ? const Color(0xFF17382F)
                                  : _greenTint)
                            : dirColor.withValues(alpha: 0.12),
                        child: hasInitials
                            ? Text(
                                student.initials,
                                style: const TextStyle(
                                  color: _green,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              )
                            : Icon(dirIcon, color: dirColor, size: 20),
                      ),
                      if (hasInitials)
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                                width: 0.8,
                              ),
                            ),
                            child: Icon(dirIcon, color: dirColor, size: 11),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: isMissed
                                ? const Color(0xFFD64545)
                                : theme.colorScheme.onSurface,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (relTime.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          relTime,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.outline,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (recording != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            height: 30,
                            child: FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                visualDensity: VisualDensity.compact,
                                minimumSize: const Size(0, 30),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () => _togglePlayback(recPath),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isThisPlaying
                                        ? Icons.stop_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isThisPlaying ? 'Stop' : 'Play Recording',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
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
                                foregroundColor: const Color(0xFFD64545),
                                side: BorderSide(
                                  color: const Color(0xFFD64545)
                                      .withValues(alpha: 0.5),
                                  width: 0.8,
                                ),
                                padding: const EdgeInsets.all(4),
                                minimumSize: const Size(30, 30),
                              ),
                              onPressed: () => _deleteRecording(recording),
                              tooltip: 'Delete recording',
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (phone.isNotEmpty) ...[
              const SizedBox(width: 6),
              _QuickIconButton(
                icon: const Icon(Icons.call_rounded),
                tooltip: 'Call $phone',
                color: _green,
                onPressed: () => widget.onCallNumber(phone),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
