import '../theme/app_colors.dart';
import '../../data/models/platform_model.dart';
import '../../services/platform_visibility_service.dart';

class PlatformConstants {
  /// Every platform the user can show on the hub (Settings → Manage
  /// Platforms). `id` names the Remote Config key `platform_<id>_enabled`.
  static final List<PlatformModel> all = [
    PlatformModel(id: 'youtube', name: 'YouTube', url: 'https://m.youtube.com', icon: 'youtube', category: 'video', subtitle: 'Browser', color: AppColors.youtube),
    PlatformModel(id: 'youtube_music', name: 'YouTube Music', url: 'https://music.youtube.com', icon: 'music', category: 'music', subtitle: 'Browser', color: AppColors.music),
    PlatformModel(id: 'twitch', name: 'Twitch', url: 'https://m.twitch.tv', icon: 'twitch', category: 'video', subtitle: 'Browser', color: AppColors.twitch),
    PlatformModel(id: 'rumble', name: 'Rumble', url: 'https://rumble.com', icon: 'rumble', category: 'video', subtitle: 'Browser', color: AppColors.rumble),
    PlatformModel(id: '9gag', name: '9GAG', url: 'https://9gag.com', icon: '9gag', category: 'social', subtitle: 'Browser', color: AppColors.gag),
    PlatformModel(id: 'ifunny', name: 'iFunny', url: 'https://ifunny.co', icon: 'ifunny', category: 'social', subtitle: 'Browser', color: AppColors.ifunny),
    PlatformModel(id: 'reddit', name: 'Reddit', url: 'https://www.reddit.com', icon: 'reddit', category: 'social', subtitle: 'Browser', color: AppColors.reddit),
    PlatformModel(id: 'busuu', name: 'Busuu', url: 'https://www.busuu.com', icon: 'busuu', category: 'learning', subtitle: 'Browser', color: AppColors.busuu),
    PlatformModel(id: 'babbel', name: 'Babbel', url: 'https://www.babbel.com', icon: 'babbel', category: 'learning', subtitle: 'Browser', color: AppColors.babbel),
    PlatformModel(id: 'dailymotion', name: 'DailyMotion', url: 'https://www.dailymotion.com', icon: 'dailymotion', category: 'video', subtitle: 'Browser', color: AppColors.dailymotion),
    PlatformModel(id: 'kick', name: 'Kick', url: 'https://kick.com', icon: 'kick', category: 'video', subtitle: 'Browser', color: AppColors.kick),
  ];

  /// Our default platforms: shown on the hub (and brought back by a reset)
  /// unless Remote Config sets them false or the user hides them.
  static const Set<String> defaultVisible = {
    'dailymotion',
    'kick',
    'twitch',
    'rumble',
  };

  /// Platforms currently shown on the hub.
  static List<PlatformModel> get platforms =>
      PlatformVisibilityService.instance.visible.value;
}
