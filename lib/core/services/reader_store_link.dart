/// The app's Google Play listing, for the "rate the app" card.
///
/// The app has no way to open an external link yet: there is no URL-launch
/// package in pubspec.yaml and none of the existing platform channels opens a
/// web address (the Worship lessons show their source links as text to
/// copy). Until one exists, [canOpen] is false and the rating card stays
/// hidden; the rules, storage and card are ready and tested.
///
/// To switch it on, make [open] launch [playStoreUrl] (for example through a
/// small method on the existing Android channel) and return true from
/// [canOpen] on Android.
abstract final class ReaderStoreLink {
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.opplexify.quranpakdualpagereader';

  static bool get canOpen => false;

  /// Opens the store listing. Returns false when it could not be opened.
  static Future<bool> open() async => false;
}
