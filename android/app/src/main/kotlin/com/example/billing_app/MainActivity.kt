package com.example.billing_app

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val WHATSAPP_CHANNEL = "com.example.billing_app/whatsapp"
        private const val MAX_RENDER_PAGES = 4
        private const val TARGET_IMAGE_WIDTH_PX = 1240
    }

    private val renderExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    override fun onDestroy() {
        renderExecutor.shutdownNow()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WHATSAPP_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "sendInvoiceImageWithMessage" -> {
                    val phone = call.argument<String>("phone")?.trim().orEmpty()
                    val filePath = call.argument<String>("filePath")?.trim().orEmpty()
                    val message = call.argument<String>("message").orEmpty()
                    val digits = phone.replace(Regex("[^0-9]"), "")
                    val pdfFile = File(filePath)

                    if (digits.isEmpty() || filePath.isEmpty() || !pdfFile.exists() || !pdfFile.canRead() || renderExecutor.isShutdown) {
                        result.success(false)
                        return@setMethodCallHandler
                    }

                    renderExecutor.execute {
                        val pngFile = renderPdfToPng(pdfFile)
                        runOnUiThread {
                            if (isFinishing || isDestroyed) {
                                result.success(false)
                                return@runOnUiThread
                            }
                            if (pngFile == null) {
                                result.success(false)
                                return@runOnUiThread
                            }
                            val ok = sendFileDirectToWhatsApp(
                                rawPhone = phone,
                                file = pngFile,
                                mimeType = "image/png",
                                clipLabel = "Invoice Image",
                                message = message,
                                includeMessage = message.isNotBlank(),
                                showPasteHint = false
                            )
                            result.success(ok)
                        }
                    }
                }
                "sendPdfWithMessage" -> {
                    val phone = call.argument<String>("phone")?.trim().orEmpty()
                    val filePath = call.argument<String>("filePath")?.trim().orEmpty()
                    val message = call.argument<String>("message").orEmpty()

                    val ok = sendFileDirectToWhatsApp(
                        rawPhone = phone,
                        file = File(filePath),
                        mimeType = "application/pdf",
                        clipLabel = "Invoice PDF",
                        message = message,
                        includeMessage = true,
                        showPasteHint = true
                    )
                    result.success(ok)
                }
                "sendPdfOnly" -> {
                    val phone = call.argument<String>("phone")?.trim().orEmpty()
                    val filePath = call.argument<String>("filePath")?.trim().orEmpty()

                    val ok = sendFileDirectToWhatsApp(
                        rawPhone = phone,
                        file = File(filePath),
                        mimeType = "application/pdf",
                        clipLabel = "Invoice PDF",
                        message = "",
                        includeMessage = false,
                        showPasteHint = false
                    )
                    result.success(ok)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isPackageInstalled(pkg: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    pkg,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(pkg, 0)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Renders a 1-to-4 page PDF invoice into a single crisp white-background PNG
     * in cacheDir so WhatsApp Android natively auto-fills EXTRA_TEXT as caption.
     */
    private fun renderPdfToPng(pdfFile: File): File? {
        if (!pdfFile.exists() || !pdfFile.canRead()) return null

        val renderedPages = mutableListOf<Bitmap>()
        var combined: Bitmap? = null
        return try {
            ParcelFileDescriptor.open(pdfFile, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                PdfRenderer(pfd).use { renderer ->
                    val pageCount = min(renderer.pageCount, MAX_RENDER_PAGES)
                    if (pageCount <= 0) return null

                    for (index in 0 until pageCount) {
                        renderer.openPage(index).use { page ->
                            val scale = TARGET_IMAGE_WIDTH_PX.toFloat() / page.width.coerceAtLeast(1)
                            val width = TARGET_IMAGE_WIDTH_PX
                            val height = (page.height * scale).roundToInt().coerceAtLeast(1)
                            val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                            bmp.eraseColor(Color.WHITE)
                            page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            renderedPages.add(bmp)
                        }
                    }
                }
            }

            if (renderedPages.isEmpty()) return null

            val dividerHeight = if (renderedPages.size > 1) 4 else 0
            val totalHeight = renderedPages.sumOf { it.height } +
                dividerHeight * (renderedPages.size - 1)
            val maxWidth = renderedPages.maxOf { it.width }

            val outBitmap = Bitmap.createBitmap(maxWidth, totalHeight, Bitmap.Config.ARGB_8888)
            combined = outBitmap
            val canvas = Canvas(outBitmap)
            canvas.drawColor(Color.WHITE)

            val dividerPaint = Paint().apply {
                color = Color.parseColor("#E2E8F0")
                style = Paint.Style.FILL
            }

            var currentY = 0
            for ((idx, pageBmp) in renderedPages.withIndex()) {
                canvas.drawBitmap(pageBmp, 0f, currentY.toFloat(), null)
                currentY += pageBmp.height
                if (!pageBmp.isRecycled) pageBmp.recycle()
                if (idx < renderedPages.lastIndex) {
                    canvas.drawRect(
                        0f,
                        currentY.toFloat(),
                        maxWidth.toFloat(),
                        (currentY + dividerHeight).toFloat(),
                        dividerPaint
                    )
                    currentY += dividerHeight
                }
            }

            val outFile = File(cacheDir, "${pdfFile.nameWithoutExtension}.png")
            FileOutputStream(outFile).use { fos ->
                outBitmap.compress(Bitmap.CompressFormat.PNG, 95, fos)
                fos.flush()
            }
            outFile
        } catch (_: OutOfMemoryError) {
            null
        } catch (_: Exception) {
            null
        } finally {
            for (bmp in renderedPages) {
                if (!bmp.isRecycled) bmp.recycle()
            }
            if (combined != null && !combined.isRecycled) {
                combined.recycle()
            }
        }
    }

    private fun sendFileDirectToWhatsApp(
        rawPhone: String,
        file: File,
        mimeType: String,
        clipLabel: String,
        message: String,
        includeMessage: Boolean,
        showPasteHint: Boolean
    ): Boolean {
        val digits = rawPhone.replace(Regex("[^0-9]"), "")
        if (digits.isEmpty() || !file.exists() || !file.canRead()) return false

        val targetPackage = when {
            isPackageInstalled("com.whatsapp") -> "com.whatsapp"
            isPackageInstalled("com.whatsapp.w4b") -> "com.whatsapp.w4b"
            else -> return false
        }

        return try {
            val contentUri: Uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.raseedo.fileprovider",
                file
            )

            grantUriPermission(
                targetPackage,
                contentUri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION
            )

            val intent = Intent(Intent.ACTION_SEND).apply {
                setPackage(targetPackage)
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, contentUri)
                putExtra("jid", "$digits@s.whatsapp.net")
                clipData = ClipData.newUri(contentResolver, clipLabel, contentUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

                if (includeMessage && message.isNotBlank()) {
                    putExtra(Intent.EXTRA_TEXT, message)
                }
            }

            if (intent.resolveActivity(packageManager) == null) {
                return false
            }

            if (includeMessage && message.isNotBlank()) {
                val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                clipboard?.setPrimaryClip(ClipData.newPlainText("Payment Reminder", message))
            }

            startActivity(intent)

            if (showPasteHint && includeMessage && message.isNotBlank()) {
                Toast.makeText(
                    this,
                    "PDF ready! Tap 'Add a caption...' -> Paste",
                    Toast.LENGTH_LONG
                ).show()
            }
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }
}
