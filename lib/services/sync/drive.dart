import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../problem_reports.dart';

/// Google no longer accepts the access given to the app.
class SignInExpired implements ExpectedFailure {}

/// Google Drive could not be reached or is busy. Trying again later helps.
class DriveUnavailable implements ExpectedFailure {}

class DriveFile {
  DriveFile.fromJson(Map<String, Object?> j)
    : id = j['id']! as String,
      name = j['name']! as String,
      hash = j['md5Checksum'] as String? ?? '',
      modified = DateTime.parse(j['modifiedTime']! as String);

  final String id;
  final String name;

  /// Changes whenever the content does.
  final String hash;
  final DateTime modified;
}

/// The hidden folder this app has in the user's own Google Drive. Only this
/// app can see it, and it can see nothing else in the Drive.
class DriveFolder {
  DriveFolder(this._token, {http.Client? client}) : _http = client ?? http.Client();

  static const scope = 'https://www.googleapis.com/auth/drive.appdata';
  static const _host = 'www.googleapis.com';
  static const _fields = 'id,name,md5Checksum,modifiedTime';

  /// Gives an access token, a new one when [renew] is set.
  final Future<String> Function({bool renew}) _token;
  final http.Client _http;

  Future<http.Response> _send(
    String method,
    String path,
    Map<String, String> query, {
    String? contentType,
    List<int>? body,
  }) async {
    Future<http.Response> attempt({required bool renew}) async {
      final request = http.Request(method, Uri.https(_host, path, query))
        ..headers['Authorization'] = 'Bearer ${await _token(renew: renew)}';
      if (contentType != null) request.headers['Content-Type'] = contentType;
      if (body != null) request.bodyBytes = body;
      try {
        return await http.Response.fromStream(await _http.send(request).timeout(const Duration(seconds: 60)));
      } catch (_) {
        throw DriveUnavailable();
      }
    }

    var response = await attempt(renew: false);
    if (response.statusCode == 401) response = await attempt(renew: true);
    final status = response.statusCode;
    if (status == 401 || (status == 403 && response.body.contains('insufficient'))) throw SignInExpired();
    if (status == 429 || status == 403 || status >= 500) {
      problemReports.report(BadAnswer(status), StackTrace.current, 'drive.request');
      throw DriveUnavailable();
    }
    return response;
  }

  static Map<String, Object?> _json(http.Response r) {
    if (r.statusCode != 200) throw BadAnswer(r.statusCode);
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>;
  }

  /// The address of the Google account in use.
  Future<String> email() async {
    final about = _json(await _send('GET', '/drive/v3/about', {'fields': 'user(emailAddress)'}));
    return (about['user'] as Map?)?['emailAddress'] as String? ?? '';
  }

  Future<List<DriveFile>> list() async {
    final files = <DriveFile>[];
    String? page;
    do {
      final result = _json(
        await _send('GET', '/drive/v3/files', {
          'spaces': 'appDataFolder',
          'pageSize': '1000',
          'fields': 'nextPageToken,files($_fields)',
          'pageToken': ?page,
        }),
      );
      for (final f in result['files']! as List) {
        files.add(DriveFile.fromJson(f as Map<String, Object?>));
      }
      page = result['nextPageToken'] as String?;
    } while (page != null);
    return files;
  }

  /// The content of a file, or null when it is no longer there.
  Future<Uint8List?> read(String id) async {
    final r = await _send('GET', '/drive/v3/files/$id', {'alt': 'media'});
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw BadAnswer(r.statusCode);
    return r.bodyBytes;
  }

  Future<DriveFile> create(String name, List<int> bytes) async {
    const boundary = 'expense-tracker-part';
    final head = jsonEncode({
      'name': name,
      'parents': ['appDataFolder'],
    });
    final body = [
      ...utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$head\r\n'),
      ...utf8.encode('--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n'),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--'),
    ];
    return DriveFile.fromJson(
      _json(
        await _send(
          'POST',
          '/upload/drive/v3/files',
          {'uploadType': 'multipart', 'fields': _fields},
          contentType: 'multipart/related; boundary=$boundary',
          body: body,
        ),
      ),
    );
  }

  Future<DriveFile> replace(String id, List<int> bytes) async => DriveFile.fromJson(
    _json(
      await _send(
        'PATCH',
        '/upload/drive/v3/files/$id',
        {'uploadType': 'media', 'fields': _fields},
        contentType: 'application/octet-stream',
        body: bytes,
      ),
    ),
  );

  Future<void> delete(String id) => _send('DELETE', '/drive/v3/files/$id', const {});
}
