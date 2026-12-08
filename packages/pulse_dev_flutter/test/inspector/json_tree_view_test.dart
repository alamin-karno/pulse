import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/src/inspector/views/json_tree_view.dart';

void main() {
  Future<void> pump(WidgetTester tester, Object? data) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: JsonTreeView(data: data)),
          ),
        ),
      );

  testWidgets('top level expanded, nested collapsed with summary',
      (tester) async {
    await pump(tester, {
      'name': 'x',
      'count': 3,
      'nested': {'a': 1, 'b': 2},
      'list': [1, 2, 3],
    });

    expect(find.textContaining('"x"', findRichText: true), findsOneWidget);
    expect(find.textContaining('{2}', findRichText: true), findsOneWidget);
    expect(find.textContaining('[3]', findRichText: true), findsOneWidget);
    expect(find.textContaining('a: ', findRichText: true), findsNothing);
  });

  testWidgets('tapping a node toggles it', (tester) async {
    await pump(tester, {
      'nested': {'a': 1},
    });

    await tester.tap(find.textContaining('{1}', findRichText: true));
    await tester.pump();
    expect(find.textContaining('a: ', findRichText: true), findsOneWidget);

    await tester.tap(find.textContaining('nested', findRichText: true));
    await tester.pump();
    expect(find.textContaining('a: ', findRichText: true), findsNothing);
  });

  testWidgets('renders scalars and null at the root', (tester) async {
    await pump(tester, null);
    expect(find.textContaining('null', findRichText: true), findsOneWidget);
  });
}
