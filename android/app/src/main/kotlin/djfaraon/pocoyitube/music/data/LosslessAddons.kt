package djfaraon.pocoyitube.music.data

import android.content.Context
import djfaraon.pocoyitube.music.util.AppLog
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Addons lossless del usuario (protocolo abierto de BitChord:
 * manifest.json + search + stream, GET/JSON). Dart guarda la lista
 * y la sincroniza por el canal del host; aquí se resuelve antes de
 * YouTube: si un addon tiene la misma grabación en FLAC/ALAC/WAV
 * VERIFICADO contra los bytes reales, suena eso; si no, el camino
 * normal de YouTube Music. PocoyiTUBE Lossless viene integrado:
 * se siembra aquí mismo para que resuelva aunque el usuario nunca
 * abra Ajustes (Dart solo sincroniza si su provider se instancia).
 *
 * Los addons con `"bitchordAuth": true` solo aceptan la app oficial
 * de BitChord (401 aquí): se saltan y queda el motivo en el registro.
 */
object LosslessAddons {
    private const val PREFS = "lossless_addons"
    private const val KEY = "addons_json"
    private const val KEY_BUILTIN_REMOVED = "builtin_removed"
    private const val BUILTIN_BASE =
        "https://stream.pencarimovie.com/66ff097863dedb7ccd8401d5ffe616f3/music"
    private const val BUILTIN_NAME = "PocoyiTUBE Lossless"

    data class Resolved(
        val url: String,
        val codec: String,
        val sampleRateHz: Int?,
        val bitDepth: Int?,
        val bitrateKbps: Int?,
        val addonName: String,
        val allowDownloads: Boolean,
        val verifiedLossless: Boolean = true,
    ) {
        fun formatInfoMap(): Map<String, Any?> = mapOf(
            "format" to codec,
            "sampleRateHz" to sampleRateHz,
            "bitDepth" to bitDepth,
            "bitrateKbps" to bitrateKbps,
        )
    }

    private data class Addon(
        val baseUrl: String,
        val name: String,
        val allowDownloads: Boolean,
        val bitchordAuth: Boolean,
        val quality: String,
        val enabled: Boolean,
    )

    fun save(context: Context, addonsJson: String) {
        // Si Dart sincroniza sin la integrada, el usuario la quitó:
        // no resucitarla al sembrar. Si viene, limpiar la marca.
        val hasBuiltIn = runCatching {
            val array = JSONArray(addonsJson)
            (0 until array.length()).any {
                array.optJSONObject(it)?.optString("baseUrl")
                    ?.trimEnd('/') == BUILTIN_BASE
            }
        }.getOrDefault(false)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, addonsJson)
            .putBoolean(KEY_BUILTIN_REMOVED, !hasBuiltIn).apply()
    }

    private fun load(context: Context): List<Addon> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY, null)
        val saved = if (raw == null) emptyList() else runCatching {
            val array = JSONArray(raw)
            (0 until array.length()).mapNotNull { i ->
                val row = array.optJSONObject(i) ?: return@mapNotNull null
                val base = row.optString("baseUrl").trimEnd('/')
                if (base.isEmpty()) return@mapNotNull null
                val options = row.optJSONArray("qualityOptions")
                val firstQuality = options?.optJSONObject(0)?.optString("value")
                val selected = row.optString("selectedQuality")
                    .takeIf { it.isNotEmpty() }
                Addon(
                    baseUrl = base,
                    name = row.optString("name", base),
                    allowDownloads = row.optBoolean("allowDownloads", true),
                    bitchordAuth = row.optBoolean("bitchordAuth", false),
                    quality = selected ?: firstQuality?.takeIf { it.isNotEmpty() }
                        ?: "LOSSLESS",
                    enabled = row.optBoolean("enabled", true),
                )
            }
        }.getOrDefault(emptyList())
        // Sembrar la integrada primero salvo que el usuario la haya
        // quitado. Si ya estaba agregada a mano, un solo renglón con
        // su interruptor y el nombre PocoyiTUBE Lossless.
        val removed = prefs.getBoolean(KEY_BUILTIN_REMOVED, false)
        val merged = if (removed) saved else {
            val manual = saved.firstOrNull { it.baseUrl == BUILTIN_BASE }
            listOf(
                Addon(
                    baseUrl = BUILTIN_BASE,
                    name = BUILTIN_NAME,
                    allowDownloads = manual?.allowDownloads ?: true,
                    bitchordAuth = false,
                    quality = manual?.quality ?: "LOSSLESS",
                    enabled = manual?.enabled ?: true,
                )
            ) + saved.filter { it.baseUrl != BUILTIN_BASE }
        }
        return merged.filter { it.enabled }
    }

    fun hasAddons(context: Context): Boolean = load(context).isNotEmpty()

    // Caché de resueltos: search+stream+verificación tarda varios
    // segundos en 4G; repetir la canción no debe pagarlos otra vez.
    private val cache = mutableMapOf<String, Pair<Long, Resolved>>()

    // 1.0.8+84: caché corta de "no estaba" SOLO para reproducción.
    // Sin ella, cada tap/next de una canción que el addon no tiene
    // repetía search+stream+verificación en segundo plano y competía
    // con el stream que sí suena. La descarga FLAC no la usa: ahí la
    // regla sigue siendo pedirle primero al addon de verdad.
    private val missCache = mutableMapOf<String, Long>()

    private fun cacheKey(title: String, artist: String, duration: Long) =
        "${normalize(title)}|${normalize(artist)}|$duration"

    private fun missKey(
        addons: List<Addon>,
        title: String,
        artist: String,
        duration: Long,
    ): String = addons.joinToString(",") {
        "${it.baseUrl}|${it.quality}|${it.bitchordAuth}"
    } + "||" + cacheKey(title, artist, duration)

    /** Resuelto ya en caché, sin tocar red (arranque instantáneo). */
    fun peekCached(
        title: String,
        artist: String,
        durationSeconds: Long,
    ): Resolved? {
        val key = cacheKey(title, artist, durationSeconds)
        synchronized(cache) {
            val hit = cache[key]
            if (hit != null &&
                System.currentTimeMillis() - hit.first < 30 * 60_000
            ) {
                return hit.second
            }
        }
        return null
    }

    /**
     * Busca la misma grabación en los addons en orden y devuelve el
     * primer stream lossless verificado. Null = seguir con YouTube.
     * [forDownload] salta addons con allowDownloads=0.
     */
    fun resolve(
        context: Context,
        title: String,
        artist: String,
        durationSeconds: Long,
        forDownload: Boolean = false,
        acceptLossyForDownload: Boolean = false,
        fastPlayback: Boolean = false,
    ): Resolved? {
        val key = cacheKey(title, artist, durationSeconds)
        synchronized(cache) {
            val hit = cache[key]
            if (hit != null &&
                System.currentTimeMillis() - hit.first < 30 * 60_000 &&
                (!forDownload || hit.second.allowDownloads)
            ) {
                return hit.second
            }
        }
        val addons = load(context)
        val miss = missKey(addons, title, artist, durationSeconds)
        if (!forDownload) {
            synchronized(missCache) {
                val missedAt = missCache[miss]
                if (missedAt != null &&
                    System.currentTimeMillis() - missedAt < 3 * 60_000
                ) {
                    return null
                }
            }
        }
        for (addon in addons) {
            if (forDownload && !addon.allowDownloads) continue
            if (addon.bitchordAuth) {
                AppLog.logAction(
                    context,
                    "addon ${addon.name}: solo acepta la app oficial de BitChord, se salta"
                )
                continue
            }
            val resolved = runCatching {
                resolveIn(
                    context, addon, title, artist, durationSeconds,
                    acceptLossyForDownload, fastPlayback,
                )
            }.onFailure {
                AppLog.logAction(
                    context,
                    "addon ${addon.name} FALLO: ${it.message}"
                )
            }.getOrNull()
            if (resolved != null) {
                synchronized(cache) {
                    cache[key] = System.currentTimeMillis() to resolved
                }
                return resolved
            }
        }
        if (!forDownload) {
            synchronized(missCache) {
                if (missCache.size > 64) missCache.clear()
                missCache[miss] = System.currentTimeMillis()
            }
        }
        return null
    }

    private fun resolveIn(
        context: Context,
        addon: Addon,
        title: String,
        artist: String,
        durationSeconds: Long,
        acceptLossyForDownload: Boolean = false,
        fastPlayback: Boolean = false,
    ): Resolved? {
        val query = if (artist.isBlank()) title else "$title $artist"
        val searchUrl = "${addon.baseUrl}/search?q=" +
            URLEncoder.encode(query, "UTF-8") +
            "&quality=" + URLEncoder.encode(addon.quality, "UTF-8")
        val search = getJson(searchUrl, fastPlayback) ?: return null
        val tracks = search.optJSONArray("tracks") ?: return null
        val wantTitle = normalize(title)
        val wantArtist = normalize(artist)
        var bestId: String? = null
        var bestStreamUrl: String? = null
        var bestScore = -1
        for (i in 0 until tracks.length()) {
            val row = tracks.optJSONObject(i) ?: continue
            val id = row.optString("id")
            if (id.isEmpty()) continue
            if (normalize(row.optString("title")) != wantTitle) continue
            val gotArtist = normalize(row.optString("artist"))
            val artistOk = wantArtist.isEmpty() ||
                (gotArtist.isNotEmpty() &&
                    (gotArtist == wantArtist ||
                        gotArtist.contains(wantArtist) ||
                        wantArtist.contains(gotArtist)))
            if (!artistOk) continue
            var score = 2
            val duration = row.optDouble("duration", -1.0)
            if (durationSeconds > 0 && duration > 0) {
                val diff = kotlin.math.abs(duration - durationSeconds)
                if (diff > 10) continue
                score += if (diff <= 3) 2 else 1
            }
            if (score > bestScore) {
                bestScore = score
                bestId = id
                bestStreamUrl = row.optString("streamURL").takeIf { it.isNotEmpty() }
            }
        }
        val trackId = bestId ?: return null
        val streamUrl = "${addon.baseUrl}/stream/" +
            URLEncoder.encode(trackId, "UTF-8").replace("+", "%20") +
            "?quality=" + URLEncoder.encode(addon.quality, "UTF-8")
        val stream = getJson(streamUrl, fastPlayback)
        val mediaUrl: String
        var codec = ""
        var sampleRate: Int? = null
        var bitDepth: Int? = null
        var bitrateKbps: Int? = null
        if (stream != null) {
            if (stream.optBoolean("encrypted", false)) return null
            mediaUrl = stream.optString("url").trim()
            codec = stream.optString("codec")
                .ifEmpty { stream.optString("format") }
                .lowercase().trim()
            sampleRate = normalizeSampleRate(stream.optDouble("sampleRate", -1.0))
            bitDepth = stream.optInt("bitDepth", -1).takeIf { it > 0 }
            bitrateKbps = normalizeBitrate(stream.optDouble("bitrate", -1.0))
        } else {
            mediaUrl = bestStreamUrl ?: return null
        }
        if (!mediaUrl.startsWith("https://") && !mediaUrl.startsWith("http://")) {
            return null
        }
        // Verificación real: los primeros bytes mandan. Etiqueta
        // lossless sobre stream con pérdida no cuenta para sonar.
        // Para descargar FLAC, si el addon entrega otro formato se
        // acepta igual y ffmpeg lo convierte a FLAC (orden del
        // usuario), dejando claro en el registro que la fuente era
        // con pérdida cuando no verifica lossless.
        val verified = verifyHeader(mediaUrl, fastPlayback)
        if (verified == null && !acceptLossyForDownload) return null
        val realCodec = verified?.first ?: codec.ifEmpty {
            mediaUrl.substringBefore('?').substringAfterLast('.', "")
                .lowercase()
        }.ifEmpty { "m4a" }
        AppLog.logAction(
            context,
            if (verified != null) {
                "addon ${addon.name}: $title en ${verified.first} verificado"
            } else {
                "addon ${addon.name}: $title en $realCodec SIN verificar " +
                    "lossless (fuente con pérdida); para descarga se " +
                    "convertirá a FLAC con ffmpeg"
            }
        )
        return Resolved(
            url = mediaUrl,
            codec = realCodec,
            sampleRateHz = sampleRate ?: verified?.second,
            bitDepth = bitDepth ?: verified?.third,
            bitrateKbps = bitrateKbps,
            addonName = addon.name,
            allowDownloads = addon.allowDownloads,
            verifiedLossless = verified != null,
        )
    }

    private fun normalizeSampleRate(value: Double): Int? = when {
        value <= 0 -> null
        value < 1000 -> (value * 1000).toInt()
        else -> value.toInt()
    }

    private fun normalizeBitrate(value: Double): Int? = when {
        value <= 0 -> null
        value > 10000 -> (value / 1000).toInt()
        else -> value.toInt()
    }

    private fun normalize(value: String): String {
        var text = value.lowercase()
        for ((from, to) in mapOf(
            "á" to "a", "é" to "e", "í" to "i", "ó" to "o",
            "ú" to "u", "ü" to "u", "ñ" to "n",
        )) {
            text = text.replace(from, to)
        }
        text = text.replace(
            Regex("""\((official|video|audio|lyric|visualizer)[^)]*\)"""), " "
        )
        text = text.replace(Regex("""\[[^\]]*\]"""), " ")
        text = text.replace(Regex("""\s*-\s*topic$"""), "")
        return text.replace(Regex("""[^a-z0-9]+"""), " ").trim()
            .replace(Regex("""\s+"""), " ")
    }

    private fun getJson(url: String, fastPlayback: Boolean = false): JSONObject? {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = if (fastPlayback) 3_000 else 6_000
            readTimeout = if (fastPlayback) 4_000 else 8_000
            setRequestProperty("Accept", "application/json")
            setRequestProperty("User-Agent", "PocoyiTUBE Music (addon client)")
        }
        try {
            val code = connection.responseCode
            if (code !in 200..299) return null
            val body = connection.inputStream.bufferedReader().use { it.readText() }
            return runCatching { JSONObject(body) }.getOrNull()
        } finally {
            connection.disconnect()
        }
    }

    /** Cabecera real: FLAC STREAMINFO, WAV RIFF/fmt o ALAC en MP4. */
    private fun verifyHeader(
        url: String,
        fastPlayback: Boolean = false,
    ): Triple<String, Int?, Int?>? {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = if (fastPlayback) 3_000 else 6_000
            readTimeout = if (fastPlayback) 4_000 else 8_000
            setRequestProperty("Range", "bytes=0-8191")
            setRequestProperty("User-Agent", "PocoyiTUBE Music (addon client)")
        }
        try {
            if (connection.responseCode !in 200..299) return null
            val bytes = connection.inputStream.use { stream ->
                // Solo la cabecera: si el servidor ignora Range no
                // bajar el FLAC entero (34 MB) antes de sonar.
                val buffer = ByteArray(8192)
                var read = 0
                while (read < buffer.size) {
                    val n = stream.read(buffer, read, buffer.size - read)
                    if (n < 0) break
                    read += n
                }
                buffer.copyOf(read)
            }
            return verifyHeaderBytes(bytes)
        } finally {
            connection.disconnect()
        }
    }

    internal fun verifyHeaderBytes(bytes: ByteArray): Triple<String, Int?, Int?>? {
        fun u(i: Int) = bytes[i].toInt() and 0xFF
        if (bytes.size >= 42 &&
            u(0) == 0x66 && u(1) == 0x4C && u(2) == 0x61 && u(3) == 0x43
        ) {
            val sampleRate = (u(18) shl 12) or (u(19) shl 4) or (u(20) shr 4)
            val bitDepth = (((u(20) and 0x01) shl 4) or (u(21) shr 4)) + 1
            return Triple(
                "flac",
                sampleRate.takeIf { it > 0 },
                bitDepth.takeIf { it > 1 },
            )
        }
        if (bytes.size >= 44 &&
            String(bytes, 0, 4, Charsets.US_ASCII) == "RIFF" &&
            String(bytes, 8, 4, Charsets.US_ASCII) == "WAVE"
        ) {
            val audioFormat = u(20) or (u(21) shl 8)
            if (audioFormat != 1 && audioFormat != 3) return null
            val sampleRate = u(24) or (u(25) shl 8) or (u(26) shl 16) or (u(27) shl 24)
            val bitDepth = u(34) or (u(35) shl 8)
            return Triple("wav", sampleRate.takeIf { it > 0 }, bitDepth.takeIf { it > 0 })
        }
        if (bytes.size >= 12 &&
            String(bytes, 4, 4, Charsets.US_ASCII) == "ftyp" &&
            String(bytes, Charsets.US_ASCII).contains("alac")
        ) {
            return Triple("alac", null, null)
        }
        return null
    }
}
