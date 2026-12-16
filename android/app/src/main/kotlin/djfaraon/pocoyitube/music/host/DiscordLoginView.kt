package djfaraon.pocoyitube.music.host

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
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
 * (Cuenta y integraciones), igual que el de YouTube: el usuario
 * pone su correo/usuario y contraseña en la página oficial de
 * Discord sin salir de PocoyiTUBE Music. Nada de Chrome externo ni
 * de redirect OAuth2 que haya que registrar en el portal.
 *
 * La contraseña nunca pasa por la app. El login se detecta SOLO:
 * un gancho en la página observa la sesión que el propio cliente
 * web de Discord usa en sus llamadas (encabezado Authorization y
 * respuesta del login) y, en cuanto aparece, el host la guarda
 * cifrada con Keystore y Dart cierra la pantalla sin que el
 * usuario tenga que tocar «Listo». La captura anterior solo leía
 * localStorage y el cliente actual ya no deja ahí el token: por
 * eso decía «Todavía no hay sesión» estando ya dentro de la
 * cuenta (captura del A07, 2026-12-15). Nunca se imprime en
 * registros.
 */
class DiscordLoginViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        DiscordLoginView(context)
}

@SuppressLint("SetJavaScriptEnabled")
class DiscordLoginView(private val appContext: Context) : PlatformView {
    private val handler = Handler(Looper.getMainLooper())
    private var saved = false
    private var disposed = false

    private val poll = object : Runnable {
        override fun run() {
            if (disposed || saved) return
            captureSession(appContext) { ok ->
                if (ok) {
                    saved = true
                } else if (!disposed) {
                    handler.postDelayed(this, 1200)
                }
            }
        }
    }

    private val webView: WebView = WebView(appContext).apply {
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
        // Discord sirve su login web normal.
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
            override fun onPageStarted(
                view: WebView?,
                url: String?,
                favicon: Bitmap?,
            ) {
                // Gancho lo antes posible, antes de que el cliente
                // de Discord haga su primera llamada con sesión.
                view?.evaluateJavascript(HOOK_JS, null)
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                CookieManager.getInstance().flush()
                view?.evaluateJavascript(HOOK_JS, null)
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
        handler.postDelayed(poll, 1500)
    }

    override fun getView(): View = webView

    override fun dispose() {
        disposed = true
        handler.removeCallbacks(poll)
        if (current?.get() === webView) current = null
        webView.stopLoading()
        webView.destroy()
    }

    companion object {
        const val VIEW_TYPE = "djfaraon.pocoyitube.music/discord-login"
        private const val LOGIN_URL = "https://discord.com/login"

        private var current: WeakReference<WebView>? = null

        /**
         * Observa la sesión que el cliente web de Discord usa en
         * sus propias llamadas: encabezado Authorization de
         * fetch/XHR y token de la respuesta de /auth/login (y de
         * /auth/mfa). Queda en window.__pocoyiDiscordToken para que
         * la captura lo lea; no sale de la página por otro lado.
         */
        private val HOOK_JS = """
            (function() {
              if (window.__pocoyiHook) return;
              window.__pocoyiHook = true;
              function save(t) {
                if (t && typeof t === 'string' && t.length >= 40 &&
                    t.indexOf('.') > 0) {
                  window.__pocoyiDiscordToken = t.replace(/^"|"$/g, '');
                }
              }
              function fromHeaders(h) {
                try {
                  if (!h) return;
                  if (typeof h.get === 'function') {
                    save(h.get('Authorization') || h.get('authorization'));
                  } else if (Array.isArray(h)) {
                    h.forEach(function(p) {
                      if (p && String(p[0]).toLowerCase() === 'authorization') save(p[1]);
                    });
                  } else {
                    save(h.Authorization || h.authorization);
                  }
                } catch (e) {}
              }
              var origFetch = window.fetch;
              if (origFetch) {
                window.fetch = function(input, init) {
                  try {
                    if (init) fromHeaders(init.headers);
                    if (input && input.headers) fromHeaders(input.headers);
                  } catch (e) {}
                  var result = origFetch.apply(this, arguments);
                  try {
                    var url = String((input && input.url) || input || '');
                    if (url.indexOf('/auth/login') >= 0 ||
                        url.indexOf('/auth/mfa') >= 0) {
                      result.then(function(r) {
                        r.clone().json().then(function(j) {
                          if (j) save(j.token);
                        }).catch(function() {});
                      }).catch(function() {});
                    }
                  } catch (e) {}
                  return result;
                };
              }
              var origOpen = XMLHttpRequest.prototype.open;
              var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
              XMLHttpRequest.prototype.open = function(method, url) {
                this.__pocoyiUrl = String(url || '');
                return origOpen.apply(this, arguments);
              };
              XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
                if (String(name).toLowerCase() === 'authorization') save(value);
                return origSetHeader.apply(this, arguments);
              };
              var origSend = XMLHttpRequest.prototype.send;
              XMLHttpRequest.prototype.send = function() {
                var xhr = this;
                if (xhr.__pocoyiUrl &&
                    (xhr.__pocoyiUrl.indexOf('/auth/login') >= 0 ||
                     xhr.__pocoyiUrl.indexOf('/auth/mfa') >= 0)) {
                  xhr.addEventListener('load', function() {
                    try { save(JSON.parse(xhr.responseText).token); } catch (e) {}
                  });
                }
                return origSend.apply(this, arguments);
              };
            })();
        """.trimIndent()

        private val READ_JS = """
            (function() {
              try {
                if (window.__pocoyiDiscordToken) {
                  return window.__pocoyiDiscordToken;
                }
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

        /**
         * Captura la sesión de Discord del WebView abierto y la
         * guarda cifrada. Devuelve true solo si había sesión.
         */
        fun captureSession(context: Context, done: (Boolean) -> Unit) {
            val view = current?.get()
            if (view == null) {
                done(false)
                return
            }
            Handler(Looper.getMainLooper()).post {
                // Reinstala el gancho por si la página navegó a una
                // ruta nueva sin pasar por onPageStarted.
                view.evaluateJavascript(HOOK_JS, null)
                view.evaluateJavascript(READ_JS) { raw ->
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
            // JSON; el token guardado también puede ir entre comillas.
            var value = runCatching {
                JSONObject("{\"v\":$raw}").optString("v")
            }.getOrDefault(raw.trim('"'))
            value = value.trim().trim('"')
            // Token de usuario de Discord: tres partes con puntos
            // (o mfa.…). Nada más corto se acepta como sesión.
            val looksLikeToken = value.length >= 40 &&
                value.count { it == '.' } >= 2 &&
                !value.contains(' ')
            return value.takeIf { looksLikeToken }
        }
    }
}
