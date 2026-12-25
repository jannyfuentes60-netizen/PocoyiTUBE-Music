package djfaraon.pocoyitube.music.host

import android.content.Context
import android.view.View
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import djfaraon.pocoyitube.music.player.PlayerManager
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * +134: superficie de video del reproductor. PlayerView sin
 * controles (los controles son los de PocoyiTUBE) enganchada al
 * deck activo de ExoPlayer: el mismo stream que suena se ve, con
 * su audio. Al salir de la vista se desengancha sin parar la
 * música.
 */
class VideoSurfaceViewFactory(
    private val playerManager: () -> PlayerManager,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        VideoSurfaceView(context, playerManager())
}

@UnstableApi
class VideoSurfaceView(
    context: Context,
    private val playerManager: PlayerManager,
) : PlatformView {
    private val playerView = PlayerView(context).apply {
        useController = false
        resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        setShutterBackgroundColor(android.graphics.Color.BLACK)
    }

    init {
        playerManager.attachVideoSurface(playerView)
    }

    override fun getView(): View = playerView

    override fun dispose() {
        playerManager.detachVideoSurface(playerView)
    }

    companion object {
        const val VIEW_TYPE = "djfaraon.pocoyitube.music/video_surface"
    }
}
