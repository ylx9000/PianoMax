package com.pianomax.app;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;
import java.util.regex.Pattern;

public class LogShareProvider extends ContentProvider {
    public static final String AUTHORITY = "com.pianomax.app.logprovider";
    private static final File DOWNLOAD_DIR = new File("/storage/emulated/0/Download");
    private static final Pattern ALLOWED_NAME = Pattern.compile("^PianoMax-[A-Za-z0-9._-]+\\.txt$");

    static File resolveAllowedFile(String name) {
        if (name == null || !ALLOWED_NAME.matcher(name).matches() || name.contains("..")) {
            return null;
        }
        File f = new File(DOWNLOAD_DIR, name);
        try {
            String dirCanon = DOWNLOAD_DIR.getCanonicalPath();
            String fileCanon = f.getCanonicalPath();
            if (!fileCanon.startsWith(dirCanon + File.separator)) {
                return null;
            }
        } catch (Exception e) {
            return null;
        }
        if (!f.exists() || !f.isFile() || !f.canRead()) {
            return null;
        }
        return f;
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public String getType(Uri uri) {
        return "text/plain";
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs, String sortOrder) {
        File f = resolveAllowedFile(uri == null ? null : uri.getLastPathSegment());
        if (f == null) return null;
        String[] cols = projection != null && projection.length > 0
                ? projection
                : new String[]{OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE};
        MatrixCursor cursor = new MatrixCursor(cols, 1);
        Object[] row = new Object[cols.length];
        for (int i = 0; i < cols.length; i++) {
            if (OpenableColumns.DISPLAY_NAME.equals(cols[i])) {
                row[i] = f.getName();
            } else if (OpenableColumns.SIZE.equals(cols[i])) {
                row[i] = f.length();
            } else {
                row[i] = null;
            }
        }
        cursor.addRow(row);
        return cursor;
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (mode != null && !mode.equals("r")) {
            throw new SecurityException("Read-only provider");
        }
        File f = resolveAllowedFile(uri == null ? null : uri.getLastPathSegment());
        if (f == null) {
            throw new FileNotFoundException("Disallowed or missing log file");
        }
        return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException("Read-only provider");
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException("Read-only provider");
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException("Read-only provider");
    }
}
