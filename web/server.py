"""Service web local de RAIW. Par défaut, il n'écoute que cette machine."""

from __future__ import annotations

import argparse
import json
import mimetypes
import secrets
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

from service import (
    MAX_FILES,
    MAX_FILE_BYTES,
    CLIRunner,
    Paths,
    Service,
    ServiceError,
    read_engine_info,
    sweep_old_jobs,
    update_engine,
)

STATIC_DIR = Path(__file__).resolve().parent / "static"
DEFAULT_PORT = 8765
BODY_LIMIT = MAX_FILE_BYTES * MAX_FILES + 1024 * 1024


def make_handler(service: Service, token: str | None):
    class Handler(BaseHTTPRequestHandler):
        server_version = "RAIW/1.0"

        def do_GET(self) -> None:
            self._route("GET")

        def do_POST(self) -> None:
            self._route("POST")

        def log_message(self, fmt: str, *args) -> None:
            sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))
            sys.stderr.flush()

        def _route(self, method: str) -> None:
            parsed = urlparse(self.path)
            path = unquote(parsed.path)
            query = parse_qs(parsed.query)
            if not self._authorized(query):
                self._json(401, {"error": "Jeton manquant."})
                return
            try:
                if method == "GET" and path == "/":
                    self._page(query)
                    return
                if method == "GET" and path.startswith("/static/"):
                    self._static(path[len("/static/"):])
                    return
                if method == "GET" and path == "/api/health":
                    self._json(200, {"ok": True, "service": "raiw"})
                    return
                if method == "GET" and path == "/api/engine":
                    self._json(200, service.engine_status())
                    return
                if method == "POST" and path == "/api/engine/update":
                    self._json(202, service.request_update())
                    return
                if method == "POST" and path == "/api/jobs":
                    self._submit()
                    return
                if method == "GET" and path == "/api/jobs":
                    self._json(200, {"jobs": service.recent()})
                    return
                parts = [piece for piece in path.split("/") if piece]
                if len(parts) == 3 and parts[0] == "api" and parts[1] == "jobs":
                    job_id = parts[2]
                    if method == "GET":
                        snapshot = service.snapshot(job_id)
                        if snapshot is None:
                            self._json(404, {"error": "Lot introuvable."})
                        else:
                            self._json(200, snapshot)
                        return
                if method == "POST" and len(parts) == 4 and parts[:2] == ["api", "jobs"] and parts[3] == "cancel":
                    snapshot = service.cancel(parts[2])
                    if snapshot is None:
                        self._json(404, {"error": "Lot introuvable."})
                    else:
                        self._json(200, snapshot)
                    return
                if method == "GET" and len(parts) == 4 and parts[:2] == ["api", "jobs"] and parts[3] == "archive":
                    archive = service.archive(parts[2])
                    if archive is None:
                        self._json(404, {"error": "Aucun fichier à télécharger."})
                    else:
                        self._file(archive, "application/zip", f"raiw-{parts[2][:8]}.zip")
                    return
                if (
                    method == "GET"
                    and len(parts) == 6
                    and parts[:2] == ["api", "jobs"]
                    and parts[3] == "items"
                    and parts[5] in {"source", "output"}
                ):
                    found = service.item_file(parts[2], parts[4], parts[5])
                    if found is None:
                        self._json(404, {"error": "Fichier introuvable."})
                    else:
                        mime = mimetypes.guess_type(found.name)[0] or "application/octet-stream"
                        download = "download" in query
                        self._file(found, mime, found.name if download else None)
                    return
                self._json(404, {"error": "Adresse inconnue."})
            except ServiceError as error:
                self._json(error.status, {"error": error.message})
            except Exception as error:
                sys.stderr.write(f"erreur interne: {error}\n")
                self._json(500, {"error": "Erreur interne du service."})

        def _authorized(self, query: dict[str, list[str]]) -> bool:
            if token is None:
                return True
            supplied = self.headers.get("X-RAIW-Token", "")
            if not supplied:
                cookie = self.headers.get("Cookie", "")
                for piece in cookie.split(";"):
                    name, _, value = piece.strip().partition("=")
                    if name == "raiw_token":
                        supplied = value
            if not supplied:
                supplied = (query.get("token") or [""])[0]
            if len(supplied) != len(token):
                return False
            return secrets.compare_digest(supplied, token)

        def _page(self, query: dict[str, list[str]]) -> None:
            page = STATIC_DIR / "index.html"
            if not page.is_file():
                self._json(500, {"error": "Page introuvable."})
                return
            body = page.read_bytes()
            extra = {}
            if token is not None and (query.get("token") or [""])[0] == token:
                extra["Set-Cookie"] = "raiw_token=%s; HttpOnly; SameSite=Lax; Path=/" % token
                extra["Location"] = "/"
                self._send(303, b"", "text/plain", extra)
                return
            self._send(200, body, "text/html; charset=utf-8")

        def _static(self, name: str) -> None:
            root = STATIC_DIR.resolve()
            path = (STATIC_DIR / name).resolve()
            if root not in path.parents or not path.is_file():
                self._json(404, {"error": "Fichier introuvable."})
                return
            mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
            self._file(path, mime, None)

        def _submit(self) -> None:
            length = int(self.headers.get("Content-Length", "0") or "0")
            if length <= 0 or length > BODY_LIMIT:
                raise ServiceError("Envoi vide ou trop volumineux.")
            body = self.rfile.read(length)
            content_type = self.headers.get("Content-Type", "")
            from service import parse_multipart

            fields, files = parse_multipart(content_type, body)
            mode = _field(fields, "mode", "visible")
            backend = _field(fields, "backend", "migan")
            strip = _field(fields, "strip_metadata", "1") != "0"
            keep = _field(fields, "keep_standard", "1") != "0"
            snapshot = service.submit(
                files,
                mode=mode,
                backend=backend,
                strip_metadata=strip,
                keep_standard=keep,
            )
            self._json(202, snapshot)

        def _json(self, status: int, payload: dict) -> None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self._send(status, body, "application/json; charset=utf-8")

        def _file(self, path: Path, mime: str, download_name: str | None) -> None:
            data = path.read_bytes()
            extra = {}
            if download_name:
                extra["Content-Disposition"] = f'attachment; filename="{_header_filename(download_name)}"'
            self._send(200, data, mime, extra)

        def _send(self, status: int, body: bytes, content_type: str, extra: dict | None = None) -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header(
                "Content-Security-Policy",
                "default-src 'self'; img-src 'self' blob:; style-src 'self'; script-src 'self'",
            )
            for key, value in (extra or {}).items():
                self.send_header(key, value)
            self.end_headers()
            self.wfile.write(body)

    return Handler


def _field(fields: dict[str, list[str]], key: str, default: str) -> str:
    values = fields.get(key) or []
    return values[0] if values else default


def _header_filename(name: str) -> str:
    return name.replace('"', "").replace("\r", "").replace("\n", "") or "image"


def build_service(paths: Paths | None = None) -> Service:
    resolved = paths or Paths.discover()
    resolved.jobs.mkdir(parents=True, exist_ok=True)
    sweep_old_jobs(resolved.jobs)
    return Service(
        jobs_dir=resolved.jobs,
        runner=CLIRunner(resolved),
        engine_info=lambda: read_engine_info(resolved),
        updater=lambda log: update_engine(resolved, log),
        ready_check=lambda: read_engine_info(resolved)["ready"],
    )


def local_ip() -> str:
    import socket

    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.connect(("192.0.2.1", 80))
        return probe.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        probe.close()


def serve(host: str, port: int, token: str | None, service: Service) -> None:
    handler = make_handler(service, token)
    server = ThreadingHTTPServer((host, port), handler)
    shown = "127.0.0.1" if host in {"127.0.0.1", "localhost"} else local_ip()
    suffix = f"/?token={token}" if token else "/"
    print(f"RAIW écoute sur http://{shown}:{port}{suffix}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nArrêt.", flush=True)
    finally:
        server.server_close()
        service.close()


def main() -> None:
    parser = argparse.ArgumentParser(description="Service web local RAIW")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--lan", action="store_true", help="Écouter sur le réseau local, avec un jeton.")
    args = parser.parse_args()
    host = "0.0.0.0" if args.lan else args.host
    token = secrets.token_urlsafe(24) if host not in {"127.0.0.1", "localhost", "::1"} else None
    service = build_service()
    serve(host, args.port, token, service)


if __name__ == "__main__":
    main()
