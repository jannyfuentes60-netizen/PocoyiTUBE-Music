package djfaraon.pocoyitube.music.data

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import djfaraon.pocoyitube.music.data.local.UserPreferencesRepository
import djfaraon.pocoyitube.music.util.AppLog
import kotlinx.coroutines.flow.first
import java.io.File
import java.io.FileInputStream

/**
 * Carpeta de descargas elegida por el usuario con SAF (5.4).
 *
 * Sin carpeta elegida se publica como siempre en MediaStore
 * (Music/PocoyiTUBE Music y Movies/PocoyiTUBE Music). Con carpeta,
 * el árbol `content://` guardado en DataStore tiene permiso
 * persistente de lectura/escritura y cada descarga crea su documento
 * ahí con el título de la canción. Room guarda el `content://` del
 * documento, así que Biblioteca lo lista en vivo y ExoPlayer lo
 * reproduce local igual que un URI de MediaStore.
 *
 * Si el permiso se revocó o la carpeta ya no existe, el estado se
 * reporta no disponible para Ajustes y la publicación cae a la
 * carpeta predeterminada: la descarga no se pierde ni se borra la
 * biblioteca.
 */
data class DownloadFolderState(
    val uri: String? = null,
    val name: String? = null,
    val isCustom: Boolean = false,
    val available: Boolean = true,
    val error: String? = null
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "uri" to uri,
        "name" to name,
        "isCustom" to isCustom,
        "available" to available,
        "error" to error
    )
}

object DownloadFolder {
    const val UNAVAILABLE_ERROR =
        "La carpeta elegida ya no está disponible o se revocó el permiso."

    suspend fun current(
        context: Context,
        preferences: UserPreferencesRepository
    ): DownloadFolderState {
        val prefs = preferences.preferencesFlow.first()
        val rawUri = prefs.downloadFolderUri.trim()
        if (rawUri.isBlank()) return DownloadFolderState()
        val savedName = prefs.downloadFolderName.trim().ifBlank { null }
        val treeUri = runCatching { Uri.parse(rawUri) }.getOrNull()
            ?: return unavailable(rawUri, savedName)
        if (!DocumentsContract.isTreeUri(treeUri)) {
            return unavailable(rawUri, savedName)
        }
        val hasPermission = context.contentResolver.persistedUriPermissions.any {
            it.uri.toString() == treeUri.toString() && it.isReadPermission &&
                it.isWritePermission
        }
        if (!hasPermission) return unavailable(rawUri, savedName)
        val liveName = queryDisplayName(context, treeDocumentUri(treeUri))
            ?: return unavailable(rawUri, savedName)
        return DownloadFolderState(
            uri = rawUri,
            name = liveName.ifBlank { savedName ?: liveName },
            isCustom = true,
            available = true
        )
    }

    suspend fun saveChosen(
        context: Context,
        preferences: UserPreferencesRepository,
        treeUri: Uri
    ): DownloadFolderState {
        require(DocumentsContract.isTreeUri(treeUri)) {
            "La carpeta elegida no es válida."
        }
        val name = queryDisplayName(context, treeDocumentUri(treeUri))
            ?.takeIf { it.isNotBlank() }
            ?: throw IllegalStateException("No se pudo leer la carpeta elegida.")
        preferences.setDownloadFolder(treeUri.toString(), name)
        AppLog.logAction(context, "descargas: carpeta elegida -> $name")
        return DownloadFolderState(
            uri = treeUri.toString(),
            name = name,
            isCustom = true,
            available = true
        )
    }

    suspend fun clear(
        context: Context,
        preferences: UserPreferencesRepository
    ): DownloadFolderState {
        val prefs = preferences.preferencesFlow.first()
        val rawUri = prefs.downloadFolderUri.trim()
        if (rawUri.isNotBlank()) {
            runCatching {
                context.contentResolver.releasePersistableUriPermission(
                    Uri.parse(rawUri),
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
            }
        }
        preferences.clearDownloadFolder()
        AppLog.logAction(context, "descargas: carpeta predeterminada")
        return DownloadFolderState()
    }

    /**
     * Publica [sourceFile] en la carpeta elegida. Devuelve null si no
     * hay carpeta elegida o si ya no está disponible/falla la
     * escritura: quien llama publica entonces en la predeterminada y
     * deja el aviso en el registro. Nunca tira por carpeta revocada.
     */
    suspend fun publish(
        context: Context,
        preferences: UserPreferencesRepository,
        sourceFile: File,
        displayName: String,
        mimeType: String
    ): PublishedDownload? {
        val state = current(context, preferences)
        if (!state.isCustom) return null
        if (!state.available || state.uri.isNullOrBlank()) {
            AppLog.logAction(
                context,
                "descargas: carpeta elegida no disponible; uso predeterminada"
            )
            return null
        }
        val treeUri = Uri.parse(state.uri)
        var createdUri: Uri? = null
        return runCatching {
            val parentDocumentUri = treeDocumentUri(treeUri)
            val concreteMime = mimeType.takeUnless { it.endsWith("/*") }
                ?: "application/octet-stream"
            createdUri = DocumentsContract.createDocument(
                context.contentResolver,
                parentDocumentUri,
                concreteMime,
                displayName
            ) ?: error("No se pudo crear el archivo en la carpeta elegida.")
            val targetUri = createdUri!!
            context.contentResolver.openOutputStream(targetUri, "w")?.use { out ->
                FileInputStream(sourceFile).use { input -> input.copyTo(out) }
            } ?: error("No se pudo escribir en la carpeta elegida.")
            val actualName = queryDisplayName(context, targetUri)
                ?.takeIf { it.isNotBlank() } ?: displayName
            val folderName = state.name?.takeIf { it.isNotBlank() } ?: "Carpeta elegida"
            AppLog.logAction(
                context,
                "descargas: guardado en carpeta elegida -> $folderName/$actualName"
            )
            PublishedDownload(
                uri = targetUri,
                displayPath = "$folderName/$actualName",
                fileName = actualName,
                fileSizeBytes = sourceFile.length()
            )
        }.onFailure { error ->
            createdUri?.let { uri ->
                runCatching {
                    DocumentsContract.deleteDocument(context.contentResolver, uri)
                }
            }
            AppLog.logAction(
                context,
                "descargas: carpeta elegida FALLO (${error.message}); uso predeterminada"
            )
        }.getOrNull()
    }

    data class PublishedDownload(
        val uri: Uri,
        val displayPath: String,
        val fileName: String,
        val fileSizeBytes: Long
    )

    private fun unavailable(uri: String, name: String?) = DownloadFolderState(
        uri = uri,
        name = name,
        isCustom = true,
        available = false,
        error = UNAVAILABLE_ERROR
    )

    private fun treeDocumentUri(treeUri: Uri): Uri =
        DocumentsContract.buildDocumentUriUsingTree(
            treeUri,
            DocumentsContract.getTreeDocumentId(treeUri)
        )

    private fun queryDisplayName(context: Context, documentUri: Uri): String? =
        runCatching {
            context.contentResolver.query(
                documentUri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return@use null
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index < 0) null else cursor.getString(index)
            }
        }.getOrNull()
}
