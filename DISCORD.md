# Discord Rich Presence — PocoyiTUBE Music

La presencia es fija (rola, artista, portada grande, logo chiquito y
tiempo de reproducción). El login es dentro de la app, como el de
YouTube: Ajustes → Conexiones → Discord → Conectar abre un navegador
interno con la página oficial de Discord para poner correo/usuario y
contraseña sin salir de PocoyiTUBE Music. Nada de Chrome externo ni
de redirect OAuth2 que registrar. La contraseña nunca pasa por la
app: el host captura la sesión que Discord deja en el WebView y la
cifra en el teléfono (Keystore); no hay servidor propio ni Supabase.

Lo único del portal de Discord (una vez, gratis) es la aplicación
registrada, porque su nombre y logo son los que salen en el perfil:

1. Aplicación llamada **PocoyiTUBE Music** en
   https://discord.com/developers/applications.
2. En **Rich Presence → Art Assets**: logo de la app (1024×1024,
   está en `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png`)
   con el nombre de asset **`pocoyitube`**. Mientras ese asset no
   exista (verificado 2026-12-15: la app registrada no tiene
   ninguno), el logo chiquito se resuelve como asset externo desde
   el repo público; si se sube el asset, la app lo usa solo.
3. El **Application ID** ya va fijo en el código
   (`kDiscordApplicationId`, `lib/core/discord/discord_presence.dart`):
   nadie lo pega en la app.

Después: Conectar Discord → iniciar sesión → Listo → la rola que
suene sale en tu perfil.
