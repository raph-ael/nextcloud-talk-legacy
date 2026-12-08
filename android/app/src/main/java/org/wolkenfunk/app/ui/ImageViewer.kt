package org.wolkenfunk.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import org.wolkenfunk.app.SessionManager

/** Full-screen image with pinch and double-tap zoom. Shows the chat preview until the large version is loaded. */
@Composable
fun ImageViewer(sessions: SessionManager, fileId: String, initial: ImageBitmap?, onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        ZoomableImage(sessions, fileId, initial, shown = true)
        CloseButton(onClose)
    }
}

/**
 * The pictures of a list in full screen, starting at [start] (docs/media.md): a swipe leads to
 * the next one. An enlarged picture is moved instead; a double tap makes it small again.
 */
@Composable
fun ImagePager(sessions: SessionManager, fileIds: List<String>, start: Int, onClose: () -> Unit) {
    if (fileIds.isEmpty()) return
    val pager = rememberPagerState(start.coerceIn(0, fileIds.lastIndex)) { fileIds.size }
    BackHandler(onBack = onClose)
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        HorizontalPager(
            pager,
            key = { fileIds[it] },
            modifier = Modifier.fillMaxSize().semantics { contentDescription = "Bild ${pager.currentPage + 1} von ${fileIds.size}" },
        ) { page ->
            val id = fileIds[page]
            ZoomableImage(sessions, id, sessions.cachedImage(id), shown = pager.settledPage == page)
        }
        CloseButton(onClose)
    }
}

@Composable
private fun CloseButton(onClose: () -> Unit) {
    IconButton(onClick = onClose, modifier = Modifier.statusBarsPadding().padding(8.dp)) {
        Icon(TalkIcons.Close, "Schließen", tint = Color.White)
    }
}

/**
 * One picture that fills the screen. One finger only moves it while it is enlarged, so a
 * pager around it keeps its swipe. Out of sight ([shown] false) it goes back to its size.
 */
@Composable
private fun ZoomableImage(sessions: SessionManager, fileId: String, initial: ImageBitmap?, shown: Boolean) {
    val image by produceState(initial, fileId) {
        if (fileId.isNotEmpty()) sessions.fullImage(fileId)?.let { value = it }
    }
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    LaunchedEffect(shown) {
        if (!shown) {
            scale = 1f
            offset = Offset.Zero
        }
    }
    Box(
        Modifier
            .fillMaxSize()
            .pointerInput(Unit) {
                detectTapGestures(onDoubleTap = { tap ->
                    if (scale > 1f) {
                        scale = 1f
                        offset = Offset.Zero
                    } else {
                        scale = 2.5f
                        offset = (Offset(size.width / 2f, size.height / 2f) - tap) * 1.5f
                    }
                })
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    do {
                        val event = awaitPointerEvent()
                        if (event.changes.count { it.pressed } > 1 || scale > 1f) {
                            scale = (scale * event.calculateZoom()).coerceIn(1f, 6f)
                            offset = if (scale == 1f) Offset.Zero else offset + event.calculatePan()
                            event.changes.forEach { if (it.positionChanged()) it.consume() }
                        }
                    } while (event.changes.any { it.pressed })
                }
            },
    ) {
        val img = image
        if (img != null) {
            Image(
                img,
                null,
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                        translationX = offset.x
                        translationY = offset.y
                    },
            )
        } else {
            CircularProgressIndicator(Modifier.align(Alignment.Center), color = Color.White)
        }
    }
}
