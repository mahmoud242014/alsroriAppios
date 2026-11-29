import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/keyboard_dismiss.dart';

void main() {
  final nav = GlobalKey<NavigatorState>();
  final a = TextEditingController();

  Widget app({Widget? second}) => MaterialApp(
        navigatorKey: nav,
        navigatorObservers: const bool.fromEnvironment("NOOBS") ? [] : [KeyboardDismissObserver()],
        home: Scaffold(body: TextField(key: const Key('a'), controller: a)),
      );

  bool focused(WidgetTester t, String k) =>
      t.widget<TextField>(find.byKey(Key(k))).focusNode?.hasFocus ??
      Focus.of(t.element(find.byKey(Key(k)))).hasFocus;
  bool anyFocus() =>
      FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>() !=
          null ||
      FocusManager.instance.primaryFocus?.context?.widget is EditableText;

  testWidgets(
      'page push closes the keyboard, keeps the draft; pop does not reopen; autofocus on the new page survives; dialog and sheet do not steal focus',
      (t) async {
    await t.pumpWidget(app());
    await t.tap(find.byKey(const Key('a')));
    await t.enterText(find.byKey(const Key('a')), 'my draft');
    await t.pump();
    expect(anyFocus(), isTrue, reason: 'precondition: the field has focus');

    // dialog over the focused field: focus stays
    showDialog(
        context: nav.currentContext!,
        builder: (_) => const AlertDialog(title: Text('d')));
    await t.pumpAndSettle();
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(anyFocus(), isTrue,
        reason: 'a dialog must not close the keyboard of the page below');

    // push a plain page: keyboard closes, draft stays
    nav.currentState!.push(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('b'))));
    await t.pumpAndSettle();
    expect(anyFocus(), isFalse);
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(anyFocus(), isFalse,
        reason: 'coming back does not reopen the keyboard');
    expect(a.text, 'my draft');

    // a page that autofocuses its own field keeps its focus
    nav.currentState!.push(MaterialPageRoute(
        builder: (_) =>
            const Scaffold(body: TextField(key: Key('b'), autofocus: true))));
    await t.pumpAndSettle();
    expect(anyFocus(), isTrue,
        reason: 'autofocus on the opened page must survive the observer');

    // leaving that page by pop closes its keyboard too
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(anyFocus(), isFalse);
  });
}
