part of '../main.dart';

class StudentCard extends StatelessWidget {
  const StudentCard({
    required this.student,
    required this.onTap,
    required this.onLongPress,
    required this.onCall,
    required this.onWhatsApp,
    required this.onSms,
    required this.onNote,
    required this.onSaveContact,
    this.onShare,
    this.onAvatarTap,
    this.isSelectionMode = false,
    this.isSelected = false,
    super.key,
  });

  final Student student;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onCall;
  final VoidCallback onWhatsApp;
  final VoidCallback onSms;
  final VoidCallback onNote;
  final VoidCallback onSaveContact;
  final VoidCallback? onShare;
  final VoidCallback? onAvatarTap;
  final bool isSelectionMode;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activity = studentActivityStatus(student);
    final hasReminder = tryParseDate(student.nextCallDateTime) != null;
    final showChips =
        student.callStatus.isNotEmpty || hasReminder;

    final statusColor = switch (student.callStatus) {
      'Very Interested' || 'Interested' || 'Answered' => _green,
      'Minimal Interested' ||
      'No Answer' ||
      'Not Responding' ||
      'Line Busy' ||
      'Call Back' ||
      'Future' => _amber,
      'Not Interested' ||
      'Not Potential' ||
      'Not Protencial' ||
      'Wrong number' ||
      'Call Cut' => _red,
      _ => theme.colorScheme.onSurfaceVariant,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_kRadiusCard),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0xFFE8EDF3),
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isSelectionMode ? onLongPress : onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Tooltip(
                      message: isSelectionMode
                          ? 'Select lead'
                          : 'Call history',
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: isSelectionMode
                              ? onLongPress
                              : (onAvatarTap ?? onNote),
                          child: Badge(
                            isLabelVisible:
                                !isSelectionMode && activity.unansweredStreak >= 3,
                            alignment: Alignment.topRight,
                            backgroundColor: activity.unansweredStreak >= 5
                                ? const Color(0xFFD64545)
                                : const Color(0xFFE58A18),
                            largeSize: 18,
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            label: Text(
                              '${activity.unansweredStreak}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 10,
                                color: Colors.white,
                              ),
                            ),
                            child: isSelectionMode
                                ? CircleAvatar(
                                    radius: 22,
                                    backgroundColor: isSelected
                                        ? _green
                                        : isDark
                                        ? const Color(0xFF17382F)
                                        : _greenTint,
                                    child: Icon(
                                      isSelected
                                          ? Icons.check_rounded
                                          : Icons.circle_outlined,
                                      color: isSelected
                                          ? Colors.white
                                          : theme.colorScheme.onSurfaceVariant,
                                    ),
                                  )
                                : _InitialsAvatar(
                                    initials: student.initials,
                                    radius: 22,
                                  ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student.name,
                            style: TextStyle(
                              color: theme.colorScheme.onSurface,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(
                                Icons.phone_outlined,
                                size: 13,
                                color: theme.colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.7),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  student.phone,
                                  style: TextStyle(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!isSelectionMode) ...[
                      const SizedBox(width: 8),
                      Tooltip(
                        message: 'Call student',
                        child: Material(
                          color: _green,
                          borderRadius: BorderRadius.circular(15),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(15),
                            onTap: onCall,
                            child: const SizedBox(
                              width: 46,
                              height: 46,
                              child: Icon(
                                Icons.call_rounded,
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (showChips || !isSelectionMode) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (showChips)
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (student.callStatus.isNotEmpty)
                                _StudentTag(
                                  text: student.callStatus,
                                  background: statusColor.withValues(alpha: 0.12),
                                  foreground: statusColor,
                                ),
                              if (tryParseDate(student.nextCallDateTime)
                                  case final reminder?) ...[
                                () {
                                  final isOverdue = !reminder.isAfter(
                                    DateTime.now(),
                                  );
                                  return _StudentTag(
                                    text: 'Call · ${_formatReminder(reminder)}',
                                    icon: isOverdue
                                        ? Icons.error_outline_rounded
                                        : Icons.schedule_rounded,
                                    background: isOverdue
                                        ? (isDark
                                              ? const Color(0xFF4A2525)
                                              : const Color(0xFFFFEBEB))
                                        : (isDark
                                              ? const Color(0xFF44351F)
                                              : const Color(0xFFFFF3DF)),
                                    foreground: isOverdue
                                        ? (isDark
                                              ? const Color(0xFFFF8B8B)
                                              : const Color(0xFFD32F2F))
                                        : (isDark
                                              ? const Color(0xFFFFC56E)
                                              : const Color(0xFF9A5A00)),
                                  );
                                }(),
                              ],
                            ],
                          ),
                        )
                      else
                        const Spacer(),
                      if (!isSelectionMode) ...[
                        _QuickIconButton(
                          icon: FaIcon(
                            FontAwesomeIcons.whatsapp,
                            color: Colors.white,
                            size: 19,
                          ),
                          tooltip: 'WhatsApp',
                          color: _waGreen,
                          onPressed: onWhatsApp,
                        ),
                        const SizedBox(width: 6),
                        _QuickIconButton(
                          icon: const Icon(Icons.sms_rounded),
                          tooltip: 'Send SMS',
                          color: _smsBlue,
                          onPressed: onSms,
                        ),
                        const SizedBox(width: 6),
                        _CardOverflowButton(onSelected: (action) {
                          switch (action) {
                            case 'whatsapp':
                              onWhatsApp();
                              break;
                            case 'history':
                              onNote();
                              break;
                            case 'save':
                              onSaveContact();
                              break;
                            case 'share':
                              onShare?.call();
                              break;
                          }
                        }),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded overflow menu on the lead card with the less-frequent actions.
class _CardOverflowButton extends StatelessWidget {
  const _CardOverflowButton({required this.onSelected});

  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      iconSize: 20,
      tooltip: 'More actions',
      icon: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          Icons.more_horiz_rounded,
          size: 20,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      onSelected: onSelected,
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'history',
          child: Row(
            children: [
              Icon(Icons.history_rounded, size: 18),
              SizedBox(width: 12),
              Text('History'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'whatsapp',
          child: Row(
            children: [
              FaIcon(FontAwesomeIcons.whatsapp, size: 18, color: _green),
              SizedBox(width: 12),
              Text('WhatsApp'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'save',
          child: Row(
            children: [
              Icon(Icons.person_add_alt_1_rounded, size: 18),
              SizedBox(width: 12),
              Text('Save contact'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              Icon(Icons.share_rounded, size: 18),
              SizedBox(width: 12),
              Text('Share'),
            ],
          ),
        ),
      ],
    );
  }
}

class _StudentTag extends StatelessWidget {
  const _StudentTag({
    required this.text,
    required this.background,
    required this.foreground,
    this.icon,
  });

  final String text;
  final Color background;
  final Color foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: foreground,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptySearchState extends StatelessWidget {
  const _EmptySearchState({required this.isSearching});

  final bool isSearching;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: isDark ? _green.withValues(alpha: 0.14) : _greenTint,
                shape: BoxShape.circle,
                border: Border.all(
                  color: _green.withValues(alpha: isDark ? 0.35 : 0.2),
                ),
              ),
              child: Icon(
                isSearching
                    ? Icons.person_search_rounded
                    : Icons.group_add_rounded,
                size: 38,
                color: _green,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isSearching ? 'No students found' : 'No students yet',
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isSearching
                  ? 'Try another name or phone number.'
                  : 'Tap Add student to add your first contact.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}
