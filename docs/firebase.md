# Firebase Authentication opcional

Esta guía cubre el adaptador de `backend/firebase_auth.py`. Úsalo cuando quieras que Firebase Authentication gestione el correo y la contraseña y que el servidor guarde el perfil y el historial en Firestore. El buscador y los demás modos de registro pueden funcionar sin activar este adaptador.

**Elige un único modo de cuentas por instalación.** Las cuentas locales y las del modo Firestore con contraseña gestionada por el servidor tienen un esquema distinto. Cambiar de modo requiere migrar las identidades y el historial. El adaptador no hace esa migración automáticamente.

## Preparar un entorno privado

1. Usa un proyecto Firebase exclusivo para Camello. El adaptador admite IDs de hasta 30 caracteres que empiecen por `camello` o `empleo-colombia`, con sufijos opcionales separados por guiones. Verifica el ID en la consola.
2. En **Authentication → Método de acceso**, habilita **Correo electrónico/contraseña** y guarda. Consulta la [guía de Firebase Authentication](https://firebase.google.com/docs/auth/web/password-auth). Si la consola exige un cambio de plan, revisa sus condiciones antes de aceptarlo.
3. Prepara Firestore en modo nativo con la base `(default)`. Comprueba que las reglas publicadas coincidan con [firestore.rules](../firestore.rules). Las reglas deniegan la lectura y escritura directa desde clientes. El servidor utiliza [OAuth e IAM](https://firebase.google.com/docs/firestore/use-rest-api) y valida la identidad antes de acceder al historial.
4. Asigna al usuario local o a una cuenta de servicio dedicada los [permisos de Firestore](https://firebase.google.com/docs/firestore/security/iam) para leer, listar, crear y actualizar documentos. Para un rol personalizado usa `datastore.entities.get`, `datastore.entities.list`, `datastore.entities.create` y `datastore.entities.update`.
5. Si el entorno aún no tiene la dependencia OAuth, instálala en el entorno Python del servidor.

```bash
python3 -m pip install 'google-auth[requests]==2.63.6'
```

En una instalación nueva, puedes publicar únicamente las reglas con la CLI de Firebase. El comando reemplaza las reglas de la base predeterminada del proyecto indicado. Verifica el destino antes de ejecutarlo.

```bash
firebase deploy --only firestore:rules --project "${CAMELLO_FIREBASE_PROJECT_ID:?Falta el ID de Camello}"
```

## Variables del servidor

Guarda estas variables en secretos privados del entorno. Mantén las credenciales fuera de Git, de la compilación web y del navegador.

| Variable | Contenido |
| --- | --- |
| `CAMELLO_FIREBASE_PROJECT_ID` | ID del proyecto exclusivo de Camello. |
| `CAMELLO_FIREBASE_API_KEY` | Clave web de ese proyecto para la [API REST de Authentication](https://firebase.google.com/docs/reference/rest/auth). |
| `CAMELLO_FIREBASE_USE_ADC` | Define `1` para las credenciales de desarrollo local descritas abajo. |
| `CAMELLO_FIREBASE_SERVICE_ACCOUNT` | Alternativa a ADC. Contenido JSON completo de una cuenta de servicio del mismo proyecto. |

Elige **ADC** o **cuenta de servicio**. Deja sin definir la otra opción y la variable `CAMELLO_FIRESTORE_PROJECT` del modo de registro del servidor. El adaptador comprueba que la clave web pertenezca al proyecto antes de enviar credenciales. Un error de configuración bloquea el acceso de este modo.

### Desarrollo local con ADC

En un entorno de confianza con Google Cloud CLI, puedes usar [credenciales predeterminadas de aplicación de usuario](https://docs.cloud.google.com/docs/authentication/set-up-adc-local-dev-environment). Los comandos siguientes actualizan las credenciales locales de gcloud y su [proyecto de cuota](https://docs.cloud.google.com/sdk/gcloud/reference/auth/application-default/set-quota-project). El usuario debe tener `serviceusage.services.use` sobre ese proyecto.

```bash
gcloud auth application-default login
gcloud auth application-default set-quota-project "${CAMELLO_FIREBASE_PROJECT_ID:?Falta el ID de Camello}"
export CAMELLO_FIREBASE_USE_ADC=1
```

Camello lee solo un archivo ADC de tipo `authorized_user` con el proyecto de cuota configurado. Busca la ruta de `GOOGLE_APPLICATION_CREDENTIALS` o, en su ausencia, `application_default_credentials.json` dentro de `CLOUDSDK_CONFIG` o `~/.config/gcloud`. Usa esta opción únicamente en un entorno local privado.

## Datos y recuperación

- La API de Authentication recibe el correo y la contraseña. Firestore guarda el UID, el nombre y el correo en `profiles/{uid}`.
- El registro usa el correo electrónico y no solicita cédula. Las reservas antiguas de `documentsByHash` no se consultan ni se modifican.
- La escritura en Firestore exige que el perfil del UID aún no exista. Authentication y Firestore son servicios separados. Si el alta se interrumpe antes del commit, el usuario puede repetir el registro con el mismo correo y contraseña. Si el commit terminó, puede iniciar sesión.
- Cada apertura actualiza en `profiles/{uid}/views/{jobId}` el contador y la hora del servidor. El historial devuelve hasta cien ofertas distintas en orden de apertura reciente. Una apertura no acredita una postulación.
- El servidor obtiene el UID desde Authentication y comprueba que coincida con el perfil. Los tokens de Firebase se reservan para la sesión del servidor. Mantén el acceso privado y usa HTTPS para acceder en remoto.

## Verificación sin proyecto real

Las pruebas unitarias sustituyen las llamadas a Authentication y OAuth por respuestas controladas.

```bash
python3 -m unittest -v backend.tests.test_firebase_auth
```

Para probar las reglas y las operaciones de Firestore, usa la [suite de emuladores](https://firebase.google.com/docs/emulator-suite/install_and_configure) con Java 21 y Firebase CLI desde la raíz del proyecto. El caso adicional solo se habilita cuando el emulador escucha en `127.0.0.1:8188`. Utiliza datos de prueba y el proyecto ficticio `demo-camello`.

```bash
firebase emulators:exec --only firestore --project demo-camello \
  'python3 -m unittest -v backend.tests.test_firebase_auth'
```

## Recuperar la contraseña

La opción **¿Olvidaste tu contraseña?** usa el modo de cuentas activo en el servidor.

- **Firebase Auth** solicita un enlace mediante [sendOobCode](https://firebase.google.com/docs/reference/rest/auth#section-send-password-reset-email). Configura la plantilla de recuperación en el proyecto. La interfaz da el mismo mensaje para correos existentes y desconocidos. La clave nueva se introduce en la página de Firebase.
- **Local** permite recuperar la cuenta desde el equipo privado que contiene el archivo de perfiles. Como propietario del equipo, ejecuta `python -m backend.recover` desde la carpeta del proyecto con el mismo usuario y entorno del servidor. Indica el correo y copia el código en la pantalla de recuperación junto a la contraseña nueva. El código vence en 15 minutos y solo funciona una vez. Generar otro invalida el anterior. Cambiar la contraseña cierra las sesiones de esa cuenta en el proceso local y conserva sus datos. No compartas el código ni el acceso a la consola.
- **Firestore con contraseña gestionada por el servidor** requiere intervención del administrador. Las cuentas de ese modo no pertenecen a Firebase Authentication.
