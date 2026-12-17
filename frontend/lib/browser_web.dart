import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

@JS('tePos.install')
external JSPromise<JSString> _installApp();
@JS('tePos.state')
external JSPromise<JSString> _notificationState();
@JS('tePos.subscribe')
external JSPromise<JSString> _subscribeNotifications(JSString publicKey);
@JS('tePos.subscription')
external JSPromise<JSString> _pushSubscription();
@JS('tePos.unsubscribe')
external JSPromise<JSString> _unsubscribeNotifications();
@JS('tePos.consumeOpen')
external JSBoolean _consumeNotificationOpen();

Future<String> installApp() async => (await _installApp().toDart).toDart;
Future<String> deviceNotificationState() async =>
    (await _notificationState().toDart).toDart;
Future<String> subscribeNotifications(String publicKey) async =>
    (await _subscribeNotifications(publicKey.toJS).toDart).toDart;
Future<String> currentPushSubscription() async =>
    (await _pushSubscription().toDart).toDart;
Future<String> unsubscribeNotifications() async =>
    (await _unsubscribeNotifications().toDart).toDart;
bool consumeNotificationOpen() => _consumeNotificationOpen().toDart;

void navigate(String url) {
  web.window.location.href = url;
}

void openExternal(String url) {
  web.window.open(url, '_blank', 'noopener,noreferrer');
}

void download(String name, String text, [String type = 'text/csv']) {
  final blob = web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: type));
  final url = web.URL.createObjectURL(blob);
  (web.HTMLAnchorElement()
        ..href = url
        ..download = name)
      .click();
  Timer(const Duration(seconds: 10), () => web.URL.revokeObjectURL(url));
}

void downloadBytes(String name, Uint8List bytes, String type) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type));
  final url = web.URL.createObjectURL(blob);
  (web.HTMLAnchorElement()
        ..href = url
        ..download = name)
      .click();
  Timer(const Duration(seconds: 10), () => web.URL.revokeObjectURL(url));
}

void printHtml(String html) {
  final blob = web.Blob(
    [html.toJS].toJS,
    web.BlobPropertyBag(type: 'text/html'),
  );
  final url = web.URL.createObjectURL(blob);
  web.window.open(url, '_blank');
  Timer(const Duration(minutes: 2), () => web.URL.revokeObjectURL(url));
}

Future<({String name, String type, Uint8List bytes})?> pickFile() async {
  final completer = Completer<({String name, String type, Uint8List bytes})?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.pdf,.jpg,.jpeg,.png,.webp';
  input.addEventListener(
    'cancel',
    ((web.Event e) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS,
  );
  Future<void> readFile() async {
    final file = input.files?.item(0);
    if (file == null) {
      completer.complete(null);
      return;
    }
    try {
      final data = await file.arrayBuffer().toDart;
      completer.complete((
        name: file.name,
        type: file.type,
        bytes: data.toDart.asUint8List(),
      ));
    } catch (e) {
      completer.completeError(e);
    }
  }

  input.addEventListener(
    'change',
    ((web.Event e) {
      unawaited(readFile());
    }).toJS,
  );
  input.click();
  return completer.future;
}
