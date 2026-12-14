part of '../main.dart';

// ── LeadPilot design system — "Fresh & Modern" ───────────────────────────────
// Design tokens and small shared visual widgets reused across every screen.
// The brand palette (_navy, _green, _canvas, _muted) stays in constants.dart.

// Radius scale: cards, sheets, and pill-shaped chips.
const double _kRadiusCard = 20;
const double _kRadiusSheet = 28;
const double _kRadiusField = 16;

// Accent colors used for quick actions and status chips.
const _waGreen = Color(0xFF25D366);
const _smsBlue = Color(0xFF2E6FA3);
const _amber = Color(0xFFB36B16);
const _red = Color(0xFFB54747);

// Tinted surfaces for avatars, icon tiles, and chips.
const _greenTint = Color(0xFFEAF3F1);
const _navyTint = Color(0xFFEDF2F8);

// Brand gradient for the primary FAB, avatar, and hero moments.
const _brandGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF1BB98D), Color(0xFF0F8263)],
);

// Soft, layered shadow used by cards and floating elements.
List<BoxShadow> _softShadow({double blur = 18, double dy = 6}) => [
  BoxShadow(
    color: const Color(0xFF142B4A).withValues(alpha: 0.07),
    blurRadius: blur,
    offset: Offset(0, dy),
  ),
  BoxShadow(
    color: const Color(0xFF142B4A).withValues(alpha: 0.05),
    blurRadius: blur / 2,
    offset: Offset(0, dy / 2),
  ),
];

/// Rounded surface card with a hairline border and a soft ambient shadow.
class _SoftCard extends StatelessWidget {
  const _SoftCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final child = Padding(padding: padding, child: this.child);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(_kRadiusCard),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFE8EDF3),
        ),
        boxShadow: isDark
            ? null
            : _softShadow(),
      ),
      child: onTap == null
          ? child
          : Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(_kRadiusCard),
                onTap: onTap,
                child: child,
              ),
            ),
    );
  }
}

/// Section label used above groups of content (forms, settings, lists).
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: theme.colorScheme.onSurfaceVariant,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

/// Standard header for every modal bottom sheet: grab handle, title,
/// optional subtitle, and a close button. Sheets place it as the first child.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.title,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: _green),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).maybePop(),
              style: IconButton.styleFrom(
                backgroundColor: theme.colorScheme.onSurfaceVariant
                    .withValues(alpha: 0.08),
                minimumSize: const Size(36, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Friendly empty state: icon inside a tinted circle, title, message, and an
/// optional call-to-action button.
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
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
                color: isDark
                    ? _green.withValues(alpha: 0.14)
                    : _greenTint,
                shape: BoxShape.circle,
                border: Border.all(
                  color: _green.withValues(alpha: isDark ? 0.35 : 0.2),
                ),
              ),
              child: Icon(icon, size: 38, color: _green),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                color: theme.colorScheme.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Circular initials avatar with a tinted background — the shared identity
/// mark on lead cards, recents, inbox, and history sheets.
class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({
    required this.initials,
    this.radius = 22,
  });

  final String initials;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return CircleAvatar(
      radius: radius,
      backgroundColor: isDark ? const Color(0xFF17382F) : _greenTint,
      child: Text(
        initials,
        style: TextStyle(
          color: _green,
          fontWeight: FontWeight.w800,
          fontSize: radius * 0.62,
        ),
      ),
    );
  }
}

/// Compact 40dp rounded-square tinted icon button used for quick actions on
/// cards and tiles. Keeps a generous tap target with a small footprint.
class _QuickIconButton extends StatelessWidget {
  const _QuickIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color = _green,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: IconTheme(
                data: const IconThemeData(size: 20, color: Colors.white),
                child: icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
