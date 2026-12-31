package app.clo

import android.content.ClipData
import android.content.Intent
import android.graphics.Bitmap
import android.text.format.DateUtils
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import app.clo.kit.*
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the Community tab shows. Lives as long as the app, so switching tabs keeps the feed. */
class Feed(private val app: AppModel, private val neon: Neon) {
    val api = CommunityApi(neon)
    val pictures = PostPictures(File(app.context.cacheDir, "posts"), neon, api)
    /** Null until the server has answered. Offline keeps the last answer. */
    var standing by mutableStateOf<Standing?>(null)
        private set
    var posts by mutableStateOf(emptyList<Post>())
        private set
    /** Your own that others can't see yet. */
    var mine by mutableStateOf(emptyList<Post>())
        private set
    var next by mutableStateOf<String?>(null)
        private set
    var loading by mutableStateOf(false)
        private set
    var failed by mutableStateOf(false)
        private set
    private var person: String? = null

    val isIn get() = standing?.run { open && agreed && !banned } == true && app.cloud.isSignedIn

    /** Starts over when somebody else signs in, or nobody does. */
    suspend fun refresh() {
        val me = app.cloud.user?.id
        if (me != person) { person = me; standing = null; clear() }
        val now = try { api.standing(me != null) } catch (_: IOException) { null } catch (_: CancellationException) { null }
        if (app.cloud.user?.id != me) return
        if (now != null) standing = now
        failed = standing == null
        if (isIn && posts.isEmpty()) load()
    }
    private fun clear() { posts = emptyList(); mine = emptyList(); next = null; pictures.forgetAll() }

    suspend fun load() {
        val me = person; loading = true
        try {
            val page = api.feed(); val own = api.mine()
            if (me == person) { posts = page.posts; next = page.next; mine = own.filter { it.state != null }; failed = false }
        } catch (e: Neon.Failure) { failed = true; if (e.status == 403) standing = try { api.standing(true) } catch (_: IOException) { standing } } catch (_: IOException) { failed = true }
        loading = false
    }

    suspend fun more() {
        val mark = next ?: return; val me = person
        if (loading) return
        loading = true
        try {
            val page = api.feed(mark)
            if (me == person && mark == next) { posts = (posts + page.posts).distinctBy { it.id }; next = page.next }
        } catch (_: IOException) {}
        loading = false
    }

    /** Says it worked only when it did. */
    fun act(done: String?, work: suspend () -> Unit) = app.scope.launch {
        try { work(); if (done != null) app.toast = Toast(done) } catch (e: Neon.Failure) {
            app.toast = Toast(if (e.status == 429) "That's enough for today. Try again tomorrow." else TRY_AGAIN)
        } catch (_: IOException) { app.toast = Toast(TRY_AGAIN) }
    }
    fun drop(gone: (Post) -> Boolean) {
        pictures.forget((posts + mine).filter(gone))
        posts = posts.filterNot(gone); mine = mine.filterNot(gone)
    }
    fun liked(id: String, on: Boolean) { posts = posts.map { if (it.id == id) it.copy(liked = on) else it } }
}

@Composable
fun CommunityScreen(app: AppModel) {
    val feed = app.feed
    var signingIn by rememberSaveable { mutableStateOf(false) }
    var composing by rememberSaveable { mutableStateOf(false) }
    var reporting by remember { mutableStateOf<Post?>(null) }
    LaunchedEffect(app.cloud.user?.id) { feed?.refresh() }
    Column(Modifier.fillMaxSize().padding(top = Space.S)) {
        ScreenHeader("Community", Modifier.padding(horizontal = Space.Screen), "Looks from people's own closets") {
            if (feed?.isIn == true) PillButton("Post a look", { composing = true })
        }
        val standing = feed?.standing
        when {
            feed != null && standing == null && !feed.failed -> Gate(null, "Loading…", "")
            feed != null && standing == null -> Gate(R.drawable.ic_warning, "Couldn't load Community", "Check your connection and try again.") { OutlineButton("Try again", { app.scope.launch { feed.refresh() } }) }
            feed == null || standing?.open != true -> Gate(R.drawable.ic_community, "Coming soon", "Soon you can see what others wear and share your own looks.")
            !app.cloud.isSignedIn -> Gate(R.drawable.ic_community, "See what others wear", "Sign in to browse looks, like them and share your own.") { FilledButton("Sign in", { signingIn = true }) }
            standing.banned -> Gate(R.drawable.ic_warning, "You can't use Community", "A post broke the rules. Your own closet and backup still work.")
            !standing.agreed -> Rules(app, feed)
            feed.posts.isEmpty() && feed.mine.isEmpty() -> when {
                feed.loading -> Gate(null, "Loading…", "")
                feed.failed -> Gate(R.drawable.ic_warning, "Couldn't load looks", "Check your connection and try again.") { OutlineButton("Try again", { app.scope.launch { feed.load() } }) }
                else -> Gate(R.drawable.ic_community, "No looks yet", "Be the first. Post a saved look from your closet.") { OutlineButton("Post a look", { composing = true }) }
            }
            else -> LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(Space.Screen), verticalArrangement = Arrangement.spacedBy(Space.Xl)) {
                items(feed.mine + feed.posts, key = { it.id }) { post ->
                    if (post.id == feed.posts.lastOrNull()?.id) LaunchedEffect(feed.next) { feed.more() }
                    PostCard(app, feed, post) { reporting = post }
                }
                item {
                    if (feed.next != null) CloText("Loading…", CloType.Label, CloColor.Oak, Modifier.fillMaxWidth().padding(Space.M))
                    else TextButton(if (feed.loading) "Loading…" else "Check for new looks", { app.scope.launch { feed.load() } }, Modifier.fillMaxWidth())
                }
            }
        }
    }
    if (signingIn) SignInSheet(app) { signingIn = false }
    if (composing) Composer(app, feed!!, null) { composing = false }
    reporting?.let { post -> ReportSheet({ reason -> feed!!.act("Thanks. We'll take a look.") { feed.api.report(post.id, reason); feed.drop { it.id == post.id } } }) { reporting = null } }
}

@Composable
private fun Gate(icon: Int?, title: String, text: String, action: @Composable () -> Unit = {}) = Column(
    Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(30.dp), Arrangement.spacedBy(Space.M, Alignment.CenterVertically), Alignment.CenterHorizontally,
) {
    if (icon != null) CloIcon(icon, CloColor.Oak, 32.dp)
    CloText(title, CloType.Subheading.copy(textAlign = TextAlign.Center))
    if (text.isNotEmpty()) CloText(text, CloType.Body.copy(textAlign = TextAlign.Center), CloColor.Oak)
    Box(Modifier.widthIn(max = 260.dp).padding(top = Space.Xs)) { action() }
}

/** Shown once, before anything else in Community. */
@Composable
private fun Rules(app: AppModel, feed: Feed) = Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Space.Screen), Arrangement.spacedBy(Space.L)) {
    var busy by remember { mutableStateOf(false) }
    CloText("Before you go in", CloType.Heading, CloColor.Walnut)
    for ((title, text) in listOf(
        "Be kind" to "No hate, harassment or judging how people dress.",
        "Your own clothes" to "Post outfits from your closet. No photos of people.",
        "Nothing sexual, violent or illegal" to "We don't tolerate it. We remove it and the person who posted it.",
        "Tell us" to "Report or block from the menu on any post. We check reports within a day.",
    )) Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(Space.Xxs)) {
        CloText(title, CloType.Button)
        CloText(text, CloType.Body, CloColor.Oak)
    }
    FilledButton(if (busy) "One moment…" else "I agree", {
        busy = true
        feed.act(null) { feed.api.agree(); feed.refresh() }.invokeOnCompletion { busy = false }
    }, enabled = !busy)
}

/** Like counts stay hidden so posts don't read as a style score. */
@Composable
private fun PostCard(app: AppModel, feed: Feed, post: Post, onReport: () -> Unit) {
    var picture by remember(post.id) { mutableStateOf<Bitmap?>(null) }
    var tries by remember(post.id) { mutableStateOf(0) }
    var failed by remember(post.id) { mutableStateOf(false) }
    var blocking by remember { mutableStateOf(false) }
    LaunchedEffect(post.id, tries) { if (picture == null) { failed = false; picture = feed.pictures.load(post); failed = picture == null } }
    fun like() {
        val on = !post.liked
        feed.liked(post.id, on)
        app.scope.launch { try { feed.api.like(post.id, on) } catch (_: IOException) { feed.liked(post.id, !on) } }
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.S)) {
            Box(Modifier.size(34.dp).background(CloColor.Beige, CircleShape), Alignment.Center) { CloText(post.author.take(1).uppercase(), CloType.Label.bold, CloColor.Walnut) }
            CloText("@${post.author}", CloType.Body.semibold)
            CloText(if (System.currentTimeMillis() - post.created < 60_000) "Just now" else DateUtils.getRelativeTimeSpanString(post.created).toString(), CloType.Caption, CloColor.Oak, Modifier.weight(1f))
            Menu(
                if (post.mine) listOf(MenuItem("Delete post", R.drawable.ic_trash) { feed.act("Post deleted.") { feed.api.delete(post.id); feed.drop { it.id == post.id } } })
                else listOf(MenuItem("Report", R.drawable.ic_warning, onClick = onReport), MenuItem("Block @${post.author}") { blocking = true }),
            ) { open -> RoundIcon(R.drawable.ic_more, "More", open) }
        }
        if (post.state != null) CloText(
            if (post.state == "waiting") "Waiting for a quick check. Only you can see it." else "Hidden while we look at a report. Only you can see it.", CloType.Label.normal, CloColor.Oak,
        )
        Box(Modifier.fillMaxWidth().aspectRatio(0.8f).clip(RoundedCornerShape(Radius.Cabinet)).pointerInput(post.id, post.liked) { detectTapGestures(onDoubleTap = { if (post.state == null) like() }) }, Alignment.Center) {
            val shown = picture
            if (shown != null) Image(shown.asImageBitmap(), "Outfit by ${post.author}", Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            else { Wood(Modifier.fillMaxSize()); if (failed) PillButton("Try again", { tries++ }) }
        }
        Row(verticalAlignment = Alignment.Top) {
            CloText(post.caption, CloType.Body, modifier = Modifier.weight(1f).padding(top = Space.S))
            if (post.state == null) RoundIcon(if (post.liked) R.drawable.ic_heart_fill else R.drawable.ic_heart, if (post.liked) "Unlike" else "Like", ::like)
            picture?.let { p -> RoundIcon(R.drawable.ic_share, "Share", { app.scope.launch { share(app, p) } }, Modifier.padding(start = Space.S)) }
        }
    }
    if (blocking) Confirm("Block @${post.author}?", "You won't see each other's looks. They aren't told. You can undo it in You.", "Block", {
        feed.act("You won't see @${post.author} again.") { feed.api.block(post.authorId, true); feed.drop { it.authorId == post.authorId } }
    }) { blocking = false }
}

/** The picture, never a link. */
private suspend fun share(app: AppModel, picture: Bitmap) {
    val context = app.context; val file = File(context.cacheDir, "share/look.jpg")
    try { withContext(Dispatchers.IO) { Closet.write(file, java.io.ByteArrayOutputStream().also { picture.compress(Bitmap.CompressFormat.JPEG, 92, it) }.toByteArray()) } }
    catch (_: IOException) { app.toast = Toast(AppModel.NO_SPACE); return }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.share", file)
    val send = Intent(Intent.ACTION_SEND).setType("image/jpeg").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    send.clipData = ClipData.newRawUri(null, uri)
    context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

@Composable
private fun ReportSheet(onSend: (String) -> Unit, onClose: () -> Unit) = Sheet("Report", onClose, full = false) { close ->
    var other by rememberSaveable { mutableStateOf("") }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.Screen)) {
        CloText("Why are you reporting this look?", CloType.Heading, CloColor.Walnut)
        CloText("Your report is anonymous.", CloType.Label.normal, CloColor.Oak, Modifier.padding(vertical = Space.S))
        for (reason in listOf("Not a real outfit or spam", "Nudity or sexual content", "Hate or harassment", "Someone else's photo")) {
            Box(Modifier.fillMaxWidth().press(sink = ROW) { onSend(reason); close() }.heightIn(min = 48.dp), Alignment.CenterStart) { CloText(reason, CloType.Button.normal) }
            Line()
        }
        Row(Modifier.heightIn(min = 54.dp), verticalAlignment = Alignment.CenterVertically) {
            Field(other, { other = it.take(200) }, "Something else", CloType.Button.normal, Modifier.weight(1f))
            TextButton("Send", { if (other.isNotBlank()) { onSend(other.trim()); close() } })
        }
    }
}

/** Pick a saved look, or the one it was opened with, add a caption, post. */
@Composable
fun Composer(app: AppModel, feed: Feed, given: Look?, onClose: () -> Unit) = Sheet("Post a look", onClose) { close ->
    val data = app.closet.data
    var chosen by rememberSaveable { mutableStateOf(given?.id ?: data.looks.lastOrNull()?.id) }
    var caption by rememberSaveable { mutableStateOf("") }
    var naming by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val pieces = data.looks.find { it.id == chosen }?.pieces(data.items).orEmpty()
    LaunchedEffect(Unit) { feed.refresh() }

    fun post() {
        if (busy) return
        if (feed.standing?.username == null) { naming = true; return }
        busy = true; problem = null
        app.scope.launch {
            try {
                val jpeg = withContext(Dispatchers.Default) { PostPictures.jpeg(Bitmap.createScaledBitmap(Picture.share(app.context, app.closet, pieces), 720, 900, true)) }
                val waits = feed.api.publish(jpeg ?: throw IOException("Too big"), caption.trim())
                close()
                app.toast = Toast(if (waits) "Posted. Your first look shows after a quick check." else "Posted.")
                feed.load()
            } catch (e: Neon.Failure) {
                problem = when (e.status) { 422 -> "Your caption has a word we don't allow."; 429 -> "That's 10 looks today. Post again tomorrow."; else -> "Couldn't post. Check your connection and try again." }
            } catch (_: IOException) { problem = "Couldn't post. Check your connection and try again." }
            busy = false
        }
    }
    if (naming) UsernameSheet(app, feed, { naming = false; post() }) { naming = false }

    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.Screen), Arrangement.spacedBy(14.dp)) {
        CloText("Post a look", CloType.Heading, CloColor.Walnut)
        Cabinet(Modifier.fillMaxWidth().height(340.dp)) { MiniLook(pieces, Modifier.fillMaxSize().padding(horizontal = 40.dp)) }
        if (given == null) {
            if (data.looks.isEmpty()) CloText("Save a look on Today first, then post it here.", CloType.Label.normal, CloColor.Oak)
            else Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(10.dp)) {
                for (look in data.looks.reversed()) Cabinet(
                    Modifier.size(84.dp, 104.dp).press { chosen = look.id }.border(3.dp, if (look.id == chosen) CloColor.Oak else Color.Transparent, RoundedCornerShape(Radius.Small)), radius = Radius.Small,
                ) { MiniLook(look.pieces(data.items), Modifier.fillMaxSize()) }
            }
        }
        Field(caption, { caption = it.take(200) }, "Say something about it (optional)", CloType.Button.normal, Modifier.fillMaxWidth().background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Card)).padding(14.dp))
        problem?.let { CloText(it, CloType.Label.normal, CloColor.Danger) }
        FilledButton(if (busy) "Posting…" else "Post to community", ::post, enabled = pieces.isNotEmpty() && !busy)
        CloText("Anyone signed in to CLO can see this. You can delete it anytime.", CloType.Caption, CloColor.Oak)
    }
}

@Composable
fun UsernameSheet(app: AppModel, feed: Feed, onDone: () -> Unit, onClose: () -> Unit) = Sheet("Pick a username", onClose, full = false) { _ ->
    var name by rememberSaveable { mutableStateOf(feed.standing?.username.orEmpty()) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.Screen), Arrangement.spacedBy(14.dp)) {
        CloText("Pick a username", CloType.Heading, CloColor.Walnut)
        CloText("Shown on looks you post. 3–20 letters, numbers, dots or underscores.", CloType.Label.normal, CloColor.Oak)
        Field(
            name, { name = it.lowercase().trim() }, "username", CloType.Button.normal, Modifier.fillMaxWidth().background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Card)).padding(14.dp),
            KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Ascii, ImeAction.Done),
        )
        error?.let { CloText(it, CloType.Label.normal, CloColor.Danger) }
        FilledButton("Save", {
            busy = true; error = null
            app.scope.launch {
                try { feed.api.setUsername(name); feed.refresh(); onDone() } catch (e: Neon.Failure) {
                    error = when (e.status) { 409 -> "That name is taken. Try another."; 422 -> "That name isn't allowed. Try another."; 429 -> "You can change your username once a week."; else -> "That didn't work. Try again." }
                } catch (_: IOException) { error = "Check your connection and try again." }
                busy = false
            }
        }, enabled = !busy && Regex("[a-z0-9_.]{3,20}").matches(name))
    }
}

/** Under Account and privacy. */
@Composable
fun BlockedPeople(feed: Feed) {
    var people by remember { mutableStateOf<List<kotlin.Pair<String, String>>?>(null) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { try { people = feed.api.blocked() } catch (_: IOException) { failed = true } }
    val list = people
    if (list == null || list.isEmpty()) CloText(if (failed) TRY_AGAIN else if (list == null) "Loading…" else "People you block show up here.", CloType.Body, CloColor.Oak)
    else Column(Modifier.background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Cabinet)).padding(horizontal = Space.L)) {
        for ((id, name) in list) Row(Modifier.heightIn(min = 54.dp), verticalAlignment = Alignment.CenterVertically) {
            CloText("@$name", CloType.Body.medium, modifier = Modifier.weight(1f))
            TextButton("Unblock", { feed.act(null) { feed.api.block(id, false); people = people?.filter { it.first != id } } })
        }
    }
}
