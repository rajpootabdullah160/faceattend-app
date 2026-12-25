package edu.faceattend.classroom

import android.app.Activity
import android.print.PrintManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import java.io.InputStream

/** Lays out the printed register with the same page styles as before and opens Android printing. */
class ReportPrinter(private val activity: Activity) {
    /** Kept while Android prints. */
    private var page: WebView? = null

    fun print(html: String, done: (Exception?) -> Unit) {
        page?.destroy()
        val web = WebView(activity)
        page = web
        web.settings.apply {
            javaScriptEnabled = false
            allowFileAccess = false
            allowContentAccess = false
        }
        web.webViewClient = object : WebViewClient() {
            private var printed = false

            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
                fun reply(type: String, code: Int, reason: String, body: InputStream) =
                    WebResourceResponse(type, "UTF-8", code, reason, emptyMap(), body)
                return when (request.url.toString()) {
                    REPORT -> reply("text/html", 200, "OK", html.byteInputStream())
                    "$HOST/dm.ttf" -> reply("font/ttf", 200, "OK", activity.assets.open("flutter_assets/assets/fonts/DM.ttf"))
                    else -> reply("text/plain", 404, "Not Found", ByteArray(0).inputStream())
                }
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (printed) return
                printed = true
                try {
                    val printing = activity.getSystemService(PrintManager::class.java)
                    printing.print("FaceAttend", view.createPrintDocumentAdapter("FaceAttend report"), null)
                    done(null)
                } catch (e: Exception) {
                    done(e)
                }
            }
        }
        web.loadUrl(REPORT)
    }

    private companion object {
        const val HOST = "https://appassets.androidplatform.net"
        const val REPORT = "$HOST/report.html"
    }
}
