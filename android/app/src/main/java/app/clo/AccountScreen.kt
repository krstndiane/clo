package app.clo

import android.content.Intent
import android.net.Uri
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import app.clo.kit.*
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Runs a backup or restore and says how it went. Quiet when the person has a question to answer first. */
suspend fun AppModel.tell(work: suspend () -> String) {
    val said = try { work() } catch (_: Cloud.Asked) { null } catch (_: CancellationException) { null }
        catch (_: Cloud.Edited) { "You changed your closet meanwhile, so it was left alone. Try again." }
        catch (_: Cloud.PhoneFull) { AppModel.NO_SPACE }
        catch (_: Neon.NewerFormat) { "This closet was saved by a newer CLO. Update the app, then try again." }
        catch (e: Neon.Failure) { when (e.status) { 401 -> "Your sign-in has ended. Sign in again to back up."; 413 -> "Your backup is full."; else -> TRY_AGAIN } }
        catch (_: Exception) { TRY_AGAIN }
    if (said != null) toast = Toast(said)
}
const val TRY_AGAIN = "That didn't work. Check your connection and try again."

@Composable
fun SignInSheet(app: AppModel, onClose: () -> Unit) = Sheet("Sign in", onClose) { close ->
    var email by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    var sent by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var wait by remember { mutableIntStateOf(0) }
    val focus = remember(sent) { FocusRequester() }
    LaunchedEffect(sent) { delay(250); if (sent || !app.hasGoogle) runCatching { focus.requestFocus() } }
    LaunchedEffect(wait) { if (wait > 0) { delay(1000); wait-- } }
    // Google's page ends in the browser, which brings CLO back signed in.
    LaunchedEffect(app.cloud.isSignedIn) { if (app.cloud.isSignedIn) close() }

    fun send() {
        if ('@' !in email || busy) return
        busy = true; error = null
        app.scope.launch {
            try { app.cloud.sendCode(email); sent = true; wait = 45 } catch (_: IOException) { error = "Couldn't send the code. Check the address and try again." }
            busy = false
        }
    }
    fun verify() {
        if (busy) return
        busy = true; error = null
        app.scope.launch {
            try { app.cloud.verify(email, code); app.arrived() } catch (_: IOException) { error = "That code didn't work. Check it or get a new one."; code = "" }
            busy = false
        }
    }

    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.Screen), Arrangement.spacedBy(Space.L)) {
        if (!sent) {
            ScreenHeader(if (app.hasGoogle) "Sign in" else "Sign in with email")
            if (app.hasGoogle) {
                OutlineButton("Continue with Google", {
                    error = null
                    app.scope.launch {
                        try { app.context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(app.cloud.neon!!.googlePage())).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                        catch (_: Exception) { error = "Google sign-in didn't work. Try again, or use a code." }
                    }
                })
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.M)) {
                    Box(Modifier.weight(1f)) { Line() }
                    CloText("or", CloType.Caption, CloColor.Oak)
                    Box(Modifier.weight(1f)) { Line() }
                }
            }
            CloText("We'll send a 6-digit code. No password.", CloType.Body, CloColor.Oak)
            Field(
                email, { email = it }, "you@school.edu.ph", CloType.Button.normal,
                Modifier.fillMaxWidth().background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Card)).padding(14.dp).focusRequester(focus),
                KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Email, ImeAction.Send), KeyboardActions(onSend = { send() }),
            )
            error?.let { CloText(it, CloType.Body, CloColor.Danger) }
            FilledButton(if (busy) "Sending…" else "Send code", ::send, enabled = '@' in email && !busy)
        } else {
            ScreenHeader("Check your email")
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    CloText("Code sent to", CloType.Body, CloColor.Oak)
                    CloText(email.trim(), CloType.Body.semibold)
                }
                TextButton("Change", { sent = false; code = ""; error = null })
            }
            BasicTextField(
                code, { new -> code = new.filter { it.isDigit() }.take(6); if (code.length == 6) verify() },
                Modifier.fillMaxWidth().focusRequester(focus).semantics { contentDescription = "6-digit code" }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                decorationBox = {
                    Row(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
                        for (i in 0 until 6) Box(
                            Modifier.weight(1f).heightIn(min = 56.dp).background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Small))
                                .border(2.dp, if (i == code.length) CloColor.Oak else Color.Transparent, RoundedCornerShape(Radius.Small)),
                            Alignment.Center,
                        ) { CloText(code.getOrNull(i)?.toString() ?: "", CloType.Title) }
                    }
                },
            )
            error?.let { CloText(it, CloType.Body, CloColor.Danger) }
            TextButton(if (busy) "Signing in…" else if (wait > 0) "Resend in ${wait}s" else "Get a new code", { if (wait == 0 && !busy) send() }, Modifier.fillMaxWidth())
        }
    }
}

/** Asks which closet to keep when the account and the phone each have one. */
@Composable
fun ClosetQuestion(app: AppModel, done: () -> Unit = {}) {
    val question = app.cloud.question ?: return
    fun answer(work: suspend () -> String) { app.scope.launch { app.tell(work); if (app.cloud.isLinked) done() } }
    val two = question as? Cloud.Question.TwoClosets
    Dialog({ app.cloud.notNow() }) {
        Column(Modifier.fillMaxWidth().background(CloColor.Cream, RoundedCornerShape(Radius.Sheet)).verticalScroll(rememberScrollState()).padding(Space.Screen), Arrangement.spacedBy(Space.M)) {
            CloText(if (two != null) "Which closet do you want to keep?" else "Back up this closet here?", CloType.Subheading, CloColor.Walnut)
            CloText(
                if (two != null) "Your account has a different closet, with ${count(two.pieces, "piece")}. The one you pick replaces the other. This can't be undone."
                else "The clothes on this phone were backed up to another account.", CloType.Body,
            )
            Spacer(Modifier.heightIn(Space.Xs))
            if (two != null) OutlineButton("Use my account's closet", { answer { app.cloud.useAccountCloset(); BACK } })
            OutlineButton("Use this phone's closet", { answer { app.cloud.usePhoneCloset(); SAVED } })
            TextButton("Not now", { app.cloud.notNow() }, Modifier.fillMaxWidth())
        }
    }
}
const val BACK = "Your closet is back."
const val SAVED = "Backed up."

/** Covers everything while a closet comes in, so nothing about to be replaced can be opened. */
@Composable
fun Restoring(app: AppModel) {
    if (app.cloud.isRestoring) Dialog({}) {
        Box(Modifier.background(CloColor.Cream, RoundedCornerShape(Radius.Sheet)).padding(Space.Xl), Alignment.Center) { CloText("Getting your closet…", CloType.Subheading, CloColor.Walnut) }
    }
}

/** The account's part of Privacy and data. */
@Composable
fun Account(app: AppModel) {
    var deleting by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val email = app.cloud.user?.email ?: return
    Column(Modifier.fillMaxWidth().background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Cabinet)).padding(horizontal = Space.M)) {
        Column(Modifier.padding(horizontal = Space.S, vertical = Space.M)) {
            CloText("Signed in as", CloType.Caption, CloColor.Oak)
            CloText(email, CloType.Body.medium)
        }
        Line()
        TextButton("Sign out", { app.scope.launch { app.cloud.signOut() } }, Modifier.heightIn(min = 54.dp))
        Line()
        TextButton(if (busy) "Deleting…" else "Delete account", { if (!busy) deleting = true }, Modifier.heightIn(min = 54.dp), CloColor.Danger)
    }
    if (deleting) Confirm("Delete your CLO account?", "This removes your backup. It can't be undone. Your closet stays on this phone.", "Delete account", {
        busy = true
        app.scope.launch { app.tell { app.cloud.deleteAccount(); "Account deleted. Your closet stays on this phone." }; busy = false }
    }) { deleting = false }
}
