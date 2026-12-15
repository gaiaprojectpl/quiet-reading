package app.quietreading.feature.friends

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.foundation.layout.size
import app.quietreading.designsystem.components.QsSegmented
import app.quietreading.designsystem.components.QsIconButton
import androidx.compose.ui.unit.dp
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavType
import androidx.navigation.compose.composable
import androidx.navigation.navArgument
import app.quietreading.R
import app.quietreading.app.AppNav
import app.quietreading.data.Book
import app.quietreading.data.BookEntity
import app.quietreading.data.Friend
import app.quietreading.data.matches
import app.quietreading.data.Handle
import app.quietreading.data.Keys
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.data.SocialStore
import app.quietreading.data.Tandem
import app.quietreading.data.TandemNote
import app.quietreading.data.rememberPref
import app.quietreading.data.rememberSocial
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.BookCover
import app.quietreading.designsystem.components.ChipFlow
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.NoticeKind
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsButtonSize
import app.quietreading.designsystem.components.QsCard
import app.quietreading.designsystem.components.QsChip
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.QsListCard
import app.quietreading.designsystem.components.QsListRow
import app.quietreading.designsystem.components.QsProgressBar
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.designsystem.semibold
import app.quietreading.feature.book.QsSheet
import app.quietreading.feature.settings.AvatarView
import app.quietreading.feature.settings.QsDialog
import kotlinx.coroutines.launch

/** Figma › Mockups › 5.3 Friends & tandem reading (Android). */
object FriendsRoutes {
    const val FRIENDS = "friends"
    const val FIND = "friends/find"
    const val PROFILE = "friends/profile/{id}"
    fun profile(id: String) = "friends/profile/$id"
    const val TANDEM = "tandem/{bookId}"
    fun tandem(bookId: Long) = "tandem/$bookId"
}

fun NavGraphBuilder.friendsGraph(nav: AppNav) {
    composable(FriendsRoutes.FRIENDS) { FriendsScreen(nav) }
    composable(FriendsRoutes.FIND) { FindPeopleScreen(nav) }
    composable(FriendsRoutes.PROFILE, listOf(navArgument("id") { type = NavType.StringType })) {
        FriendProfileScreen(nav, it.arguments?.getString("id").orEmpty())
    }
    composable(FriendsRoutes.TANDEM, listOf(navArgument("bookId") { type = NavType.LongType })) {
        TandemScreen(nav, it.arguments?.getLong("bookId") ?: 0)
    }
}

@Composable
private fun SectionLabel(text: String) {
    Text(text.uppercase(), style = QsType.caption.semibold(), color = QsTheme.colors.ink2,
        modifier = Modifier.padding(top = QsSpace.s8).semantics { heading() })
}

@Composable
fun PersonRow(f: Friend, line: String, modifier: Modifier = Modifier, trailing: @Composable () -> Unit = {}) {
    val c = QsTheme.colors
    Row(modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid).padding(vertical = QsSpace.s4),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
        AvatarView(null, f.name, QsSpace.s48)
        Column(Modifier.weight(1f)) {
            Text(f.name, style = QsType.body.medium(), color = c.ink)
            Text(line, style = QsType.footnote, color = c.ink2)
        }
        trailing()
    }
}

/** Step 2 · Friends: invite link, Find people, tandem invites, requests, friends. */
@Composable
fun FriendsScreen(nav: AppNav) {
    val c = QsTheme.colors
    val social = rememberSocial()
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val books by env.library.books.collectAsState(initial = emptyList())
    val (handle, setHandle) = rememberPref(Keys.handle, "")
    val (name, _) = rememberPref(Keys.name, "")
    val current = books.filter { it.status == ReadingStatus.Reading }.maxByOrNull { it.entity.lastUpdated }
    LaunchedEffect(handle, name) { if (handle.isEmpty()) setHandle(Handle.make(name)) }

    var showQr by remember { mutableStateOf(false) }
    FlowScreen("Friends", onBack = nav::back, backLabel = "Back to Profile") {
        QsCard {
            Text("Read with people you know", style = QsType.body.semibold(), color = c.ink)
            Text("Send your link. Nobody can add you without it, unless your profile is public.", style = QsType.subheadline, color = c.ink2)
            QsButton("Share my link", {
                val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, "Read with me on Quiet Reading. I’m @$handle. ${SocialStore.inviteLink(handle)}")
                context.startActivity(Intent.createChooser(send, "Share my link"))
            }, Modifier.fillMaxWidth())
            QsButton("Show my QR code", { showQr = true }, Modifier.fillMaxWidth(), kind = QsButtonKind.Secondary)
        }
        if (showQr) QrSheet(handle) { showQr = false }
        QsListCard(rows = listOf({ QsListRow(R.drawable.ic_qs_search, "Find people", subtitle = "By their exact @name") { nav.controller.navigate(FriendsRoutes.FIND) } }))
        if (social.incoming.isNotEmpty()) {
            SectionLabel("Tandem invites")
            social.incoming.forEach { t ->
                val f = social.friend(t.friendId) ?: return@forEach
                QsCard {
                    Text("${f.name} wants to read ${t.bookTitle} with you", style = QsType.body.medium(), color = c.ink)
                    Text("${t.bookAuthor} · ${f.name} is on page ${t.friendPage}. The book goes to your Reading now.", style = QsType.footnote, color = c.ink2)
                    QsButton("Start the tandem", {
                        scope.launch {
                            val existing = books.firstOrNull { it.title.equals(t.bookTitle, true) && it.author.equals(t.bookAuthor, true) }
                            val key = if (existing != null) {
                                if (existing.status != ReadingStatus.Reading) env.library.save(existing.entity.copy(status = ReadingStatus.Reading.raw))
                                existing.matchKey
                            } else {
                                env.library.add(BookEntity(title = t.bookTitle, author = t.bookAuthor, pageCount = t.pageCount, status = ReadingStatus.Reading.raw))
                                "t:${t.bookTitle.lowercase()}|${t.bookAuthor.lowercase()}"
                            }
                            social.start(t, key)
                            notifier.show("Reading in tandem with ${f.name}", "${t.bookTitle} is in your Reading now.")
                        }
                    }, Modifier.fillMaxWidth())
                    QsButton("Not now", { social.decline(t) }, Modifier.fillMaxWidth(), kind = QsButtonKind.Secondary)
                }
            }
        }
        if (social.requests.isNotEmpty()) {
            SectionLabel("Requests · ${social.requests.size}")
            social.requests.forEach { f ->
                PersonRow(f, if (f.inCommon > 0) "@${f.handle} · ${f.inCommon} in common" else "@${f.handle}") {
                    QsButton("Accept", { social.accept(f); notifier.show("You and ${f.name} are friends", "You can see what each other is reading.") },
                        Modifier.width(IntrinsicSize.Max), size = QsButtonSize.Small)
                    QsButton("Ignore", { social.ignore(f) }, Modifier.width(IntrinsicSize.Max), kind = QsButtonKind.Text, size = QsButtonSize.Small)
                }
            }
        }
        if (social.friends.isEmpty()) {
            Text("No friends here yet", style = QsTheme.headline(22), color = c.ink, modifier = Modifier.semantics { heading() })
            Text("Friends need an account, which comes with sync. Until then you can try it all with sample friends. Nothing leaves your phone.",
                style = QsType.subheadline, color = c.ink2)
            QsButton("Try with sample friends", { social.useSample(current) }, Modifier.fillMaxWidth(), kind = QsButtonKind.Secondary)
        } else {
            SectionLabel("Friends · ${social.friends.size}")
            social.friends.forEach { f ->
                val t = social.tandems.firstOrNull { it.friendId == f.id && it.status == "active" }
                val line = t?.let { "In tandem: ${it.bookTitle}" } ?: f.readingTitle?.let { "Reading $it" } ?: "@${f.handle}"
                PersonRow(f, line, Modifier.pressable(label = "Open ${f.name}'s profile") { nav.controller.navigate(FriendsRoutes.profile(f.id)) }) {
                    QsIcon(R.drawable.ic_qs_chevron, tint = c.ink2, size = QsSize.iconS)
                }
            }
        }
        if (social.isSample) QsButton("Remove sample friends", { social.clearSample() }, Modifier.fillMaxWidth(), kind = QsButtonKind.Text, size = QsButtonSize.Small)
    }
}

/** Step 3 · Find people: exact @name only. */
@Composable
fun FindPeopleScreen(nav: AppNav) {
    val c = QsTheme.colors
    val social = rememberSocial()
    var query by rememberSaveable { mutableStateOf("") }
    FlowScreen("Find people", onBack = nav::back, backLabel = "Back to Friends") {
        app.quietreading.feature.book.QsTextField(query, { query = it }, "Their exact @name")
        val f = social.search(query)
        if (f != null) {
            PersonRow(f, if (f.inCommon > 0) "@${f.handle} · ${f.inCommon} in common" else "@${f.handle}",
                Modifier.pressable(label = "Open ${f.name}'s profile") { nav.controller.navigate(FriendsRoutes.profile(f.id)) }) {
                when {
                    social.isFriend(f.id) -> Text("Friends", style = QsType.footnote.semibold(), color = c.accentInk)
                    social.isRequested(f.id) -> Text("Requested", style = QsType.footnote.semibold(), color = c.ink2)
                    else -> QsButton("Add friend", { social.sendRequest(f) }, Modifier.width(IntrinsicSize.Max), size = QsButtonSize.Small)
                }
            }
        } else if (Handle.clean(query).length >= Handle.MIN) {
            Text("No one with that @name can be found. Check the spelling, or send them your link instead.", style = QsType.subheadline, color = c.ink2)
        }
        Text("Only an exact @name finds someone, and only if their profile is public. Their shelves stay hidden until you’re friends.",
            style = QsType.footnote, color = c.ink2)
    }
}

/**
 * Step 4 / 5 · Someone's public profile (Kaja, 15 Dec 2026), same as iOS: who they are, what they read, what you share.
 * Friends see everything they share. A public profile you aren't friends with shows the basics (about, books this year,
 * favourite genres); a private one only their name until you're friends.
 */
@Composable
fun FriendProfileScreen(nav: AppNav, id: String) {
    val c = QsTheme.colors
    val social = rememberSocial()
    val notifier = LocalNotifier.current
    val env = LocalApp.current
    val books by env.library.books.collectAsState(initial = emptyList())
    val sample = SocialStore.SAMPLE.firstOrNull { it.id == id }
    // Sample friends saved before profiles had details get them from the sample directory.
    val saved = social.friend(id)
    val f = (saved ?: sample)?.let { p ->
        if (sample == null) p else p.copy(
            about = p.about ?: sample.about, booksThisYear = p.booksThisYear ?: sample.booksThisYear,
            recentlyFinished = p.recentlyFinished.ifEmpty { sample.recentlyFinished },
            favouriteGenres = p.favouriteGenres.ifEmpty { sample.favouriteGenres },
        )
    } ?: return
    val friends = social.isFriend(f.id)
    var picking by remember { mutableStateOf(false) }
    var bookQuery by remember { mutableStateOf("") }
    var inviteBook by remember { mutableStateOf<Book?>(null) }
    var confirmBlock by remember { mutableStateOf(false) }
    val together = social.tandems.filter { it.friendId == f.id && it.status != "incoming" }

    @Composable
    fun bookRow(title: String, author: String, line: String, onClick: (() -> Unit)? = null) {
        val local = books.firstOrNull { it.title.equals(title, ignoreCase = true) && it.entity.coverFile != null }
        val url by androidx.compose.runtime.produceState<String?>(null, title, local) {
            if (local == null) value = app.quietreading.data.BookSearch.coverUrl(title, author)
        }
        Row(
            Modifier.fillMaxWidth().let { m -> if (onClick != null) m.pressable(label = "Open the tandem", onClick = onClick) else m }
                .semantics(mergeDescendants = true) {},
            horizontalArrangement = Arrangement.spacedBy(QsSpace.s12), verticalAlignment = Alignment.CenterVertically,
        ) {
            BookCover(local?.entity?.coverFile, title, width = QsSize.coverS, url = url)
            Column(Modifier.weight(1f)) {
                Text(title, style = QsType.body.medium(), color = c.ink)
                Text(line, style = QsType.footnote, color = c.ink2)
            }
        }
    }

    @Composable
    fun genres(list: List<String>) {
        ChipFlow {
            list.forEach { g ->
                Text(g, style = QsType.subheadline.medium(), color = c.ink,
                    modifier = Modifier.padding(vertical = QsSpace.s4).background(c.soft2, RoundedCornerShape(50))
                        .padding(horizontal = QsSpace.s12, vertical = QsSpace.s8))
            }
        }
    }

    @Composable
    fun stat(value: String, label: String, modifier: Modifier) {
        Column(
            modifier.heightIn(min = QsSize.touchAndroid).background(c.surface, RoundedCornerShape(QsTheme.shapes.card))
                .padding(vertical = QsSpace.s12, horizontal = QsSpace.s4).semantics(mergeDescendants = true) {},
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s2),
        ) {
            Text(value, style = QsTheme.headline(24), color = c.ink)
            Text(label, style = QsType.caption, color = c.ink2, textAlign = TextAlign.Center)
        }
    }

    FlowScreen(null, onBack = nav::back) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
            AvatarView(null, f.name, QsSpace.s80)
            Text(f.name, style = QsTheme.headline(28), color = c.ink, modifier = Modifier.semantics { heading() })
            val since = java.time.Instant.ofEpochMilli(f.since).atZone(java.time.ZoneId.systemDefault())
                .format(java.time.format.DateTimeFormatter.ofPattern("MMMM yyyy", java.util.Locale.getDefault()))
            Text(if (friends) "@${f.handle} · friends since $since" else "@${f.handle}", style = QsType.subheadline, color = c.ink2, textAlign = TextAlign.Center)
            if ((friends || f.isPublic) && !f.about.isNullOrBlank())
                Text(f.about, style = QsType.body, color = c.ink, textAlign = TextAlign.Center, modifier = Modifier.padding(top = QsSpace.s4))
        }
        if (friends || f.isPublic) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
                stat(f.booksThisYear?.toString() ?: "–", "books this year", Modifier.weight(1f))
                stat("${f.inCommon}", "books in common", Modifier.weight(1f))
                if (friends) stat("${together.size}", if (together.size == 1) "tandem together" else "tandems together", Modifier.weight(1f))
            }
        }
        if (friends) {
            f.readingTitle?.let { title ->
                SectionLabel("Reading now")
                bookRow(title, f.readingAuthor.orEmpty(), listOfNotNull(f.readingAuthor, f.readingPercent?.let { "$it%" }).joinToString(" · "))
            }
            QsButton("Invite to tandem", { picking = true }, Modifier.fillMaxWidth())
            if (together.isNotEmpty()) {
                SectionLabel("Reading together")
                together.forEach { t ->
                    val mine = books.firstOrNull { it.matchKey == t.bookKey }
                    bookRow(t.bookTitle, t.bookAuthor, "${f.name} is on page ${t.friendPage}",
                        onClick = mine?.let { b -> { nav.controller.navigate(FriendsRoutes.tandem(b.id)) } })
                }
            }
            if (f.recentlyFinished.isNotEmpty()) {
                SectionLabel("Recently finished")
                f.recentlyFinished.forEach { b ->
                    val stars = b.stars?.let { s -> " · ${if (s % 1.0 == 0.0) s.toInt().toString() else s.toString()} stars" }.orEmpty()
                    bookRow(b.title, b.author, b.author + stars)
                }
            }
            if (f.favouriteGenres.isNotEmpty()) { SectionLabel("Likes to read"); genres(f.favouriteGenres) }
            if (f.sharedShelves.isNotEmpty()) {
                SectionLabel("Shelves ${f.name} shares")
                QsListCard(rows = f.sharedShelves.toSortedMap().map { (n, count) -> @Composable { QsListRow(R.drawable.ic_qs_bookmark, n, subtitle = "$count books") } })
            }
            QsButton("Remove friend", { social.remove(f); notifier.show("${f.name} removed", "They aren’t told.", NoticeKind.Info); nav.back() },
                Modifier.fillMaxWidth(), kind = QsButtonKind.Text, size = QsButtonSize.Small)
            QsButton("Block", { confirmBlock = true }, Modifier.fillMaxWidth(), kind = QsButtonKind.Text, size = QsButtonSize.Small)
            QsButton("Report", { notifier.show("Thanks for telling us", "We’ll look at it. ${f.name} isn’t told.", NoticeKind.Info) },
                Modifier.fillMaxWidth(), kind = QsButtonKind.Text, size = QsButtonSize.Small)
        } else {
            if (f.isPublic && f.favouriteGenres.isNotEmpty()) { SectionLabel("Likes to read"); genres(f.favouriteGenres) }
            QsCard {
                Text(if (f.isPublic) "Become friends to see more" else "${f.name} keeps their shelves to themselves", style = QsType.body.medium(), color = c.ink)
                Text("Once you’re friends, you’ll see what they’re reading and the shelves they share.", style = QsType.footnote, color = c.ink2)
            }
            if (social.isRequested(f.id)) Text("Request sent. You’ll be friends when ${f.name} says yes.", style = QsType.subheadline, color = c.ink2)
            else QsButton("Add friend", { social.sendRequest(f) }, Modifier.fillMaxWidth())
        }
    }
    if (picking) QsSheet(onDismiss = { picking = false }) {
        Text("Which book with ${f.name}?", style = QsTheme.headline(24), color = c.ink)
        val choices = books.filter { it.status == ReadingStatus.Reading || it.status == ReadingStatus.ToRead }
        if (choices.isEmpty()) Text("Add a book to Reading or Want to read first.", style = QsType.subheadline, color = c.ink2)
        if (choices.size > 1) app.quietreading.feature.add.QsTextField(bookQuery, { bookQuery = it }, "Search your books",
            leadingIcon = R.drawable.ic_qs_search, capitalization = androidx.compose.ui.text.input.KeyboardCapitalization.None)
        val q = bookQuery.trim()
        val shownBooks = choices.filter { q.isEmpty() || it.title.contains(q, ignoreCase = true) || it.author.contains(q, ignoreCase = true) }
        if (choices.isNotEmpty() && shownBooks.isEmpty())
            Text("Nothing on Reading or Want to read matches “$q”.", style = QsType.subheadline, color = c.ink2)
        shownBooks.forEach { b ->
            Row(Modifier.fillMaxWidth().pressable(label = b.title) { picking = false; inviteBook = b }.padding(vertical = QsSpace.s4),
                horizontalArrangement = Arrangement.spacedBy(QsSpace.s12), verticalAlignment = Alignment.CenterVertically) {
                BookCover(b.entity.coverFile, b.title, width = QsSize.coverS)
                Column { Text(b.title, style = QsType.body.medium(), color = c.ink); Text(b.author, style = QsType.footnote, color = c.ink2) }
            }
        }
    }
    inviteBook?.let { b -> TandemInviteSheet(b, preselected = f) { inviteBook = null } }
    if (confirmBlock) QsDialog("Block ${f.name}?", "You won’t be friends, any tandem ends, and they can’t find or add you. They aren’t told.",
        "Block", { social.block(f); confirmBlock = false; nav.back() }, "Cancel", { confirmBlock = false }, destructive = true)
}

/** Tandem step 2 · Choose a friend + optional pace. */
@Composable
fun TandemInviteSheet(book: Book, preselected: Friend? = null, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val social = rememberSocial()
    val notifier = LocalNotifier.current
    var chosen by remember { mutableStateOf(preselected?.id ?: social.friends.singleOrNull()?.id) }
    var query by remember { mutableStateOf("") }
    var withDate by remember { mutableStateOf(false) }
    var finishBy by remember { mutableStateOf(System.currentTimeMillis() + 30L * 86_400_000) }
    var pickingDate by remember { mutableStateOf(false) }
    val df = java.text.SimpleDateFormat("d MMMM yyyy", java.util.Locale.getDefault())
    if (pickingDate) FinishByPicker(finishBy, onPick = { finishBy = it; withDate = true; pickingDate = false }, onDismiss = { pickingDate = false })
    QsSheet(onDismiss = onDismiss) {
        Text("Read it in tandem", style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
        Text("Pick a friend who wants to read ${book.title} now. You’ll both see each other’s progress, notes and quotes.", style = QsType.subheadline, color = c.ink2)
        if (social.friends.isEmpty()) Text("Add a friend first: Profile › Friends.", style = QsType.subheadline, color = c.ink2)
        // Search (Kaja, 15 Dec 2026): by name or @name, once there's more than one friend to choose from.
        if (social.friends.size > 1) app.quietreading.feature.add.QsTextField(query, { query = it }, "Search friends",
            leadingIcon = R.drawable.ic_qs_search, capitalization = androidx.compose.ui.text.input.KeyboardCapitalization.None)
        val shown = social.friends.filter { it.matches(query) }
        if (social.friends.isNotEmpty() && shown.isEmpty())
            Text("No friend called “$query”. To read with someone new, add them first in Profile › Friends.", style = QsType.subheadline, color = c.ink2)
        shown.forEach { f ->
            PersonRow(f, f.readingTitle?.let { "Reading $it" } ?: "@${f.handle}", Modifier.pressable(label = f.name) { chosen = f.id }) {
                RadioButton(chosen == f.id, { chosen = f.id }, colors = RadioButtonDefaults.colors(selectedColor = c.accent, unselectedColor = c.lineStrong))
            }
        }
        SectionLabel("Pace (optional)")
        ChipFlow {
            QsChip("Your own pace", selected = !withDate) { withDate = false }
            QsChip("Finish by a date", selected = withDate) { pickingDate = true }
        }
        if (withDate) QsListRow(R.drawable.ic_qs_calendar, "Finish by", df.format(java.util.Date(finishBy))) { pickingDate = true }
        Text("A note stays hidden until the other person reaches its page, so nothing is spoiled. Missing the date sends nothing.", style = QsType.footnote, color = c.ink2)
        QsButton("Send invite", {
            val f = chosen?.let { social.friend(it) } ?: return@QsButton
            social.invite(f, book, if (withDate) finishBy else null)
            onDismiss()
            notifier.show("Invite sent to ${f.name}", "The tandem starts when they say yes.", NoticeKind.Info)
        }, Modifier.fillMaxWidth(), enabled = chosen != null)
    }
}

/** Book details: "In tandem with Zosia" card. */
@Composable
fun TandemCard(book: Book, t: Tandem, onClick: () -> Unit) {
    val c = QsTheme.colors
    val f = rememberSocial().friend(t.friendId)
    Row(Modifier.fillMaxWidth().background(c.surface, RoundedCornerShape(QsTheme.shapes.card)).pressable(label = "Open the tandem", onClick = onClick).padding(QsSpace.s16),
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s12), verticalAlignment = Alignment.CenterVertically) {
        QsIcon(R.drawable.ic_qs_users, tint = c.accentInk)
        Column(Modifier.weight(1f)) {
            Text(if (t.status == "invited") "Invite sent to ${f?.name.orEmpty()}" else "In tandem with ${f?.name.orEmpty()}", style = QsType.body.medium(), color = c.ink)
            Text(if (t.status == "invited") "It starts when they say yes" else "${f?.name.orEmpty()} is on ${book.position(t.friendPage, withTotal = false)}", style = QsType.footnote, color = c.ink2)
        }
        QsIcon(R.drawable.ic_qs_chevron, tint = c.ink2, size = QsSize.iconS)
    }
}

/**
 * Tandem step 4 · laid out like Book details (cover header, tabs, progress card, notes card, info rows),
 * with both readers' progress and both readers' notes and quotes. Theirs past your page stay hidden.
 */
@Composable
fun TandemScreen(nav: AppNav, bookId: Long) {
    val c = QsTheme.colors
    val social = rememberSocial()
    val env = LocalApp.current
    val books by env.library.books.collectAsState(initial = emptyList())
    val book = books.firstOrNull { it.id == bookId } ?: return
    val t = social.tandemFor(book.matchKey)
    val f = t?.let { social.friend(it.friendId) }
    var confirmLeave by remember { mutableStateOf(false) }
    var showMore by remember { mutableStateOf(false) }
    var notesTab by rememberSaveable { mutableStateOf(false) }
    val df = java.text.SimpleDateFormat("d MMMM", java.util.Locale.getDefault())
    Column(
        Modifier.fillMaxSize().background(c.bg).statusBarsPadding().verticalScroll(rememberScrollState())
            .navigationBarsPadding().padding(horizontal = QsSpace.s20).padding(top = QsSpace.s4, bottom = QsSpace.s40),
        verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
    ) {
        // Top bar: back, more (Leave tandem).
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            QsIconButton(R.drawable.ic_qs_arrow_left, "Back", onClick = nav::back)
            Box(Modifier.weight(1f))
            if (t != null) Box {
                QsIconButton(R.drawable.ic_qs_more, "More") { showMore = true }
                DropdownMenu(showMore, { showMore = false }, containerColor = c.surface) {
                    DropdownMenuItem({ Text("Leave tandem", color = c.error) }, { showMore = false; confirmLeave = true })
                }
            }
        }
        if (t == null || f == null) {
            Text("This tandem has ended. Your progress stays in your library.", style = QsType.subheadline, color = c.ink2)
            return@Column
        }
        val mine = book.quotes.map { TandemNote(true, true, it.page ?: 0, it.text) } +
            book.sessions.mapNotNull { s -> s.note?.takeIf { it.isNotBlank() }?.let { TandemNote(true, false, s.toPage, it) } }
        val items = (mine + t.friendNotes).sortedBy { it.page }
        fun meta(n: TandemNote) = "${if (n.mine) "You" else f.name} · ${if (n.quote) "quote" else "note"} · ${book.position(n.page, withTotal = false)}"

        // Header: cover, title, author, pages, "In tandem with Zosia" chip (opens her profile).
        Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s16)) {
            BookCover(book.entity.coverFile, book.title, width = 112.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                Text(book.title, style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
                if (book.author.isNotBlank()) Text(book.author, style = QsType.subheadline, color = c.ink2)
                book.pageCount?.let { Text("$it pages", style = QsType.footnote, color = c.ink2) }
                QsChip("In tandem with ${f.name}", selected = true, icon = R.drawable.ic_qs_users) { nav.controller.navigate(FriendsRoutes.profile(f.id)) }
            }
        }
        QsSegmented(listOf(false to "Progress", true to "Notes & quotes · ${items.size}"), notesTab) { notesTab = it }

        if (!notesTab) {
            QsCard {
                listOf("You" to book.currentPage, f.name to t.friendPage).forEach { (who, page) ->
                    val share = book.pageCount?.takeIf { it > 0 }?.let { minOf(1f, page.toFloat() / it) } ?: 0f
                    Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                        Row(Modifier.fillMaxWidth()) {
                            Text(who, style = QsType.body.medium(), color = c.ink, modifier = Modifier.weight(1f))
                            Text(when { page == 0 -> "Not started"; book.pageCount == null -> book.position(page, withTotal = false)
                                else -> "${book.position(page)} · ${(share * 100).toInt()}%" }, style = QsType.footnote, color = c.ink2)
                        }
                        QsProgressBar(share)
                    }
                }
                val gap = t.friendPage - book.currentPage
                val n = kotlin.math.abs(gap)
                val unit = if (n == 1) "page" else "pages"
                Text(when { gap == 0 -> "You’re on the same page."; gap > 0 -> "${f.name} is $n $unit ahead."; else -> "You’re $n $unit ahead." },
                    style = QsType.footnote, color = c.ink2)
                QsButton("Update my page", { nav.controller.navigate(app.quietreading.feature.book.BookRoutes.update(book.id)) }, Modifier.fillMaxWidth())
            }
            // Newest note or quote you can see, like the notes card on Book details. Tap for all.
            if (items.isNotEmpty()) {
                val visible = items.filter { it.mine || it.page <= book.currentPage }
                val hidden = items.size - visible.size
                QsCard(Modifier.pressable(label = "See all notes and quotes") { notesTab = true }) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                        QsIcon(R.drawable.ic_qs_quote, tint = c.accentInk)
                        Text("Notes & quotes · ${items.size}", style = QsType.subheadline.semibold(), color = c.ink)
                    }
                    visible.lastOrNull()?.let { n ->
                        Text(if (n.quote) "“${n.text}”" else n.text, style = QsTheme.headline(17), color = c.ink, maxLines = 4)
                        Text(meta(n), style = QsType.footnote, color = c.ink2)
                    }
                    if (hidden > 0) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                        QsIcon(R.drawable.ic_qs_lock, tint = c.ink2, size = QsSize.iconS)
                        Text(when {
                            visible.isEmpty() && hidden == 1 -> "1 note from ${f.name} is waiting further on"
                            visible.isEmpty() -> "$hidden notes from ${f.name} are waiting further on"
                            hidden == 1 -> "1 more is hidden until you read further"
                            else -> "$hidden more are hidden until you read further"
                        }, style = QsType.footnote, color = c.ink2)
                    }
                }
            }
            QsListCard(rows = listOf(
                { QsListRow(R.drawable.ic_qs_users, "Reading with", "${f.name} · @${f.handle}") { nav.controller.navigate(FriendsRoutes.profile(f.id)) } },
                { QsListRow(R.drawable.ic_qs_calendar, "Started together", df.format(java.util.Date(t.started))) },
                { QsListRow(R.drawable.ic_qs_target, "Pace", t.finishBy?.let { "Finish by ${df.format(java.util.Date(it))}" } ?: "Your own pace") },
                { QsListRow(R.drawable.ic_qs_lock, "Spoilers", "Notes stay hidden until you reach their page") },
            ))
        } else {
            if (items.isEmpty()) Text("Notes and quotes you both save on this book show up here.", style = QsType.subheadline, color = c.ink2)
            items.forEach { n ->
                val hidden = !n.mine && n.page > book.currentPage
                Column(Modifier.fillMaxWidth().background(if (hidden) c.disabledBg else c.surface, RoundedCornerShape(QsTheme.shapes.card)).padding(QsSpace.s16)
                    .semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
                    Text(meta(n), style = QsType.footnote, color = c.ink2)
                    if (hidden) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                        QsIcon(R.drawable.ic_qs_lock, tint = c.ink2, size = QsSize.iconS)
                        Text("Hidden until you reach ${book.position(n.page, withTotal = false)}", style = QsType.body, color = c.ink2)
                    } else Text(if (n.quote) "“${n.text}”" else n.text, style = if (n.quote) QsTheme.headline(17) else QsType.body, color = c.ink)
                }
            }
            QsButton("Add a note", { nav.controller.navigate(app.quietreading.feature.book.BookRoutes.note(book.id)) }, Modifier.fillMaxWidth(), kind = QsButtonKind.Secondary)
        }
    }
    if (confirmLeave && t != null) QsDialog("Leave this tandem?", "Your progress, notes and quotes stay in your library.",
        "Leave tandem", { social.leave(t); confirmLeave = false; nav.back() }, "Cancel", { confirmLeave = false }, destructive = true)
}

/** Home › "Reading in tandem": one row per tandem under Reading now. Cover, title, both progress bars, with who. */
@Composable
fun TandemHomeSection(books: List<Book>, nav: AppNav, onMenu: (Book) -> Unit = {}) {
    val c = QsTheme.colors
    val social = rememberSocial()
    val pairs = social.tandems.filter { it.status != "incoming" }.mapNotNull { t -> books.firstOrNull { it.matchKey == t.bookKey }?.let { it to t } }
    if (pairs.isEmpty()) return
    Text("Reading in tandem", style = QsTheme.headline(20), color = c.ink, modifier = Modifier.semantics { heading() })
    QsListCard(rows = pairs.map { (book, t) -> @Composable {
        val name = social.friend(t.friendId)?.name.orEmpty()
        val total = (book.pageCount ?: 0).coerceAtLeast(1).toFloat()
        Row(Modifier.fillMaxWidth().pressable(label = "Open the tandem", onLongClick = { onMenu(book) }, longClickLabel = "More options") { nav.controller.navigate(FriendsRoutes.tandem(book.id)) }
            .semantics(mergeDescendants = true) {}.padding(QsSpace.s12),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
            BookCover(book.entity.coverFile, book.title, width = QsSpace.s40)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
                Text(book.title, style = QsTheme.headline(17), color = c.ink, maxLines = 2)
                if (t.status == "invited") {
                    Text("Invite sent to $name · it starts when they say yes", style = QsType.footnote, color = c.ink2)
                } else {
                    listOf("You" to book.currentPage, name to t.friendPage).forEach { (who, page) ->
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                            Text(who, style = QsType.caption.medium(), color = c.ink2, modifier = Modifier.width(QsSpace.s48))
                            Box(Modifier.weight(1f)) { QsProgressBar(if (book.pageCount == null) 0f else minOf(1f, page / total), small = true) }
                        }
                    }
                    Text(if (book.currentPage == 0) "With $name · $name is on ${book.position(t.friendPage, withTotal = false)}"
                         else "With $name · you’re on ${book.position(book.currentPage, withTotal = false)}, $name on ${book.position(t.friendPage, withTotal = false)}",
                        style = QsType.footnote, color = c.ink2)
                }
            }
            QsIcon(R.drawable.ic_qs_chevron, tint = c.ink2, size = QsSize.iconS)
        }
    } })
}

/** "Finish by a date": Material date picker, today or later (same as the iOS DatePicker). */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun FinishByPicker(initial: Long, onPick: (Long) -> Unit, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val today = java.time.LocalDate.now().atStartOfDay(java.time.ZoneOffset.UTC).toInstant().toEpochMilli()
    val state = androidx.compose.material3.rememberDatePickerState(
        initialSelectedDateMillis = initial,
        selectableDates = object : androidx.compose.material3.SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis >= today
        },
    )
    androidx.compose.material3.DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = { androidx.compose.material3.TextButton({ state.selectedDateMillis?.let(onPick) ?: onDismiss() }) { Text("Done", color = c.accentInk) } },
        dismissButton = { androidx.compose.material3.TextButton(onDismiss) { Text("Cancel", color = c.accentInk) } },
    ) { androidx.compose.material3.DatePicker(state) }
}

/** "Scan to add me": the invite link as a QR code (same as iOS QRCodeSheet). Dark modules on white for any theme. */
@Composable
private fun QrSheet(handle: String, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val link = SocialStore.inviteLink(handle)
    val bitmap = remember(link) {
        val m = com.google.zxing.qrcode.QRCodeWriter().encode(link, com.google.zxing.BarcodeFormat.QR_CODE, 512, 512,
            mapOf(com.google.zxing.EncodeHintType.ERROR_CORRECTION to com.google.zxing.qrcode.decoder.ErrorCorrectionLevel.M, com.google.zxing.EncodeHintType.MARGIN to 1))
        val px = IntArray(m.width * m.height) { i -> if (m[i % m.width, i / m.width]) android.graphics.Color.BLACK else android.graphics.Color.WHITE }
        android.graphics.Bitmap.createBitmap(px, m.width, m.height, android.graphics.Bitmap.Config.ARGB_8888).asImageBitmap()
    }
    QsSheet(onDismiss = onDismiss) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s16)) {
            Text("Scan to add me", style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
            androidx.compose.foundation.Image(bitmap, "QR code that adds @$handle as a friend",
                Modifier.size(220.dp).background(androidx.compose.ui.graphics.Color.White, RoundedCornerShape(QsTheme.shapes.card)).padding(QsSpace.s16),
                filterQuality = androidx.compose.ui.graphics.FilterQuality.None)
            Text("@$handle", style = QsType.body.semibold(), color = c.ink)
            Text("Your friend points their phone camera at it.", style = QsType.footnote, color = c.ink2)
            QsButton("Done", onDismiss, Modifier.fillMaxWidth())
        }
    }
}
