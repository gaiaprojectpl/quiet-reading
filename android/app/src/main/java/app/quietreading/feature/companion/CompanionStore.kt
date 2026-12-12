package app.quietreading.feature.companion

import android.content.Context
import android.util.Log
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import app.quietreading.QuietReadingApplication
import app.quietreading.data.Book
import app.quietreading.data.Prefs
import com.google.mlkit.genai.common.DownloadStatus
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.io.File

/**
 * The conversation, its state and Astrid's settings. Lives for the app process;
 * the chat text is kept on this phone for the chosen number of days (30 by default).
 */
class CompanionStore private constructor(context: Context) {
    enum class Phase { Idle, Thinking, Answering }

    private val prefs: Prefs = (context.applicationContext as QuietReadingApplication).env.prefs
    private val file = File(context.filesDir, "companion-chat.json")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val engine = OnDeviceCompanion()
    private var task: Job? = null

    val messages = mutableStateListOf<CompanionMessage>()
    var phase by mutableStateOf(Phase.Idle)
        private set
    var availability by mutableStateOf(Availability.Checking)
        private set
    /** Bytes downloaded / to download while the model is fetched (null = not downloading). */
    var download by mutableStateOf<Pair<Long, Long>?>(null)
        private set
    /** Held as state so "Turn on Astrid" switches to the chat straight away. */
    var isEnabled by mutableStateOf(false)
        private set
    var includeNotes by mutableStateOf(false)
        private set
    /** First name and "About me" for Astrid (off by default). */
    var includeProfile by mutableStateOf(false)
        private set
    var historyDays by mutableStateOf(30)
        private set
    var nudge by mutableStateOf(false)
        private set
    /** A question to ask as soon as the chat opens (Home nudge, starters from elsewhere). */
    var pendingPrompt by mutableStateOf<String?>(null)
    var loaded by mutableStateOf(false)
        private set
    /** Books the reader turned down (Settings › Books you said weren't for you). */
    var notForMe by mutableStateOf<List<String>>(emptyList())
        private set
    /** The last suggestion request, for "More like these" / "Something shorter". */
    private var lastRequest: AstridPicker.Request? = null
    /** The reader said no to an offer of book ideas: don't offer again in this conversation. */
    private var declinedOffer = false
    private val appContext = context.applicationContext
    /**
     * Astrid's short "getting to know you" in the first chat (Kaja, 30 Nov): 0 = may I ask?, 1 genres, 2 books & authors,
     * 3 not for you, 4 places & films. null = not running. Every answer goes to Profile › Your reading taste.
     */
    var tasteStep by mutableStateOf<Int?>(null)
        private set

    init {
        scope.launch {
            isEnabled = prefs.get(CompanionKeys.enabled, false)
            includeNotes = prefs.get(CompanionKeys.includeNotes, false)
            includeProfile = prefs.get(CompanionKeys.includeProfile, false)
            AstridReaders.load(appContext)
            historyDays = prefs.get(CompanionKeys.historyDays, 30)
            nudge = prefs.get(CompanionKeys.nudge, false)
            notForMe = prefs.get(CompanionKeys.notForMe, "").split("\n").filter { it.isNotBlank() }
            load()
            loaded = true
            refreshAvailability()
        }
    }

    fun changeEnabled(on: Boolean) {
        isEnabled = on
        scope.launch { prefs.set(CompanionKeys.enabled, on) }
        if (!on) deleteHistory()
    }

    fun changeIncludeNotes(on: Boolean) { includeNotes = on; scope.launch { prefs.set(CompanionKeys.includeNotes, on) } }
    fun changeIncludeProfile(on: Boolean) { includeProfile = on; scope.launch { prefs.set(CompanionKeys.includeProfile, on) } }

    /** Settings › Books you said weren't for you › Forget (one title, or all with null). */
    fun forget(title: String?) {
        notForMe = if (title == null) emptyList() else notForMe.filter { it != title }
        scope.launch { prefs.set(CompanionKeys.notForMe, notForMe.joinToString("\n")) }
    }

    fun changeNudge(on: Boolean) { nudge = on; scope.launch { prefs.set(CompanionKeys.nudge, on) } }
    fun changeHistoryDays(days: Int) {
        historyDays = days
        scope.launch { prefs.set(CompanionKeys.historyDays, days) }
        if (days == 0) deleteHistory() else save()
    }

    fun refreshAvailability() {
        scope.launch { if (download == null) availability = engine.availability() }
    }

    /** One-time Gemini Nano download, with progress. */
    fun startDownload() {
        if (download != null) return
        download = 0L to 0L
        availability = Availability.Downloading
        scope.launch {
            var total = 0L
            runCatching {
                engine.download().collect { s ->
                    when (s) {
                        is DownloadStatus.DownloadStarted -> { total = s.bytesToDownload; download = 0L to total }
                        is DownloadStatus.DownloadProgress -> download = s.totalBytesDownloaded to total
                        is DownloadStatus.DownloadCompleted -> { download = null; availability = Availability.Available }
                        is DownloadStatus.DownloadFailed -> { download = null; availability = Availability.Downloadable }
                    }
                }
            }.onFailure { Log.w("Astrid", "download failed", it); download = null; availability = engine.availability() }
            if (download != null) { download = null; availability = engine.availability() }
        }
    }

    // Asking

    fun send(text: String, books: List<Book>, goal: Int) {
        val question = text.trim()
        if (question.isEmpty() || phase != Phase.Idle) return
        messages += CompanionMessage(CompanionMessage.Role.Me, question)
        if (isGuided) { tasteStep = null; runGuided(question, books, goal); return }
        if (tasteStep != null) { answerTaste(question); return }
        // "Yes" to adding her one card ("Would you like to add it to your Want to read?").
        val last = messages.dropLast(1).lastOrNull()
        val pick = last?.picks?.singleOrNull()
        if (last?.role == CompanionMessage.Role.Companion && last.offersAdd && pick?.state == CompanionPick.State.Open &&
            CompanionConversation.classify(question) == CompanionConversation.Intent.Yes) {
            pendingAdd = pick to last
            return
        }
        run(question, books, goal)
    }

    /** A typed "yes" to her one card: the chat screen saves the book, then calls [confirmAdd]. */
    var pendingAdd by mutableStateOf<Pair<CompanionPick, CompanionMessage>?>(null)

    fun confirmAdd(title: String) {
        pendingAdd = null
        messages += CompanionMessage(CompanionMessage.Role.Companion, "Lovely choice. *$title* is waiting on your Want to read list.")
        save()
    }

    // Getting to know you (Kaja, 30 Nov)

    /** First chat, nothing known yet: ask once, gently, and let the reader skip. */
    fun startGettingToKnow() {
        scope.launch {
            // Guided Astrid can't take typed answers, so the questions wait for a phone with Gemini Nano.
            if (isGuided || messages.isNotEmpty() || prefs.get(app.quietreading.data.ReadingTaste.askedKey, false)) return@launch
            if (!app.quietreading.data.ReadingTaste.load(prefs).isEmpty) return@launch
            prefs.set(app.quietreading.data.ReadingTaste.askedKey, true)
            tasteStep = 0
            messages += CompanionMessage(CompanionMessage.Role.Companion,
                "Before we start, may I ask a few quick things about what you like to read? It helps me find books you’ll love. You can skip any of it and add it later in your profile.",
                followUps = listOf("Yes, ask me", "Skip for now"))
            save()
        }
    }

    private fun answerTaste(answer: String) {
        val l = answer.lowercase()
        val step = tasteStep ?: 0
        // "No sad endings" answers the "rather not read" question; it isn't a "no" to the question.
        val skipped = listOf("skip", "not now", "no thanks", "no thank you", "maybe later", "pass", "next").any { it in l } ||
            (step != 3 && CompanionConversation.classify(answer) == CompanionConversation.Intent.No)
        fun reply(text: String, follow: List<String> = emptyList()) {
            messages += CompanionMessage(CompanionMessage.Role.Companion, text, followUps = follow); save()
        }
        // An insult or sexual message is never saved as a taste answer; the question stays open.
        if (CompanionSafety.crossesLine(answer)) { reply(CompanionSafety.boundaryLine); return }
        if (step == 0 && skipped) {
            tasteStep = null
            reply("Of course. You can tell me any time, or add it in your profile. Where shall we start?")
            return
        }
        val next = step + 1
        tasteStep = if (next <= 4) next else null
        scope.launch {
            if (!skipped) {
                val t = app.quietreading.data.ReadingTaste
                val now = t.load(prefs)
                when (step) {
                    1 -> {
                        val found = t.genres(answer)
                        // Words that aren't genres ("books that make me cry") still help: keep them with favourites.
                        t.save(prefs, if (found.isNotEmpty()) now.copy(genres = found) else now.copy(favourites = answer))
                    }
                    2 -> t.save(prefs, now.copy(favourites = listOfNotNull(now.favourites, answer).joinToString("; ")))
                    3 -> t.save(prefs, now.copy(avoid = answer))
                    4 -> t.save(prefs, now.copy(worlds = answer))
                }
            }
            delay(400)
            when (next) {
                1 -> reply("Lovely. Which kinds of books do you enjoy most?", listOf("Fantasy", "Literary", "Mystery", "Skip"))
                2 -> reply("Are there books or authors you’ve loved? A few names are plenty.", listOf("Skip"))
                3 -> reply("Is there anything you’d rather not read?", listOf("No sad endings", "No horror", "Skip"))
                4 -> reply("Last one, just for fun: places you’d love to visit, or films and series you love? I can find books set there, or with the same feeling.", listOf("Skip"))
                else -> {
                    messages += CompanionMessage(CompanionMessage.Role.Companion,
                        "Thank you. I’ve saved this in your profile, where you can change it any time. Shall I find your next book?", offersBooks = true)
                    save()
                }
            }
        }
    }

    /** "Not sent · Tap to try again". */
    fun retry(message: CompanionMessage, books: List<Book>, goal: Int) {
        val i = messages.indexOfFirst { it.id == message.id }
        if (i < 0 || phase != Phase.Idle) return
        messages[i] = messages[i].copy(status = CompanionMessage.Status.Done)
        if (i + 1 < messages.size && messages[i + 1].status == CompanionMessage.Status.Failed) messages.removeAt(i + 1)
        run(message.text, books, goal)
    }

    fun stop() {
        task?.cancel()
        task = null
        val last = messages.lastIndex
        if (last >= 0 && messages[last].status == CompanionMessage.Status.Streaming) messages[last] = messages[last].copy(status = CompanionMessage.Status.Done)
        phase = Phase.Idle
    }

    /** Guided Astrid: no Gemini Nano here (or it's still downloading), so she works with tap choices. */
    val isGuided: Boolean get() = availability != Availability.Available && availability != Availability.Checking

    /** The last shelf request in guided mode, so "More like these" builds on it. */
    private var guidedRequest: AstridPicker.Request? = null

    /** Guided Astrid: one tap, one answer from [GuidedAstrid] (no model). */
    private fun runGuided(choice: String, books: List<Book>, goal: Int) {
        phase = Phase.Thinking
        task = scope.launch {
            try {
                val taste = app.quietreading.data.ReadingTaste.load(prefs)
                val context = withContext(Dispatchers.Default) {
                    CompanionContext(books, goal, false, notForMe, emptyList(), taste, null, null, appContext)
                }
                delay(400)
                val (message, request) = GuidedAstrid.answer(choice, context, guidedRequest, appContext)
                if (request != null) guidedRequest = request
                messages += message
            } finally {
                phase = Phase.Idle
                save()
            }
        }
    }

    private fun run(question: String, books: List<Book>, goal: Int) {
        phase = Phase.Thinking
        // 👍 / 👎 shape the next answers.
        val liked = messages.filter { it.feedback == 1 }.flatMap { m -> m.picks.map { it.title } }
        val disliked = messages.filter { it.feedback == -1 }.flatMap { m -> m.picks.map { it.title } }
        val history = messages.dropLast(1).takeLast(6).toList()
        val lastAstrid = messages.dropLast(1).lastOrNull { it.role == CompanionMessage.Role.Companion }
        task = scope.launch {
            try {
                val taste = app.quietreading.data.ReadingTaste.load(prefs)
                val first = if (includeProfile) prefs.get(app.quietreading.data.Keys.name, "").split(" ").firstOrNull()?.ifEmpty { null } else null
                val about = if (includeProfile) prefs.get(app.quietreading.data.Keys.about, "").ifEmpty { null }?.take(200) else null
                val context = withContext(Dispatchers.Default) {
                    CompanionContext(books, goal, includeNotes, notForMe + disliked, liked, taste, first, about, appContext)
                }
                // Persona v0.4 · natural answers first (greetings, who are you, thanks, goals, heavy news…): no model, no cards.
                val intent = CompanionConversation.classify(question)
                if (intent == CompanionConversation.Intent.No && lastAstrid?.offersBooks == true) declinedOffer = true
                val alreadyAsked = lastAstrid?.askedPreference == true
                // "Is it good?": what readers say, from catalogue data only (never her own opinion).
                if (intent is CompanionConversation.Intent.Opinion) {
                    val title = intent.title ?: bookInTalk(question, lastAstrid?.text, context)
                    if (title != null) { messages += AstridReaders.answer(title, context); return@launch }
                }
                if (!(intent == CompanionConversation.Intent.VagueRequest && alreadyAsked)) {
                    CompanionConversation.reply(intent, context, includeNotes, includeProfile)?.let {
                        delay(500)
                        messages += it
                        return@launch
                    }
                }
                // Suggest only when asked, after a yes to an offer, or right after her one question.
                val saidYes = intent == CompanionConversation.Intent.Yes && lastAstrid?.offersBooks == true
                val rereads = CompanionConversation.asksReread(question)
                val mode = if (saidYes || alreadyAsked || intent == CompanionConversation.Intent.VagueRequest) CompanionConversation.Mode.Suggest(rereads)
                    else CompanionConversation.Mode.Converse(mayOffer = !declinedOffer)
                if (AstridPicker.asksForBooks(question) || mode is CompanionConversation.Mode.Suggest) {
                    val basis = if (saidYes || alreadyAsked) question + " " + lastAstrid?.text.orEmpty() else question
                    val req = AstridPicker.request(basis, lastRequest)
                    AstridPicker.suggest(question, context, req, rereads, appContext)?.let { (message, next) ->
                        lastRequest = next
                        messages += message
                        return@launch
                    }
                }
                if (availability != Availability.Available) {
                    availability = engine.availability()
                    if (availability != Availability.Available) {
                        delay(700)
                        messages += CompanionFallback.unavailable(availability)
                        return@launch
                    }
                }
                var reply = CompanionMessage(CompanionMessage.Role.Companion, "", status = CompanionMessage.Status.Streaming)
                withContext(Dispatchers.Default) {
                var asked = if (saidYes) "Yes, please suggest a few books. (" + lastAstrid?.text.orEmpty() + ")" else question
                // Book talk: real facts about the book being discussed, so her "one small thought" is true.
                if (mode is CompanionConversation.Mode.Converse) bookInTalk(question, lastAstrid?.text, context)?.let { t ->
                    facts(t)?.let { asked += "\n\n(Facts about *$t* from the catalogue, use at most one small one and never spoil beyond what the reader said: $it)" }
                }
                engine.answer(asked, context, history, mode).collect { partial ->
                        withContext(Dispatchers.Main) { show(partial, reply).let { reply = it } }
                    }
                }
                if (messages.none { it.id == reply.id }) {
                    messages += CompanionMessage(CompanionMessage.Role.Companion, "I couldn’t find a good answer to that. Would you ask me another way?")
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: CompanionError) {
                messages += CompanionMessage(CompanionMessage.Role.Companion, e.message.orEmpty())
            } catch (e: Exception) {
                Log.e("Astrid", "Companion failed", e)
                // Flow 12 › Something went wrong: the question stays, marked "Not sent".
                val last = messages.indexOfLast { it.role == CompanionMessage.Role.Me }
                if (last >= 0) {
                    messages[last] = messages[last].copy(status = CompanionMessage.Status.Failed)
                    messages += CompanionMessage(CompanionMessage.Role.Companion, "Something went wrong on my side. Your message is saved; shall I try again?", status = CompanionMessage.Status.Failed)
                }
            } finally {
                phase = Phase.Idle
                save()
            }
        }
    }

    /** Streams the answer in (all at once with Reduce Motion handled by the view's fade). */
    private fun show(p: CompanionPartial, reply: CompanionMessage): CompanionMessage {
        var r = reply.copy(text = p.text)
        val i = messages.indexOfFirst { it.id == r.id }
        if (p.isFinal) {
            r = r.copy(text = if (p.picks.isEmpty()) CompanionText.talk(p.text).ifEmpty { p.text } else p.text, picks = p.picks,
                followUps = p.followUps, showGoal = p.showGoal, offersBooks = p.offersBooks, status = CompanionMessage.Status.Done)
        }
        if (i < 0) {
            if (r.text.isEmpty() && !p.isFinal) return r
            phase = Phase.Answering
            messages += r
        } else {
            messages[i] = r
        }
        return r
    }

    /** The book being talked about: named in the question, or in Astrid's last message ("You finished *X*…"). */
    private fun bookInTalk(question: String, last: String?, c: CompanionContext): String? {
        val q = CompanionContext.key(question)
        (c.finished + c.reading + c.wantToRead).firstOrNull { it.title.length > 3 && q.contains(CompanionContext.key(it.title)) }?.let { return it.title }
        return last?.let { Regex("\\*([^*]+)\\*").find(it)?.groupValues?.get(1) }
    }

    /** First sentences of a book's description (Open Library, Google Books), at most ~280 characters. */
    private suspend fun facts(title: String): String? {
        val book = runCatching {
            app.quietreading.feature.explore.ExploreCatalog.search(title,
                app.quietreading.feature.explore.ExploreFilters(language = app.quietreading.feature.explore.ExploreLanguage.Any),
                app.quietreading.feature.explore.ExploreSort.BestMatch, limit = 1).books.firstOrNull()
        }.getOrNull() ?: return null
        if (!CompanionContext.key(book.title).startsWith(CompanionContext.key(title).take(8))) return null
        val about = app.quietreading.feature.explore.ExploreCatalog.description(book) ?: return null
        val out = StringBuilder()
        for (sentence in about.split(". ")) if (out.length + sentence.length < 280) out.append(sentence).append(". ")
        return out.toString().trim().ifEmpty { about.take(280) }
    }

    // Picks & feedback

    fun setPick(pick: CompanionPick, message: CompanionMessage, state: CompanionPick.State) {
        val m = messages.indexOfFirst { it.id == message.id }
        if (m < 0) return
        val current = messages[m]
        val othersDeclined = current.picks.any { it.state == CompanionPick.State.NotForMe && it.id != pick.id }
        messages[m] = current.copy(picks = current.picks.map { if (it.id == pick.id) it.copy(state = state) else it })
        if (state == CompanionPick.State.NotForMe) {
            notForMe = (notForMe + pick.title).takeLast(50)
            scope.launch { prefs.set(CompanionKeys.notForMe, notForMe.joinToString("\n")) }
            // Astrid · key line "Not for me" (only once per answer).
            if (!othersDeclined) messages.add(m + 1, CompanionMessage(CompanionMessage.Role.Companion, "Thank you for telling me. I’ll remember that and find something different."))
        }
        save()
    }

    fun rate(message: CompanionMessage, value: Int) {
        val i = messages.indexOfFirst { it.id == message.id }
        if (i < 0) return
        messages[i] = messages[i].copy(feedback = if (messages[i].feedback == value) 0 else value)
        save()
    }

    // History (kept on this phone only)

    fun save() {
        if (historyDays <= 0) return
        val kept = messages.filter { it.status != CompanionMessage.Status.Streaming }.map { it.json() }
        scope.launch(Dispatchers.IO) { runCatching { file.writeText(JSONArray(kept).toString()) } }
    }

    private suspend fun load() {
        if (historyDays <= 0) return
        val saved = withContext(Dispatchers.IO) {
            runCatching { JSONArray(file.readText()) }.getOrNull()?.let { a -> (0 until a.length()).mapNotNull { CompanionMessage.from(a.getJSONObject(it)) } }
        } ?: return
        val cutoff = System.currentTimeMillis() - historyDays * 86_400_000L
        messages.clear()
        messages += saved.filter { it.date >= cutoff }
    }

    fun deleteHistory() {
        stop()
        messages.clear()
        declinedOffer = false
        lastRequest = null
        tasteStep = null
        scope.launch(Dispatchers.IO) { file.delete() }
    }

    companion object {
        @Volatile private var instance: CompanionStore? = null
        fun get(context: Context): CompanionStore = instance ?: synchronized(this) {
            instance ?: CompanionStore(context.applicationContext).also { instance = it }
        }
    }
}

@Composable
fun rememberCompanion(): CompanionStore {
    val context = LocalContext.current
    return remember { CompanionStore.get(context) }
}
