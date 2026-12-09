package app.quietreading.feature.add

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.quietreading.R
import app.quietreading.app.AppNav
import app.quietreading.app.Routes
import app.quietreading.data.BookEntity
import app.quietreading.data.BookSearch
import app.quietreading.data.BookSource
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.CoverFrame
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.QsListCard
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.components.rememberRemoteImage
import app.quietreading.designsystem.medium
import app.quietreading.feature.book.QsSheet
import app.quietreading.feature.book.bookScope
import app.quietreading.feature.book.rememberAllBooks
import app.quietreading.feature.explore.ExploreCatalog
import app.quietreading.feature.explore.shelfKey
import app.quietreading.feature.settings.QsTextField
import kotlinx.coroutines.launch

const val SHELF_SCAN_ROUTE = "add-shelf"

/** Library opens on the All chip once (after Scan a bookshelf adds books as "Not sorted yet"). */
object LibraryRequest {
    var openAll by mutableStateOf(false)
}

private enum class ShelfStep { Start, Camera, Reading, Review }

/**
 * Add › Scan a bookshelf (Kaja, 30 Nov; same as iOS `ShelfScanFlow`): one photo of a shelf → the titles on the
 * spines are read on the phone (nothing uploaded) → each one is checked in the catalogue → the reader reviews the
 * list (Edit, Remove) → "Add all" puts them in Library › All as "Not sorted yet", ready to be moved to a shelf.
 */
@Composable
fun ShelfScanScreen(nav: AppNav) {
    val c = QsTheme.colors
    val context = LocalContext.current
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val scope = rememberCoroutineScope()
    val shelf = rememberAllBooks().orEmpty()
    var step by remember { mutableStateOf(ShelfStep.Start) }
    var photo by remember { mutableStateOf<Bitmap?>(null) }
    val found = remember { mutableStateListOf<ShelfReader.Found>() }
    var done by remember { mutableIntStateOf(0) }
    var total by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<ShelfReader.Found?>(null) }
    val hasCamera = remember { context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) }

    val owned = remember(shelf) { shelf.map { shelfKey(it.title, it.author) }.toSet() }
    fun isOwned(f: ShelfReader.Found) = shelfKey(f.title, f.author) in owned
    val toAdd = found.filter { !isOwned(it) }

    fun read(image: Bitmap) {
        photo = image
        found.clear(); done = 0; total = 0
        step = ShelfStep.Reading
        scope.launch {
            val candidates = ShelfReader.candidates(image)
            total = candidates.size
            ShelfReader.match(candidates).collect { f ->
                if (f != null) {
                    // The same book twice: keep the plainer title ("Little Women", not "Little Women, By Louisa May Alcott").
                    val i = found.indexOfFirst { ShelfReader.same(it, f) }
                    if (i < 0) found += f
                    else if (f.title.length < found[i].title.length && shelfKey(f.title, "") != shelfKey(found[i].title, "")) found[i] = f
                }
                if (done < total) done++
            }
            android.util.Log.i("ShelfScan", "lines: " + candidates.joinToString(" ¦ ") { it.text })
            android.util.Log.i("ShelfScan", "${candidates.size} lines → " + found.joinToString(" | ") { "${it.title} / ${it.author}" })
            step = ShelfStep.Review
        }
    }

    fun addAll() {
        val adding = toAdd
        bookScope.launch {
            val ids = adding.map { f ->
                env.library.add(BookEntity(title = f.title, author = f.author, isbn = f.isbn, pageCount = f.pages,
                    status = ReadingStatus.Unsorted.raw, source = BookSource.Manual.raw)) to f
            }
            notifier.show(if (adding.size == 1) "1 book added" else "${adding.size} books added",
                "They’re in Library › All, marked Not sorted yet.", actionTitle = "Undo") {
                bookScope.launch { ids.forEach { (id, _) -> env.library.dao.book(id)?.let { env.library.dao.delete(it) } } }
            }
            // Covers arrive in the background.
            for ((id, f) in ids) launch {
                // The cover shown in the list (the English edition), before any cover found by ISBN.
                val bytes = f.coverUrl?.let { BookSearch.download(it) } ?: BookSearch.coverBytes(f.isbn, f.coverUrl) ?: return@launch
                val file = env.covers.save(bytes) ?: return@launch
                env.library.dao.book(id)?.let { env.library.dao.update(it.copy(coverFile = file)) }
            }
        }
        LibraryRequest.openAll = true
        nav.back()
        nav.openTab(Routes.LIBRARY)
    }

    val gallery = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri: Uri? ->
        uri?.let { decode(context, it) }?.let(::read)
    }
    var cameraDenied by remember { mutableStateOf(false) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) step = ShelfStep.Camera else cameraDenied = true
    }
    fun openCamera() {
        if (androidx.core.content.ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) step = ShelfStep.Camera
        else permission.launch(Manifest.permission.CAMERA)
    }

    BackHandler(step == ShelfStep.Camera) { step = ShelfStep.Start }

    when (step) {
        ShelfStep.Camera -> ShelfCamera(onCancel = { step = ShelfStep.Start }, onPhoto = ::read)
        ShelfStep.Start -> FlowScreen(
            "Scan a bookshelf", onBack = nav::back, backLabel = "Cancel", closeInstead = true,
            actions = {
                if (hasCamera) QsButton("Take a photo", ::openCamera)
                QsButton("Choose from Photos", { gallery.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                    kind = if (hasCamera) QsButtonKind.Outline else QsButtonKind.Primary)
            },
        ) {
            Text("Take one photo of your shelf. The titles on the spines are read on your phone, and you check the list before anything is added.",
                style = QsType.body, color = c.ink2)
            QsListCard(rows = listOf(
                { Tip(R.drawable.ic_qs_sun, "Good light, no glare on the spines") },
                { Tip(R.drawable.ic_qs_library, "One shelf at a time, about 10 to 20 books") },
                { Tip(R.drawable.ic_qs_camera, "Hold the phone straight, spines filling the photo") },
            ))
            if (cameraDenied) Text("Camera access is off. You can choose a photo instead, or allow the camera in Settings.",
                style = QsType.footnote, color = c.ink2)
        }
        ShelfStep.Reading -> FlowScreen(null, onBack = nav::back, backLabel = "Cancel", closeInstead = true) {
            Column(
                Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
            ) {
                photo?.let {
                    Image(it.asImageBitmap(), null, contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxWidth().heightIn(max = 280.dp).clip(RoundedCornerShape(QsTheme.shapes.card)).alpha(0.7f))
                }
                CircularProgressIndicator(color = c.accent, strokeWidth = 2.dp, modifier = Modifier.size(QsSize.iconL + QsSpace.s4))
                Text(if (total == 0) "Reading the spines…" else "Checking titles in the catalogue… $done of $total",
                    style = QsType.subheadline, color = c.ink2)
                if (toAdd.isNotEmpty()) Text(if (toAdd.size == 1) "1 new book found so far" else "${toAdd.size} new books found so far",
                    style = QsType.footnote.medium(), color = c.accentInk)
            }
        }
        ShelfStep.Review -> if (found.isEmpty()) FlowScreen(
            null, onBack = nav::back, backLabel = "Cancel", closeInstead = true,
            actions = { QsButton("Try another photo", { step = ShelfStep.Start }) },
        ) {
            EmptyState(R.drawable.ic_qs_library, "No titles found",
                "The spines were hard to read. Try a closer photo with good light, or add the books with Search.")
        } else FlowScreen(
            if (found.size == 1) "We found 1 book" else "We found ${found.size} books", onBack = nav::back, backLabel = "Cancel", closeInstead = true,
            actions = {
                QsButton(if (toAdd.size == 1) "Add 1 book" else "Add all ${toAdd.size} books", ::addAll, enabled = toAdd.isNotEmpty())
                QsButton("Scan another shelf", { found.clear(); step = ShelfStep.Start }, kind = QsButtonKind.Text)
            },
        ) {
            Text("Check them before adding. Edit a title that isn’t quite right, or remove one that isn’t yours.", style = QsType.subheadline, color = c.ink2)
            Column(Modifier.animateContentSize()) {
                found.forEach { f -> FoundRow(f, isOwned(f), onEdit = { editing = f }, onRemove = { found.removeAll { it.id == f.id } }) }
            }
            Text("Missing a book? Add it later with Search.", style = QsType.footnote, color = c.ink2)
        }
    }

    editing?.let { f ->
        EditFoundSheet(f, onDismiss = { editing = null }) { updated ->
            val i = found.indexOfFirst { it.id == f.id }
            if (i >= 0) found[i] = updated.copy(id = f.id)
            editing = null
        }
    }
}

@Composable
private fun Tip(icon: Int, text: String) {
    val c = QsTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid).padding(horizontal = QsSpace.s16, vertical = QsSpace.s12),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        QsIcon(icon, tint = c.accentInk, size = QsSize.iconM)
        Text(text, style = QsType.subheadline, color = c.ink)
    }
}

@Composable
private fun FoundRow(f: ShelfReader.Found, owned: Boolean, onEdit: () -> Unit, onRemove: () -> Unit) {
    val c = QsTheme.colors
    var menu by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().padding(vertical = QsSpace.s8).alpha(if (owned) 0.6f else 1f),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        val image = rememberRemoteImage(f.coverUrl)
        if (image != null) CoverFrame(image, f.title, width = QsSpace.s40)
        else Box(Modifier.size(QsSpace.s40, QsSpace.s40 * 1.5f).background(c.soft2, RoundedCornerShape(QsTheme.shapes.cover)).clearAndSetSemantics {})
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(QsSpace.s2)) {
            Text(f.title, style = QsTheme.headline(17), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(f.author.ifEmpty { "Author unknown" }, style = QsType.footnote, color = c.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (owned) Text("Already in your library", style = QsType.caption.medium(), color = c.accentInk)
        }
        Box {
            Box(
                Modifier.size(QsSize.touchAndroid).pressable(label = "Edit or remove ${f.title}") { menu = true }
                    .semantics { contentDescription = "Edit or remove ${f.title}" },
                contentAlignment = Alignment.Center,
            ) { QsIcon(R.drawable.ic_qs_more, tint = c.ink2, size = QsSize.iconM) }
            DropdownMenu(menu, { menu = false }, containerColor = c.surface) {
                DropdownMenuItem({ Text("Edit", style = QsType.body, color = c.ink) }, { menu = false; onEdit() },
                    leadingIcon = { QsIcon(R.drawable.ic_qs_pencil, tint = c.ink, size = QsSize.iconM) })
                DropdownMenuItem({ Text("Remove", style = QsType.body, color = c.error) }, { menu = false; onRemove() },
                    leadingIcon = { QsIcon(R.drawable.ic_qs_trash, tint = c.error, size = QsSize.iconM) })
            }
        }
    }
}

/** Edit a title or author the scan got wrong; the catalogue is checked again for the cover. */
@Composable
private fun EditFoundSheet(f: ShelfReader.Found, onDismiss: () -> Unit, onSave: (ShelfReader.Found) -> Unit) {
    val c = QsTheme.colors
    val scope = rememberCoroutineScope()
    var title by remember { mutableStateOf(f.title) }
    var author by remember { mutableStateOf(f.author) }
    var saving by remember { mutableStateOf(false) }
    QsSheet(onDismiss) {
        Text("Edit book", style = QsTheme.headline(22), color = c.ink, modifier = Modifier.semantics { heading() })
        QsTextField("Title", title, { title = it })
        QsTextField("Author", author, { author = it })
        QsButton(if (saving) "Checking…" else "Save", {
            saving = true
            scope.launch {
                val t = title.trim(); val a = author.trim()
                val b = ExploreCatalog.find(t, a)
                onSave(if (b != null) ShelfReader.Found(b.title, b.author.substringBefore(", "), b.isbn, b.pages, b.largeCoverUrl ?: b.coverUrl)
                    else ShelfReader.Found(t, a))
            }
        }, enabled = title.isNotBlank() && !saving)
    }
}

/** The camera for a shelf photo: preview and the shutter (CameraX, nothing uploaded). */
@Composable
private fun ShelfCamera(onCancel: () -> Unit, onPhoto: (Bitmap) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val controller = remember { CameraController() }
    var busy by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxSize().background(QsSystemColor.camera).statusBarsPadding().navigationBarsPadding()
            .padding(horizontal = QsSpace.s20).padding(top = QsSpace.s8, bottom = QsSpace.s24),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "Cancel", onClick = onCancel), contentAlignment = Alignment.Center) {
                Text("Cancel", style = QsType.body.medium(), color = QsSystemColor.onCamera)
            }
        }
        Box(
            Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(QsTheme.shapes.sheet)).background(QsSystemColor.viewfinder)
                .semantics { contentDescription = "Camera. Fill the photo with one shelf of spines." },
        ) { CameraView(barcode = false, controller = controller, onISBN = {}, modifier = Modifier.fillMaxSize()) }
        Text("One shelf, spines filling the photo", style = QsType.subheadline, color = QsSystemColor.onCamera)
        Box(
            Modifier.size(72.dp).clip(CircleShape).border(4.dp, QsSystemColor.onCamera.copy(alpha = if (busy) 0.4f else 1f), CircleShape)
                .pressable(enabled = !busy, label = "Take photo") {
                    busy = true
                    scope.launch { controller.capturePhoto(context)?.let(onPhoto); busy = false }
                }
                .semantics { contentDescription = "Take photo" },
            contentAlignment = Alignment.Center,
        ) { Box(Modifier.size(56.dp).background(QsSystemColor.onCamera.copy(alpha = if (busy) 0.4f else 1f), CircleShape)) }
    }
}

/** A photo from the gallery, at most about 4000 px on the long side (spine text needs the detail). */
private fun decode(context: android.content.Context, uri: Uri): Bitmap? = runCatching {
    if (Build.VERSION.SDK_INT >= 28) ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { d, info, _ ->
        d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        d.setTargetSampleSize(maxOf(1, maxOf(info.size.width, info.size.height) / 4000))
    } else @Suppress("DEPRECATION") MediaStore.Images.Media.getBitmap(context.contentResolver, uri)
}.getOrNull()
