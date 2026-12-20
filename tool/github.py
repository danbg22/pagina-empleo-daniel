"""Crea el repositorio privado de Camello y abre su Codespace una sola vez."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
NAME = "empleo-colombia"
FILES = """
.gitignore .metadata .gitattributes .vscode/tasks.json .devcontainer/devcontainer.json
.devcontainer/Dockerfile .devcontainer/*.sh README.md analysis_options.yaml pubspec.lock pubspec.yaml
firebase.json firestore.rules requirements.txt assets/OFL.txt assets/PlusJakartaSans.ttf
backend/providers/geotrust-g1.pem backend/*.py backend/*.cjs backend/providers/*.py backend/tests/*.py
lib/**/*.dart test/**/*.dart docs/*.md tool/*.py tool/*.sh
web/*.svg web/*.html web/*.js web/manifest.json
""".split()
REQUIRED = {"pubspec.yaml", "lib/main.dart", "backend/server.py", ".devcontainer/devcontainer.json", "tool/run.sh"}


def run(*args, interactive=False):
    # Ignora variables de Git de otra carpeta y usa exclusivamente github.com.
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_") and k != "GH_REPO"}
    env["GH_HOST"] = "github.com"
    result = subprocess.run(
        args, cwd=ROOT, env=env, check=True, text=True, encoding="utf-8",
        stdout=None if interactive else subprocess.PIPE,
    )
    return (result.stdout or "").strip()


def git(*args):
    return run("git", *args)


def sources():
    if any(os.path.lexists(folder / ".git") for folder in ROOT.parents):
        raise ValueError("Extrae el proyecto fuera de cualquier otro repositorio Git.")
    files = set()
    for pattern in FILES:
        for path in ROOT.glob(pattern):
            if not path.is_file() or path.resolve() != path:
                raise ValueError(f"Ruta inesperada o enlace en {path.name}.")
            if re.search(r"credential|secret|service[-_]?account|token|^\.env", path.name, re.I):
                raise ValueError(f"Revisa el archivo potencialmente confidencial {path.name}.")
            files.add(path.relative_to(ROOT).as_posix())
    if not REQUIRED <= files or "name: empleo_colombia" not in (ROOT / "pubspec.yaml").read_text("utf-8").splitlines():
        raise ValueError("Faltan archivos del proyecto Camello. Extrae el ZIP completo.")
    return files


def prepare(user, files):
    metadata = ROOT / ".git"
    if not os.path.lexists(metadata):
        git("init", "--initial-branch=main")
        git("-c", "core.autocrlf=input", "add", "--", *sorted(files))
        git("update-index", "--chmod=+x", "tool/run.sh")
        login = user["login"]
        email = f"{user['id']}+{login}@users.noreply.github.com"
        git("-c", f"user.name={login}", "-c", f"user.email={email}",
            "commit", "-m", "Camello, buscador de empleo en Colombia")
    if (not metadata.is_dir() or metadata.resolve() != metadata
            or Path(git("rev-parse", "--show-toplevel")).resolve() != ROOT
            or git("branch", "--show-current") != "main" or git("remote")):
        raise ValueError("Se requiere una copia independiente en main sin remotos.")
    tracked = set(git("ls-files", "-z").rstrip("\0").split("\0"))
    history = set(git("log", "--format=", "--name-only", "--no-renames", "main").splitlines())
    if tracked != files or not (history - {""}) <= files or git("status", "--porcelain", "-uno"):
        raise ValueError("Hay cambios o archivos fuera de la lista permitida. Revisa la copia local.")
    return git("rev-parse", "refs/heads/main")


def publish(owner):
    files = sources()
    user = json.loads(run("gh", "api", "user"))
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}", owner) or user["login"].lower() != owner.lower():
        raise ValueError("La cuenta activa de GitHub CLI no coincide con --owner.")
    slug = f"{user['login']}/{NAME}"
    url = f"https://github.com/{slug}.git"
    sha = prepare(user, files)

    # La creación falla si el nombre ya existe. Nunca reutilizamos un repositorio.
    print(f"Creando el repositorio privado {slug}…", flush=True)
    repo = json.loads(run("gh", "api", "user/repos", "--method", "POST",
                          "-f", f"name={NAME}", "-F", "private=true"))
    if (repo["private"] is not True or repo["full_name"] != slug
            or repo["owner"]["id"] != user["id"] or repo["clone_url"] != url):
        raise ValueError("No se pudo confirmar el propietario o la privacidad del destino.")
    git("remote", "add", "origin", url)
    if git("remote", "get-url", "--push", "--all", "origin") != url:
        raise ValueError("Git ha reescrito la dirección de destino. Se canceló la subida.")
    git("-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
        "-c", "http.followRedirects=false", "push", "--no-follow-tags", "--set-upstream",
        "origin", "refs/heads/main:refs/heads/main")
    remote = run("gh", "api", f"repos/{slug}/git/ref/heads/main", "--jq", ".object.sha")
    if remote != sha:
        raise ValueError("GitHub no confirmó la revisión esperada de main.")
    print(f"Subida verificada en https://github.com/{slug}", flush=True)
    print("Codespaces consume cuota de GitHub. Si se solicita, elige la máquina más pequeña.", flush=True)
    run("gh", "codespace", "create", "-R", slug, "--branch", "main", "--default-permissions", interactive=True)
    run("gh", "codespace", "code", "-R", slug, interactive=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--owner", required=True, help="Usuario personal de GitHub que creará el repositorio")
    try:
        publish(parser.parse_args().owner)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f"{error}\nConsulta docs/github.md antes de volver a intentarlo.")
