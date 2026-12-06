Future<void> startReaderVoice(String locale,void Function(String) result,void Function(String) error, {bool useDeviceService = false}) async {
  if (useDeviceService) throw UnsupportedError('Device speech service is available only in the Android app.');
  throw UnsupportedError('On-device speech recognition is unavailable.');
}
Future<void> stopReaderVoice() async {}
