/// Text recognition is not available on this platform (web and desktop).
bool get ocrAvailable => false;

Future<String> recognizeReceiptText(String imagePath) async => '';
