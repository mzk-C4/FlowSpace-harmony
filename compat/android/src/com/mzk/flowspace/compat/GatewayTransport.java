package com.mzk.flowspace.compat;

import android.util.Base64;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.Proxy;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.net.URISyntaxException;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;

final class GatewayTransport {
    interface Events {
        void emit(String id, String type, int status, String value);
    }

    private static final int MAX_REQUEST_BYTES = 2 * 1024 * 1024;
    private static final int MAX_RESPONSE_BYTES = 12 * 1024 * 1024;
    private final Map<String, Exchange> active = new ConcurrentHashMap<>();
    private final ExecutorService workers = Executors.newFixedThreadPool(3);
    private final Events events;

    GatewayTransport(Events events) {
        this.events = events;
    }

    static String normalizeAddress(String value) throws URISyntaxException {
        String trimmed = value == null ? "" : value.trim();
        URI uri = new URI(trimmed);
        String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase(Locale.ROOT);
        if (trimmed.length() > 2048 || (!scheme.equals("https") && !scheme.equals("http"))
                || uri.getHost() == null || uri.getUserInfo() != null || uri.getQuery() != null
                || uri.getFragment() != null || uri.getPort() == 0 || uri.getPort() > 65535) {
            throw new URISyntaxException(trimmed, "Invalid FlowSpace gateway address");
        }
        return uri.toASCIIString().replaceFirst("/+$", "");
    }

    void start(String id, String address, String method, String path, String text) {
        if (id == null || !id.matches("[A-Za-z0-9-]{1,80}") || active.containsKey(id)) return;
        boolean health = "GET".equals(method) && "/api/health".equals(path);
        boolean generation = "POST".equals(method)
                && ("/api/mindmaps/generate".equals(path) || "/api/lessons/generate".equals(path));
        if (!health && !generation) {
            events.emit(id, "error", 0, "不支持这个 AI 请求。");
            return;
        }
        if (active.size() >= 6 || (text != null && text.length() > MAX_REQUEST_BYTES)) {
            events.emit(id, "error", 0, "请求过多或正文过长，请稍后重试。");
            return;
        }
        byte[] body = generation && text != null ? text.getBytes(StandardCharsets.UTF_8) : new byte[0];
        if (body.length > MAX_REQUEST_BYTES) {
            events.emit(id, "error", 0, "请求正文过长。");
            return;
        }

        Exchange exchange = new Exchange();
        if (active.putIfAbsent(id, exchange) != null) return;
        try {
            workers.execute(() -> transfer(id, exchange, address + path, method, body));
        } catch (RejectedExecutionException ignored) {
            active.remove(id, exchange);
        }
    }

    private void transfer(String id, Exchange exchange, String url, String method, byte[] body) {
        try {
            HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection(Proxy.NO_PROXY);
            exchange.connection = connection;
            if (exchange.cancelled) return;
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(5000);
            connection.setReadTimeout(125000);
            connection.setRequestMethod(method);
            connection.setRequestProperty("Accept", "application/json, text/event-stream");
            if ("POST".equals(method)) {
                connection.setRequestProperty("Content-Type", "application/json; charset=utf-8");
                connection.setDoOutput(true);
                connection.setFixedLengthStreamingMode(body.length);
                try (OutputStream output = connection.getOutputStream()) {
                    output.write(body);
                }
            }

            int status = connection.getResponseCode();
            if (exchange.cancelled) return;
            if (status < 200 || status > 599 || (status >= 300 && status < 400)) {
                events.emit(id, "error", 0, "网关地址返回重定向或无效响应，请检查设置。");
                return;
            }
            String contentType = connection.getContentType();
            events.emit(id, "headers", status, contentType == null ? "application/octet-stream" : contentType);

            try (InputStream input = status >= 400 ? connection.getErrorStream() : connection.getInputStream()) {
                if (input != null) {
                    byte[] buffer = new byte[8192];
                    int total = 0;
                    int count;
                    while (!exchange.cancelled && (count = input.read(buffer)) != -1) {
                        total += count;
                        if (total > MAX_RESPONSE_BYTES) {
                            events.emit(id, "error", 0, "网关响应过大。");
                            return;
                        }
                        events.emit(id, "chunk", 0, Base64.encodeToString(buffer, 0, count, Base64.NO_WRAP));
                    }
                }
            }
            if (!exchange.cancelled) events.emit(id, "done", 0, "");
        } catch (SocketTimeoutException error) {
            if (!exchange.cancelled) events.emit(id, "error", 0, "连接 AI 网关超时。");
        } catch (IOException | RuntimeException error) {
            if (!exchange.cancelled) events.emit(id, "error", 0, "无法连接 AI 网关，请检查地址和网络。");
        } finally {
            exchange.disconnect();
            active.remove(id, exchange);
        }
    }

    void cancel(String id) {
        Exchange exchange = active.remove(id);
        if (exchange == null) return;
        exchange.cancelled = true;
        exchange.disconnect();
    }

    void close() {
        for (String id : active.keySet()) cancel(id);
        workers.shutdownNow();
    }

    private static final class Exchange {
        volatile boolean cancelled;
        volatile HttpURLConnection connection;

        void disconnect() {
            HttpURLConnection current = connection;
            if (current != null) current.disconnect();
        }
    }
}
