# Crear el repositorio privado y abrir Camello en VS Code

Usa **PowerShell en tu PC**, fuera de cualquier Codespace. Extrae el ZIP en su propia carpeta, fuera de otros repositorios. Abre PowerShell en la carpeta que contiene `pubspec.yaml`. Conserva los secretos de Firebase y las credenciales fuera de esta carpeta.

## Preparar Windows

Necesitas [Python 3.10 o superior](https://www.python.org/downloads/windows/), [Git](https://git-scm.com/downloads/win), [VS Code](https://code.visualstudio.com/) y [GitHub CLI](https://github.com/cli/cli/blob/trunk/docs/install_windows.md). Si falta GitHub CLI, instálalo y abre una ventana nueva de PowerShell.

```powershell
winget install --id GitHub.cli --source winget
```

Instala la [extensión GitHub Codespaces](https://docs.github.com/en/codespaces/developing-in-a-codespace/using-github-codespaces-in-visual-studio-code) e inicia sesión con la misma cuenta en VS Code y GitHub CLI.

```powershell
code --install-extension GitHub.codespaces
gh auth login --hostname github.com --web --git-protocol https --scopes codespace
gh api user --jq .login
```

Si ya tienes sesión y te falta permiso para Codespaces, usa `gh auth refresh --hostname github.com --scopes codespace`. [GitHub documenta el inicio de sesión en el navegador](https://cli.github.com/manual/gh_auth_login). Nunca compartas códigos o tokens en el chat.

## Crear el proyecto una sola vez

Comprueba la [cuota de cómputo y almacenamiento de GitHub](https://docs.github.com/en/billing/concepts/product-billing/github-codespaces). Reemplaza `TU_USUARIO` por tu usuario personal confirmado arriba.

```powershell
py -3 tool/github.py --owner TU_USUARIO
```

El asistente prepara `main` con los archivos permitidos de Camello, crea `TU_USUARIO/empleo-colombia` como repositorio **privado** y verifica el commit subido. Se detiene si el nombre ya está ocupado o la copia local tiene remotos. Luego [crea un Codespace](https://cli.github.com/manual/gh_codespace_create) independiente y [lo abre en VS Code](https://cli.github.com/manual/gh_codespace_code). Si GitHub ofrece distintas máquinas, elige la más pequeña. Al finalizar la preparación, abre el puerto privado **8090** en la pestaña **Puertos**.

## Si se interrumpe

- Si ya se creó el repositorio, revisa su contenido en GitHub antes de continuar. El asistente nunca sobrescribe un repositorio existente.
- Si `main` ya está en GitHub, consulta [tus Codespaces](https://github.com/codespaces). Abre el de `empleo-colombia` o créalo desde la rama `main` si aún no existe.
- [Detén el Codespace](https://docs.github.com/en/codespaces/developing-in-a-codespace/stopping-and-starting-a-codespace) cuando termines para evitar cómputo adicional. El almacenamiento se contabiliza mientras el entorno exista.
