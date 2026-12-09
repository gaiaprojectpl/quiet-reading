package app.quietreading.feature.onboarding

import android.annotation.SuppressLint
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.luminance
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.heading
import app.quietreading.designsystem.semibold
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.quietreading.R
import app.quietreading.data.BookFormat
import app.quietreading.data.BookSource
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.data.rememberPref
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.QsListCard
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import androidx.datastore.preferences.core.stringPreferencesKey
import org.json.JSONArray

/** Amazon Kindle stores that have the Kindle Notebook (same as iOS `KindleRegion`). */
enum class KindleRegion(val domain: String, val title: String) {
    Us("com", "Amazon.com (US and most countries)"), Uk("co.uk", "Amazon.co.uk"), De("de", "Amazon.de (also Poland and Austria)"),
    Fr("fr", "Amazon.fr"), Es("es", "Amazon.es"), It("it", "Amazon.it"), Ca("ca", "Amazon.ca"), Au("com.au", "Amazon.com.au"),
    India("in", "Amazon.in"), Jp("co.jp", "Amazon.co.jp");

    val notebookUrl: String get() = "https://read.amazon.$domain/notebook"

    companion object {
        val key = stringPreferencesKey("kindleRegion")   // stores the domain, like iOS
        /** The store most readers in this country use. */
        val guess: KindleRegion
            get() = when (java.util.Locale.getDefault().country) {
                "GB", "IE" -> Uk
                "DE", "AT", "PL", "CH", "CZ", "NL" -> De
                "FR", "BE" -> Fr
                "ES" -> Es
                "IT" -> It
                "CA" -> Ca
                "AU", "NZ" -> Au
                "IN" -> India
                "JP" -> Jp
                else -> Us
            }
        fun of(domain: String) = entries.firstOrNull { it.domain == domain } ?: guess
    }
}

private sealed interface KindleStep {
    data object Intro : KindleStep
    data object SignIn : KindleStep
    data class Fetching(val done: Int, val total: Int) : KindleStep
    data object Nothing : KindleStep
    data object Failed : KindleStep
}

/**
 * Import › Amazon Kindle (Kaja, 30 Nov; same as iOS `KindleNotebookSheet`): sign in on Amazon's own page inside the
 * app, then copy the Kindle books and highlights from Amazon's Kindle Notebook (read.amazon.<country>/notebook) once.
 * It is a fetch, not a live sync: fetch again any time to bring in new highlights (nothing is copied twice).
 * The password goes only to Amazon; the sign-in isn't kept (cookies are cleared before and after this screen).
 */
@Composable
fun KindleNotebookScreen(onStarted: () -> Unit, onClose: () -> Unit) {
    val c = QsTheme.colors
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    var step by remember { mutableStateOf<KindleStep>(KindleStep.Intro) }
    val (regionRaw, setRegion) = rememberPref(KindleRegion.key, KindleRegion.guess.domain)
    val region = KindleRegion.of(regionRaw)
    var attempt by remember { mutableStateOf(0) }

    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        // Dark status bar icons on a light page (and light ones in Night), like the rest of the app.
        val view = androidx.compose.ui.platform.LocalView.current
        val lightPage = c.bg.luminance() > 0.5f
        androidx.compose.runtime.SideEffect {
            (view.parent as? androidx.compose.ui.window.DialogWindowProvider)?.window?.let { w ->
                androidx.core.view.WindowCompat.getInsetsController(w, view).apply {
                    isAppearanceLightStatusBars = lightPage; isAppearanceLightNavigationBars = lightPage
                }
            }
        }
        Box(Modifier.fillMaxSize().background(c.bg)) {
            when (val s = step) {
                KindleStep.Intro -> FlowScreen(
                    null, onBack = onClose, backLabel = "Cancel", closeInstead = true,
                    modifier = Modifier.navigationBarsPadding(),
                    actions = { QsButton("Sign in to Amazon", { attempt++; step = KindleStep.SignIn }) },
                ) {
                    Text("Kindle highlights from Amazon", style = QsTheme.headline(28), color = c.ink,
                        modifier = Modifier.semantics { heading() })
                    Text("Sign in on Amazon’s own page, and we’ll copy your Kindle books and highlights into Quiet Reading.",
                        style = QsType.body, color = c.ink2)
                    QsListCard(rows = listOf(
                        { Point(R.drawable.ic_qs_refresh, "This copies them once. It isn’t a live sync: fetch again any time to bring in new highlights.") },
                        { Point(R.drawable.ic_qs_lock, "Your password goes only to Amazon. We don’t see it or keep you signed in.") },
                        { Point(R.drawable.ic_qs_library, "Books arrive in Library › All as Not sorted yet, with their highlights as quotes.") },
                    ))
                    RegionPicker(region) { setRegion(it.domain) }
                }
                KindleStep.SignIn, is KindleStep.Fetching -> Column(Modifier.fillMaxSize().statusBarsPadding()) {
                    Row(Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid).padding(horizontal = QsSpace.s16), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "Cancel", onClick = onClose), contentAlignment = Alignment.Center) {
                            Text("Cancel", style = QsType.body.medium(), color = c.accentInk)
                        }
                    }
                    Box(Modifier.weight(1f).fillMaxWidth()) {
                        KindleWebView(region.notebookUrl, attempt,
                            onProgress = { done, total -> step = KindleStep.Fetching(done, total) },
                            onFound = { books ->
                                if (books.isEmpty()) step = KindleStep.Nothing
                                else { ImportSession.start(books, env, notifier); onStarted(); onClose() }
                            },
                            onFailed = { step = KindleStep.Failed })
                        if (s is KindleStep.Fetching) Column(
                            Modifier.fillMaxSize().background(c.bg).padding(QsSpace.s24).semantics(mergeDescendants = true) {},
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(QsSpace.s12, Alignment.CenterVertically),
                        ) {
                            CircularProgressIndicator(color = c.accent, strokeWidth = 2.dp, modifier = Modifier.size(QsSize.iconL + QsSpace.s4))
                            Text("Copying your Kindle highlights…", style = QsType.body.semibold(), color = c.ink)
                            if (s.total > 0) Text("${s.done} of ${s.total} books", style = QsType.subheadline, color = c.ink2)
                            Text("Keep this screen open. It takes about a minute for a big library.", style = QsType.footnote, color = c.ink2,
                                textAlign = TextAlign.Center)
                        }
                    }
                }
                KindleStep.Nothing -> Message(onClose, "No Kindle highlights found",
                    "Your Amazon account has no Kindle books with highlights in this country’s store. Try another country, or import My Clippings.txt from your Kindle.") {
                    step = KindleStep.Intro
                }
                KindleStep.Failed -> Message(onClose, "We couldn’t read your Kindle notebook",
                    "Amazon may have changed its page, or the connection dropped. Nothing was added. Try again in a moment.") {
                    step = KindleStep.Intro
                }
            }
        }
    }
}

@Composable
private fun Point(icon: Int, text: String) {
    val c = QsTheme.colors
    Row(Modifier.fillMaxWidth().padding(horizontal = QsSpace.s16, vertical = QsSpace.s12), horizontalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
        QsIcon(icon, tint = c.accentInk, size = QsSize.iconM)
        Text(text, style = QsType.subheadline, color = c.ink, modifier = Modifier.weight(1f))
    }
}

@Composable
private fun RegionPicker(region: KindleRegion, onPick: (KindleRegion) -> Unit) {
    val c = QsTheme.colors
    var open by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
        Text("Kindle store", style = QsType.footnote.medium(), color = c.ink2)
        Box {
            Row(
                Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid)
                    .background(c.surface, androidx.compose.foundation.shape.RoundedCornerShape(QsTheme.shapes.field))
                    .border(QsSize.stroke, c.lineStrong, androidx.compose.foundation.shape.RoundedCornerShape(QsTheme.shapes.field))
                    .pressable(label = "Kindle store: ${region.title}") { open = true }
                    .padding(horizontal = QsSpace.s16)
                    .semantics { contentDescription = "Kindle store: ${region.title}" },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(region.title, style = QsType.body, color = c.ink, modifier = Modifier.weight(1f))
                Box(Modifier.rotate(90f)) { QsIcon(R.drawable.ic_qs_chevron, tint = c.ink2, size = QsSize.iconS) }
            }
            DropdownMenu(open, { open = false }, containerColor = c.surface) {
                KindleRegion.entries.forEach { r ->
                    DropdownMenuItem({ Text(r.title, style = QsType.body, color = c.ink) }, { open = false; onPick(r) },
                        trailingIcon = if (r == region) ({ QsIcon(R.drawable.ic_qs_check, tint = c.accentInk, size = QsSize.iconM) }) else null)
                }
            }
        }
    }
}

@Composable
private fun Message(onClose: () -> Unit, title: String, body: String, onTryAgain: () -> Unit) {
    FlowScreen(null, onBack = onClose, backLabel = "Cancel", closeInstead = true, modifier = Modifier.navigationBarsPadding(),
        actions = { QsButton("Try again", onTryAgain, kind = QsButtonKind.Outline) }) {
        EmptyState(R.drawable.ic_qs_alert, title, body)
    }
}

/** Clears Amazon's sign-in from this app's web storage (before and after the screen: nothing is kept). */
private fun forgetSignIn() {
    CookieManager.getInstance().removeAllCookies(null)
    CookieManager.getInstance().flush()
    WebStorage.getInstance().deleteAllData()
}

/**
 * Amazon's page. Once the Kindle Notebook shows the reader's library (they're signed in), it reads every book and
 * its highlights with the page's own signed-in session, and hands back imported books.
 */
@SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
@Composable
private fun KindleWebView(url: String, attempt: Int, onProgress: (Int, Int) -> Unit, onFound: (List<ImportedBook>) -> Unit, onFailed: () -> Unit) {
    val main = remember { Handler(Looper.getMainLooper()) }
    var reading by remember(attempt) { mutableStateOf(false) }
    DisposableEffect(attempt) {
        forgetSignIn()
        onDispose { forgetSignIn() }
    }
    AndroidView(
        factory = { ctx ->
            WebView(ctx).apply {
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                // The page talks back only through these three calls (progress, the books, or a failure).
                addJavascriptInterface(object {
                    @JavascriptInterface fun progress(done: Int, total: Int) = main.post { onProgress(done, total) }
                    @JavascriptInterface fun found(json: String) = main.post { onFound(books(json)) }
                    @JavascriptInterface fun failed() = main.post { reading = false; onFailed() }
                }, "QRKindle")
                webViewClient = object : WebViewClient() {
                    override fun onPageFinished(view: WebView, pageUrl: String?) {
                        val u = android.net.Uri.parse(pageUrl ?: return)
                        if (reading || u.host?.startsWith("read.amazon.") != true || u.path?.startsWith("/notebook") != true) return
                        // Signed in when the notebook's library list is on the page.
                        view.evaluateJavascript("!!document.querySelector('#kp-notebook-library, .kp-notebook-library-each-book')") { ready ->
                            if (ready != "true" || reading) return@evaluateJavascript
                            reading = true
                            onProgress(0, 0)
                            view.evaluateJavascript(SCRIPT, null)
                        }
                    }
                }
                loadUrl(url)
            }
        },
        modifier = Modifier.fillMaxSize(),
    )
}

/** "Piranesi (English Edition)" / "Circe: A Novel" → "Piranesi" / "Circe". */
private fun cleanTitle(t: String) = t.replace(Regex("\\s*\\((English Edition|Kindle Edition|[^)]*Edition)\\)", RegexOption.IGNORE_CASE), "")
    .replace(Regex(":\\s*A Novel$", RegexOption.IGNORE_CASE), "").trim()

private fun books(json: String): List<ImportedBook> = runCatching {
    val a = JSONArray(json)
    (0 until a.length()).mapNotNull { i ->
        val b = a.getJSONObject(i)
        val title = b.optString("title").trim().ifEmpty { return@mapNotNull null }
        val hs = b.optJSONArray("highlights")
        val highlights = (0 until (hs?.length() ?: 0)).mapNotNull { j ->
            val h = hs!!.getJSONObject(j)
            val text = h.optString("text").trim().ifEmpty { return@mapNotNull null }
            text to (if (h.isNull("page")) null else h.optInt("page"))
        }
        ImportedBook(cleanTitle(title), b.optString("author").trim(), null, null, ReadingStatus.Unsorted, null, null,
            BookSource.Kindle, BookFormat.Ebook, highlights)
    }
}.getOrDefault(emptyList())

/** Runs inside Amazon's notebook page: every book in the library (all pages), then each book's highlights (all pages). */
private const val SCRIPT = """
(async () => {
  try {
    const parse = async (url) => new DOMParser().parseFromString(await (await fetch(url, { credentials: 'include' })).text(), 'text/html');
    const books = [];
    let page = document;
    for (let i = 0; i < 60; i++) {
      page.querySelectorAll('.kp-notebook-library-each-book').forEach(el => {
        const asin = el.id;
        const title = (el.querySelector('h2') || {}).textContent || '';
        const author = ((el.querySelector('p') || {}).textContent || '').replace(/^\s*(By|Von|De|Di|Par|Por|著者)\s*:?\s*/i, '');
        if (asin && title.trim() && !books.some(b => b.asin === asin)) books.push({ asin, title: title.trim(), author: author.trim(), highlights: [] });
      });
      const next = page.querySelector('.kp-notebook-library-next-page-start');
      if (!next || !next.value) break;
      page = await parse('/notebook?library=list&token=' + encodeURIComponent(next.value));
    }
    for (let b = 0; b < books.length; b++) {
      const book = books[b];
      let url = '/notebook?asin=' + book.asin + '&contentLimitState=&';
      for (let p = 0; p < 40; p++) {
        const d = await parse(url);
        d.querySelectorAll('.a-row.a-spacing-base').forEach(row => {
          const hl = row.querySelector('#highlight, .kp-notebook-highlight');
          const text = hl ? hl.textContent.trim() : '';
          if (!text) return;
          const header = ((row.querySelector('#annotationHighlightHeader, .kp-notebook-metadata') || {}).textContent || '');
          const m = header.match(/(Page|Seite|Página|Pagina|Strona|ページ)\s*[:：]?\s*([0-9]+)/i);
          book.highlights.push({ text, page: m ? parseInt(m[2], 10) : null });
        });
        const tok = d.querySelector('.kp-notebook-annotations-next-page-start');
        const state = d.querySelector('.kp-notebook-content-limit-state');
        if (!tok || !tok.value) break;
        url = '/notebook?asin=' + book.asin + '&token=' + encodeURIComponent(tok.value) + '&contentLimitState=' + encodeURIComponent(state ? state.value : '');
      }
      QRKindle.progress(b + 1, books.length);
    }
    QRKindle.found(JSON.stringify(books));
  } catch (e) { QRKindle.failed(); }
})();
"""
