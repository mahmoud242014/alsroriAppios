import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/reaction_action.dart';

void main() {
  test('no reaction yet means react', () {
    expect(reactionActionFor(iReact: false, iReaction: null, reaction: 'love'), 'react');
  });

  test('tapping the reaction you already have removes it', () {
    expect(reactionActionFor(iReact: true, iReaction: 'love', reaction: 'love'), 'unreact');
  });

  test('tapping a different reaction sets it', () {
    expect(reactionActionFor(iReact: true, iReaction: 'love', reaction: 'haha'), 'react');
  });

  test('a stale flag with no stored reaction still reacts', () {
    expect(reactionActionFor(iReact: true, iReaction: null, reaction: 'love'), 'react');
  });
}
