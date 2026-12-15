package cn.crid.next.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.rememberTransformableState
import androidx.compose.foundation.gestures.transformable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import cn.crid.next.export.TimetableExporter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable
private fun pageImage(pages: TimetableExporter.Preview, index: Int, longestSide: Int): ImageBitmap? {
    var image by remember(pages, index, longestSide) { mutableStateOf<ImageBitmap?>(null) }
    LaunchedEffect(pages, index, longestSide) {
        image = withContext(Dispatchers.Default) { pages.page(index, longestSide).asImageBitmap() }
    }
    return image
}

@Composable
internal fun ExportThumbnail(pages: TimetableExporter.Preview, text: UiText, enabled: Boolean, onOpen: () -> Unit) {
    Surface(onClick = hapticClick(onOpen), enabled = enabled, shape = appCardShape(),
        color = MaterialTheme.colorScheme.surfaceContainerHigh, modifier = Modifier.fillMaxWidth()) {
        Box(Modifier.height(168.dp).padding(12.dp), contentAlignment = Alignment.Center) {
            pageImage(pages, 0, 560)?.let { image ->
                Image(image, text.t("预览第一页", "Preview the first page", "預覽第一頁"), Modifier.fillMaxSize())
            }
        }
    }
}

@Composable
internal fun ExportPreview(pages: TimetableExporter.Preview, text: UiText, close: () -> Unit) {
    var requested by rememberSaveable { mutableIntStateOf(0) }
    val page = requested.coerceIn(0, pages.count - 1)
    AnimatedAppDialog(onDismissRequest = close, fullScreen = true) { motion ->
        Surface(color = MaterialTheme.colorScheme.surfaceContainerHigh, modifier = Modifier.fillMaxSize().testTag("export_preview")) {
            Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
                Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 4.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Text(text.t("课表预览", "Timetable preview", "課表預覽"), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                    GlyphAction("close", text.t("关闭预览", "Close preview", "關閉預覽"), motion.dismiss)
                }
                key(pages, page) {
                    val image = pageImage(pages, page, 2240)
                    var size by remember { mutableStateOf(IntSize.Zero) }
                    var zoom by remember { mutableFloatStateOf(1f) }
                    var translation by remember { mutableStateOf(Offset.Zero) }
                    fun move(scale: Float, pan: Offset) {
                        zoom = scale.coerceIn(1f, 8f)
                        if (image == null) return
                        val fit = minOf(size.width.toFloat() / image.width, size.height.toFloat() / image.height)
                        val x = ((image.width * fit * zoom - size.width) * .5f).coerceAtLeast(0f)
                        val y = ((image.height * fit * zoom - size.height) * .5f).coerceAtLeast(0f)
                        translation = Offset(pan.x.coerceIn(-x, x), pan.y.coerceIn(-y, y))
                    }
                    val transform = rememberTransformableState { scale, pan, _ ->
                        move(zoom * scale, translation + pan)
                    }
                    Box(Modifier.weight(1f).fillMaxWidth().padding(12.dp).clipToBounds()
                        .onSizeChanged { size = it; move(1f, Offset.Zero) }
                        .transformable(transform)
                        .pointerInput(image) {
                            detectTapGestures(onDoubleTap = { tap ->
                                if (zoom > 1f) move(1f, Offset.Zero)
                                else move(2.5f, (Offset(size.width / 2f, size.height / 2f) - tap) * 1.5f)
                            })
                        }, contentAlignment = Alignment.Center) {
                        if (image == null) CircularProgressIndicator()
                        else Image(image, text.t("第 ${page + 1} 页", "Page ${page + 1}", "第 ${page + 1} 頁"),
                            Modifier.fillMaxSize().graphicsLayer {
                                scaleX = zoom
                                scaleY = zoom
                                translationX = translation.x
                                translationY = translation.y
                            })
                    }
                    Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically) {
                        if (pages.count > 1) {
                            GlyphAction("previous", text.t("上一页", "Previous page", "上一頁"), { requested = page - 1 }, page > 0)
                            Text("${page + 1} / ${pages.count}", style = MaterialTheme.typography.labelLarge)
                            GlyphAction("next", text.t("下一页", "Next page", "下一頁"), { requested = page + 1 }, page + 1 < pages.count)
                            Spacer(Modifier.width(12.dp))
                        }
                        TextButton(onClick = { move(if (zoom > 1f) 1f else 2.5f, Offset.Zero) }) {
                            Text(if (zoom > 1f) text.t("适合窗口", "Fit", "符合視窗") else text.t("放大", "Zoom in", "放大"))
                        }
                    }
                }
            }
        }
    }
}
