package djfaraon.pocoyitube.music.host

import android.annotation.SuppressLint
import android.content.Context
import android.view.View
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Navegador dentro de la app para iniciar sesión en YouTube
 * (Ajustes → Conexiones). Es un WebView real de Android: la
 * contraseña la escribe el usuario en la página de Google y la app
 * nunca la ve; solo captura las cookies de sesión que Google deja
 * en el CookieManager (ver YouTubeSession).
 */
class YouTubeLoginViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        YouTubeLoginView(context)
}

@SuppressLint("SetJavaScriptEnabled")
class YouTubeLoginView(context: Context) : PlatformView {
    private val webView: WebView = WebView(context).apply {
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.databaseEnabled = true
        settings.cacheMode = WebSettings.LOAD_DEFAULT
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = true
        settings.setSupportZoom(true)
        settings.builtInZoomControls = true
        settings.displayZoomControls = false
        // UA de escritorio: el login web de YouTube Music es el que
        // deja las cookies WEB_REMIX que usa el motor InnerTube.
        settings.userAgentString =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
        val cookies = CookieManager.getInstance()
        cookies.setAcceptCookie(true)
        cookies.setAcceptThirdPartyCookies(this, true)
        webChromeClient = WebChromeClient()
        webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                CookieManager.getInstance().flush()
            }
        }
        loadUrl(LOGIN_URL)
    }

    override fun getView(): View = webView

    override fun dispose() {
        webView.stopLoading()
        webView.destroy()
    }

    companion object {
        const val VIEW_TYPE = "djfaraon.pocoyitube.music/youtube-login"
        private const val LOGIN_URL =
            "https://accounts.google.com/ServiceLogin?service=youtube" +
                "&continue=https%3A%2F%2Fmusic.youtube.com%2F"
    }
}
