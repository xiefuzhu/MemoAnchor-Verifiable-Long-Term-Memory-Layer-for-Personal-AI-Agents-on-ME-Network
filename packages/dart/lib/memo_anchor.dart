import 'dart:convert';
import 'dart:io';

typedef JsonMap = Map<String, dynamic>;

class MemoAnchorException implements Exception {
  final String code;
  final String message;
  final int status;
  const MemoAnchorException(this.code, this.message, this.status);
  @override
  String toString() => '$code: $message';
}

/// One instance per account and agent. Uses dart:io on mobile and desktop.
/// Android emulator: --dart-define=MEMO_URL=http://10.0.2.2:8787
class MemoAnchorApi {
  MemoAnchorApi({
    String baseUrl = const String.fromEnvironment(
      'MEMO_URL',
      defaultValue: 'http://127.0.0.1:8787',
    ),
    this.agentId = 'personal',
    String? owner,
  }) : base = Uri.parse(baseUrl),
       _owner = owner;
  final Uri base;
  final String agentId;
  final _http = HttpClient();
  String? _owner;
  String? _token;
  String? _mode;
  void close() => _http.close();

  Future<JsonMap> _request(
    String path, {
    bool post = false,
    bool scoped = true,
    JsonMap data = const {},
  }) async {
    if (scoped && _owner == null) {
      throw StateError(
        'Call connect() first. ME mode requires an EVM address.',
      );
    }
    final fields = <String, dynamic>{
      if (scoped) 'owner': _owner,
      if (scoped) 'agentId': agentId,
      ...data,
    };
    final url = base.resolve(path);
    final target = post
        ? url
        : url.replace(
            queryParameters: fields.map((k, v) => MapEntry(k, v.toString())),
          );
    final req = await _http.openUrl(post ? 'POST' : 'GET', target);
    req.followRedirects = false;
    if (_token != null)
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    if (post) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(fields)));
    }
    final res = await req.close();
    final value = jsonDecode(await utf8.decoder.bind(res).join()) as JsonMap;
    if (res.statusCode >= 300) {
      throw MemoAnchorException(
        value['code'] ?? 'HTTP',
        value['message'] ?? 'Request failed',
        res.statusCode,
      );
    }
    return value;
  }

  Future<JsonMap> connect() async {
    final health = await _request('/health', scoped: false);
    _mode = health['mode'] as String;
    if (_mode != 'me') _owner = health['demoOwner'] as String?;
    return health;
  }

  Future<JsonMap> identity() {
    if (_owner == null) throw StateError('Missing wallet address');
    return _request('/identity', scoped: false, data: {'owner': _owner});
  }

  Future<JsonMap> signIn(
    Future<String> Function(String message) signMessage,
  ) async {
    if (_mode != 'me') throw StateError('Wallet sign-in is only for ME mode.');
    final challenge = await _request('/auth/challenge', post: true);
    final signature = await signMessage(challenge['message'] as String);
    final session = await _request(
      '/auth/verify',
      post: true,
      data: {'nonce': challenge['nonce'], 'signature': signature},
    );
    _token = session['token'] as String;
    return session['identity'] as JsonMap;
  }

  Future<JsonMap> memory({int? version}) =>
      _request('/memory', data: {if (version != null) 'version': version});
  Future<JsonMap> recall(String q, {int? version}) => _request(
    '/recall',
    data: {'q': q, if (version != null) 'version': version},
  );
  Future<JsonMap> saveNote(JsonMap note) =>
      _request('/notes', post: true, data: {'note': note});
  Future<JsonMap> verify(int version, {List<dynamic>? notes}) => _request(
    '/verify',
    post: true,
    data: {'version': version, if (notes != null) 'notes': notes},
  );
  Future<JsonMap> rollback(int version) =>
      _request('/rollback', post: true, data: {'version': version});
  Future<JsonMap> prepareSnapshot() => _request('/snapshots', post: true);
  Future<JsonMap> runRecall(String q) =>
      _request('/agent/run', post: true, data: {'q': q});
  Future<JsonMap> recordAction({
    required String tool,
    required String summary,
    required Object? input,
    required Object? output,
  }) => _request(
    '/actions',
    post: true,
    data: {'tool': tool, 'summary': summary, 'input': input, 'output': output},
  );
  Future<JsonMap> prepareAction(String id) =>
      _request('/actions/anchor', post: true, data: {'id': id});
  Future<JsonMap> verifyAction(String id) =>
      _request('/actions/verify', post: true, data: {'id': id});
  Future<JsonMap> receipt(String id) =>
      _request('/actions/receipt', data: {'id': id});
  Future<JsonMap> verifyReceipt(JsonMap receipt) =>
      _request('/receipts/verify', post: true, data: {'receipt': receipt});
  Future<JsonMap> operation(String operationId) =>
      _request('/operation', data: {'operationId': operationId});
  Future<JsonMap> sendLocal(String operationId) {
    if (_mode != 'local')
      throw StateError('Only available on the temporary local chain.');
    return _request(
      '/dev/send',
      post: true,
      data: {'operationId': operationId},
    );
  }

  Future<JsonMap> confirm(String operationId, String txHash) => _request(
    '/confirm',
    post: true,
    data: {'operationId': operationId, 'txHash': txHash},
  );
  Future<JsonMap> backup(String password) =>
      _request('/backup', post: true, data: {'password': password});
  Future<JsonMap> importBackup(JsonMap backup, String password) => _request(
    '/import',
    post: true,
    data: {'backup': backup, 'password': password},
  );
  Future<JsonMap> exportNotes() => _request('/notes/export');
}
