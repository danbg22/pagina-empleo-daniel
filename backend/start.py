"""Arranque sin propagar credenciales de GitHub al servicio web."""
import os
import sys

if __name__ == "__main__":
    env = {k: v for k, v in os.environ.items() if k.startswith("CAMELLO_") or k in {
        "HOME", "PATH", "LANG", "GOOGLE_APPLICATION_CREDENTIALS",
    }}
    os.execve(sys.executable, [sys.executable, "-m", "backend.server"], env)
