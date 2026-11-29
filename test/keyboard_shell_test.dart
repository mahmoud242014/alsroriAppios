import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/keyboard_dismiss.dart';

/// Real auto_route stack + AutoTabsScaffold, wired like main.dart (KeyboardDismissObserver on the
/// router) and main_screen.dart (dismissKeyboardOnTabChange in the bottom bar builder). The tab
/// pages are stand-ins with a TextField each: this proves the focus lifecycle, not the real screens.
final _drafts = <String, TextEditingController>{};

class _Field extends StatefulWidget {
  final String name;
  final bool autofocus;
  const _Field(this.name, {this.autofocus = false});
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
        body: Center(
            child: TextField(
                key: Key('f-${widget.name}'),
                autofocus: widget.autofocus,
                controller: _drafts.putIfAbsent(
                    widget.name, () => TextEditingController()))));
  }
}

class _R extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(
            page: PageInfo('MainRoute', builder: (_) => const _Shell()),
            initial: true,
            children: [
              for (final n in ['T0', 'T1', 'T2'])
                AutoRoute(page: PageInfo(n, builder: (_) => _Field(n))),
            ]),
        AutoRoute(
            page: PageInfo('PushedRoute',
                builder: (_) => const _Field('pushed', autofocus: true))),
        AutoRoute(
            page: PageInfo('PlainRoute',
                builder: (_) => const Scaffold(body: Text('plain')))),
      ];
}

int? _prev;

class _Shell extends StatelessWidget {
  const _Shell();
  @override
  Widget build(BuildContext context) => AutoTabsScaffold(
        routes: [
          for (final n in ['T0', 'T1', 'T2']) PageRouteInfo(n)
        ],
        bottomNavigationBuilder: (_, tabs) {
          dismissKeyboardOnTabChange(_prev, tabs.activeIndex);
          _prev = tabs.activeIndex;
          return Row(children: [
            for (var i = 0; i < 3; i++)
              TextButton(
                  key: Key('tab$i'),
                  onPressed: () => tabs.setActiveIndex(i),
                  child: Text('t$i')),
          ]);
        },
      );
}

bool _kbOpen() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>() !=
    null;

void main() {
  late _R router;
  Future<void> boot(WidgetTester t) async {
    _drafts.clear();
    _prev = null;
    router = _R();
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp.router(
        routerConfig: router.config(
            navigatorObservers: () => [KeyboardDismissObserver()])));
    await t.pumpAndSettle();
  }

  testWidgets(
      'typing in a tab then switching tabs closes the keyboard and keeps the draft; the other tab does not open it',
      (t) async {
    await boot(t);
    await t.tap(find.byKey(const Key('f-T0')));
    await t.enterText(find.byKey(const Key('f-T0')), 'half written');
    await t.pump();
    expect(_kbOpen(), isTrue, reason: 'precondition');
    await t.tap(find.byKey(const Key('tab1')));
    await t.pumpAndSettle();
    expect(_kbOpen(), isFalse);
    await t.tap(find.byKey(const Key('tab0')));
    await t.pumpAndSettle();
    expect(_kbOpen(), isFalse, reason: 'coming back does not reopen it');
    expect(_drafts['T0']!.text, 'half written');
    // typing still works after the switch
    await t.tap(find.byKey(const Key('f-T0')));
    await t.enterText(find.byKey(const Key('f-T0')), 'half written more');
    await t.pump();
    expect(_kbOpen(), isTrue);
    expect(_drafts['T0']!.text, 'half written more');
  });

  testWidgets(
      'push a page from a focused tab: keyboard closes; the new page autofocus works; back closes it; drafts stay',
      (t) async {
    await boot(t);
    await t.tap(find.byKey(const Key('f-T0')));
    await t.enterText(find.byKey(const Key('f-T0')), 'draft');
    await t.pump();
    router.push(const PageRouteInfo('PlainRoute'));
    await t.pumpAndSettle();
    expect(_kbOpen(), isFalse);
    router.maybePop();
    await t.pumpAndSettle();
    expect(_kbOpen(), isFalse);
    router.push(const PageRouteInfo('PushedRoute'));
    await t.pumpAndSettle();
    expect(_kbOpen(), isTrue, reason: 'autofocus on the opened page');
    router.maybePop();
    await t.pumpAndSettle();
    expect(_kbOpen(), isFalse, reason: 'leaving the page closes its keyboard');
    expect(_drafts['T0']!.text, 'draft');
  });

  testWidgets(
      'bottom sheet over a focused field keeps focus while open and after dismiss',
      (t) async {
    await boot(t);
    await t.tap(find.byKey(const Key('f-T0')));
    await t.enterText(find.byKey(const Key('f-T0')), 'x');
    await t.pump();
    final ctx = t.element(find.byKey(const Key('f-T0')));
    showModalBottomSheet<void>(
        context: ctx,
        builder: (_) => const SizedBox(height: 100, child: Text('sheet')));
    await t.pumpAndSettle();
    expect(find.text('sheet'), findsOneWidget);
    Navigator.of(ctx).pop();
    await t.pumpAndSettle();
    expect(find.text('sheet'), findsNothing);
    expect(_drafts['T0']!.text, 'x');
    // the observer does not unfocus for sheets: the field the user was typing in still has its focus node
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });
}
