String patchAndroidManifestXml(String xml) {
  var out = xml;
  const internetPerm =
      '    <uses-permission android:name="android.permission.INTERNET" />';
  if (!out.contains('android.permission.INTERNET')) {
    out = out.replaceFirst('<application', '$internetPerm\n    <application');
  }
  if (!out.contains('android.permission.REQUEST_INSTALL_PACKAGES')) {
    out = out.replaceFirst(
      '<application',
      '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />\n    <application',
    );
  }
  // Granted by Android only after the user explicitly enables this option.
  if (!out.contains('android.permission.POST_NOTIFICATIONS')) {
    out = out.replaceFirst(
      '<application',
      '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n    <application',
    );
  }
  if (!out.contains('android:name="androidx.core.content.FileProvider"')) {
    out = out.replaceFirst('</application>', r'''    <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.updatefiles"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/update_paths" />
        </provider>
    </application>''');
  }
  if (!out.contains('android:name=".MeowWidgetProvider"')) {
    out = out.replaceFirst('</application>', r'''    <receiver
            android:name=".MeowWidgetProvider"
            android:label="@string/meow_widget_name"
            android:exported="false">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data
                android:name="android.appwidget.provider"
                android:resource="@xml/meow_widget_info" />
        </receiver>
    </application>''');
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
