"""Arranque sin propagar credenciales de GitHub al servicio web."""
import os
import subprocess
import sys

if __name__ == "__main__":
    env = {k: v for k, v in os.environ.items() if k.startswith("CAMELLO_") or k in {
        "HOME", "PATH", "LANG", "GOOGLE_APPLICATION_CREDENTIALS", "CLOUDSDK_CONFIG",
        "USERPROFILE", "HOMEDRIVE", "HOMEPATH", "SYSTEMROOT", "WINDIR",
        "APPDATA", "LOCALAPPDATA", "TEMP", "TMP",
    }}
    command = [sys.executable, "-m", "backend.server"]
    if os.name == "nt":
        # En Windows execve no conserva el proceso de la consola como en POSIX.
        sys.exit(subprocess.call(command, env=env))
    os.execve(sys.executable, command, env)
