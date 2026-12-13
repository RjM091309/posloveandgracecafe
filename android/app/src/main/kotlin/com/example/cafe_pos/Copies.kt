package com.example.cafe_pos

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import java.io.File
import java.io.IOException

/** Files in Documents/Love and Grace Cafe, which Android keeps when the app is removed. */
class Copies(private val context: Context) {
    private val scoped = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

    /** Writes a new file and returns its full path. */
    fun save(name: String, bytes: ByteArray): String = if (scoped) insert(name, bytes) else write(name, bytes)

    fun names(): List<String> = if (scoped) mine().map { it.second } else folder().list()?.toList() ?: listOf()

    fun delete(names: List<String>) {
        if (scoped) {
            for ((uri, name) in mine()) if (name in names) context.contentResolver.delete(uri, null, null)
        } else {
            for (name in names) File(folder(), name).delete()
        }
    }

    @get:RequiresApi(Build.VERSION_CODES.Q)
    private val collection: Uri
        get() = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun insert(name: String, bytes: ByteArray): String {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
            put(MediaStore.MediaColumns.RELATIVE_PATH, RELATIVE)
            // Hidden from other apps until it is complete.
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: throw IOException("No place to save")
        try {
            (resolver.openOutputStream(uri) ?: throw IOException("Cannot write")).use { it.write(bytes) }
            val size = resolver.openFileDescriptor(uri, "r")?.use { it.statSize }
            if (size != bytes.size.toLong()) throw IOException("Incomplete file")
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        // Android may have changed the name, so ask where it really went.
        @Suppress("DEPRECATION")
        return resolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: File(folder(), name).path
    }

    /** Android shows an app only the files it made itself. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun mine(): List<Pair<Uri, String>> {
        val columns = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME)
        val where = "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.OWNER_PACKAGE_NAME} = ?"
        return context.contentResolver.query(collection, columns, where, arrayOf(RELATIVE, context.packageName), null)?.use {
            buildList { while (it.moveToNext()) add(ContentUris.withAppendedId(collection, it.getLong(0)) to it.getString(1)) }
        } ?: listOf()
    }

    @Suppress("DEPRECATION")
    private fun folder() = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS), FOLDER)

    private fun write(name: String, bytes: ByteArray): String {
        if (context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException()
        }
        val folder = folder()
        folder.mkdirs()
        val part = File(folder, "$name.part")
        part.writeBytes(bytes)
        val file = File(folder, name)
        if (!part.renameTo(file)) throw IOException("Cannot finish the file")
        return file.path
    }

    private companion object {
        const val FOLDER = "Love and Grace Cafe"
        val RELATIVE = "${Environment.DIRECTORY_DOCUMENTS}/$FOLDER/"
    }
}
