"""Genera un código temporal desde el equipo privado del perfil local."""
from .profiles import load_profiles, FirebaseError


def main():
    store, mode = load_profiles()
    if mode != "Local":
        raise SystemExit("Este comando solo corresponde al modo local.")
    try:
        code = store.issue_reset(input("Correo del perfil local: ").strip())
    except FirebaseError as exc:
        raise SystemExit(exc.message) from None
    print("Código de un solo uso, válido 15 minutos. No lo compartas.")
    print(code)


if __name__ == "__main__":
    main()
