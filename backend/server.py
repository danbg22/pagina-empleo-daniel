"""Servidor local de Camello para un Codespace privado o equipo personal."""
import argparse
import gzip
import json
from http.cookies import SimpleCookie, CookieError
from .profiles import Sessions, load_profiles
from .firebase_auth import FirebaseError
import mimetypes
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
from urllib.parse import parse_qs, urlsplit

from .catalog import Busy, Catalog

WEB = Path(__file__).resolve().parent.parent / "build" / "web"
LOCAL_HOSTS = {"localhost", "127.0.0.1", "[::1]"}


def parameters(url):
    values = parse_qs(url, max_num_fields=4, errors="strict", keep_blank_values=True)
    if set(values) - {"q", "city", "page", "practices"} or any(len(v) != 1 for v in values.values()):
        raise ValueError()
    args = tuple(" ".join(values.get(k, [""])[0].split()) for k in ("q", "city"))
    if (len(args[0]) > 200 or len(args[1]) > 60
            or any(not v.isprintable() for v in args)
            or re.search(r"[^\w .,#&+()/'-]", args[1])):
        raise ValueError()
    page = int(values.get("page", ["1"])[0])
    if not 1 <= page <= 20:
        raise ValueError()
    practices = values.get("practices", ["0"])[0]
    if practices not in ("0", "1"):
        raise ValueError()
    return (*args, page, True) if practices == "1" else (*args, page)


class Handler(BaseHTTPRequestHandler):
    server_version = "Camello"
    sys_version = ""

    def setup(self):
        self.request.settimeout(15)
        super().setup()

    def log_message(self, *args):
        pass  # No guardar los términos buscados ni la IP.

    def send_data(self, body, content_type, status=200):
        self.send_response(status)
        cookie = getattr(self, "cookie", None)
        if cookie is not None:
            self.send_header("Set-Cookie", cookie)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store" if "application/json" in content_type else "no-cache")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Content-Security-Policy",
            "default-src 'self'; object-src 'none'; frame-ancestors 'none'; frame-src 'none'; "
            "base-uri 'self'; form-action 'none'; img-src 'self' data: blob:; "
            "script-src 'self' 'wasm-unsafe-eval'; worker-src 'self' blob:; "
            "style-src 'self' 'unsafe-inline'")
        if len(body) > 2048 and "gzip" in self.headers.get("Accept-Encoding", ""):
            body = gzip.compress(body, compresslevel=2)
            self.send_header("Content-Encoding", "gzip")
            self.send_header("Vary", "Accept-Encoding")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def result(self, data, status=200):
        self.send_data(json.dumps(data, ensure_ascii=False).encode(), "application/json; charset=utf-8", status)

    def session_id(self):
        cookies = SimpleCookie()
        try:
            cookies.load(self.headers.get("Cookie", ""))
        except CookieError:
            return ""
        sid = cookies["camello_session"].value if "camello_session" in cookies else ""
        return sid if re.fullmatch(r"[a-zA-Z0-9_-]{43}", sid) else ""

    def api_origin(self):
        """Comprueba el origen completo sin confiar en cabeceras de reenvío."""
        if self.headers.get("Sec-Fetch-Site", "same-origin") != "same-origin":
            return None
        if any(len(self.headers.get_all(key, [])) > 1 for key in
               ("Origin", "Host", "Sec-Fetch-Site", "Cookie", "Content-Length", "Content-Type", "X-Camello")):
            return None
        host = self.headers.get("Host", "").lower()
        if not re.fullmatch(r"(?:[a-z0-9.-]+|\[::1\])(?::[0-9]{1,5})?", host):
            return None
        local = host in LOCAL_HOSTS or host.rpartition(":")[0] in LOCAL_HOSTS
        origin = self.headers.get("Origin", ("http://" if local else "https://") + host)
        if origin == "https://" + host or (local and origin == "http://" + host):
            return origin
        return None

    def do_POST(self):
        try:
            origin = self.api_origin()
            if (not origin
                    or self.headers.get("X-Camello") != "1"
                    or self.headers.get_content_type() != "application/json"):
                return self.result({}, 403)
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 4096 or self.headers.get("Transfer-Encoding"):
                return self.result({}, 413)
            data = json.loads(self.rfile.read(size))
            if not isinstance(data, dict):
                raise ValueError()
            if self.path not in ("/api/register", "/api/login", "/api/recover", "/api/logout", "/api/view", "/api/bookmark"):
                return self.result({}, 404)
            result, sid = self.server.sessions.handle(self.session_id(), self.path[5:], data)
            if sid is not None:
                secure = "; Secure" if origin.startswith("https://") else ""
                self.cookie = f"camello_session={sid}; HttpOnly; SameSite=Strict; Path=/" + secure
                if not sid:
                    self.cookie += "; Max-Age=0"
            return self.result(result)
        except FirebaseError as exc:
            return self.result({"message": exc.message}, exc.status)
        except (ValueError, RecursionError):
            return self.result({}, 400)
        except Exception:
            return self.result({"message": "No se pudo actualizar el perfil."}, 503)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        try:
            parts = urlsplit(self.path)
            if parts.netloc or parts.scheme:
                raise ValueError()
            if parts.path.startswith("/api/"):
                if not self.api_origin():
                    return self.result({}, 403)
                if parts.path == "/api/session":
                    return self.result(self.server.sessions.public(self.session_id()))
                if parts.path == "/api/jobs":
                    query, known = re.subn(r"(?:^|&)known=([0-9-]{1,40})$", "", parts.query)
                    if known and parts.query.endswith("known=" + self.server.catalog.version()):
                        return self.result({"unchanged": True})
                    return self.result(self.server.catalog.search(*parameters(query)))
                if re.fullmatch(r"/api/detail/[0-9a-f]{24}", parts.path):
                    return self.result(self.server.catalog.detail(parts.path.split("/")[-1]))
                return self.result({}, 404)
            path = (WEB / (parts.path.lstrip("/") or "index.html")).resolve()
            if not path.is_relative_to(WEB) or not path.is_file() or path.suffix == ".map":
                return self.result({}, 404)
            mime = mimetypes.guess_type(path)[0] or "application/octet-stream"
            return self.send_data(path.read_bytes(), mime)
        except Busy:
            return self.result({}, 429)
        except KeyError:
            return self.result({}, 404)
        except ValueError:
            return self.result({}, 400)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            return
        except Exception:
            return self.result({}, 502)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8090)
    args = parser.parse_args()
    with ThreadingHTTPServer(("127.0.0.1", args.port), Handler) as server:
        server.sessions = Sessions(*load_profiles())
        server.catalog = Catalog()
        server.catalog.run()
        print(f"Camello disponible en http://127.0.0.1:{args.port}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
