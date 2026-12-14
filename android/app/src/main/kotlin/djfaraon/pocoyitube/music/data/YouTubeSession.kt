package djfaraon.pocoyitube.music.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.webkit.CookieManager
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Sesión de YouTube del usuario (Conexiones).
 *
 * Las cookies nacen en el WebView de inicio de sesión y NUNCA salen
 * del teléfono salvo en las peticiones a YouTube que hace la propia
 * app. En reposo van cifradas con AES-GCM y una llave del Android
 * Keystore (no exportable); Dart solo recibe nombre/foto/estado,
 * jamás los valores de las cookies, y ningún log los imprime.
 */
object YouTubeSession {
    private const val PREFS = "youtube_session"
    private const val KEY_COOKIES = "cookies_enc"
    private const val KEY_IV = "cookies_iv"
    private const val KEY_NAME = "account_name"
    private const val KEY_PHOTO = "account_photo"
    private const val KEY_HANDLE = "account_handle"
    private const val KEY_ALIAS = "pocoyitube_youtube_session"
    private const val ORIGIN = "https://music.youtube.com"

    data class Account(
        val connected: Boolean,
        val name: String? = null,
        val photoUrl: String? = null,
        val handle: String? = null,
        val error: String? = null,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "connected" to connected,
            "name" to name,
            "photoUrl" to photoUrl,
            "handle" to handle,
            "error" to error,
        )
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun cachedAccount(context: Context): Account {
        val p = prefs(context)
        val connected = cookieHeader(context) != null
        return Account(
            connected = connected,
            name = if (connected) p.getString(KEY_NAME, null) else null,
            photoUrl = if (connected) p.getString(KEY_PHOTO, null) else null,
            handle = if (connected) p.getString(KEY_HANDLE, null) else null,
        )
    }

    /** ¿Hay sesión guardada? (sin descifrar de más ni loguear nada). */
    fun isConnected(context: Context): Boolean =
        cookieHeader(context) != null

    /**
     * Lee las cookies que el WebView ya dejó en el CookieManager de
     * Android, las cifra y valida la cuenta contra account_menu.
     * Devuelve la cuenta real (nombre/foto) o el motivo si aún no hay
     * sesión completa.
     */
    fun captureFromWebView(context: Context): Account {
        val manager = CookieManager.getInstance()
        runCatching { manager.flush() }
        // Candidatos en orden, cada uno validado contra account_menu
        // antes de guardarse. Antes se mezclaban los cuatro dominios
        // en un solo mapa y el ÚLTIMO ganaba: las cookies de
        // google.com pisaban las de youtube.com (SAPISID y compañía
        // existen en ambos dominios con valores distintos), así que
        // a music.youtube.com le llegaba una mezcla que no reconoce
        // y respondía sin cuenta aunque el WebView ya estaba dentro
        // (captura del A07, 2026-12-14: YouTube Music con su cuenta
        // y la app diciendo "todavía no quedó la sesión"). La ruta
        // de InnerTune/Metrolist es leer solo music.youtube.com.
        val perUrl = listOf(
            "https://music.youtube.com",
            "https://www.youtube.com",
            "https://accounts.google.com",
            "https://www.google.com",
        ).map { url ->
            parseCookieHeader(runCatching { manager.getCookie(url) }.getOrNull())
        }
        val candidates = mutableListOf<Map<String, String>>()
        // 1) Solo music.youtube.com, 2) solo www.youtube.com,
        // 3) mezcla con prioridad YouTube (el primero gana, Google
        // solo rellena lo que falte, p. ej. SID).
        candidates += perUrl[0]
        candidates += perUrl[1]
        val merged = linkedMapOf<String, String>()
        for (cookies in perUrl) {
            for ((name, value) in cookies) {
                if (name !in merged) merged[name] = value
            }
        }
        candidates += merged
        var lastError: Account? = null
        for (candidate in candidates.distinct()) {
            if (!hasAuthCookie(candidate)) continue
            val header = candidate.entries
                .joinToString("; ") { "${it.key}=${it.value}" }
            val account = validateAndStore(context, header)
            if (account.connected) return account
            lastError = account
        }
        return lastError ?: Account(connected = false, error = "waiting")
    }

    private fun parseCookieHeader(raw: String?): Map<String, String> {
        val cookies = linkedMapOf<String, String>()
        if (raw.isNullOrBlank()) return cookies
        for (part in raw.split(';')) {
            val pair = part.trim()
            val eq = pair.indexOf('=')
            if (eq <= 0) continue
            val name = pair.substring(0, eq).trim()
            val value = pair.substring(eq + 1).trim()
            if (name.isNotEmpty() && value.isNotEmpty()) cookies[name] = value
        }
        return cookies
    }

    /**
     * ¿Trae cookie de autenticación? Solo SAPISID y variantes: el
     * SID vive en .google.com y no siempre viene en las cookies de
     * youtube.com, así que exigirlo rechazaba sesiones buenas.
     */
    private fun hasAuthCookie(cookies: Map<String, String>): Boolean =
        cookies.keys.any {
            it == "SAPISID" || it == "__Secure-3PAPISID" || it == "__Secure-1PAPISID"
        }

    /**
     * Respaldo si Google bloquea el WebView: el usuario pega el
     * header Cookie de su navegador ya con sesión. Se valida igual
     * que la captura y se guarda cifrado; nunca se loguea.
     */
    fun savePastedCookie(context: Context, raw: String): Account {
        val merged = linkedMapOf<String, String>()
        for (part in raw.split(';', '\n')) {
            val pair = part.trim().removePrefix("Cookie:").trim()
            val eq = pair.indexOf('=')
            if (eq <= 0) continue
            val name = pair.substring(0, eq).trim()
            val value = pair.substring(eq + 1).trim()
            if (name.isNotEmpty() && value.isNotEmpty()) merged[name] = value
        }
        val hasAuth = merged.keys.any {
            it == "SAPISID" || it == "__Secure-3PAPISID" || it == "__Secure-1PAPISID"
        }
        if (!hasAuth) return Account(connected = false, error = "waiting")
        return validateAndStore(
            context,
            merged.entries.joinToString("; ") { "${it.key}=${it.value}" },
        )
    }

    /**
     * Valida las cookies candidatas contra account_menu ANTES de
     * guardarlas. Antes se guardaban primero y se validaban después:
     * si Google había bloqueado el login y las cookies eran parciales
     * o muertas, quedaban guardadas igual (el error de red/HTTP se
     * devolvía como "conectado" cacheado) y desde ahí cada petición
     * de Inicio/buscar/resolve salía con credenciales muertas. Eso
     * tumbaba la música tras intentar conectar. Ahora una sesión que
     * YouTube no reconoce jamás se guarda.
     */
    private fun validateAndStore(context: Context, header: String): Account {
        val parsed = try {
            parseAccount(postAccountMenu(header))
        } catch (e: Exception) {
            return Account(connected = false, error = e.message ?: "expired")
        } ?: return Account(connected = false, error = "waiting")
        storeCookies(context, header)
        prefs(context).edit()
            .putString(KEY_NAME, parsed.name)
            .putString(KEY_PHOTO, parsed.photoUrl)
            .putString(KEY_HANDLE, parsed.handle)
            .apply()
        return parsed
    }

    /** Valida la sesión guardada y actualiza nombre/foto cacheados. */
    fun refreshAccount(context: Context): Account {
        val header = cookieHeader(context)
            ?: return Account(connected = false)
        return try {
            val root = postAccountMenu(header)
            val parsed = parseAccount(root)
            if (parsed == null) {
                // Cookies presentes pero YouTube no reconoce cuenta:
                // sesión vencida o incompleta. Se limpia para no
                // mandar credenciales muertas en cada petición.
                disconnect(context)
                Account(connected = false, error = "expired")
            } else {
                prefs(context).edit()
                    .putString(KEY_NAME, parsed.name)
                    .putString(KEY_PHOTO, parsed.photoUrl)
                    .putString(KEY_HANDLE, parsed.handle)
                    .apply()
                parsed
            }
        } catch (e: Exception) {
            // HTTP 400/401/403 = YouTube rechazó la sesión: se borra
            // para no seguir mandando credenciales muertas. Sin red
            // (excepción de IO) no se borra: se devuelve lo cacheado.
            val code = (e as? IllegalStateException)?.message
                ?.removePrefix("HTTP ")?.toIntOrNull()
            if (code == 400 || code == 401 || code == 403) {
                disconnect(context)
                return Account(connected = false, error = "expired")
            }
            val cached = cachedAccount(context)
            if (cached.connected) cached
            else Account(connected = false, error = e.message)
        }
    }

    fun disconnect(context: Context) {
        prefs(context).edit().clear().apply()
        runCatching {
            val manager = CookieManager.getInstance()
            manager.removeAllCookies(null)
            manager.flush()
        }
    }

    /**
     * Pone los headers de autenticación InnerTube (Cookie +
     * SAPISIDHASH) si hay sesión. Sin sesión no toca la conexión:
     * todo sigue anónimo como antes.
     */
    fun applyAuth(context: Context, connection: HttpURLConnection, origin: String = ORIGIN) {
        val header = cookieHeader(context) ?: return
        applyAuthHeader(connection, header, origin)
    }

    /**
     * Cookie + Authorization SAPISIDHASH. Cada variante de cookie
     * lleva su propio esquema (como yt-dlp): SAPISID → SAPISIDHASH,
     * __Secure-1PAPISID → SAPISID1PHASH, __Secure-3PAPISID →
     * SAPISID3PHASH. Antes el valor de __Secure-3PAPISID se mandaba
     * como SAPISIDHASH y YouTube no reconocía la sesión cuando no
     * venía el SAPISID pelón.
     */
    private fun applyAuthHeader(
        connection: HttpURLConnection,
        header: String,
        origin: String,
    ): Boolean {
        val timestamp = System.currentTimeMillis() / 1000
        val schemes = listOf(
            "SAPISID" to "SAPISIDHASH",
            "__Secure-1PAPISID" to "SAPISID1PHASH",
            "__Secure-3PAPISID" to "SAPISID3PHASH",
        )
        val authorization = schemes.mapNotNull { (cookie, scheme) ->
            val value = cookieValue(header, cookie) ?: return@mapNotNull null
            val digest = MessageDigest.getInstance("SHA-1")
                .digest("$timestamp $value $origin".toByteArray(Charsets.UTF_8))
                .joinToString("") { "%02x".format(it) }
            "$scheme ${timestamp}_$digest"
        }
        if (authorization.isEmpty()) return false
        connection.setRequestProperty("Cookie", header)
        connection.setRequestProperty(
            "Authorization", authorization.joinToString(" ")
        )
        connection.setRequestProperty("X-Origin", origin)
        connection.setRequestProperty("X-Goog-AuthUser", "0")
        return true
    }

    private fun cookieValue(header: String, name: String): String? {
        for (part in header.split(';')) {
            val pair = part.trim()
            val eq = pair.indexOf('=')
            if (eq > 0 && pair.substring(0, eq).trim() == name) {
                return pair.substring(eq + 1).trim().takeIf { it.isNotEmpty() }
            }
        }
        return null
    }

    private fun postAccountMenu(cookieHeader: String): JSONObject {
        val url = URL(
            "https://music.youtube.com/youtubei/v1/account/account_menu" +
                "?prettyPrint=false"
        )
        val body = JSONObject().apply {
            put("context", JSONObject().apply {
                put("client", JSONObject().apply {
                    put("clientName", "WEB_REMIX")
                    put("clientVersion", "1.20240122.01.00")
                    put("hl", "es")
                    put("gl", "MX")
                })
            })
        }
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 15000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", ORIGIN)
            setRequestProperty("Referer", "$ORIGIN/")
        }
        // Auth con el header recién capturado (aún no releído de prefs).
        applyAuthHeader(connection, cookieHeader, ORIGIN)
        try {
            connection.outputStream.use {
                it.write(body.toString().toByteArray(Charsets.UTF_8))
            }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                error("HTTP ${connection.responseCode}")
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    /** Busca activeAccountHeaderRenderer en cualquier nivel. */
    private fun parseAccount(root: JSONObject): Account? {
        val header = findObject(root, "activeAccountHeaderRenderer") ?: return null
        val name = runsText(header.optJSONObject("accountName"))
            .ifBlank { runsText(header.optJSONObject("accountByline")) }
        val handle = runsText(header.optJSONObject("channelHandle"))
            .ifBlank { null }
        val thumbs = header.optJSONObject("accountPhoto")
            ?.optJSONArray("thumbnails")
        var photo: String? = null
        var bestWidth = -1
        if (thumbs != null) {
            for (i in 0 until thumbs.length()) {
                val t = thumbs.optJSONObject(i) ?: continue
                val width = t.optInt("width", 0)
                val url = t.optString("url").takeIf { it.isNotBlank() } ?: continue
                if (width >= bestWidth) {
                    bestWidth = width
                    photo = url
                }
            }
        }
        if (name.isBlank() && photo == null) return null
        return Account(
            connected = true,
            name = name.takeIf { it.isNotBlank() },
            photoUrl = photo,
            handle = handle,
        )
    }

    private fun findObject(node: Any?, key: String): JSONObject? {
        when (node) {
            is JSONObject -> {
                node.optJSONObject(key)?.let { return it }
                val keys = node.keys()
                while (keys.hasNext()) {
                    findObject(node.opt(keys.next()), key)?.let { return it }
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    findObject(node.opt(i), key)?.let { return it }
                }
            }
        }
        return null
    }

    private fun runsText(obj: JSONObject?): String {
        if (obj == null) return ""
        obj.optString("simpleText").takeIf { it.isNotBlank() }?.let { return it }
        val runs = obj.optJSONArray("runs") ?: return ""
        val out = StringBuilder()
        for (i in 0 until runs.length()) {
            out.append(runs.optJSONObject(i)?.optString("text").orEmpty())
        }
        return out.toString().trim()
    }

    // ---- Cifrado en reposo (AES-GCM + Android Keystore) ----

    private fun secretKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)
            ?.let { return it.secretKey }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore"
        )
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return generator.generateKey()
    }

    private fun storeCookies(context: Context, header: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, secretKey())
        val encrypted = cipher.doFinal(header.toByteArray(Charsets.UTF_8))
        prefs(context).edit()
            .putString(KEY_COOKIES, Base64.encodeToString(encrypted, Base64.NO_WRAP))
            .putString(KEY_IV, Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            .apply()
    }

    private fun cookieHeader(context: Context): String? {
        val p = prefs(context)
        val encrypted = p.getString(KEY_COOKIES, null) ?: return null
        val iv = p.getString(KEY_IV, null) ?: return null
        return runCatching {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.DECRYPT_MODE,
                secretKey(),
                GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP))
            )
            String(
                cipher.doFinal(Base64.decode(encrypted, Base64.NO_WRAP)),
                Charsets.UTF_8
            )
        }.getOrNull()?.takeIf { it.isNotBlank() }
    }
}
