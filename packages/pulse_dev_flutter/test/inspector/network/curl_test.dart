import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';
import 'package:pulse_dev_flutter/src/inspector/network/curl.dart';

NetworkEvent _net({
  String method = 'GET',
  String url = 'https://api.example.com/users?page=2',
  Map<String, String>? headers,
  Object? body,
}) =>
    NetworkEvent(
      id: 'id',
      timestamp: DateTime.utc(2024),
      sdkVersion: kPulseSdkVersion,
      appVersion: null,
      environment: 'test',
      platform: 'test',
      context: PulseContext.empty,
      method: method,
      url: url,
      duration: Duration.zero,
      success: true,
      requestHeaders: headers,
      requestBody: body,
    );

void main() {
  test('simple GET has no -X and quotes the url', () {
    expect(
      buildCurlCommand(_net()),
      "curl \\\n  'https://api.example.com/users?page=2'",
    );
  });

  test('POST with sorted headers and JSON map body', () {
    final cmd = buildCurlCommand(_net(
      method: 'post',
      url: 'https://api.example.com/login',
      headers: {'X-Trace': '1', 'Content-Type': 'application/json'},
      body: {'user': 'a'},
    ));
    expect(
      cmd,
      "curl \\\n  -X POST \\\n  'https://api.example.com/login' \\\n"
      "  -H 'Content-Type: application/json' \\\n  -H 'X-Trace: 1' \\\n"
      "  --data-raw '{\"user\":\"a\"}'",
    );
  });

  test('escapes single quotes for the shell', () {
    final cmd = buildCurlCommand(_net(method: 'PUT', body: "it's"));
    expect(cmd, contains(r"--data-raw 'it'\''s'"));
  });

  test('empty string body is omitted', () {
    expect(buildCurlCommand(_net(body: '')), isNot(contains('--data-raw')));
  });

  test('a sanitized event copies with secrets redacted', () {
    const sanitizer = DefaultSanitizer();
    final event = sanitizer.sanitize(_net(
      method: 'POST',
      url: 'https://api.example.com/login',
      headers: {'Authorization': 'Bearer abc', 'Accept': '*/*'},
      body: '{"user":"jo","password":"hunter2"}',
    )) as NetworkEvent;

    final cmd = buildCurlCommand(event);

    expect(cmd, contains("-H 'Authorization: [REDACTED]'"));
    expect(cmd, contains("-H 'Accept: */*'"));
    expect(cmd, contains('"password":"[REDACTED]"'));
    expect(cmd, isNot(contains('Bearer abc')));
    expect(cmd, isNot(contains('hunter2')));
  });
}
