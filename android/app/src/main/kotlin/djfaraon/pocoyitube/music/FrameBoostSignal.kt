package djfaraon.pocoyitube.music

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.PowerManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * +144: adaptado de Mornye (FrameBoostSignal.kt, LGPL-3.0-only).
 * Android 13 agregó las llamadas nativas de hint de rendimiento
 * que hace el lado Dart (lib/core/perf/frame_boost.dart).
 */
internal fun frameBoostAllowed(sdk: Int, shown: Boolean, powerSave: Boolean): Boolean =
    sdk >= Build.VERSION_CODES.TIRAMISU && shown && !powerSave

/**
 * Dice a Dart si puede pedir velocidad de procesador al empezar
 * un movimiento: solo con la actividad visible y sin ahorro de
 * batería. Sin aviso nunca pide, así un motor sin actividad
 * queda callado.
 */
internal class FrameBoostSignal(private val context: Context) : BroadcastReceiver() {
    private var channel: MethodChannel? = null

    fun start(engine: FlutterEngine) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || channel != null) return
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        context.registerReceiver(
            this,
            IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED),
            Context.RECEIVER_NOT_EXPORTED,
        )
        send(shown = true)
    }

    fun stop() {
        if (channel == null) return
        context.unregisterReceiver(this)
        send(shown = false)
        channel = null
    }

    override fun onReceive(context: Context, intent: Intent) = send(shown = true)

    private fun send(shown: Boolean) {
        val powerSave = context.getSystemService(PowerManager::class.java)?.isPowerSaveMode ?: true
        channel?.invokeMethod("allow", frameBoostAllowed(Build.VERSION.SDK_INT, shown, powerSave))
    }

    private companion object {
        const val CHANNEL = "djfaraon.pocoyitube.music/frame_boost"
    }
}
