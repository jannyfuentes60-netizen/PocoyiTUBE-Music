# Discord Rich Presence — PocoyiTUBE Music

La presencia es fija (rola, artista, portada grande, logo chiquito y
tiempo de reproducción). Solo falta registrar la aplicación una vez
en Discord, gratis:

1. Entra a https://discord.com/developers/applications y crea una
   aplicación nueva llamada **PocoyiTUBE Music**.
2. En **OAuth2**: enciende **Public Client** y agrega el redirect
   exacto `http://127.0.0.1:9384/callback`.
3. En **Discord Social SDK → Getting Started**: activa el Social SDK
   para la aplicación (el scope `sdk.social_layer_presence` es de
   ahí; sin esto Discord rechaza el login).
4. En **Rich Presence → Art Assets**: sube el logo de la app
   (1024×1024, está en
   `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png`) con el
   nombre de asset **`pocoyitube`**.
5. Copia el **Application ID** (General Information) y pégalo en la
   app: Ajustes → Conexiones → Discord → Pegar Application ID.
   Para la oficial se fija en `kDiscordApplicationId`
   (`lib/core/discord/discord_presence.dart`) y ya no se pide.

Después: Conectar Discord → autorizar → la rola que suene sale en tu
perfil. El token queda cifrado en el teléfono (Keystore); no hay
servidor propio ni Supabase.
