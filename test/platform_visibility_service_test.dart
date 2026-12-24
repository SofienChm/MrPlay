import 'package:flutter_test/flutter_test.dart';
import 'package:mrplay/core/constants/platform_constants.dart';
import 'package:mrplay/services/platform_visibility_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = PlatformVisibilityService.instance;
  byId(String id) =>
      PlatformConstants.all.firstWhere((p) => p.id == id);

  test('defaults show DailyMotion, Kick, Twitch and Rumble only', () async {
    SharedPreferences.setMockInitialValues({});
    await service.init();
    expect(service.visible.value.map((p) => p.id).toSet(),
        {'dailymotion', 'kick', 'twitch', 'rumble'});
  });

  test('user choice wins and is saved', () async {
    SharedPreferences.setMockInitialValues({});
    await service.init();
    await service.setVisible(byId('youtube'), true);
    await service.setVisible(byId('kick'), false);
    final ids = service.visible.value.map((p) => p.id).toSet();
    expect(ids, contains('youtube'));
    expect(ids, isNot(contains('kick')));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('platform_visibility_overrides'),
        contains('"youtube":true'));
  });
}
