import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

import '../helpers/test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CapturingTransport transport;

  setUp(() async {
    Pulse.reset();
    transport = CapturingTransport();
    await Pulse.initialize(
      testConfig(transport: transport, captureAppLifecycle: true),
    );
  });
  tearDown(Pulse.reset);

  List<BreadcrumbEvent> lifecycle() => transport.captured
      .whereType<BreadcrumbEvent>()
      .where((b) => b.category == 'app.lifecycle')
      .toList();

  testWidgets('records lifecycle changes and collapses duplicates',
      (tester) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    final states = lifecycle().map((b) => b.data!['state']).toList();
    expect(states, ['inactive', 'hidden', 'paused']);
    expect(lifecycle().last.message, 'App paused');
    expect(lifecycle().last.data!['previous'], 'hidden');

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('disabled via config records nothing', (tester) async {
    Pulse.reset();
    transport = CapturingTransport();
    await Pulse.initialize(testConfig(transport: transport));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(lifecycle(), isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('close stops recording', (tester) async {
    await Pulse.close();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(lifecycle(), isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
