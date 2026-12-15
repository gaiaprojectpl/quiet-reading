package app.quietreading.designsystem.components

import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.quietreading.data.BookSearch
import app.quietreading.data.LocalApp
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.security.MessageDigest

/** Decoded covers, up to ~48 MB, least recently shown dropped first (was an unbounded map). */
private val memory = object : LruCache<String, ImageBitmap>(48 * 1024 * 1024) {
    override fun sizeOf(key: String, value: ImageBitmap) = value.width * value.height * 4
}

/** Covers are never shown taller than ~300 dp: decode at most 900 px instead of the full photo (Kaja, 15 Dec 2026). */
private const val MAX_PX = 900

private fun sampleSize(w: Int, h: Int): Int {
    var size = 1
    while (maxOf(w, h) / (size * 2) >= MAX_PX) size *= 2
    return size
}

private fun decodeFileSampled(path: String) = BitmapFactory.Options().run {
    inJustDecodeBounds = true
    BitmapFactory.decodeFile(path, this)
    inSampleSize = sampleSize(outWidth, outHeight)
    inJustDecodeBounds = false
    BitmapFactory.decodeFile(path, this)
}

private fun decodeBytesSampled(bytes: ByteArray) = BitmapFactory.Options().run {
    inJustDecodeBounds = true
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, this)
    inSampleSize = sampleSize(outWidth, outHeight)
    inJustDecodeBounds = false
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, this)
}

/** Loads a stored cover file (cached in memory). */
@Composable
fun rememberCover(file: String?): ImageBitmap? {
    val covers = LocalApp.current.covers
    val image by produceState(file?.let { memory.get(it) }, file) {
        if (file == null) { value = null; return@produceState }
        value = memory.get(file) ?: withContext(Dispatchers.IO) {
            decodeFileSampled(covers.file(file).path)?.asImageBitmap()?.also { memory.put(file, it) }
        }
    }
    return image
}

/** Web covers are also kept on disk (cache/covers), so they show at once next time, even after a restart. */
private fun diskFile(cacheDir: File, url: String): File {
    val name = MessageDigest.getInstance("SHA-256").digest(url.toByteArray()).joinToString("") { "%02x".format(it) }
    return File(File(cacheDir, "covers").apply { mkdirs() }, "$name.img")
}

/** Loads a cover from the web (search results, Explore, Astrid's picks, friends' books). */
@Composable
fun rememberRemoteImage(url: String?): ImageBitmap? {
    val cacheDir = LocalContext.current.cacheDir
    val image by produceState(url?.let { memory.get(it) }, url) {
        if (url == null) { value = null; return@produceState }
        value = memory.get(url) ?: withContext(Dispatchers.IO) {
            val disk = diskFile(cacheDir, url)
            val bytes = disk.takeIf { it.exists() }?.readBytes()
                ?: BookSearch.download(url)?.also { runCatching { disk.writeBytes(it) } }
            bytes?.let { decodeBytesSampled(it)?.asImageBitmap() }
        }?.also { memory.put(url, it) }
    }
    return image
}

/**
 * A book cover at 2:3 with the theme's cover radius and a soft shadow.
 * Without an image it shows a calm placeholder with the title (covers fill in later).
 * [width] null = fill the available width (grid tiles).
 */
@Composable
fun BookCover(file: String?, title: String, modifier: Modifier = Modifier, width: Dp? = QsSize.coverM, url: String? = null) {
    val local = rememberCover(file)
    val remote = if (local == null && url != null) rememberRemoteImage(url) else null
    CoverFrame(local ?: remote, title, modifier, width)
}

@Composable
fun CoverFrame(image: ImageBitmap?, title: String, modifier: Modifier = Modifier, width: Dp? = QsSize.coverM) {
    val c = QsTheme.colors
    val shape = RoundedCornerShape(QsTheme.shapes.cover)
    val sized = if (width != null) modifier.size(width, width * 1.5f) else modifier.fillMaxWidth().aspectRatio(2f / 3f)
    Box(
        sized.shadow(3.dp, shape, ambientColor = Color.Black.copy(alpha = 0.16f), spotColor = Color.Black.copy(alpha = 0.16f))
            .clip(shape).background(c.disabledBg).clearAndSetSemantics {},
        contentAlignment = Alignment.Center,
    ) {
        if (image != null) {
            Image(image, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            Text(title, style = QsType.caption2, color = c.ink2, textAlign = TextAlign.Center, modifier = Modifier.padding(QsSpace.s4))
        }
    }
}
