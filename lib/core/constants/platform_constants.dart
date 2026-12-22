import '../theme/app_colors.dart';
import '../../data/models/platform_model.dart';

class PlatformConstants {
  static final List<PlatformModel> platforms = [
    PlatformModel(name: 'DailyMotion', url: 'https://www.dailymotion.com', icon: 'dailymotion', category: 'video', subtitle: 'Browser', color: AppColors.dailymotion),
    PlatformModel(name: 'Kick', url: 'https://kick.com', icon: 'kick', category: 'video', subtitle: 'Browser', color: AppColors.kick),
    PlatformModel(name: 'Twitch', url: 'https://m.twitch.tv', icon: 'twitch', category: 'video', subtitle: 'Browser', color: AppColors.twitch),
  ];
}
