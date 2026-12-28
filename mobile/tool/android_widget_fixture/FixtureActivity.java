package com.wynxing.meow_focus.widgetfixture;

import android.app.Activity;
import android.appwidget.AppWidgetHost;
import android.appwidget.AppWidgetHostView;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProviderInfo;
import android.content.ComponentName;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Separate test-only host for a fresh emulator, with shell-granted binding
 * permission. It binds the actual candidate APK's non-exported provider via
 * Android's AppWidgetManager, not via a mock or directly injected snapshots.
 * No INTERNET/credential access. Never distribute this host for production.
 */
public final class FixtureActivity extends Activity {
    private static final ComponentName PROVIDER = new ComponentName(
            "com.wynxing.meow_focus", "com.wynxing.meow_focus.MeowWidgetProvider");
    private static final int HOST_ID = 3160;
    private AppWidgetHost host;
    private AppWidgetManager manager;
    private LinearLayout container;
    private TextView status;
    private AppWidgetHostView view;
    private int widgetId = -1;
    private boolean narrow = false;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        manager = AppWidgetManager.getInstance(this);
        host = new AppWidgetHost(this, HOST_ID);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(12), dp(12), dp(12), dp(12));
        status = new TextView(this);
        status.setText("Widget fixture ready");
        root.addView(status);
        button(root, "Add fixture widget", () -> add());
        button(root, "Resize fixture widget", () -> resize());
        button(root, "Remove fixture widget", () -> remove());
        container = new LinearLayout(this);
        container.setGravity(Gravity.CENTER_HORIZONTAL);
        root.addView(container, new LinearLayout.LayoutParams(-1, -2));
        setContentView(root);
        int[] ids = host.getAppWidgetIds();
        if (ids.length == 1) {
            widgetId = ids[0];
            AppWidgetProviderInfo info = manager.getAppWidgetInfo(widgetId);
            if (info != null && PROVIDER.equals(info.provider)) {
                render(info);
                status.setText("Widget fixture bound");
            } else {
                remove();
            }
        } else if (ids.length > 1) {
            status.setText("Widget fixture unexpected bindings");
        }
    }

    private int dp(int unit) {
        return Math.round(unit * getResources().getDisplayMetrics().density);
    }

    private void button(LinearLayout root, String text, Runnable listener) {
        Button b = new Button(this);
        b.setAllCaps(false);
        b.setText(text);
        b.setOnClickListener(v -> listener.run());
        root.addView(b, new LinearLayout.LayoutParams(-1, -2));
    }

    private Bundle options() {
        Bundle b = new Bundle();
        int width = narrow ? 216 : 330;
        b.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, width);
        b.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, width);
        b.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 144);
        b.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 144);
        return b;
    }

    private void render(AppWidgetProviderInfo info) {
        container.removeAllViews();
        view = host.createView(this, widgetId, info);
        container.addView(view, new LinearLayout.LayoutParams(dp(narrow ? 216 : 330), dp(144)));
    }

    private void add() {
        if (widgetId != -1) {
            status.setText("Widget fixture already bound");
            return;
        }
        int allocated = host.allocateAppWidgetId();
        boolean bound = manager.bindAppWidgetIdIfAllowed(allocated, PROVIDER, options());
        if (!bound) {
            host.deleteAppWidgetId(allocated);
            status.setText("Widget fixture binding denied");
            return;
        }
        widgetId = allocated;
        AppWidgetProviderInfo info = manager.getAppWidgetInfo(widgetId);
        if (info == null || !PROVIDER.equals(info.provider)) {
            remove();
            status.setText("Widget fixture wrong provider");
            return;
        }
        render(info);
        status.setText("Widget fixture bound");
    }

    private void resize() {
        if (widgetId == -1 || view == null) {
            status.setText("Widget fixture not bound");
            return;
        }
        narrow = !narrow;
        view.setLayoutParams(new LinearLayout.LayoutParams(dp(narrow ? 216 : 330), dp(144)));
        manager.updateAppWidgetOptions(widgetId, options());
        status.setText("Widget fixture resized");
    }

    private void remove() {
        if (widgetId != -1) host.deleteAppWidgetId(widgetId);
        widgetId = -1;
        view = null;
        container.removeAllViews();
        status.setText(host.getAppWidgetIds().length == 0 ? "Widget fixture removed" : "Widget fixture removal failed");
    }

    @Override protected void onStart() {
        super.onStart();
        host.startListening();
    }

    @Override protected void onStop() {
        host.stopListening();
        super.onStop();
    }
}
