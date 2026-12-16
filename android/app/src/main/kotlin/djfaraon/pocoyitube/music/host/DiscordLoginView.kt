package djfaraon.pocoyitube.music.host

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import djfaraon.pocoyitube.music.data.DiscordTokenStore
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.lang.ref.WeakReference
import org.json.JSONObject

/**
 * Navegador dentro de la app para iniciar sesión en Discord
 * (Ajustes → Conexiones), igual que el de YouTube: el usuario pone
 * su correo/usuario y contraseña en la página oficial de Discord
 * sin salir de PocoyiTUBE Music. Nada de Chrome externo ni de
 * redirect OAuth2 que haya que registrar en el portal.
 *
 * La contraseña nunca pasa por la app: al tocar «Listo» el host
 * captura el token de sesión que Discord ya dejó en el WebView
 * (localStorage, como hacen Metrolist/InnerTune para su Rich
 * Presence), lo cifra con Keystore y Dart solo lo usa para hablar
 * con Discord. Nunca se imprime en registros.
 */
class DiscordLoginViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        DiscordLoginView(context)
}

@SuppressLint("SetJavaScriptEnabled")
class DiscordLoginView(context: Context) : PlatformView {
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
        // UA de Chrome Android sin la marca «; wv» del WebView:
        // Discord sirve su login web normal y deja la sesión en
        // localStorage igual que en el navegador.
        settings.userAgentString =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) " +
                "AppleWebKit/537.36 (KHTML, like Gecko) " +
                "Chrome/131.0.0.0 Mobile Safari/537.36"
        settings.javaScriptCanOpenWindowsAutomatically = true
        settings.mediaPlaybackRequiresUserGesture = false
        val cookies = CookieManager.getInstance()
        cookies.setAcceptCookie(true)
        cookies.setAcceptThirdPartyCookies(this, true)
        webChromeClient = WebChromeClient()
        webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                CookieManager.getInstance().flush()
            }

            // Todo se queda dentro de la app: ningún enlace abre
            // Chrome ni la app de Discord.
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: android.webkit.WebResourceRequest?,
            ): Boolean = false
        }
        loadUrl(LOGIN_URL)
    }

    init {
        current = WeakReference(webView)
    }

    override fun getView(): View = webView

    override fun dispose() {
        if (current?.get() === webView) current = null
        webView.stopLoading()
        webView.destroy()
    }

    companion object {
        const val VIEW_TYPE = "djfaraon.pocoyitube.music/discord-login"
        private const val LOGIN_URL = "https://discord.com/login"

        private var current: WeakReference<WebView>? = null

        /**
         * Captura la sesión que Discord dejó en el WebView abierto.
         * Devuelve true solo si había token y quedó cifrado.
         */
        fun captureSession(context: Context, done: (Boolean) -> Unit) {
            val view = current?.get()
            if (view == null) {
                done(false)
                return
            }
            val script = """
                (function() {
                  try {
                    var t = localStorage.getItem('token');
                    if (t) return t;
                    var f = document.createElement('iframe');
                    document.body.appendChild(f);
                    t = f.contentWindow.localStorage.getItem('token');
                    f.remove();
                    return t;
                  } catch (e) { return null; }
                })()
            """.trimIndent()
            Handler(Looper.getMainLooper()).post {
                view.evaluateJavascript(script) { raw ->
                    val token = parseToken(raw)
                    if (token == null) {
                        done(false)
                    } else {
                        val json = JSONObject()
                            .put("access", token)
                            .put("kind", "user")
                            .toString()
                        DiscordTokenStore.save(context, json)
                        done(true)
                    }
                }
            }
        }

        /** Borra la sesión web de Discord al desconectar. */
        fun clearWebSession() {
            WebStorage.getInstance().deleteOrigin("https://discord.com")
            CookieManager.getInstance().flush()
        }

        private fun parseToken(raw: String?): String? {
            if (raw.isNullOrBlank() || raw == "null") return null
            // evaluateJavascript devuelve el string entre comillas
            // JSON; el token guardado también va entre comillas.
            var value = runCatching {
                JSONObject("{\"v\":$raw}").optString("v")
            }.getOrDefault(raw.trim('"'))
            value = value.trim().trim('"')
            return value.takeIf { it.length >= 20 && !it.contains(' ') }
        }
    }
}
