// Run from the repository root: dart packages/dart/example/main.dart
import '../lib/memo_anchor.dart';

Future<void> main() async {
  final api = MemoAnchorApi();
  try {
    final health = await api.connect();
    if (health['mode'] == 'me') {
      print('Use a connected EVM address and signIn() for the persistent API.');
      return;
    }
    final workspace = await api.memory();
    print([
      health['mode'],
      workspace['head'],
      workspace['notes'].length,
      workspace['actions'].length,
    ]);
    final matches = await api.recall('出行');
    print(matches['hits']);
    if (health['mode'] == 'local' && workspace['version'] > 0) {
      print(await api.verify(workspace['version']));
    }
  } finally {
    api.close();
  }
}
