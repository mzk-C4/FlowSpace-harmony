package com.mzk.flowspace.compat;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.util.Base64;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class Documents {
    private static final int OPEN_BACKUP = 2101;
    private static final int SAVE_EXPORT = 2102;
    private static final int MAX_BACKUP = 8 * 1024 * 1024;
    private static final int MAX_EXPORT = 32 * 1024 * 1024;
    private final ExecutorService files = Executors.newSingleThreadExecutor();
    private final MainActivity activity;
    private Export pending;
    private boolean importing;

    Documents(MainActivity activity) {
        this.activity = activity;
    }

    synchronized boolean beginExport(String name, String mime, int bytes) {
        if (pending != null || importing || name == null || mime == null || bytes <= 0
                || bytes > MAX_EXPORT || !name.matches("[^/\\\\\\p{Cntrl}]{1,80}")) return false;
        boolean supported = (mime.equals("application/json") && name.endsWith(".json") && bytes <= MAX_BACKUP)
                || (mime.equals("text/markdown") && name.endsWith(".md"))
                || (mime.equals("image/png") && name.endsWith(".png"));
        if (!supported) return false;
        File file = null;
        try {
            file = File.createTempFile("flowspace-export-", ".tmp", activity.getCacheDir());
            pending = new Export(name, mime, file, new FileOutputStream(file), bytes);
            return true;
        } catch (IOException error) {
            if (file != null) file.delete();
            return false;
        }
    }

    synchronized boolean appendExport(String base64) {
        if (pending == null || pending.writer == null || base64 == null || base64.length() > 45000) return false;
        try {
            byte[] data = Base64.decode(base64, Base64.DEFAULT);
            if (pending.written + data.length > pending.expected) return false;
            pending.writer.write(data);
            pending.written += data.length;
            return true;
        } catch (IOException | IllegalArgumentException error) {
            return false;
        }
    }

    synchronized boolean selectExportDestination() {
        if (pending == null || pending.writer == null || pending.written != pending.expected) return false;
        Export export = pending;
        try {
            export.writer.close();
            export.writer = null;
        } catch (IOException error) {
            return false;
        }
        Intent picker = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(export.mime)
                .putExtra(Intent.EXTRA_TITLE, export.name);
        activity.runOnUiThread(() -> {
            try {
                activity.startActivityForResult(picker, SAVE_EXPORT);
            } catch (ActivityNotFoundException error) {
                clearExport();
                activity.message("系统文件选择器不可用。");
            }
        });
        return true;
    }

    synchronized void clearExport() {
        if (pending == null) return;
        pending.dispose();
        pending = null;
    }

    synchronized void openBackup() {
        if (importing || pending != null) {
            activity.message("请先完成当前文件操作。");
            return;
        }
        importing = true;
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*");
        activity.runOnUiThread(() -> {
            try {
                activity.startActivityForResult(picker, OPEN_BACKUP);
            } catch (ActivityNotFoundException error) {
                finishImport();
                activity.message("系统文件选择器不可用。");
            }
        });
    }

    boolean onResult(int request, int result, Intent data) {
        Uri uri = result == Activity.RESULT_OK && data != null ? data.getData() : null;
        if (uri != null && !"content".equals(uri.getScheme())) uri = null;
        if (request == OPEN_BACKUP) {
            if (uri == null) finishImport();
            else {
                Uri selected = uri;
                files.execute(() -> readBackup(selected));
            }
            return true;
        }
        if (request == SAVE_EXPORT) {
            if (uri == null) clearExport();
            else {
                Uri selected = uri;
                files.execute(() -> writeExport(selected));
            }
            return true;
        }
        return false;
    }

    private void readBackup(Uri uri) {
        activity.receiveBackup("start", "");
        try (InputStream input = activity.getContentResolver().openInputStream(uri)) {
            if (input == null) throw new IOException("Missing input");
            byte[] buffer = new byte[16384];
            int total = 0;
            int size;
            while ((size = input.read(buffer)) != -1) {
                total += size;
                if (total > MAX_BACKUP) {
                    activity.receiveBackup("error", "备份文件不能超过 8 MB。");
                    return;
                }
                activity.receiveBackup("chunk", Base64.encodeToString(buffer, 0, size, Base64.NO_WRAP));
            }
            activity.receiveBackup("done", "");
        } catch (IOException | SecurityException error) {
            activity.receiveBackup("error", "无法读取选中的文件。");
        } finally {
            finishImport();
        }
    }

    private synchronized void finishImport() {
        importing = false;
    }

    private void writeExport(Uri uri) {
        Export export;
        synchronized (this) {
            export = pending;
        }
        if (export == null) return;
        try (InputStream input = new FileInputStream(export.file);
             OutputStream output = activity.getContentResolver().openOutputStream(uri, "w")) {
            if (output == null) throw new IOException("Missing output");
            byte[] buffer = new byte[16384];
            int size;
            while ((size = input.read(buffer)) != -1) output.write(buffer, 0, size);
            output.flush();
            activity.message("导出文件已保存。");
        } catch (IOException | SecurityException error) {
            activity.message("导出失败，请重新选择保存位置。");
        } finally {
            clearExport();
        }
    }

    void close() {
        files.shutdownNow();
        clearExport();
    }

    private static final class Export {
        final String name;
        final String mime;
        final File file;
        final int expected;
        OutputStream writer;
        int written;

        Export(String name, String mime, File file, OutputStream writer, int expected) {
            this.name = name;
            this.mime = mime;
            this.file = file;
            this.writer = writer;
            this.expected = expected;
        }

        void dispose() {
            try {
                if (writer != null) writer.close();
            } catch (IOException ignored) {
                // The temporary copy is discarded.
            }
            file.delete();
        }
    }
}
