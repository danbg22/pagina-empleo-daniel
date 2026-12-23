# Continuar Camello en Codex Cloud

Trabaja en `ivanbolano19/pagina-empleo` sobre `main`, sin crear Codespaces. Al empezar, comprueba la rama y los cambios locales. Ejecuta `git pull --ff-only origin main` en una copia con acceso al remoto. Conserva el trabajo pendiente de otros colaboradores. Si solo hay una copia de lectura, anota el SHA disponible y devuelve un parche.

Para retomar una tarea interrumpida, consulta el último commit publicado y el estado de la tarea en la nube. Comprueba qué cambios y pruebas faltan antes de editar. Guarda avances verificables por separado. Termina con `git diff --cached --check`, commit de los archivos revisados y `git push origin HEAD:main` desde la copia autorizada. Confirma el SHA remoto. No fuerces la rama ni publiques credenciales, perfiles locales o resultados privados.

## Verificación

- Ejecuta `python -m unittest discover -s backend/tests`, `flutter analyze` y `flutter test`. Consulta la versión de Flutter del proyecto en `tool/run.sh`.
- Compila con `flutter build web --no-web-resources-cdn --csp --no-wasm-dry-run`. Para pruebas locales usa `python -m backend.start` y el puerto 8090.
- Prueba una búsqueda, un filtro, el desplazamiento y una ficha al recargar. Verifica el registro con una profesión del catálogo y otra libre. Usa cuentas sintéticas en una base temporal para comprobar que los guardados y el historial permanecen separados.

## Decisiones de implementación

El selector usa el [índice de denominaciones ocupacionales CUOC 2026 del DANE](https://www.dane.gov.co/files/sen/nomenclatura/cuoc/CUOC-indice-2026.xlsx). La lista local separa variantes de nombres de ocupaciones. El número de denominaciones no equivale al de profesiones distintas. Las recomendaciones combinan términos y equivalencias con títulos, habilidades, carreras y búsquedas recientes.

La vista se recuerda en `sessionStorage` por pestaña. El servidor confirma la cuenta por cookie. Al recargar, se validan los parámetros, se repite la consulta y solo se reabre una oferta presente en el listado. Se restauran hasta diez páginas y 600 elementos visibles. No se guardan claves ni datos del formulario en ese estado. Al cerrar sesión se elimina la vista. Los datos de búsqueda pueden quedar visibles para quien use el mismo navegador.

En un despliegue remoto, usa HTTPS y conserva el Host público al reenviar la petición. El backend de desarrollo escucha en loopback y conserva las sesiones en memoria. Reiniciarlo invalida las sesiones. Mantén las credenciales fuera del frontend y de Git. Al agregar un portal, verifica el dominio, la ruta y los parámetros de destino en `lib/portals.dart` y añade pruebas de compatibilidad.
