package com.nfccontrol.nfcc_mobile

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.util.Log

/**
 * Read-only list of the tags that tell PLANR when they're tapped, so PLANR
 * can offer "When this tag is tapped" in its routine editor.
 *
 * `content://com.nfccontrol.nfcc_mobile.tags/tags` → columns
 * `uid`, `name` (nickname, may be null), `last_tapped` (local ISO-8601 time, or null).
 *
 * Guarded by [READ_PERMISSION], a runtime permission PLANR asks the user for.
 * Only tags the user switched to "Send taps to PLANR" are listed. Reads the
 * app's own sqflite database file read-only; nothing is written.
 */
class TagsProvider : ContentProvider() {
    companion object {
        const val AUTHORITY = "com.nfccontrol.nfcc_mobile.tags"
        const val READ_PERMISSION = "com.nfccontrol.permission.READ_TAGS"
        private const val TAG = "NFCC_Tags"
        val COLUMNS = arrayOf("uid", "name", "last_tapped")
    }

    override fun onCreate(): Boolean = true

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val out = MatrixCursor(COLUMNS)
        if (uri.pathSegments.firstOrNull() != "tags") return out
        val ctx = context ?: return out
        val file = ctx.getDatabasePath("nfcc.db")
        if (!file.exists()) return out
        try {
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.rawQuery(
                    """
                    SELECT l.tag_uid, t.nickname, t.last_scanned
                    FROM tag_links l LEFT JOIN nfc_tags t ON t.uid = l.tag_uid
                    WHERE l.to_planr = 1
                    ORDER BY t.nickname IS NULL, t.nickname
                    """.trimIndent(),
                    null,
                ).use { c ->
                    while (c.moveToNext()) {
                        out.addRow(arrayOf<Any?>(c.getString(0), c.getString(1), c.getString(2)))
                    }
                }
            }
        } catch (e: Exception) {
            // Old database without tag_links yet, or busy: list nothing.
            Log.w(TAG, "query failed: ${e.message}")
        }
        return out
    }

    override fun getType(uri: Uri): String = "vnd.android.cursor.dir/vnd.nfccontrol.tag"
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
