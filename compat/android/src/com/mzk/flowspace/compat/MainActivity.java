package com.mzk.flowspace.compat;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.InputType;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.Toast;
import android.window.OnBackInvokedDispatcher;

import org.json.JSONArray;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.net.URISyntaxException;
import java.util.Collections;

public final class MainActivity extends Activity {
    private static final String APP_HOST = "appassets.androidplatform.net";
    private static final String APP_PAGE = "https://" + APP_HOST + "/assets/index.html";
    private static final String USB_GATEWAY = "http://127.0.0.1:18817";
    private static final String GATEWAY_KEY = "gateway";
    private static final String CONTENT_POLICY = "default-src 'none'; script-src 'self' 'unsafe-inline'; "
            + "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self'; "
            + "connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'";
    private SharedPreferences preferences;
    private WebView view;
    private GatewayTransport gateway;
    private Documents documents;

    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);
        preferences = getSharedPreferences("flowspace", MODE_PRIVATE);
        gateway = new GatewayTransport((id, type, status, value) ->
                emit("receiveGateway", new JSONArray().put(id).put(type).put(status).put(value)));
        documents = new Documents(this);
        updateSystemBars(systemDark());

        view = new WebView(this);
        view.setBackgroundColor(getColor(systemDark() ? R.color.flowspace_background_dark : R.color.flowspace_background));
        WebSettings settings = view.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setSupportMultipleWindows(false);
        view.setWebViewClient(new LocalContent());
        view.addJavascriptInterface(new DeviceBridge(), "FlowSpaceDevice");
        setContentView(view);
        view.loadUrl(APP_PAGE);

        if (Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::navigateBack);
        }
    }

    @Override
    public void onConfigurationChanged(Configuration configuration) {
        super.onConfigurationChanged(configuration);
        emit("systemAppearanceChanged", new JSONArray());
    }

    @SuppressWarnings("deprecation")
    @Override
    public void onBackPressed() {
        navigateBack();
    }

    private void navigateBack() {
        if (view == null) return;
        view.evaluateJavascript("Boolean(window.FlowSpacePlatform && window.FlowSpacePlatform.goBack())",
                handled -> { if (!"true".equals(handled)) finish(); });
    }

    private String gatewayAddress() {
        return preferences.getString(GATEWAY_KEY, USB_GATEWAY);
    }

    private boolean systemDark() {
        return (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
    }

    @SuppressWarnings("deprecation")
    private void updateSystemBars(boolean dark) {
        Window window = getWindow();
        int color = getColor(dark ? R.color.flowspace_background_dark : R.color.flowspace_background);
        window.setStatusBarColor(color);
        window.setNavigationBarColor(color);
        window.getDecorView().setSystemUiVisibility(dark ? 0 : View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
    }

    private void showGatewaySettings() {
        if (isFinishing() || isDestroyed()) return;
        EditText address = new EditText(this);
        address.setSingleLine(true);
        address.setHint("http://127.0.0.1:18817");
        address.setContentDescription("AI 网关地址");
        address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        address.setText(gatewayAddress());
        address.setSelectAllOnFocus(true);

        FrameLayout content = new FrameLayout(this);
        int padding = Math.round(24 * getResources().getDisplayMetrics().density);
        content.setPadding(padding, 0, padding, 0);
        content.addView(address, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT));
        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("设置 AI 网关")
                .setMessage("填写手机可访问的 FlowSpace 网关地址。")
                .setView(content)
                .setNegativeButton("取消", null)
                .setPositiveButton("保存", null)
                .create();
        dialog.setOnShowListener(unused -> dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(button -> {
            try {
                String value = GatewayTransport.normalizeAddress(address.getText().toString());
                preferences.edit().putString(GATEWAY_KEY, value).apply();
                dialog.dismiss();
                emit("gatewayChanged", new JSONArray());
            } catch (URISyntaxException error) {
                address.setError("请填写有效的 HTTP 或 HTTPS 地址。");
            }
        }));
        if (dialog.getWindow() != null) {
            dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        }
        dialog.show();
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (!documents.onResult(request, result, data)) super.onActivityResult(request, result, data);
    }

    void receiveBackup(String type, String value) {
        emit("receiveBackup", new JSONArray().put(type).put(value));
    }

    void message(String text) {
        runOnUiThread(() -> {
            if (!isDestroyed()) Toast.makeText(this, text, Toast.LENGTH_SHORT).show();
        });
    }

    private void emit(String method, JSONArray args) {
        runOnUiThread(() -> {
            if (view != null) {
                view.evaluateJavascript("window.FlowSpacePlatform && window.FlowSpacePlatform."
                        + method + "(" + args + ")", null);
            }
        });
    }

    @Override
    protected void onDestroy() {
        WebView closing = view;
        view = null;
        gateway.close();
        documents.close();
        if (closing != null) {
            closing.removeJavascriptInterface("FlowSpaceDevice");
            setContentView(new FrameLayout(this));
            closing.destroy();
        }
        super.onDestroy();
    }

    private static String localAsset(Uri uri) {
        if (!"https".equals(uri.getScheme()) || !APP_HOST.equals(uri.getAuthority()) || uri.getQuery() != null) return "";
        if ("/assets/index.html".equals(uri.getEncodedPath())) return "index.html";
        if ("/assets/android-compat.js".equals(uri.getEncodedPath())) return "android-compat.js";
        return "";
    }

    private final class LocalContent extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView webView, WebResourceRequest request) {
            String name = localAsset(request.getUrl());
            if ("GET".equals(request.getMethod()) && !name.isEmpty()) {
                try {
                    String mime = name.endsWith(".html") ? "text/html" : "application/javascript";
                    return new WebResourceResponse(mime, "UTF-8", 200, "OK",
                            Collections.singletonMap("Content-Security-Policy", CONTENT_POLICY),
                            getAssets().open(name));
                } catch (IOException ignored) {
                    // The packaged file is unavailable.
                }
            }
            return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", Collections.emptyMap(),
                    new ByteArrayInputStream(new byte[0]));
        }

        @Override
        public boolean shouldOverrideUrlLoading(WebView webView, WebResourceRequest request) {
            Uri uri = request.getUrl();
            if (request.isForMainFrame() && APP_PAGE.equals(uri.toString())) return false;
            if (request.isForMainFrame() && uri.getHost() != null && !APP_HOST.equals(uri.getHost())
                    && ("https".equals(uri.getScheme()) || "http".equals(uri.getScheme()))) {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE));
                } catch (ActivityNotFoundException error) {
                    message("手机上没有可打开这个链接的浏览器。");
                }
            }
            return true;
        }
    }

    public final class DeviceBridge {
        @JavascriptInterface public String gatewayAddress() { return MainActivity.this.gatewayAddress(); }

        @JavascriptInterface public void configureGateway() { runOnUiThread(MainActivity.this::showGatewaySettings); }

        @JavascriptInterface public boolean isSystemDark() { return systemDark(); }

        @JavascriptInterface public void setDark(boolean dark) { runOnUiThread(() -> updateSystemBars(dark)); }

        @JavascriptInterface public void request(String id, String method, String path, String body) {
            gateway.start(id, gatewayAddress(), method, path, body);
        }

        @JavascriptInterface public void cancel(String id) { gateway.cancel(id); }

        @JavascriptInterface public void openBackup() { documents.openBackup(); }

        @JavascriptInterface public boolean beginExport(String name, String mime, int bytes) {
            return documents.beginExport(name, mime, bytes);
        }

        @JavascriptInterface public boolean appendExport(String chunk) { return documents.appendExport(chunk); }

        @JavascriptInterface public boolean finishExport() { return documents.selectExportDestination(); }

        @JavascriptInterface public void cancelExport() { documents.clearExport(); }
    }
}
