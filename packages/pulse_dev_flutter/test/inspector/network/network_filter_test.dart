import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';
import 'package:pulse_dev_flutter/src/inspector/network/network_filter.dart';

NetworkEvent _net({
  String method = 'GET',
  String url = 'https://api.example.com/users',
  int? status = 200,
  int ms = 100,
  bool? success,
}) =>
    NetworkEvent(
      id: '$method$url$status$ms',
      timestamp: DateTime.utc(2024),
      sdkVersion: kPulseSdkVersion,
      appVersion: null,
      environment: 'test',
      platform: 'test',
      context: PulseContext.empty,
      method: method,
      url: url,
      duration: Duration(milliseconds: ms),
      success: success ?? (status != null && status < 400),
      statusCode: status,
    );

void main() {
  final ok = _net();
  final notFound = _net(url: 'https://api.example.com/missing', status: 404);
  final serverErr =
      _net(method: 'POST', url: 'https://cdn.other.io/upload', status: 503);
  final slow = _net(url: 'https://api.example.com/report', ms: 1200);
  final timeout = _net(url: 'https://api.example.com/t', status: null);
  final all = [ok, notFound, serverErr, slow, timeout];

  List<NetworkEvent> run(String q) => NetworkFilter.parse(q).apply(all);

  test('empty query matches everything', () {
    expect(NetworkFilter.parse('  ').isEmpty, isTrue);
    expect(run(''), all);
  });

  test('plain text matches method, url and status', () {
    expect(run('missing'), [notFound]);
    expect(run('post'), [serverErr]);
    expect(run('503'), [serverErr]);
  });

  test('status class, exact, comparison and error', () {
    expect(run('status:4xx'), [notFound]);
    expect(run('status:5xx'), [serverErr]);
    expect(run('status:404'), [notFound]);
    expect(run('status:>=400'), [notFound, serverErr]);
    expect(run('status:error'), [notFound, serverErr, timeout]);
  });

  test('method, host and ms', () {
    expect(run('method:POST'), [serverErr]);
    expect(run('host:cdn'), [serverErr]);
    expect(run('ms:>1000'), [slow]);
    expect(run('ms:<=100'), [ok, notFound, serverErr, timeout]);
  });

  test('terms combine with AND and support negation', () {
    expect(run('host:api -status:error'), [ok, slow]);
    expect(run('-users -report'), [notFound, serverErr, timeout]);
  });

  test('unknown keys and invalid values fall back to text search', () {
    expect(run('foo:bar'), isEmpty);
    expect(run('ms:abc'), isEmpty);
    expect(run('https://api.example.com/users'), [ok]);
  });
}
