part of '../main.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.isSheetConnected,
    required this.hasActiveFilters,
    required this.biometricEnabled,
    required this.onBiometricChanged,
    this.sheetUrl = '',
    this.sheetName = '',
    this.savedSheets = const [],
    this.onSaveSheetConfig,
    this.students = const [],
    this.filteredStudents = const [],
    this.settingsStore,
    this.updateService,
    this.onOpenLeadFilters,
    this.onExportCsv,
    this.onOpenLeadReports,
    this.onSaveVisibleContacts,
    this.initialSubPage,
    super.key,
  });

  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode) onThemeModeChanged;
  final bool isSheetConnected;
  final bool hasActiveFilters;
  final bool biometricEnabled;
  final Future<void> Function(bool) onBiometricChanged;
  final String sheetUrl;
  final String sheetName;
  final List<LinkedSheet> savedSheets;
  final Future<void> Function(LinkedSheet)? onSaveSheetConfig;
  final List<Student> students;
  final List<Student> filteredStudents;
  final AppSettingsStore? settingsStore;
  final AppUpdateService? updateService;
  final Future<void> Function()? onOpenLeadFilters;
  final Future<void> Function()? onExportCsv;
  final Future<void> Function()? onOpenLeadReports;
  final Future<void> Function()? onSaveVisibleContacts;
  final String? initialSubPage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _callerIdEnabled = true;
  bool _hasOverlayPermission = false;
  bool _hasPhonePermissions = false;
  bool _isIgnoringBattery = true;
  bool _directCalling = true;
  int _preferredSimSlot = -1;
  String _preferredCallingApp = '';
  List<Map<String, dynamic>> _detectedSimSlots = [];
  List<Map<String, dynamic>> _detectedCallingApps = [];
  int _cachedCount = 0;
  String _geminiApiKey = '';
  bool _autoCheckUpdates = true;
  bool _isCheckingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadCallerIdState();
    _loadGeminiState();
    _loadUpdateState();
    if (widget.initialSubPage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openInitialSubPage(widget.initialSubPage!);
      });
    }
  }

  void _openInitialSubPage(String pageKey) {
    if (!mounted) return;
    switch (pageKey.toLowerCase()) {
      case 'sheets':
      case 'googlesheets':
      case 'sync':
        _openGoogleSheetsSync();
        break;
      case 'messages':
        _openMessages();
        break;
      case 'calling':
        _openCalling();
        break;
      case 'callerid':
        _openCallerId();
        break;
      case 'data':
        _openData();
        break;
      case 'security':
        _openSecurity();
        break;
      case 'appearance':
        _openAppearance();
        break;
      case 'updates':
      case 'about':
        _openUpdatesAbout();
        break;
    }
  }

  Future<void> _loadUpdateState() async {
    final enabled = await widget.settingsStore?.readAutoCheckUpdates() ?? true;
    if (mounted) {
      setState(() => _autoCheckUpdates = enabled);
    }
  }

  Future<void> _checkForUpdatesManually() async {
    setState(() => _isCheckingUpdate = true);
    try {
      final info = await (widget.updateService ?? AppUpdateService())
          .checkForUpdates(currentVersion: kAppVersion);
      if (!mounted) return;
      if (info.hasUpdate) {
        await showAppUpdateDialog(context, info);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('LeadPilot is up to date (v$kAppVersion).'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not check for updates: $e'),
          duration: const Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isCheckingUpdate = false);
      }
    }
  }

  Future<void> _loadGeminiState() async {
    final key = await widget.settingsStore?.readGeminiApiKey() ?? '';
    if (mounted) {
      setState(() => _geminiApiKey = key);
    }
  }

  Future<void> _loadCallerIdState() async {
    final enabled = await CallerIdService.isEnabled();
    final hasOverlay = await CallerIdService.canDrawOverlays();
    final hasPhone = await CallerIdService.hasPhonePermissions();
    final isIgnoringBattery =
        await CallerIdService.isIgnoringBatteryOptimizations();
    final directCalling =
        await widget.settingsStore?.readDirectCalling() ?? true;
    final preferredSimSlot =
        await widget.settingsStore?.readPreferredSimSlot() ?? -1;
    final preferredCallingApp =
        await widget.settingsStore?.readPreferredCallingApp() ?? '';
    final sims = await CallerIdService.getSimSlots();
    final callingApps = await CallerIdService.getCallingApps();
    var count = await CallerIdService.getCachedCount();
    if (count == 0 && widget.students.isNotEmpty) {
      await CallerIdService.syncStudents(widget.students);
      count = await CallerIdService.getCachedCount();
    }
    if (mounted) {
      setState(() {
        _callerIdEnabled = enabled;
        _hasOverlayPermission = hasOverlay;
        _hasPhonePermissions = hasPhone;
        _isIgnoringBattery = isIgnoringBattery;
        _directCalling = directCalling;
        _preferredSimSlot = preferredSimSlot;
        _preferredCallingApp = preferredCallingApp;
        _detectedSimSlots = sims;
        _detectedCallingApps = callingApps;
        _cachedCount = count > 0 ? count : widget.students.length;
      });
    }
  }

  Future<void> _showDefaultSimDialog() async {
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Default Calling SIM'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(-1),
            child: Row(
              children: [
                Icon(
                  _preferredSimSlot == -1
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: _green,
                  size: 20,
                ),
                const SizedBox(width: 12),
                const Text('Always Ask / System Default'),
              ],
            ),
          ),
          ..._detectedSimSlots.map((slot) {
            final idx = (slot['slotIndex'] as num?)?.toInt() ?? 0;
            final carrier = slot['carrierName']?.toString() ?? '';
            final display =
                slot['displayName']?.toString() ?? 'SIM ${idx + 1}';
            final isSelected = _preferredSimSlot == idx;
            return SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(idx),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: _green,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(carrier.isNotEmpty ? '$display ($carrier)' : display),
                ],
              ),
            );
          }),
        ],
      ),
    );

    if (selected != null) {
      setState(() => _preferredSimSlot = selected);
      await widget.settingsStore?.savePreferredSimSlot(selected);
    }
  }

  String _getSimSlotSubtitle() {
    if (_preferredSimSlot == -1) return 'Always Ask / System Default';
    final match = _detectedSimSlots.firstWhere(
      (s) => s['slotIndex'] == _preferredSimSlot,
      orElse: () => {},
    );
    if (match.isEmpty) return 'SIM ${_preferredSimSlot + 1}';
    final carrier = match['carrierName']?.toString() ?? '';
    final display =
        match['displayName']?.toString() ?? 'SIM ${_preferredSimSlot + 1}';
    return carrier.isNotEmpty ? '$display ($carrier)' : display;
  }

  Future<void> _showCallingAppDialog() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Default Calling App'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(''),
            child: Row(
              children: [
                Icon(
                  _preferredCallingApp.isEmpty
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: _green,
                  size: 20,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('Always Ask / System Chooser'),
                ),
              ],
            ),
          ),
          ..._detectedCallingApps.map((app) {
            final pkg = app['packageName']?.toString() ?? '';
            final name = app['appName']?.toString() ?? pkg;
            final is3cx = name.toLowerCase().contains('3cx') ||
                pkg.toLowerCase().contains('tcx');
            final isSelected = _preferredCallingApp == pkg;
            return SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(pkg),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: _green,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          is3cx ? name : '$name (SIM Call)',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          pkg,
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );

    if (selected != null) {
      setState(() => _preferredCallingApp = selected);
      await widget.settingsStore?.savePreferredCallingApp(selected);
    }
  }

  String _getCallingAppSubtitle() {
    if (_preferredCallingApp.isEmpty) return 'Always Ask / System Chooser';
    final match = _detectedCallingApps.firstWhere(
      (a) => a['packageName'] == _preferredCallingApp,
      orElse: () => {},
    );
    if (match.isEmpty) return _preferredCallingApp;
    final name = match['appName']?.toString() ?? _preferredCallingApp;
    final is3cx = name.toLowerCase().contains('3cx') ||
        _preferredCallingApp.toLowerCase().contains('tcx');
    return is3cx ? name : '$name (SIM Call)';
  }

  Future<void> _requestPermissions() async {
    final hasOverlay = await CallerIdService.canDrawOverlays();
    if (!mounted) return;
    if (!hasOverlay) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.layers_outlined, color: Color(0xFF62D6B0)),
              SizedBox(width: 8),
              Text('Display Over Apps'),
            ],
          ),
          content: const Text(
            'To show the Caller ID popup when a student calls, LeadPilot needs the "Display over other apps" permission.\n\nPlease enable it on the next screen.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: const Text('Grant Permission'),
            ),
          ],
        ),
      );
      if (proceed == true) {
        await CallerIdService.requestOverlayPermission();
      }
    }

    final hasPhone = await CallerIdService.hasPhonePermissions();
    if (!hasPhone) {
      await CallerIdService.requestPhonePermissions();
    }

    if (widget.students.isNotEmpty) {
      await CallerIdService.syncStudents(widget.students);
    }

    await _loadCallerIdState();
  }

  Future<void> _handleCallerIdToggle(bool enable) async {
    if (enable) {
      await CallerIdService.setEnabled(true);
      await _requestPermissions();
    } else {
      await CallerIdService.setEnabled(false);
      if (mounted) setState(() => _callerIdEnabled = false);
    }
  }

  Future<void> _testCallerIdPopup() async {
    final hasOverlay = await CallerIdService.canDrawOverlays();
    final hasPhone = await CallerIdService.hasPhonePermissions();
    if (!mounted) return;
    if (!hasOverlay || !hasPhone) {
      await _requestPermissions();
      return;
    }
    await CallerIdService.testCallerIdPopup();
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Sample Caller ID popup displayed!'),
        duration: Duration(seconds: 3),
      ),
    );
  }

  Future<void> _testNotificationBanner() async {
    final hasPhone = await CallerIdService.hasPhonePermissions();
    if (!mounted) return;
    if (!hasPhone) {
      await _requestPermissions();
      return;
    }
    await CallerIdService.testNotificationBanner();
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Sample Heads-Up / Lock Screen banner displayed! Check your notifications.',
        ),
        duration: Duration(seconds: 3),
      ),
    );
  }

  Future<void> _openCompanyDescriptionDialog() async {
    final current = await widget.settingsStore?.readCompanyDescription() ?? '';
    if (!mounted) return;
    final controller = TextEditingController(text: current);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.business_rounded, color: Color(0xFF8B5CF6)),
            SizedBox(width: 8),
            Text('Company Description'),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AI uses this description to represent your institute (LNBTI) in generated follow-up messages politely without overwhelming details.',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: 'Description about your company',
                  hintText: 'Enter institute details...',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.restart_alt_rounded),
                    tooltip: 'Reset to default',
                    onPressed: () {
                      controller.text = _defaultCompanyDescription;
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B5CF6),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (updated != null) {
      await widget.settingsStore?.saveCompanyDescription(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Company description saved for AI messaging.'),
        ),
      );
    }
  }

  void _pushPage(Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  // --- Sub-page Navigators ---

  Future<void> _openGoogleSheetsSync() async {
    final result = await Navigator.of(context).push<LinkedSheet>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Google Sheets Sync')),
          body: _SheetSettingsSheet(
            initialUrl: widget.sheetUrl,
            initialName: widget.sheetName,
            savedSheets: widget.savedSheets,
            isConnected: widget.isSheetConnected,
          ),
        ),
      ),
    );
    if (result != null) {
      if (widget.onSaveSheetConfig != null) {
        await widget.onSaveSheetConfig!(result);
      }
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  void _openMessages() {
    _pushPage(_MessagesSettingsSubPage(
      geminiApiKey: _geminiApiKey,
      settingsStore: widget.settingsStore,
      onOpenCompanyDescription: _openCompanyDescriptionDialog,
      onRefreshGemini: _loadGeminiState,
    ));
  }

  void _openCalling() {
    _pushPage(_CallingSettingsSubPage(
      directCalling: _directCalling,
      detectedSimSlots: _detectedSimSlots,
      detectedCallingApps: _detectedCallingApps,
      simSlotSubtitle: _getSimSlotSubtitle(),
      callingAppSubtitle: _getCallingAppSubtitle(),
      onDirectCallingChanged: (val) async {
        setState(() => _directCalling = val);
        await widget.settingsStore?.saveDirectCalling(val);
      },
      onSelectSim: _showDefaultSimDialog,
      onSelectCallingApp: _showCallingAppDialog,
      onOpenSmsInbox: () {
        Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const SmsInboxScreen()),
        );
      },
    ));
  }

  void _openCallerId() {
    _pushPage(_CallerIdSettingsSubPage(
      callerIdEnabled: _callerIdEnabled,
      hasOverlayPermission: _hasOverlayPermission,
      hasPhonePermissions: _hasPhonePermissions,
      isIgnoringBattery: _isIgnoringBattery,
      cachedCount: _cachedCount,
      studentsCount: widget.students.length,
      onToggleCallerId: _handleCallerIdToggle,
      onRequestPermissions: _requestPermissions,
      onTestPopup: _testCallerIdPopup,
      onTestBanner: _testNotificationBanner,
      onAllowBattery: () async {
        await CallerIdService.requestIgnoreBatteryOptimizations();
        await Future<void>.delayed(const Duration(seconds: 1));
        await _loadCallerIdState();
      },
      onXiaomiFix: () async {
        await CallerIdService.openAppDetailsSettings();
      },
      onResyncLeads: () async {
        if (widget.students.isNotEmpty) {
          await CallerIdService.syncStudents(widget.students);
          await _loadCallerIdState();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '${widget.students.length} leads synced for Caller ID!',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        }
      },
    ));
  }

  void _openData() {
    _pushPage(_DataSettingsSubPage(
      hasActiveFilters: widget.hasActiveFilters,
      onExportCsv: () async {
        Navigator.pop(context);
        Navigator.pop(context);
        await widget.onExportCsv?.call();
      },
      onOpenReports: () async {
        Navigator.pop(context);
        Navigator.pop(context);
        await widget.onOpenLeadReports?.call();
      },
      onSaveContacts: () async {
        Navigator.pop(context);
        Navigator.pop(context);
        await widget.onSaveVisibleContacts?.call();
      },
      onOpenFilters: () async {
        Navigator.pop(context);
        Navigator.pop(context);
        await widget.onOpenLeadFilters?.call();
      },
    ));
  }

  void _openSecurity() {
    _pushPage(_SecuritySettingsSubPage(
      biometricEnabled: widget.biometricEnabled,
      onBiometricChanged: widget.onBiometricChanged,
    ));
  }

  void _openAppearance() {
    _pushPage(_AppearanceSettingsSubPage(
      themeMode: widget.themeMode,
      onThemeModeChanged: widget.onThemeModeChanged,
    ));
  }

  void _openUpdatesAbout() {
    _pushPage(_UpdatesAboutSettingsSubPage(
      isCheckingUpdate: _isCheckingUpdate,
      autoCheckUpdates: _autoCheckUpdates,
      onCheckForUpdates: _checkForUpdatesManually,
      onAutoCheckChanged: (val) async {
        setState(() => _autoCheckUpdates = val);
        await widget.settingsStore?.saveAutoCheckUpdates(val);
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 21,
            letterSpacing: -0.4,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          const _SectionLabel('Sync & Calling'),
          _SettingsMenuTile(
            icon: Icons.cloud_sync_outlined,
            color: _green,
            title: 'Google Sheets Sync',
            subtitle: widget.isSheetConnected
                ? 'Connected • Sheet URL and linked sheets'
                : 'Link a Google Apps Script Web App',
            onTap: _openGoogleSheetsSync,
          ),
          _SettingsMenuTile(
            icon: Icons.phone_forwarded_rounded,
            color: _smsBlue,
            title: 'Calling',
            subtitle: 'Direct calling, default SIM, default calling app',
            onTap: _openCalling,
          ),
          _SettingsMenuTile(
            icon: Icons.phone_in_talk_rounded,
            color: const Color(0xFF7C5CFC),
            title: 'Caller ID',
            subtitle: 'Enable popup and permissions',
            onTap: _openCallerId,
          ),
          const SizedBox(height: 8),
          const _SectionLabel('Messaging & Data'),
          _SettingsMenuTile(
            icon: Icons.chat_outlined,
            color: _waGreen,
            title: 'Messages',
            subtitle: 'WhatsApp/SMS templates, Gemini AI, company description',
            onTap: _openMessages,
          ),
          _SettingsMenuTile(
            icon: Icons.storage_rounded,
            color: _amber,
            title: 'Data',
            subtitle: 'Export CSV, lead reports, save contacts, filters',
            onTap: _openData,
          ),
          const SizedBox(height: 8),
          const _SectionLabel('App'),
          _SettingsMenuTile(
            icon: Icons.security_rounded,
            color: const Color(0xFFE0567A),
            title: 'Security',
            subtitle: 'Fingerprint login',
            onTap: _openSecurity,
          ),
          _SettingsMenuTile(
            icon: Icons.palette_outlined,
            color: const Color(0xFF12A5B8),
            title: 'Appearance',
            subtitle: 'Theme',
            onTap: _openAppearance,
          ),
          _SettingsMenuTile(
            icon: Icons.system_update_rounded,
            color: _navy,
            title: 'Updates & About',
            subtitle: 'Check for updates, auto-check, version',
            onTap: _openUpdatesAbout,
          ),
          const SizedBox(height: 18),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.07,
                ),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'LeadPilot v$kAppVersion',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

/// Settings row: tinted rounded icon tile, title/subtitle, and chevron.
class _SettingsMenuTile extends StatelessWidget {
  const _SettingsMenuTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return _SoftCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: isDark ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: theme.colorScheme.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 12.5,
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 1. Google Sheets Sync Small Page
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// 2. Messages Small Page
// ─────────────────────────────────────────────────────────────────────────────

class _MessagesSettingsSubPage extends StatelessWidget {
  const _MessagesSettingsSubPage({
    required this.geminiApiKey,
    required this.settingsStore,
    required this.onOpenCompanyDescription,
    required this.onRefreshGemini,
  });

  final String geminiApiKey;
  final AppSettingsStore? settingsStore;
  final VoidCallback onOpenCompanyDescription;
  final VoidCallback onRefreshGemini;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Messages'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.chat_outlined),
                  title: const Text('WhatsApp & SMS templates'),
                  subtitle: const Text('Manage pre-written message templates'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => _ManageWhatsAppTemplatesSheet(
                        settingsStore: settingsStore ?? MemoryAppSettingsStore(),
                      ),
                    );
                  },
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
                  title: const Text('Gemini AI Assistant'),
                  subtitle: Text(
                    geminiApiKey.trim().isEmpty
                        ? 'Connect free API key for smart follow-ups'
                        : 'Connected • Ready for AI messaging',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => ManageGeminiAiSheet(
                        settingsStore: settingsStore ?? MemoryAppSettingsStore(),
                      ),
                    );
                    onRefreshGemini();
                  },
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(
                    Icons.business_rounded,
                    color: Color(0xFF8B5CF6),
                  ),
                  title: const Text('Description about your company'),
                  subtitle: const Text(
                    'Configure institute details (LNBTI) for AI messaging',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onOpenCompanyDescription,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 3. Calling Small Page
// ─────────────────────────────────────────────────────────────────────────────

class _CallingSettingsSubPage extends StatefulWidget {
  const _CallingSettingsSubPage({
    required this.directCalling,
    required this.detectedSimSlots,
    required this.detectedCallingApps,
    required this.simSlotSubtitle,
    required this.callingAppSubtitle,
    required this.onDirectCallingChanged,
    required this.onSelectSim,
    required this.onSelectCallingApp,
    required this.onOpenSmsInbox,
  });

  final bool directCalling;
  final List<Map<String, dynamic>> detectedSimSlots;
  final List<Map<String, dynamic>> detectedCallingApps;
  final String simSlotSubtitle;
  final String callingAppSubtitle;
  final ValueChanged<bool> onDirectCallingChanged;
  final VoidCallback onSelectSim;
  final VoidCallback onSelectCallingApp;
  final VoidCallback onOpenSmsInbox;

  @override
  State<_CallingSettingsSubPage> createState() =>
      _CallingSettingsSubPageState();
}

class _CallingSettingsSubPageState extends State<_CallingSettingsSubPage>
    with WidgetsBindingObserver {
  late bool _directCalling = widget.directCalling;
  bool? _isDefaultDialer;
  bool _isDefaultSmsApp = false;
  bool _autoRecord = false;
  bool _autoSpeakerRecording = false;
  String _storageLocation = 'music';
  String _audioSource = 'auto';
  bool _hasMicPermission = true;
  bool _isHelperEnabled = false;
  Map<String, dynamic> _diagnostics = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshDefaultDialerStatus();
    _refreshDefaultSmsApp();
    _loadAutoRecordStatus();
    _loadStorageLocation();
    _loadRecordingSetupState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshDefaultDialerStatus();
      _refreshDefaultSmsApp();
      _loadRecordingSetupState();
    }
  }

  Future<void> _loadAutoRecordStatus() async {
    try {
      final val = await CallerIdService.isAutoRecordEnabled();
      final speakerVal = await CallerIdService.isAutoSpeakerRecordingEnabled();
      if (mounted) {
        setState(() {
          _autoRecord = val;
          _autoSpeakerRecording = speakerVal;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadStorageLocation() async {
    try {
      final loc = await CallerIdService.getRecordingStorageLocation();
      if (mounted) setState(() => _storageLocation = loc);
    } catch (_) {}
  }

  Future<void> _loadRecordingSetupState() async {
    try {
      final mic = await CallerIdService.hasMicrophonePermission();
      final helper = await CallerIdService.isCallRecordingHelperEnabled();
      final src = await CallerIdService.getRecordingAudioSource();
      final diag = await CallerIdService.getRecordingDiagnostics();
      if (mounted) {
        setState(() {
          _hasMicPermission = mic;
          _isHelperEnabled = helper;
          _audioSource = src;
          _diagnostics = diag;
        });
      }
    } catch (_) {}
  }

  String _audioSourceSubtitle(String src) {
    switch (src) {
      case 'voice_call':
        return 'Voice Call (Two-Way if OEM supported)';
      case 'unprocessed':
        return 'Unprocessed Mic (No Echo Cancel)';
      case 'camcorder':
        return 'Camcorder (Top Mic near Earpiece)';
      case 'voice_recognition':
        return 'Voice Recognition (Best with Audio Helper)';
      case 'mic':
        return 'Microphone';
      case 'voice_communication':
        return 'Voice Communication';
      case 'auto':
      default:
        final cached = _diagnostics['cachedSourceName'] as String? ?? '';
        if (cached.isNotEmpty) {
          return 'Auto (Verified: $cached)';
        }
        return 'Auto (Tries Voice Call ➔ Mic)';
    }
  }

  Future<void> _showAudioSourcePicker() async {
    final options = <({String key, String title, String subtitle})>[
      (
        key: 'auto',
        title: 'Auto (Recommended)',
        subtitle: 'Tests Voice Call first, then skips silent sources automatically',
      ),
      (
        key: 'voice_call',
        title: 'Voice Call (Two-Way Mix)',
        subtitle: 'Records both sides digitally on supported OEM devices',
      ),
      (
        key: 'unprocessed',
        title: 'Unprocessed Raw Mic (Recommended Fallback)',
        subtitle: 'Disables echo cancellation so earpiece voice stays clearer',
      ),
      (
        key: 'camcorder',
        title: 'Camcorder (Top Earpiece Mic)',
        subtitle: 'Uses the top microphone physically closest to the earpiece',
      ),
      (
        key: 'voice_recognition',
        title: 'Voice Recognition',
        subtitle: 'Best for Android 10–15 when Audio Helper is enabled',
      ),
      (
        key: 'mic',
        title: 'Microphone',
        subtitle: 'Standard hardware microphone capture',
      ),
      (
        key: 'voice_communication',
        title: 'Voice Communication',
        subtitle: 'Alternative VoIP/voice channel on some phones',
      ),
    ];

    final selected = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  'Recording Audio Source',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 4),
              for (final opt in options)
                ListTile(
                  leading: Icon(
                    _audioSource == opt.key
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: _audioSource == opt.key
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  title: Text(opt.title),
                  subtitle: Text(opt.subtitle),
                  onTap: () => Navigator.pop(ctx, opt.key),
                ),
            ],
          ),
        ),
      ),
    );

    if (selected != null && selected != _audioSource) {
      setState(() => _audioSource = selected);
      await CallerIdService.setRecordingAudioSource(selected);
      await _loadRecordingSetupState();
    }
  }

  Future<void> _openAudioHelperGuide() async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Call Audio Helper (Android 10+)'),
        content: const Text(
          'Modern Android versions mute normal call recording during cellular calls unless an Accessibility Audio Helper is enabled.\n\n'
          'Enabling "LeadPilot Call Audio Helper" unlocks clear audio capture during calls. It does NOT read or collect any screen content.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
    if (proceed == true) {
      await CallerIdService.openCallRecordingHelperSettings();
    }
  }

  String _storageLocationSubtitle(String loc) {
    switch (loc) {
      case 'documents':
        return 'Documents/LeadPilotRecordings';
      case 'internal':
        return 'App Private Storage (Secure)';
      case 'music':
      default:
        return 'Music/LeadPilotRecordings (Default)';
    }
  }

  Future<void> _showStorageLocationPicker() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  'Recording Storage Location',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Text(
                  'Choose where your audio call recordings will be stored on this device.',
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: Icon(
                  _storageLocation == 'music'
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: _storageLocation == 'music'
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                title: const Text('Music Folder (Recommended)'),
                subtitle: const Text('Music/LeadPilotRecordings • Easy to play in music apps'),
                onTap: () => Navigator.pop(ctx, 'music'),
              ),
              ListTile(
                leading: Icon(
                  _storageLocation == 'documents'
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: _storageLocation == 'documents'
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                title: const Text('Documents Folder'),
                subtitle: const Text('Documents/LeadPilotRecordings • Standard docs location'),
                onTap: () => Navigator.pop(ctx, 'documents'),
              ),
              ListTile(
                leading: Icon(
                  _storageLocation == 'internal'
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: _storageLocation == 'internal'
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                title: const Text('App Private Storage'),
                subtitle: const Text('Kept strictly private inside app storage sandbox'),
                onTap: () => Navigator.pop(ctx, 'internal'),
              ),
            ],
          ),
        ),
      ),
    );

    if (selected != null && selected != _storageLocation) {
      setState(() => _storageLocation = selected);
      await CallerIdService.setRecordingStorageLocation(selected);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Storage set to ${_storageLocationSubtitle(selected)}'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _refreshDefaultDialerStatus() async {
    try {
      final val = await CallerIdService.isDefaultDialer();
      if (mounted) setState(() => _isDefaultDialer = val);
    } catch (_) {
      if (mounted) setState(() => _isDefaultDialer = false);
    }
  }

  Future<void> _requestDefaultDialer() async {
    await CallerIdService.requestDefaultDialer();
    await _refreshDefaultDialerStatus();
  }

  Future<void> _refreshDefaultSmsApp() async {
    try {
      final isDefault = await SmsService.isDefaultSmsApp();
      if (mounted) setState(() => _isDefaultSmsApp = isDefault);
    } on MissingPluginException {
      if (mounted) setState(() => _isDefaultSmsApp = false);
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _isDefaultSmsApp = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not check default messaging app: $error')),
        );
      }
    }
  }

  Future<void> _requestDefaultSmsApp() async {
    try {
      final isDefault = await SmsService.requestDefaultSmsApp();
      if (!mounted) return;
      setState(() => _isDefaultSmsApp = isDefault);
      if (!isDefault) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('LeadPilot was not set as the default messaging app.'),
          ),
        );
      }
    } on MissingPluginException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Default SMS apps are only supported on Android.'),
          ),
        );
      }
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not set the default messaging app: $error'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calling'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.phone_forwarded_rounded),
                  title: const Text('Direct In-App Calling'),
                  subtitle: const Text(
                    'Call directly without opening dialpad • Keep LeadPilot in front',
                  ),
                  value: _directCalling,
                  onChanged: (val) {
                    setState(() => _directCalling = val);
                    widget.onDirectCallingChanged(val);
                  },
                ),
                if (widget.detectedSimSlots.isNotEmpty) ...[
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.colorScheme.outlineVariant,
                  ),
                  ListTile(
                    leading: const Icon(Icons.sim_card_outlined),
                    title: const Text('Default Calling SIM'),
                    subtitle: Text(widget.simSlotSubtitle),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: widget.onSelectSim,
                  ),
                ],
                if (widget.detectedCallingApps.length > 1) ...[
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.colorScheme.outlineVariant,
                  ),
                  ListTile(
                    leading: const Icon(Icons.phone_android_rounded),
                    title: const Text('Default Calling App (Phone / 3CX)'),
                    subtitle: Text(widget.callingAppSubtitle),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: widget.onSelectCallingApp,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          // ── Default Phone App card ──────────────────────────────────────
          Card(
            child: ListTile(
              leading: Icon(
                Icons.dialer_sip_rounded,
                color: (_isDefaultDialer ?? false)
                    ? theme.colorScheme.primary
                    : null,
              ),
              title: const Text('Default Phone App'),
              subtitle: _isDefaultDialer == null
                  ? const Text('Checking…')
                  : _isDefaultDialer!
                      ? const Text(
                          'LeadPilot is your default dialer — full in-call UI for all calls',
                        )
                      : const Text(
                          'Set LeadPilot as default dialer to show CRM info during all calls',
                        ),
              trailing: _isDefaultDialer == null
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _isDefaultDialer!
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: theme.colorScheme.primary,
                        )
                      : FilledButton.tonal(
                          onPressed: _requestDefaultDialer,
                          child: const Text('Set Default'),
                        ),
              onTap: _isDefaultDialer == true ? null : _requestDefaultDialer,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(
                Icons.sms_outlined,
                color: _isDefaultSmsApp
                    ? theme.colorScheme.primary
                    : null,
              ),
              title: const Text('Default Messages App'),
              subtitle: _isDefaultSmsApp
                  ? const Text(
                      'LeadPilot is your default SMS app — open your inbox and reply here',
                    )
                  : const Text(
                      'Set LeadPilot as default to view SMS inbox and conversations',
                    ),
              trailing: _isDefaultSmsApp
                  ? FilledButton.tonalIcon(
                      onPressed: widget.onOpenSmsInbox,
                      icon: const Icon(Icons.inbox_outlined, size: 18),
                      label: const Text('Inbox'),
                    )
                  : FilledButton.tonal(
                      onPressed: _requestDefaultSmsApp,
                      child: const Text('Set Default'),
                    ),
              onTap: _isDefaultSmsApp == true
                  ? widget.onOpenSmsInbox
                  : _requestDefaultSmsApp,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(
                    Icons.fiber_manual_record_rounded,
                    color: _autoRecord ? Colors.red : null,
                  ),
                  title: const Text('Auto-Record Calls'),
                  subtitle: const Text(
                    'Automatically record calls locally when set as Default Phone App',
                  ),
                  value: _autoRecord,
                  onChanged: (val) async {
                    final messenger = ScaffoldMessenger.of(context);
                    if (val && !_hasMicPermission) {
                      final granted = await CallerIdService.requestMicrophonePermission();
                      if (!mounted) return;
                      setState(() => _hasMicPermission = granted);
                      if (!granted) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Microphone permission is required for call recording'),
                          ),
                        );
                        return;
                      }
                    }
                    if (!mounted) return;
                    setState(() => _autoRecord = val);
                    await CallerIdService.setAutoRecordEnabled(val);
                  },
                ),
                if (!_hasMicPermission) ...[
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.colorScheme.outlineVariant,
                  ),
                  ListTile(
                    leading: const Icon(Icons.mic_off_rounded, color: Colors.orange),
                    title: const Text('Microphone Permission Required'),
                    subtitle: const Text('Tap to grant microphone access for recording'),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        final ok = await CallerIdService.requestMicrophonePermission();
                        if (mounted) setState(() => _hasMicPermission = ok);
                      },
                      child: const Text('Allow'),
                    ),
                  ),
                ],
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: Icon(
                    Icons.hearing_rounded,
                    color: _isHelperEnabled ? theme.colorScheme.primary : Colors.orange,
                  ),
                  title: const Text('Call Audio Helper (Android 10+)'),
                  subtitle: Text(
                    _isHelperEnabled
                        ? 'Active • Prevents Android from muting call audio'
                        : 'Recommended • Fix silent recordings on Android 10–15',
                  ),
                  trailing: _isHelperEnabled
                      ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
                      : FilledButton.tonal(
                          onPressed: _openAudioHelperGuide,
                          child: const Text('Enable'),
                        ),
                  onTap: _openAudioHelperGuide,
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(Icons.settings_voice_rounded),
                  title: const Text('Recording Audio Source'),
                  subtitle: Text(_audioSourceSubtitle(_audioSource)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _showAudioSourcePicker,
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                SwitchListTile(
                  secondary: Icon(
                    Icons.volume_up_rounded,
                    color: _autoSpeakerRecording ? theme.colorScheme.primary : null,
                  ),
                  title: const Text('Auto-Speakerphone for Two-Way Audio'),
                  subtitle: const Text(
                    'Turn on speaker when recording so both callers are clearly captured if OS blocks internal call audio',
                  ),
                  value: _autoSpeakerRecording,
                  onChanged: (val) async {
                    setState(() => _autoSpeakerRecording = val);
                    await CallerIdService.setAutoSpeakerRecordingEnabled(val);
                  },
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('Recording Storage Location'),
                  subtitle: Text(_storageLocationSubtitle(_storageLocation)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _showStorageLocationPicker,
                ),
                if ((_diagnostics['lastSourceName'] as String? ?? '').isNotEmpty) ...[
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.colorScheme.outlineVariant,
                  ),
                  ListTile(
                    leading: Icon(
                      (_diagnostics['lastHadSound'] == true)
                          ? Icons.graphic_eq_rounded
                          : Icons.volume_off_rounded,
                      color: (_diagnostics['lastHadSound'] == true)
                          ? Colors.green
                          : Colors.orange,
                    ),
                    title: const Text('Last Recording Status'),
                    subtitle: Text(
                      (_diagnostics['lastHadSound'] == true)
                          ? (_diagnostics['voiceCallBlocked'] == true &&
                                  _diagnostics['lastSourceName'] != 'Voice Call'
                              ? 'Mic captured via ${_diagnostics['lastSourceName']} (OS blocked internal line — enable Auto-Speakerphone or Call Audio Helper for other caller)'
                              : 'Audio captured via ${_diagnostics['lastSourceName']}')
                          : (_diagnostics['lastWasSilenced'] == true
                              ? 'Blocked by OS (${_diagnostics['lastSourceName']}) — enable Call Audio Helper above'
                              : 'No sound detected via ${_diagnostics['lastSourceName']}'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 4. Caller ID Small Page
// ─────────────────────────────────────────────────────────────────────────────

class _CallerIdSettingsSubPage extends StatelessWidget {
  const _CallerIdSettingsSubPage({
    required this.callerIdEnabled,
    required this.hasOverlayPermission,
    required this.hasPhonePermissions,
    required this.isIgnoringBattery,
    required this.cachedCount,
    required this.studentsCount,
    required this.onToggleCallerId,
    required this.onRequestPermissions,
    required this.onTestPopup,
    required this.onTestBanner,
    required this.onAllowBattery,
    required this.onXiaomiFix,
    required this.onResyncLeads,
  });

  final bool callerIdEnabled;
  final bool hasOverlayPermission;
  final bool hasPhonePermissions;
  final bool isIgnoringBattery;
  final int cachedCount;
  final int studentsCount;
  final ValueChanged<bool> onToggleCallerId;
  final VoidCallback onRequestPermissions;
  final VoidCallback onTestPopup;
  final VoidCallback onTestBanner;
  final VoidCallback onAllowBattery;
  final VoidCallback onXiaomiFix;
  final VoidCallback onResyncLeads;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Caller ID'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.phone_in_talk_rounded),
                  title: const Text('Incoming Caller ID Popup'),
                  subtitle: Text(
                    callerIdEnabled
                        ? (hasOverlayPermission && hasPhonePermissions
                            ? 'Active • $cachedCount lead(s) cached offline'
                            : 'Permission required for call detection')
                        : 'Disabled',
                  ),
                  value: callerIdEnabled,
                  onChanged: onToggleCallerId,
                ),
                if (callerIdEnabled &&
                    (!hasOverlayPermission || !hasPhonePermissions)) ...[
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.colorScheme.outlineVariant,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: Color(0xFFFFAA48),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Setup Action Required',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: const Color(0xFFFFAA48),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          !hasPhonePermissions
                              ? 'Allow Phone & Call Log permission so LeadPilot can detect caller numbers.'
                              : 'Allow "Display over other apps" so the popup can show on incoming calls.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.lock_open_rounded, size: 16),
                          label: const Text('Grant Permissions'),
                          onPressed: onRequestPermissions,
                        ),
                      ],
                    ),
                  ),
                ],
                if (callerIdEnabled) ...[
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.colorScheme.outlineVariant,
                  ),
                  ListTile(
                    leading: const Icon(Icons.sync_rounded),
                    title: const Text('Re-sync Leads to Phone'),
                    subtitle: Text('$cachedCount student lead(s) stored in phone'),
                    trailing: TextButton(
                      onPressed: onResyncLeads,
                      child: const Text('Sync'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Collapsed Advanced section
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.tune_rounded),
              title: const Text(
                'Advanced',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Preview, alert banner & manufacturer background fix',
              ),
              initiallyExpanded: false,
              children: [
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(Icons.preview_rounded),
                  title: const Text('Preview / Test Popup'),
                  subtitle: const Text(
                    'Display a sample floating card over the screen',
                  ),
                  onTap: onTestPopup,
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(Icons.notification_important_rounded),
                  title: const Text('Test Lock Screen & Heads-Up Banner'),
                  subtitle: const Text('Display a sample calling alert banner'),
                  onTap: onTestBanner,
                ),
                if (!isIgnoringBattery) ...[
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.colorScheme.outlineVariant,
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.battery_alert_rounded,
                      color: Color(0xFFFFAA48),
                    ),
                    title: const Text('Allow Background Running'),
                    subtitle: const Text(
                      'Exempt from Battery Optimization so detection runs when phone is asleep',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: onAllowBattery,
                      child: const Text('Allow'),
                    ),
                  ),
                ],
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(Icons.app_settings_alt_rounded),
                  title: const Text('Xiaomi / Samsung Background Fix'),
                  subtitle: const Text(
                    'Open App Settings to allow Autostart & Pop-ups in background',
                  ),
                  trailing: Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onTap: onXiaomiFix,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 5. Data Small Page
// ─────────────────────────────────────────────────────────────────────────────

class _DataSettingsSubPage extends StatelessWidget {
  const _DataSettingsSubPage({
    required this.hasActiveFilters,
    required this.onExportCsv,
    required this.onOpenReports,
    required this.onSaveContacts,
    required this.onOpenFilters,
  });

  final bool hasActiveFilters;
  final VoidCallback onExportCsv;
  final VoidCallback onOpenReports;
  final VoidCallback onSaveContacts;
  final VoidCallback onOpenFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Data'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.file_download_outlined),
                  title: const Text('Download CSV report'),
                  subtitle: const Text(
                    'Export the students matching your current filters',
                  ),
                  onTap: onExportCsv,
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(Icons.assessment_outlined),
                  title: const Text('Lead reports'),
                  subtitle: const Text(
                    'Export Not Interested and Not Potential separately',
                  ),
                  onTap: onOpenReports,
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: const Icon(Icons.contact_phone_outlined),
                  title: const Text('Save contacts'),
                  subtitle: const Text(
                    'Save displayed contacts and skip numbers already saved',
                  ),
                  onTap: onSaveContacts,
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                ListTile(
                  leading: Badge(
                    isLabelVisible: hasActiveFilters,
                    child: const Icon(Icons.tune_rounded),
                  ),
                  title: const Text('Filter by date and call status'),
                  subtitle: const Text(
                    'Choose a date range and status such as No Answer',
                  ),
                  onTap: onOpenFilters,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 6. Security Small Page
// ─────────────────────────────────────────────────────────────────────────────

class _SecuritySettingsSubPage extends StatefulWidget {
  const _SecuritySettingsSubPage({
    required this.biometricEnabled,
    required this.onBiometricChanged,
  });

  final bool biometricEnabled;
  final Future<void> Function(bool) onBiometricChanged;

  @override
  State<_SecuritySettingsSubPage> createState() =>
      _SecuritySettingsSubPageState();
}

class _SecuritySettingsSubPageState extends State<_SecuritySettingsSubPage> {
  late bool _biometricEnabled = widget.biometricEnabled;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Security'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.fingerprint_rounded),
              title: const Text('Fingerprint Login'),
              subtitle: const Text('Use fingerprint to log in instead of PIN'),
              value: _biometricEnabled,
              onChanged: (val) {
                setState(() => _biometricEnabled = val);
                unawaited(widget.onBiometricChanged(val));
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 7. Appearance Small Page
// ─────────────────────────────────────────────────────────────────────────────

class _AppearanceSettingsSubPage extends StatelessWidget {
  const _AppearanceSettingsSubPage({
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode) onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Appearance'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DropdownButtonFormField<ThemeMode>(
                key: ValueKey(themeMode),
                initialValue: themeMode,
                decoration: const InputDecoration(
                  labelText: 'Theme',
                  prefixIcon: Icon(Icons.palette_outlined),
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: ThemeMode.system,
                    child: Text('System default'),
                  ),
                  DropdownMenuItem(
                    value: ThemeMode.light,
                    child: Text('Light'),
                  ),
                  DropdownMenuItem(
                    value: ThemeMode.dark,
                    child: Text('Dark'),
                  ),
                ],
                onChanged: (mode) {
                  if (mode != null) unawaited(onThemeModeChanged(mode));
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 8. Updates & About Small Page
// ─────────────────────────────────────────────────────────────────────────────

class _UpdatesAboutSettingsSubPage extends StatefulWidget {
  const _UpdatesAboutSettingsSubPage({
    required this.isCheckingUpdate,
    required this.autoCheckUpdates,
    required this.onCheckForUpdates,
    required this.onAutoCheckChanged,
  });

  final bool isCheckingUpdate;
  final bool autoCheckUpdates;
  final VoidCallback onCheckForUpdates;
  final ValueChanged<bool> onAutoCheckChanged;

  @override
  State<_UpdatesAboutSettingsSubPage> createState() =>
      _UpdatesAboutSettingsSubPageState();
}

class _UpdatesAboutSettingsSubPageState
    extends State<_UpdatesAboutSettingsSubPage> {
  late bool _autoCheckUpdates = widget.autoCheckUpdates;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Updates & About'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.system_update_rounded),
                  title: const Text('Check for Updates'),
                  subtitle: Text(
                    widget.isCheckingUpdate
                        ? 'Checking GitHub for updates...'
                        : 'Current version: v$kAppVersion',
                  ),
                  trailing: widget.isCheckingUpdate
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : FilledButton.tonal(
                          key: const Key('check_updates_button'),
                          onPressed: widget.onCheckForUpdates,
                          child: const Text('Check'),
                        ),
                  onTap:
                      widget.isCheckingUpdate ? null : widget.onCheckForUpdates,
                ),
                Divider(
                  height: 1,
                  indent: 56,
                  color: theme.colorScheme.outlineVariant,
                ),
                SwitchListTile(
                  key: const Key('auto_check_updates_switch'),
                  secondary: const Icon(Icons.autorenew_rounded),
                  title: const Text('Auto-check on Startup'),
                  subtitle: const Text(
                    'Automatically check for new releases when app opens',
                  ),
                  value: _autoCheckUpdates,
                  onChanged: (val) {
                    setState(() => _autoCheckUpdates = val);
                    widget.onAutoCheckChanged(val);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Column(
              children: [
                Text(
                  'LeadPilot v$kAppVersion',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Student lead management & call CRM',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
