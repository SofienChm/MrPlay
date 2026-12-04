import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../core/constants/platform_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/hub_backgrounds.dart';
import '../../core/utils/tv_mode.dart';
import '../../data/models/custom_bookmark.dart';
import '../../data/models/platform_model.dart';
import '../../data/repositories/custom_bookmarks_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../services/analytics_service.dart';
import '../../services/ad_config_service.dart';
import '../../widgets/native_ad_slot.dart';
import '../../widgets/unified_banner_ad_slot.dart';
import '../widgets/platform_card.dart';
import '../pages/search_page.dart';
import 'favorites_page.dart';
import 'history_page.dart';
import 'playlists_page.dart';
import 'settings_page.dart';
import 'stats_page.dart';
import '../../app.dart';

class HubPage extends StatefulWidget {
  const HubPage({super.key});

  @override
  State<HubPage> createState() => _HubPageState();
}

class _HubPageState extends State<HubPage> {
  final TextEditingController _searchController = TextEditingController();
  List<CustomBookmark> _customBookmarks = [];
  List<PlatformModel> _filteredPlatforms = PlatformConstants.platforms;
  bool _showResults = false;
  String _defaultPlatform = 'YouTube';

  /// Android TV: the search box only opens the keyboard after OK is pressed on
  /// it, not as soon as the remote passes over it. Unused on phones.
  final FocusNode _tvSearchFocus = FocusNode();
  bool _tvTyping = false;

  List<PlatformModel> get _allPlatforms {
    final bookmarks = _customBookmarks
        .map(
          (b) => PlatformModel(
            name: b.name,
            url: b.url,
            icon: 'custom',
            category: 'custom',
            subtitle: 'Custom',
            color: AppColors.border,
          ),
        )
        .toList();
    final platforms = [...PlatformConstants.platforms, ...bookmarks];
    platforms.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    if (_defaultPlatform != 'YouTube') {
      final idx = platforms.indexWhere((p) => p.name == _defaultPlatform);
      if (idx > 0) {
        final def = platforms.removeAt(idx);
        platforms.insert(0, def);
      }
    }
    return platforms;
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_syncSearchFromController);
    if (TvMode.isTv) _tvSearchFocus.addListener(_onTvSearchFocus);
    _loadCustomBookmarks();
    _loadDefaultPlatform();
  }

  Future<void> _loadDefaultPlatform() async {
    final platform = await SettingsRepository.getDefaultPlatform();
    if (!mounted) return;
    setState(() {
      _defaultPlatform = platform;
      if (!_showResults) _filteredPlatforms = _allPlatforms;
    });
  }

  Future<void> _loadCustomBookmarks() async {
    final bookmarks = await CustomBookmarksRepository.getAll();
    if (mounted) {
      setState(() {
        _customBookmarks = bookmarks;
        if (!_showResults) _filteredPlatforms = _allPlatforms;
      });
    }
  }

  @override
  void dispose() {
    _searchController.removeListener(_syncSearchFromController);
    _searchController.dispose();
    _tvSearchFocus.dispose();
    super.dispose();
  }

  void _onTvSearchFocus() {
    if (!_tvSearchFocus.hasFocus && _tvTyping) {
      setState(() => _tvTyping = false);
    }
  }

  KeyEventResult _onTvSearchKey(FocusNode node, KeyEvent event) {
    if (_tvTyping || event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.select &&
        key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    setState(() => _tvTyping = true);
    // Once the field is editable (next frame), bring up the keyboard.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    });
    return KeyEventResult.handled;
  }

  void _syncSearchFromController() {
    final query = _searchController.text;
    setState(() {
      if (query.isEmpty) {
        _filteredPlatforms = _allPlatforms;
        _showResults = false;
      } else {
        _filteredPlatforms = _allPlatforms
            .where((p) => p.name.toLowerCase().contains(query.toLowerCase()))
            .toList();
        _showResults = true;
      }
    });
  }

  Future<void> _showAddBookmarkDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => const _AddBookmarkDialog(),
    );
    if (saved == true) _loadCustomBookmarks();
  }

  Future<void> _confirmDeleteBookmark(PlatformModel platform) async {
    final bookmark = _customBookmarks.cast<CustomBookmark?>().firstWhere(
          (b) => b!.url == platform.url,
          orElse: () => null,
        );
    if (bookmark == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${platform.name}?'),
        content: const Text('This shortcut will be removed from the hub.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await CustomBookmarksRepository.remove(bookmark.id);
      _loadCustomBookmarks();
    }
  }

  void _onSearchSubmitted(String query) {
    if (query.isEmpty) return;
    AnalyticsService.logSearch(query);

    final matched = PlatformConstants.platforms
        .where((p) => p.name.toLowerCase() == query.toLowerCase())
        .toList();

    if (matched.isNotEmpty) {
      _onPlatformTap(matched.first);
    } else {
      _launchGoogleSearch(query);
    }
    _searchController.clear();
  }

  void _launchGoogleSearch(String query) {
    final url = Uri.parse(
      'https://www.google.com/search?q=${Uri.encodeComponent(query)}',
    );
    MrPlayApp.webViewKey.currentState?.loadUrl(url.toString());
  }

  void _onPlatformTap(PlatformModel platform) {
    AnalyticsService.logPlatformOpened(platform.name);
    SettingsRepository.setLastPlatformUrl(platform.url);
    MrPlayApp.webViewKey.currentState?.loadUrl(platform.url);
  }

  void _openMoreChannels() {
    Navigator.push(
      context,
      MaterialPageRoute(
          settings: const RouteSettings(name: 'Search'),
          builder: (_) => const SearchPage()),
    );
  }

  void _openFavorites() {
    Navigator.push(
      context,
      MaterialPageRoute(settings: const RouteSettings(name: 'Favorites'), builder: (_) => const FavoritesPage()),
    );
  }

  void _openPlaylists() {
    Navigator.push(
      context,
      MaterialPageRoute(settings: const RouteSettings(name: 'Playlists'), builder: (_) => const PlaylistsPage()),
    );
  }

  void _openHistory() {
    Navigator.push(
      context,
      MaterialPageRoute(settings: const RouteSettings(name: 'History'), builder: (_) => const HistoryPage()),
    );
  }

  void _openStats() {
    Navigator.push(
      context,
      MaterialPageRoute(settings: const RouteSettings(name: 'Stats'), builder: (_) => const StatsPage()),
    );
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(settings: const RouteSettings(name: 'Settings'), builder: (_) => const SettingsPage()),
    );
  }

  Widget _tvSearchWrapper(Widget field) {
    if (!TvMode.isTv) return field;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onTvSearchKey,
      child: field,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: MrPlayApp.hubBackgroundNotifier,
      builder: (context, background, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Container(
          decoration: HubBackgrounds.decorationFor(background),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'MrPlay',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add, color: Colors.white70),
                        tooltip: 'Add shortcut',
                        onPressed: _showAddBookmarkDialog,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.cardDark,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border, width: 1),
                    ),
                    child: _tvSearchWrapper(TextField(
                      controller: _searchController,
                      focusNode: TvMode.isTv ? _tvSearchFocus : null,
                      readOnly: TvMode.isTv && !_tvTyping,
                      onSubmitted: _onSearchSubmitted,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Search',
                        hintStyle: const TextStyle(
                            color: Colors.white38, fontSize: 14),
                        prefixIcon: const Icon(Icons.search,
                            color: Colors.white38, size: 20),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear,
                                    color: Colors.white38, size: 18),
                                onPressed: _searchController.clear,
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 13),
                      ),
                    )),
                  ),
                ),
                const SizedBox(height: 16),
                // Like iOS the hub only carries the native ad; the banner
                // stays as a fallback until a native unit is set remotely.
                ValueListenableBuilder<String>(
                  valueListenable: AdConfigService.instance.hubNativeAdUnitId,
                  builder: (context, nativeUnit, _) =>
                      ValueListenableBuilder<bool>(
                    valueListenable: AdConfigService.instance.hubNativeEnabled,
                    builder: (context, nativeEnabled, _) {
                      if (nativeUnit.isNotEmpty && nativeEnabled) {
                        return const SizedBox.shrink();
                      }
                      return Center(
                        child: UnifiedBannerAdSlot(
                          adSize: AdSize.banner,
                          alignment: Alignment.center,
                          showDismissButton: false,
                          adUnitNotifier:
                              AdConfigService.instance.hubBannerAdUnitId,
                          enabledNotifier:
                              AdConfigService.instance.hubBannerEnabled,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _showResults && _filteredPlatforms.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.search_off,
                                  size: 64, color: Colors.white38),
                              const SizedBox(height: 16),
                              Text(
                                'No platforms match "${_searchController.text}"',
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 14),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Press Enter to search Google',
                                style: TextStyle(
                                    color: Colors.white38, fontSize: 12),
                              ),
                            ],
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: GridView.builder(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              // TV: smaller cards so more than one row fits on
                              // the wide screen.
                              crossAxisCount: TvMode.isTv ? 5 : 3,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                              childAspectRatio: TvMode.isTv ? 1.25 : 0.95,
                            ),
                            itemCount: _filteredPlatforms.length +
                                (_showResults ? 0 : 1),
                            itemBuilder: (context, index) {
                              if (index >= _filteredPlatforms.length) {
                                return _MoreCard(onTap: _openMoreChannels);
                              }
                              final platform = _filteredPlatforms[index];
                              return PlatformCard(
                                platform: platform,
                                onTap: () => _onPlatformTap(platform),
                                onLongPress: platform.category == 'custom'
                                    ? () => _confirmDeleteBookmark(platform)
                                    : null,
                              );
                            },
                          ),
                        ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Center(child: NativeAdSlot()),
                ),
                _QuickActionBar(
                  onFavorite: _openFavorites,
                  onPlaylist: _openPlaylists,
                  onHistory: _openHistory,
                  onStats: _openStats,
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _HubBottomNav(onSettings: _openSettings),
      ),
    );
  }
}

class _QuickActionBar extends StatelessWidget {
  final VoidCallback onFavorite;
  final VoidCallback onPlaylist;
  final VoidCallback onHistory;
  final VoidCallback onStats;

  const _QuickActionBar({
    required this.onFavorite,
    required this.onPlaylist,
    required this.onHistory,
    required this.onStats,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        children: [
          _QuickAction(
            icon: Icons.favorite_border,
            label: 'Favorite',
            onTap: onFavorite,
          ),
          _QuickAction(
            icon: Icons.queue_music,
            label: 'Playlist',
            onTap: onPlaylist,
          ),
          _QuickAction(
            icon: Icons.history,
            label: 'History',
            onTap: onHistory,
          ),
          _QuickAction(
            icon: Icons.bar_chart,
            label: 'Stats',
            onTap: onStats,
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.cardDark,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border, width: 1),
                ),
                child: Icon(icon, color: Colors.white70, size: 24),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoreCard extends StatelessWidget {
  final VoidCallback onTap;

  const _MoreCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onSelect: onTap,
      child: GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.cardDark,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border, width: 1),
        ),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'More',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Channels',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
            const Spacer(),
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.more_horiz,
                    color: Colors.white70, size: 20),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _HubBottomNav extends StatelessWidget {
  final VoidCallback onSettings;

  const _HubBottomNav({required this.onSettings});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0A0A0A),
        border: Border(top: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: _NavItem(
                icon: Icons.grid_view_rounded,
                label: 'Home',
                color: AppColors.youtube,
                onTap: () {},
              ),
            ),
            Expanded(
              child: _NavItem(
                icon: Icons.settings_outlined,
                label: 'Setting',
                color: Colors.white54,
                onTap: onSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: color == AppColors.youtube
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddBookmarkDialog extends StatefulWidget {
  const _AddBookmarkDialog();

  @override
  State<_AddBookmarkDialog> createState() => _AddBookmarkDialogState();
}

class _AddBookmarkDialogState extends State<_AddBookmarkDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _urlController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    var url = _urlController.text.trim();
    if (name.isEmpty || url.isEmpty) return;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    await CustomBookmarksRepository.add(
      CustomBookmark(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: name,
        url: url,
        addedAt: DateTime.now(),
      ),
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add shortcut'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name',
              hintText: 'My Site',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'URL',
              hintText: 'example.com',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _save,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
