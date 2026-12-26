package app.clo.kit

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp

@Preview(widthDp = 390, heightDp = 844)
@Composable
fun KitGallery() {
    var code by remember { mutableStateOf("Free dress") }
    var toast by remember { mutableStateOf<Toast?>(null) }
    CloScreen {
        Column(
            Modifier.safeDrawingPadding().verticalScroll(rememberScrollState()).padding(Space.Screen),
            verticalArrangement = Arrangement.spacedBy(Space.L),
        ) {
            ScreenHeader("Today", subtitle = "Rain later. Closed shoes may help.") {
                RoundIcon("Shuffle", onClick = {}) { Canvas(Modifier.size(16.dp)) { drawCircle(CloColor.Walnut, style = androidx.compose.ui.graphics.drawscope.Stroke(2.dp.toPx())) } }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
                listOf(CloColor.Walnut, CloColor.Ink, CloColor.Oak, CloColor.Tan, CloColor.Beige, CloColor.Sage, CloColor.WarmLight).forEach { c ->
                    Canvas(Modifier.size(32.dp)) { drawCircle(c) }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
                listOf("Free dress", "Campus rules", "Uniform").forEach { Chip(it, it == code, onClick = { code = it }) }
            }
            Cabinet(Modifier.fillMaxWidth().height(260.dp)) {
                Column(Modifier.padding(top = 40.dp), verticalArrangement = Arrangement.spacedBy(60.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Rail(); Hanger(); Shelf()
                }
            }
            CloText("Blue oxford, wide denim, loafers", CloType.Button, CloColor.Walnut)
            Row(horizontalArrangement = Arrangement.spacedBy(Space.M)) {
                OutlineButton("Shuffle", onClick = { toast = Toast("New idea ready.") {} }, Modifier.weight(1f))
                FilledButton("Wear this", onClick = { toast = Toast("Marked as worn today.") {} }, Modifier.weight(1f))
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
                PillButton("Done", onClick = {}); PillButton("Sign in", onClick = {}, dark = true)
            }
            AddSlot("Add shoes", onClick = {}, Modifier.fillMaxWidth().height(90.dp))
            var tab by remember { mutableStateOf(0) }
            TagBar(listOf("Today", "Closet", "Add", "Community", "You").map { t ->
                TagEntry(t) { c -> Canvas(Modifier.size(18.dp)) { drawCircle(c, style = androidx.compose.ui.graphics.drawscope.Stroke(2.dp.toPx())) } }
            }, tab, onSelect = { tab = it })
            CloType.run { listOf(Display, Title, Heading, Subheading, Button, Body, Label, Caption, Small) }.forEach {
                CloText("Open your closet.", it, CloColor.Walnut)
            }
            Box(Modifier.height(80.dp))
        }
        ToastView(toast, onDismiss = { toast = null }, Modifier.align(Alignment.BottomCenter).safeDrawingPadding())
    }
}
