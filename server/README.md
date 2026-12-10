# Desplegar HogarQuest en la nube (gratis)

Con esto la app del celular y la web funcionan en cualquier parte, **sin que la PC esté encendida**.

## Opción A: Render (recomendado, más fácil)

1. Ve a https://render.com y crea una cuenta gratuita.
2. Botón **"New +" → "Web Service"**.
3. Conecta tu cuenta de GitHub y sube la carpeta `HogarQuest` a un repositorio (o usa "Public Git repository" si ya está en línea).
4. Configura el Web Service:
   - **Root Directory**: `server`
   - **Build Command**: (vacío)
   - **Start Command**: `npm start`
   - **Instance Type**: Free
5. Da **"Create Web Service"**. Espera 3-5 minutos a que haga deploy.
6. Cuando esté listo tendrás una URL tipo `https://hogarquest-server.onrender.com`.

> Importante: antes del deploy, copia la carpeta `build/web` **dentro de `server/`** (llámala `web`), porque el servidor sirve la web compilada. Puedes generar el build con `flutter build web`.

## Opción B: Railway

1. Ve a https://railway.app y crea una cuenta.
2. **"New Project" → "Deploy from GitHub repo"** (sube `HogarQuest`).
3. Ajusta:
   - **Root Directory**: `server`
   - **Start Command**: `npm start`
   - Mismo paso: copia `build/web` a `server/web`.
4. Railway detecta `package.json` y arranca solo.

## Configurar la app para apuntar a la nube

Configura `API_BASE_URL` al compilar con la URL del servicio. No agregues claves
privadas ni tokens compartidos a Flutter.

```dart
static const String baseUrl = 'https://hogarquest-server.onrender.com';
```

Recompila la app: `flutter build apk` (celular) y `flutter build web`.

## Persistencia de datos

> **Recomendado:** configura una base MongoDB gratuita (Atlas) para que tu información
> **sobreviva a los redespliegues** de Render. Sin esto, el servidor guarda en su disco
> local, que Render **borra en cada deploy**.

### Opción recomendada: MongoDB Atlas (gratis)

1. Ve a https://www.mongodb.com/atlas → **"Try Free"** → crea cuenta.
2. En **Deployments → Databases** pulsa **"Create"** para un clúster **M0 Free** (eligiendo MongoDB Atlas, no local). Espera ~2 min a que se cree.
3. **Database Access → Add New Database User**: usuario `hogarquest` + contraseña propia (guárdala).
4. **Network Access → Add IP Address**: elige **"Allow access from anywhere"** (0.0.0.0/0).
5. **Connect → Drivers**: copia la **connection string** que termina en `.mongodb.net/`.
6. En **Render → tu Web Service → Environment**: agrega la variable:

   ```
   MONGODB_URI=mongodb+srv://hogarquest:TU_PASSWORD@cluster0.xxxxx.mongodb.net/hogarquest?retryWrites=true&w=majority
   ```

7. **Deploy** (Render se redespliega). En los logs verás `DB en la nube (MongoDB) conectada`.

La primera vez sube los datos actuales; de ahí en adelante espeja todo a la nube.

## Autenticación familiar

Antes de arrancar la nueva versión del servidor, configura estas variables en
el entorno del servicio:

- `SESSION_SECRET`: secreto aleatorio de al menos 32 caracteres. Puedes
  generarlo localmente con `node -e "console.log(require('crypto').randomBytes(48).toString('base64url'))"`.
- `FIREBASE_CREDENTIALS_B64`: credencial JSON de Firebase Admin codificada en
  Base64, necesaria para verificar los tokens de Google y enviar notificaciones.
  Guárdala solo en el gestor de secretos del proveedor, nunca en el repositorio.
- `MONGODB_URI`: recomendado para conservar los hogares y sus invitaciones entre
  redespliegues.

En Firebase Console habilita **Authentication → Google** y **Correo
electrónico/contraseña**. Asegúrate de que las opciones de Firebase de
Android/Web y sus clientes OAuth correspondan a los paquetes y dominios donde
se publica la app. El registro con correo y Google está disponible en Android
y Web; en Windows se mantiene el acceso por código de familia y PIN.

El registro guarda primero la cuenta y su rol. Después de iniciar sesión con
Google, los padres crean el hogar y los hijos solicitan unirse con el código de
invitación; las cuentas que aún no completan este paso se conservan en el
almacenamiento local o en MongoDB y pueden retomarlo al volver a iniciar sesión.

El primer arranque migra la base existente como el hogar inicial y conserva su
código de hogar; en almacenamiento local crea una copia `.pre-family-migration.bak`.
Los demás miembros se incorporan con una invitación de un solo uso y esperan la
aprobación del administrador. Las sesiones del servidor se firman con
`SESSION_SECRET`.

El token de escritura antiguo ya no se usa. Si se publicó previamente, rótalo y
no lo vuelvas a incluir en builds de la app.

- Sin `MONGODB_URI`, el servidor sigue funcionando con `hogarquest_data.json` local (como antes).

## Datos iniciales

La primera vez, el servidor sirve `hogarquest_data.json` tal cual. Si quieres empezar limpio, borra el archivo antes del primer deploy o sube uno nuevo desde cualquier cliente con la app (el botón de sincronizar lo reemplaza).
