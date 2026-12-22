import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mrplay/services/filter_list_service.dart';

void main() {
  final service = FilterListService.instance;

  setUpAll(() async {
    await service.loadFromTexts([
      File('assets/filters/easylist.txt').readAsStringSync(),
      File('assets/filters/easyprivacy.txt').readAsStringSync(),
    ]);
  });

  test('blocks third-party ad and tracker hosts', () {
    expect(service.shouldBlock('securepubads.g.doubleclick.net', 'kick.com'),
        isTrue);
    expect(service.shouldBlock('www.google-analytics.com', 'example.org'),
        isTrue);
    expect(service.shouldBlock('imasdk.googleapis.com', 'dailymotion.com'),
        isTrue);
  });

  test('never blocks first-party or playback hosts', () {
    expect(service.shouldBlock('rr3---sn-abc.googlevideo.com', 'm.youtube.com'),
        isFalse);
    expect(service.shouldBlock('i.ytimg.com', 'm.youtube.com'), isFalse);
    expect(service.shouldBlock('m.youtube.com', 'm.youtube.com'), isFalse);
    expect(service.shouldBlock('video-weaver.fra05.hls.ttvnw.net', 'm.twitch.tv'),
        isFalse);
    expect(service.shouldBlock('static-cdn.jtvnw.net', 'm.twitch.tv'), isFalse);
    expect(service.shouldBlock('files.kick.com', 'kick.com'), isFalse);
    expect(service.shouldBlock('dmxleo.com', 'www.dailymotion.com'), isFalse);
    expect(service.shouldBlock('s1.dmcdn.net', 'www.dailymotion.com'), isFalse);
  });

  test('builds cosmetic scripts', () {
    final generic = service.genericCosmeticScript();
    expect(generic, isNotNull);
    expect(generic!.length, greaterThan(100000));
    expect(generic, contains('youtube.com'));
  });
}
