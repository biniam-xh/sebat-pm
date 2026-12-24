import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/features/notifications/local_notifier.dart';

void main() {
  test('foreground notification payload round-trips the push data', () {
    expect(
      DeviceLocalNotifier.decodePayload(
        '{"type":"mention","channelId":"default_standup","n":1}',
      ),
      {'type': 'mention', 'channelId': 'default_standup'},
    );
    expect(DeviceLocalNotifier.decodePayload(null), isEmpty);
    expect(DeviceLocalNotifier.decodePayload('not json'), isEmpty);
    expect(DeviceLocalNotifier.decodePayload('[1]'), isEmpty);
  });

  test('the channel pops up as a banner', () {
    expect(DeviceLocalNotifier.channel.id, 'messages');
    expect(
      DeviceLocalNotifier.channel.importance.value,
      greaterThanOrEqualTo(4),
    );
  });
}
