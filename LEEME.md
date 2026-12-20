# Camara para iPhone (uso privado, gratis, sin Mac)

    iPhone (app)  --cable USB (Punto de acceso)  o  Wi-Fi-->  PC (camara_usb.py)  -->  camara virtual  -->  Discord

La app muestra una **clave de 4 digitos** que cambia cada vez que la abres. El PC debe usarla,
asi nadie mas de tu red puede ver la camara.

## PARTE 1: Obtener la app en tu iPhone (sin Mac)
Necesitas: cuenta gratuita de GitHub, tu Apple ID y **Sideloadly** (sideloadly.io) en el PC.

1. Crea un repositorio en GitHub (publico = minutos de compilacion gratis; privado tambien sirve
   pero consume del limite mensual gratuito).
2. Sube TODO el contenido de esta carpeta (incluida la carpeta oculta `.github`).
3. Ve a la pestana **Actions**. Se ejecuta "Compilar IPA" (si no, pulsa *Run workflow*). Tarda unos minutos.
4. Cuando termine en verde, entra en la ejecucion y descarga el artefacto **CamaraUSB-ipa**
   (es un .zip con `CamaraUSB.ipa` dentro).
5. Conecta el iPhone al PC, abre **Sideloadly**, arrastra el `.ipa`, escribe tu Apple ID y pulsa *Start*.
6. En el iPhone: *Ajustes > General > VPN y gestion de dispositivos* > confia en tu Apple ID.
   (Con iOS 16 o superior, activa tambien *Ajustes > Privacidad y seguridad > Modo desarrollador*.)
7. Abre la app, acepta los permisos de **camara** y **red local**.

Con Apple ID gratis la app **caduca a los 7 dias**: vuelve a instalarla con Sideloadly.

Si tienes un Mac: `brew install xcodegen`, `xcodegen generate`, abre `CamaraUSB.xcodeproj`,
elige tu equipo en *Signing* y pulsa Run.

## PARTE 2: PC (Windows)
1. Instala **OBS Studio** (solo por su "OBS Virtual Camera") y **Python 3.10+**.
2. En la carpeta `pc`: `pip install -r requirements.txt`

## PARTE 3: Conexion
### Opcion A: por cable USB (Punto de acceso)
1. Instala **Apple Devices** (Microsoft Store) o iTunes, para que Windows reconozca el iPhone.
2. En el iPhone: *Ajustes > Punto de acceso personal* > activar. Conecta el cable USB y toca *Confiar*.
3. Windows crea una red por el cable. La app muestra la IP del iPhone (normalmente `172.20.10.1`).
4. En `pc`:  `python camara_usb.py --host 172.20.10.1 --key 1234`   (usa la clave de tu pantalla)

### Opcion B: por Wi-Fi (misma red)
`python camara_usb.py --host IP_QUE_MUESTRA_LA_APP --key 1234`

Despues, en Discord: *Ajustes > Voz y video > Camara* > **OBS Virtual Camera**.

Opciones utiles: `--preview` (ventana de prueba), `--mirror`, `--rotate 90|180|270`,
`--width 1920 --height 1080`.

## Problemas frecuentes
- Imagen girada: prueba `--rotate`. La camara frontal puede requerir `--mirror`.
- "No llego ningun cuadro": abre la app en primer plano, revisa IP y clave, y el permiso de Red local.
- El Punto de acceso no aparece: depende de tu operador; prueba la Opcion B (Wi-Fi).
- Falla la compilacion en Actions: abre el paso que fallo, copia el error y envialo para corregirlo.
- La app debe estar abierta con la pantalla encendida (se mantiene encendida a proposito).
