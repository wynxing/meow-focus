String patchAndroidManifestXml(String xml) {
  var out = xml;
  const internetPerm =
      '    <uses-permission android:name="android.permission.INTERNET" />';
  if (!out.contains('android.permission.INTERNET')) {
    out = out.replaceFirst(
      '<application',
      '$internetPerm\n    <application',
    );
  }
  if (!out.contains('android:usesCleartextTraffic')) {
    out = out.replaceFirst(
      '<application',
      '<application\n        android:usesCleartextTraffic="true"',
    );
  }
  out = out.replaceFirst(
    'android:label="meow_focus"',
    'android:label="喵时 MeowFocus"',
  );
  return out;
}
