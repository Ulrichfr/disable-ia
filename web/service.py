"""Traitement par lots et mise à jour du moteur, partagés avec le serveur web."""

from __future__ import annotations

import io
import json
import os
import re
import shutil
import subprocess
import threading
import time
import uuid
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

IMAGE_EXTENSIONS = {
    "png", "jpg", "jpeg", "jfif", "webp", "tif", "tiff",
    "heic", "heif", "bmp", "gif", "avif", "jxl", "dng",
}
MODES = {"identify", "visible", "metadata", "clean", "synthid"}
CUDA_INDEX = "https://download.pytorch.org/whl/cu128"
NVTORCH_INDEX = "https://pypi.nvidia.com/nvtorch_oot"
# Paire publiée par NVIDIA pour Windows on Arm (RTX Spark), Python 3.12.
SPARK_TORCH = "2.14.0+cu134"
SPARK_VISION = "0.29.0+cu134"
CUDA_TAG = re.compile(r"cu\d{2,4}")
WHEEL_VERSION = re.compile(r"\d+\.\d+\.\d+\+cu\d{2,4}")
NVTORCH_MARKER = re.compile(rf"^nvtorch:({WHEEL_VERSION.pattern}):({WHEEL_VERSION.pattern})$")
PIXEL_LIMIT = (
    "Le SynthID dans les pixels reste en place sans GPU NVIDIA. "
    "Le contrôle local ne peut pas le lire."
)
BACKENDS = {"auto", "cv2", "migan", "lama"}
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
MAX_FILE_BYTES = 80 * 1024 * 1024
MAX_FILES = 40


class ServiceError(Exception):
    def __init__(self, message: str, status: int = 400) -> None:
        super().__init__(message)
        self.message = message
        self.status = status


@dataclass
class CommandResult:
    status: int
    text: str


@dataclass
class Paths:
    root: Path

    @property
    def engine(self) -> Path:
        return self.root / "engine"

    @property
    def venv(self) -> Path:
        return self.root / "venv"

    @property
    def cli(self) -> Path:
        return _venv_executable(self.venv, "remove-ai-watermarks")

    @property
    def python(self) -> Path:
        return _venv_executable(self.venv, "python")

    @property
    def jobs(self) -> Path:
        return self.root / "web-jobs"

    @property
    def cache(self) -> Path:
        return self.root / "cache"

    @property
    def huggingface(self) -> Path:
        return self.root / "huggingface"

    @classmethod
    def discover(cls) -> Paths:
        override = os.environ.get("RAIW_SUPPORT")
        if override:
            return cls(Path(override))
        if os.name == "nt":
            base = os.environ.get("LOCALAPPDATA")
            root = Path(base) if base else Path.home() / "AppData" / "Local"
            return cls(root / "RAIW")
        return cls(Path.home() / "Library/Application Support/RAIW")

    def owns_engine(self) -> bool:
        return self.engine.name == "engine" and self.engine.parent.name == "RAIW"


def sweep_old_jobs(jobs_dir: Path, max_age_seconds: int = 2 * 24 * 3600) -> None:
    if not jobs_dir.is_dir():
        return
    cutoff = time.time() - max_age_seconds
    for child in jobs_dir.iterdir():
        try:
            if child.is_dir() and child.stat().st_mtime < cutoff:
                shutil.rmtree(child)
        except OSError:
            continue


def find_uv() -> Path | None:
    found = shutil.which("uv")
    if found:
        return Path(found)
    home = Path.home()
    names = ("uv.exe", "uv") if os.name == "nt" else ("uv",)
    directories = (
        home / ".local/bin",
        home / "AppData/Local/uv",
        Path("/opt/homebrew/bin"),
        Path("/usr/local/bin"),
    )
    for directory in directories:
        for name in names:
            candidate = directory / name
            if os.access(candidate, os.X_OK):
                return candidate
    return None


def find_git() -> Path | None:
    found = shutil.which("git")
    if found:
        return Path(found)
    for candidate in (
        Path("/usr/bin/git"),
        Path("/opt/homebrew/bin/git"),
        Path(r"C:\Program Files\Git\cmd\git.exe"),
    ):
        if os.access(candidate, os.X_OK):
            return candidate
    return None


def _venv_executable(venv: Path, name: str) -> Path:
    if os.name == "nt":
        folder = venv / "Scripts"
        for candidate in (folder / f"{name}.exe", folder / name):
            if candidate.is_file():
                return candidate
        return folder / f"{name}.exe"
    return venv / "bin" / name


def clean_outcome(report: dict | None) -> tuple[str, str]:
    """Résultat du contrôle relu après nettoyage.

    Un fichier sans signal local est traité. Un signal encore lu reste un
    résultat partiel : le moteur ne peut pas affirmer qu'une image est naturelle.
    """
    if report is None:
        return "cleaned", f"Fichier écrit. Le contrôle d'identification n'a pas pu relire le résultat. {PIXEL_LIMIT}"
    watermarks = [item for item in report.get("watermarks") or [] if isinstance(item, str) and item.strip()]
    verdict = str(report.get("verdict") or "")
    still_marked = verdict in {
        "Image générée par une IA",
        "Signal d'IA détecté",
        "Photo réelle avec une zone générée",
    }
    if still_marked or watermarks:
        listed = ", ".join(watermarks) if watermarks else verdict
        return "residual", f"Fichier écrit. Signal encore lu : {listed}. {PIXEL_LIMIT}"
    return "cleaned", f"Métadonnées d'IA retirées. Le contrôle local ne lit plus de signal. {PIXEL_LIMIT}"


def safe_filename(name: str) -> str:
    base = Path(name or "").name.replace("\x00", "")
    cleaned = []
    for character in base:
        if character.isalnum() or character in "._- ":
            cleaned.append(character)
        else:
            cleaned.append("_")
    result = "".join(cleaned).strip(" .")
    return result or "image"


def is_image_name(name: str) -> bool:
    return Path(name).suffix.lower().lstrip(".") in IMAGE_EXTENSIONS


def is_zip_name(name: str) -> bool:
    return Path(name).suffix.lower() == ".zip"


def images_from_uploads(uploads: list[tuple[str, bytes]]) -> list[tuple[str, bytes]]:
    """Images déposées telles quelles, plus celles contenues dans les archives zip."""
    images: list[tuple[str, bytes]] = []
    for name, data in uploads:
        if is_zip_name(name):
            images.extend(read_zip_images(data))
        elif is_image_name(name):
            images.append((Path(name).name, data))
    return images


def read_zip_images(data: bytes) -> list[tuple[str, bytes]]:
    if len(data) > MAX_FILE_BYTES * MAX_FILES:
        raise ServiceError("L'archive dépasse la taille d'un lot.")
    try:
        archive = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile as exc:
        raise ServiceError("Archive zip illisible.") from exc
    images: list[tuple[str, bytes]] = []
    total = 0
    with archive:
        for info in archive.infolist():
            if info.is_dir() or info.flag_bits & 0x1:
                if info.flag_bits & 0x1:
                    raise ServiceError("L'archive est protégée par un mot de passe.")
                continue
            member = info.filename.replace("\\", "/")
            parts = [part for part in member.split("/") if part not in ("", ".")]
            if not parts or any(part == ".." for part in parts) or "__MACOSX" in parts:
                continue
            base = parts[-1]
            if base.startswith("."):
                continue
            if not is_image_name(base):
                continue
            if info.file_size > MAX_FILE_BYTES:
                raise ServiceError(f"{safe_filename(base)} dépasse 80 Mo.")
            total += info.file_size
            if total > MAX_FILE_BYTES * MAX_FILES:
                raise ServiceError("L'archive dépasse la taille d'un lot.")
            try:
                payload = archive.read(info)
            except RuntimeError as exc:
                raise ServiceError("L'archive est protégée par un mot de passe.") from exc
            images.append((base, payload))
            if len(images) > MAX_FILES:
                raise ServiceError(f"{MAX_FILES} images au maximum par lot.")
    return images


def unique_name(name: str, used: set[str]) -> str:
    candidate = safe_filename(name)
    stem = Path(candidate).stem or "image"
    ext = Path(candidate).suffix
    number = 2
    while candidate.lower() in used:
        candidate = f"{stem}-{number}{ext}"
        number += 1
    used.add(candidate.lower())
    return candidate


def plain(text: str, limit: int = 800) -> str:
    clean = ANSI.sub("", text).replace("\r", "\n")
    compact = " ".join(line.strip() for line in clean.splitlines() if line.strip())
    if len(compact) <= limit:
        return compact
    return compact[-limit:]


def first_json_object(text: str) -> dict | None:
    start = text.find("{")
    if start < 0:
        return None
    depth = 0
    in_string = False
    escaped = False
    for index in range(start, len(text)):
        character = text[index]
        if in_string:
            if escaped:
                escaped = False
            elif character == "\\":
                escaped = True
            elif character == '"':
                in_string = False
            continue
        if character == '"':
            in_string = True
        elif character == "{":
            depth += 1
        elif character == "}":
            depth -= 1
            if depth == 0:
                try:
                    value = json.loads(text[start : index + 1])
                except json.JSONDecodeError:
                    return None
                return value if isinstance(value, dict) else None
    return None


def verdict_text(report: dict) -> str:
    flag = report.get("is_ai_generated")
    kind = report.get("ai_source_kind")
    if flag is True and kind == "enhanced":
        return "Photo réelle avec une zone générée"
    if flag is True and kind == "generated":
        return "Image générée par une IA"
    if flag is True:
        return "Signal d'IA détecté"
    if flag is False:
        return "Aucun signal d'IA lu"
    return "Provenance inconnue"


def confidence_text(value: object) -> str:
    if value == "high":
        return "Haute"
    if value == "medium":
        return "Moyenne"
    if value == "none":
        return "Aucune"
    if value is None or value == "":
        return "—"
    return str(value)


def public_report(report: dict) -> dict:
    platform = str(report.get("platform") or "").strip()
    watermarks = [item for item in report.get("watermarks") or [] if isinstance(item, str)]
    if not watermarks:
        for signal in report.get("signals") or []:
            if not isinstance(signal, dict):
                continue
            name = str(signal.get("name") or "").strip()
            if not name:
                continue
            detail = str(signal.get("detail") or "").strip()
            watermarks.append(f"{name} — {detail}" if detail else name)
    return {
        "verdict": verdict_text(report),
        "platform": platform or "Non déterminée",
        "confidence": confidence_text(report.get("confidence")),
        "watermarks": watermarks,
        "caveats": [item for item in report.get("caveats") or [] if isinstance(item, str)],
        "clashes": [item for item in report.get("integrity_clashes") or [] if isinstance(item, str)],
    }


def parse_multipart(content_type: str, body: bytes) -> tuple[dict[str, list[str]], list[tuple[str, bytes]]]:
    if "multipart/form-data" not in content_type.lower():
        raise ServiceError("Le formulaire doit être envoyé en multipart.")
    boundary = ""
    for piece in content_type.split(";"):
        piece = piece.strip()
        if piece.lower().startswith("boundary="):
            boundary = piece.split("=", 1)[1].strip().strip('"')
    if not boundary:
        raise ServiceError("Frontière multipart manquante.")
    marker = b"--" + boundary.encode("utf-8", "strict")
    fields: dict[str, list[str]] = {}
    files: list[tuple[str, bytes]] = []
    for chunk in body.split(marker):
        if chunk.startswith(b"\r\n"):
            chunk = chunk[2:]
        if chunk.endswith(b"\r\n"):
            chunk = chunk[:-2]
        if chunk in (b"", b"--") or chunk.startswith(b"--"):
            continue
        header_blob, separator, data = chunk.partition(b"\r\n\r\n")
        if not separator:
            continue
        disposition = ""
        for line in header_blob.decode("utf-8", "replace").split("\r\n"):
            if line.lower().startswith("content-disposition:"):
                disposition = line.split(":", 1)[1]
        name = _disposition_value(disposition, "name") or ""
        filename = _disposition_value(disposition, "filename")
        if filename is None:
            fields.setdefault(name, []).append(data.decode("utf-8", "replace"))
        elif filename:
            files.append((filename, data))
    return fields, files


def _disposition_value(disposition: str, key: str) -> str | None:
    star = f"{key}*="
    for part in disposition.split(";"):
        part = part.strip()
        if part.lower().startswith(star):
            raw = part.split("=", 1)[1].strip().strip('"')
            if "''" in raw:
                raw = raw.split("''", 1)[1]
            return raw
    token = f"{key}="
    for part in disposition.split(";"):
        part = part.strip()
        if part.lower().startswith(token):
            return part.split("=", 1)[1].strip().strip('"')
    return None


@dataclass
class Item:
    id: str
    name: str
    state: str = "queued"
    detail: str = ""
    source: Path | None = None
    output: Path | None = None
    report: dict | None = None

    def public(self) -> dict:
        has_output = self.output is not None and self.output.is_file()
        return {
            "id": self.id,
            "name": self.name,
            "state": self.state,
            "detail": self.detail,
            "report": self.report,
            "has_output": has_output,
        }


@dataclass
class Job:
    id: str
    directory: Path
    mode: str
    backend: str
    strip_metadata: bool
    keep_standard: bool
    items: list[Item] = field(default_factory=list)
    status: str = "queued"
    cancel_requested: bool = False

    def public(self) -> dict:
        done = sum(1 for item in self.items if item.state not in {"queued", "running"})
        return {
            "id": self.id,
            "status": self.status,
            "mode": self.mode,
            "backend": self.backend,
            "processed": done,
            "total": len(self.items),
            "items": [item.public() for item in self.items],
        }


class CLIRunner:
    def __init__(self, paths: Paths) -> None:
        self.paths = paths
        self._lock = threading.Lock()
        self._process: subprocess.Popen[str] | None = None

    def run(self, args: list[str], timeout: int = 1800) -> CommandResult:
        environment = os.environ.copy()
        environment.update(self._environment())
        process = subprocess.Popen(
            [str(self.paths.cli), *args],
            cwd=str(self.paths.engine),
            env=environment,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        with self._lock:
            self._process = process
        try:
            stdout, stderr = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            process.kill()
            stdout, stderr = process.communicate()
            stderr = (stderr or "") + "\nDélai dépassé pour cette image."
        finally:
            with self._lock:
                self._process = None
        return CommandResult(process.returncode or 0, (stdout or "") + (stderr or ""))

    def cancel(self) -> None:
        with self._lock:
            process = self._process
        if process is not None and process.poll() is None:
            process.terminate()

    def _environment(self) -> dict[str, str]:
        home = str(Path.home())
        path = os.environ.get("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
        bin_dir = str(self.paths.cli.parent)
        return {
            "HF_HOME": str(self.paths.huggingface),
            "HUGGINGFACE_HUB_CACHE": str(self.paths.huggingface / "hub"),
            "XDG_CACHE_HOME": str(self.paths.cache),
            "VIRTUAL_ENV": str(self.paths.venv),
            "PYTHONUNBUFFERED": "1",
            "PYTHONIOENCODING": "utf-8",
            "GIT_TERMINAL_PROMPT": "0",
            "PATH": f"{bin_dir}{os.pathsep}{home}/.local/bin{os.pathsep}/opt/homebrew/bin{os.pathsep}{path}",
        }


class Service:
    def __init__(
        self,
        jobs_dir: Path,
        runner: CLIRunner | object,
        engine_info,
        updater,
        ready_check=None,
    ) -> None:
        self.jobs_dir = jobs_dir
        self.runner = runner
        self.engine_info = engine_info
        self.updater = updater
        self.ready_check = ready_check or (lambda: True)
        self.jobs: dict[str, Job] = {}
        self.lock = threading.Lock()
        self.updating = False
        self.update_message = ""
        self._queue: list[str] = []
        self._stop = threading.Event()
        self._wake = threading.Event()
        self._thread = threading.Thread(target=self._loop, name="raiw-jobs", daemon=True)
        self._thread.start()

    def close(self) -> None:
        self._stop.set()
        self._wake.set()
        self.runner.cancel()
        self._thread.join(timeout=2)

    def submit(
        self,
        uploads: list[tuple[str, bytes]],
        *,
        mode: str,
        backend: str,
        strip_metadata: bool,
        keep_standard: bool,
    ) -> dict:
        if mode not in MODES:
            raise ServiceError("Traitement inconnu.")
        if backend not in BACKENDS:
            raise ServiceError("Remplissage inconnu.")
        if not self.ready_check():
            raise ServiceError("Le moteur n'est pas installé.", 503)
        with self.lock:
            if self.updating:
                raise ServiceError("Une mise à jour est en cours.", 409)
        saw_zip = any(is_zip_name(name) for name, _ in uploads)
        images = images_from_uploads(uploads)
        if not images:
            if saw_zip:
                raise ServiceError("Aucune image dans l'archive.")
            raise ServiceError("Aucune image reconnue. Formats : PNG, JPEG, WebP, HEIC, TIFF…")
        if len(images) > MAX_FILES:
            raise ServiceError(f"{MAX_FILES} images au maximum par lot.")
        for name, data in images:
            if len(data) > MAX_FILE_BYTES:
                raise ServiceError(f"{safe_filename(name)} dépasse 80 Mo.")

        job_id = uuid.uuid4().hex
        directory = self.jobs_dir / job_id
        incoming = directory / "in"
        directory.mkdir(parents=True, mode=0o700)
        incoming.mkdir(mode=0o700)
        used: set[str] = set()
        items: list[Item] = []
        for index, (name, data) in enumerate(images):
            stored = unique_name(name, used)
            source = incoming / stored
            source.write_bytes(data)
            items.append(Item(id=str(index), name=stored, source=source))
        job = Job(
            id=job_id,
            directory=directory,
            mode=mode,
            backend=backend,
            strip_metadata=strip_metadata,
            keep_standard=keep_standard,
            items=items,
        )
        with self.lock:
            self.jobs[job_id] = job
            self._queue.append(job_id)
            self._wake.set()
        return job.public()

    def snapshot(self, job_id: str) -> dict | None:
        with self.lock:
            job = self.jobs.get(job_id)
            return None if job is None else job.public()

    def recent(self) -> list[dict]:
        with self.lock:
            jobs = list(self.jobs.values())
        return [job.public() for job in jobs[-12:]]

    def cancel(self, job_id: str) -> dict | None:
        with self.lock:
            job = self.jobs.get(job_id)
            if job is None:
                return None
            job.cancel_requested = True
            if job.status == "queued":
                job.status = "cancelled"
                for item in job.items:
                    if item.state == "queued":
                        item.state = "cancelled"
                        item.detail = "Annulé."
        self.runner.cancel()
        return self.snapshot(job_id)

    def item_file(self, job_id: str, item_id: str, kind: str) -> Path | None:
        if not _safe_id(job_id) or not item_id.isdigit() or kind not in {"source", "output"}:
            return None
        with self.lock:
            job = self.jobs.get(job_id)
            if job is None:
                return None
            item = next((entry for entry in job.items if entry.id == item_id), None)
            if item is None:
                return None
            path = item.source if kind == "source" else item.output
        if path is None or not path.is_file():
            return None
        if not _contained(path, job.directory):
            return None
        return path

    def archive(self, job_id: str) -> Path | None:
        if not _safe_id(job_id):
            return None
        with self.lock:
            job = self.jobs.get(job_id)
            if job is None:
                return None
            outputs = [
                item.output for item in job.items
                if item.output is not None and item.output.is_file() and _contained(item.output, job.directory)
            ]
            destination = job.directory / "archive.zip"
        if not outputs:
            return None
        with zipfile.ZipFile(destination, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            for path in outputs:
                archive.write(path, arcname=path.name)
        return destination

    def engine_status(self) -> dict:
        info = dict(self.engine_info())
        with self.lock:
            info["updating"] = self.updating
            info["update_message"] = self.update_message
        return info

    def request_update(self) -> dict:
        with self.lock:
            if self.updating:
                raise ServiceError("Une mise à jour est déjà en cours.", 409)
            if any(job.status in {"queued", "running"} for job in self.jobs.values()):
                raise ServiceError("Attendez la fin du lot avant de mettre à jour.", 409)
            self.updating = True
            self.update_message = "Recherche des nouveaux commits…"
        threading.Thread(target=self._run_update, name="raiw-update", daemon=True).start()
        return {"status": "running"}

    def _run_update(self) -> None:
        try:
            message = self.updater(lambda text: self._set_update_message(text))
            self._set_update_message(message)
        except Exception as error:
            self._set_update_message(str(error))
        finally:
            with self.lock:
                self.updating = False

    def _set_update_message(self, text: str) -> None:
        with self.lock:
            self.update_message = text

    def _loop(self) -> None:
        while not self._stop.is_set():
            self._wake.wait(timeout=0.2)
            self._wake.clear()
            while not self._stop.is_set():
                with self.lock:
                    if self.updating or not self._queue:
                        job_id = None
                    else:
                        job_id = self._queue.pop(0)
                if job_id is None:
                    break
                self._run_job(job_id)

    def _run_job(self, job_id: str) -> None:
        with self.lock:
            job = self.jobs.get(job_id)
            if job is None or job.cancel_requested:
                if job is not None and job.status == "queued":
                    job.status = "cancelled"
                return
            job.status = "running"
        for item in list(job.items):
            with self.lock:
                if job.cancel_requested:
                    if item.state == "queued":
                        item.state = "cancelled"
                        item.detail = "Annulé."
                    continue
                item.state = "running"
            outcome = self._run_item(job, item)
            with self.lock:
                if job.cancel_requested and outcome[0] not in {"cleaned", "identified", "no_mark"}:
                    item.state = "cancelled"
                    item.detail = "Annulé."
                    item.output = None
                else:
                    item.state, item.detail, item.output, item.report = outcome
        with self.lock:
            job.status = "cancelled" if job.cancel_requested else "done"

    def _run_item(self, job: Job, item: Item) -> tuple[str, str, Path | None, dict | None]:
        source = item.source
        if source is None:
            return "failed", "Fichier source manquant.", None, None
        if job.mode == "identify":
            result = self.runner.run(["identify", str(source), "--json"])
            if job.cancel_requested:
                return "cancelled", "Annulé.", None, None
            report = first_json_object(result.text) if result.status == 0 else None
            if report is None:
                return "failed", plain(result.text) or "Identification impossible.", None, None
            public = public_report(report)
            return "identified", public["verdict"], None, public

        output_dir = job.directory / "out"
        output_dir.mkdir(exist_ok=True)
        output = output_dir / item.name
        if job.mode == "clean":
            return self._run_clean(job, source, output)
        if job.mode == "synthid":
            return self._run_synthid(job, source, output)
        if job.mode == "visible":
            arguments = [
                "visible", str(source), "-o", str(output),
                "--backend", job.backend, "--mark", "auto",
                "--strip-metadata" if job.strip_metadata else "--keep-metadata",
            ]
            result = self.runner.run(arguments)
            if job.cancel_requested and result.status != 0:
                return "cancelled", "Annulé.", None, None
            if result.status == 0 and output.is_file():
                return "cleaned", "Marque visible retirée.", output, None
            if result.status == 2:
                return "no_mark", plain(result.text) or "Pas de marque visible.", None, None
            return "failed", plain(result.text) or "Le retrait a échoué.", None, None

        arguments = [
            "metadata", str(source), "--remove", "-o", str(output),
            "--keep-standard" if job.keep_standard else "--remove-all",
        ]
        result = self.runner.run(arguments)
        if job.cancel_requested and result.status != 0:
            return "cancelled", "Annulé.", None, None
        if result.status == 0 and output.is_file():
            return "cleaned", "Métadonnées d'IA retirées.", output, None
        return "failed", plain(result.text) or "Le retrait des métadonnées a échoué.", None, None

    def _run_clean(self, job: Job, source: Path, output: Path) -> tuple[str, str, Path | None, dict | None]:
        scratch = output.parent / f".{output.name}.part"
        try:
            visible = self.runner.run([
                "visible", str(source), "-o", str(scratch),
                "--backend", job.backend, "--mark", "auto", "--strip-metadata",
            ])
            if job.cancel_requested and visible.status not in {0, 2}:
                return "cancelled", "Annulé.", None, None
            if visible.status == 0 and scratch.is_file():
                metadata_source = scratch
            elif visible.status == 2:
                metadata_source = source
            else:
                return "failed", plain(visible.text) or "Le retrait visible a échoué.", None, None
            metadata = self.runner.run([
                "metadata", str(metadata_source), "--remove", "-o", str(output), "--remove-all",
            ])
            if job.cancel_requested and metadata.status != 0:
                return "cancelled", "Annulé.", None, None
            if metadata.status != 0 or not output.is_file():
                return "failed", plain(metadata.text) or "Le retrait des métadonnées a échoué.", None, None
            identified = self.runner.run(["identify", str(output), "--json"])
            if job.cancel_requested and identified.status != 0:
                return "cancelled", "Annulé.", output, None
            report = first_json_object(identified.text) if identified.status == 0 else None
            public = public_report(report) if report else None
            state, detail = clean_outcome(public)
            return state, detail, output, public
        finally:
            scratch.unlink(missing_ok=True)

    def _run_synthid(self, job: Job, source: Path, output: Path) -> tuple[str, str, Path | None, dict | None]:
        scratch = output.parent / f".{output.name}.part"
        try:
            regenerated = self.runner.run(
                [
                    "invisible", str(source), "-o", str(scratch),
                    "--pipeline", "auto", "--vendor", "google",
                ],
                timeout=7200,
            )
            if job.cancel_requested and regenerated.status != 0:
                return "cancelled", "Annulé.", None, None
            if regenerated.status != 0 or not scratch.is_file():
                detail = plain(regenerated.text) or "La régénération CUDA a échoué."
                return "failed", detail, None, None
            metadata = self.runner.run([
                "metadata", str(scratch), "--remove", "-o", str(output), "--remove-all",
            ])
            if job.cancel_requested and metadata.status != 0:
                return "cancelled", "Annulé.", None, None
            if metadata.status != 0 or not output.is_file():
                return "failed", plain(metadata.text) or "Le retrait des métadonnées a échoué.", None, None
            identified = self.runner.run(["identify", str(output), "--json"])
            report = first_json_object(identified.text) if identified.status == 0 else None
            public = public_report(report) if report else None
            state, detail = synthid_outcome(public)
            return state, detail, output, public
        finally:
            scratch.unlink(missing_ok=True)


def synthid_outcome(report: dict | None) -> tuple[str, str]:
    """La régénération a écrit un fichier. Le moteur n'a pas de décodeur SynthID."""
    note = "Ce programme ne peut pas relire le SynthID dans les pixels."
    if report is None:
        return "cleaned", f"Régénération CUDA terminée. Le contrôle d'identification n'a pas pu relire le résultat. {note}"
    watermarks = [item for item in report.get("watermarks") or [] if isinstance(item, str) and item.strip()]
    verdict = str(report.get("verdict") or "")
    still_marked = verdict in {
        "Image générée par une IA",
        "Signal d'IA détecté",
        "Photo réelle avec une zone générée",
    }
    if still_marked or watermarks:
        listed = ", ".join(watermarks) if watermarks else verdict
        return "residual", f"Image régénérée. Signal encore lu : {listed}. {note}"
    return "cleaned", f"Régénération CUDA terminée, métadonnées retirées. {note}"


_gpu_cache: dict | None = None
_gpu_lock = threading.Lock()


def clear_gpu_cache() -> None:
    global _gpu_cache
    with _gpu_lock:
        _gpu_cache = None


def gpu_status(paths: Paths) -> dict:
    global _gpu_cache
    with _gpu_lock:
        if _gpu_cache is not None:
            return dict(_gpu_cache)
        probed = _probe_gpu(paths)
        _gpu_cache = probed
        return dict(probed)


def _probe_gpu(paths: Paths) -> dict:
    empty = {"cuda": False, "synthid": False, "gpu": "", "torch": ""}
    if not os.access(paths.python, os.X_OK):
        return empty
    code = (
        "import json\n"
        "info = {'cuda': False, 'synthid': False, 'gpu': '', 'torch': ''}\n"
        "try:\n"
        "    import diffsynth\n"
        "    info['synthid'] = True\n"
        "except Exception:\n"
        "    pass\n"
        "try:\n"
        "    import torch\n"
        "    info['torch'] = str(torch.__version__)\n"
        "    info['cuda'] = bool(torch.cuda.is_available())\n"
        "    if info['cuda']:\n"
        "        info['gpu'] = str(torch.cuda.get_device_name(0))\n"
        "except Exception:\n"
        "    pass\n"
        "print(json.dumps(info))\n"
    )
    result = _command([str(paths.python), "-c", code], paths.engine, paths)
    if result.status != 0:
        return empty
    parsed = first_json_object(result.text)
    if not parsed:
        return empty
    return {
        "cuda": bool(parsed.get("cuda")),
        "synthid": bool(parsed.get("synthid")),
        "gpu": str(parsed.get("gpu") or ""),
        "torch": str(parsed.get("torch") or ""),
    }


def nvidia_marker(paths: Paths) -> str | None:
    path = paths.root / "nvidia.marker"
    if not path.is_file():
        return None
    text = path.read_text(encoding="utf-8", errors="replace").strip()
    return text or "cu128"


def nvidia_plan(marker: str | None) -> dict | None:
    """Décrit comment réinstaller PyTorch sans le remplacer par un wheel CPU.

    cu128 vient de download.pytorch.org et vise un PC x64.
    nvtorch:2.14.0+cu134:0.29.0+cu134 vise le wheel Windows ARM du RTX Spark.
    """
    if marker is None:
        return None
    text = marker.strip()
    if not text:
        return {"kind": "pytorch", "tag": "cu128"}
    if text == "spark":
        return {
            "kind": "nvtorch",
            "torch": SPARK_TORCH,
            "vision": SPARK_VISION,
            "index": NVTORCH_INDEX,
        }
    spark = NVTORCH_MARKER.fullmatch(text)
    if spark:
        return {
            "kind": "nvtorch",
            "torch": spark.group(1),
            "vision": spark.group(2),
            "index": NVTORCH_INDEX,
        }
    if CUDA_TAG.fullmatch(text):
        return {"kind": "pytorch", "tag": text}
    raise ServiceError("Le fichier nvidia.marker est illisible. Relancez installer.bat.")


def cuda_reinstall_command(uv: str, python: str, plan: dict) -> list[str]:
    command = [str(uv), "pip", "install", "--python", str(python), "--reinstall"]
    if plan["kind"] == "nvtorch":
        return command + [
            "--index-strategy", "unsafe-best-match",
            "--extra-index-url", plan["index"],
            f"torch=={plan['torch']}",
            f"torchvision=={plan['vision']}",
        ]
    return command + [
        "torch", "torchvision",
        "--index-url", f"https://download.pytorch.org/whl/{plan['tag']}",
    ]


def read_engine_info(paths: Paths) -> dict:
    version = _pyproject_version(paths.engine / "pyproject.toml")
    commit = _git(paths, ["rev-parse", "--short=8", "HEAD"])
    subject = _git(paths, ["log", "-1", "--format=%s"])
    ready = os.access(paths.cli, os.X_OK) and (paths.engine / "src/remove_ai_watermarks/cli.py").is_file()
    if ready:
        shown = _command([str(paths.cli), "--version"], paths.engine, paths)
        if shown.status == 0:
            token = shown.text.strip().split()
            if token and "." in token[-1]:
                version = token[-1]
    info = {
        "ready": ready,
        "version": version,
        "commit": commit,
        "subject": subject,
    }
    info.update(gpu_status(paths))
    return info


def update_engine(paths: Paths, log) -> str:
    if not paths.owns_engine() or not (paths.engine / ".git").exists():
        raise ServiceError("Le moteur local est introuvable.")
    uv = find_uv()
    if uv is None:
        raise ServiceError("uv est introuvable. Relancez l'installation depuis l'application.")
    git = find_git()
    if git is None:
        raise ServiceError("git est introuvable.")
    log("Recherche des nouveaux commits…")
    fetched = _command(
        [str(git), "-C", str(paths.engine), "fetch", "--depth=1", "origin", "main"],
        paths.engine,
        paths,
    )
    if fetched.status != 0:
        raise ServiceError(plain(fetched.text) or "git fetch a échoué.")
    local = _git(paths, ["rev-parse", "HEAD"])
    remote = _git(paths, ["rev-parse", "FETCH_HEAD"])
    if not local or not remote:
        raise ServiceError("Impossible de lire la version Git du moteur.")
    if local == remote:
        info = read_engine_info(paths)
        label = info.get("commit") or local[:8]
        return f"Déjà à jour ({label})."
    log(f"Nouveau commit {remote[:8]}. Remplacement de la copie locale…")
    reset = _command(
        [str(git), "-C", str(paths.engine), "reset", "--hard", "FETCH_HEAD"],
        paths.engine,
        paths,
    )
    if reset.status != 0:
        raise ServiceError(plain(reset.text) or "git reset a échoué.")
    _command(
        [
            str(git), "-C", str(paths.engine), "sparse-checkout", "set",
            "--skip-checks", "src", "pyproject.toml", "README.md", "LICENSE",
        ],
        paths.engine,
        paths,
    )
    log("Installation des bibliothèques…")
    extras = "visible,heif,lama,migan"
    plan = nvidia_plan(nvidia_marker(paths))
    if plan:
        extras += ",qwen-zimage"
    install = [str(uv), "pip", "install", "--python", str(paths.python), "-e", f".[{extras}]"]
    if plan and plan["kind"] == "nvtorch":
        log("PyTorch CUDA pour RTX Spark…")
        spark = _command(cuda_reinstall_command(uv, paths.python, plan), paths.engine, paths)
        if spark.status != 0:
            raise ServiceError(plain(spark.text) or "L'installation de PyTorch CUDA a échoué.")
        constraint = paths.root / "torch-constraint.txt"
        constraint.write_text(
            f"torch=={plan['torch']}\ntorchvision=={plan['vision']}\n",
            encoding="ascii",
        )
        install += ["--constraint", str(constraint)]
    installed = _command(install, paths.engine, paths)
    if installed.status != 0:
        raise ServiceError(plain(installed.text) or "L'installation des bibliothèques a échoué.")
    if plan and plan["kind"] == "pytorch":
        log("PyTorch CUDA…")
        cuda_torch = _command(cuda_reinstall_command(uv, paths.python, plan), paths.engine, paths)
        if cuda_torch.status != 0:
            raise ServiceError(plain(cuda_torch.text) or "La réinstallation de PyTorch CUDA a échoué.")
    if plan:
        clear_gpu_cache()
    info = read_engine_info(paths)
    version = info.get("version") or ""
    commit = info.get("commit") or remote[:8]
    return f"Moteur mis à jour. v{version} · {commit}".strip()


def _pyproject_version(path: Path) -> str | None:
    if not path.is_file():
        return None
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        trimmed = line.strip()
        if trimmed.startswith('version = "') and trimmed.endswith('"'):
            return trimmed[len('version = "'):-1]
    return None


def _git(paths: Paths, args: list[str]) -> str | None:
    if not (paths.engine / ".git").exists():
        return None
    git = find_git()
    if git is None:
        return None
    result = _command([str(git), "-C", str(paths.engine), *args], paths.engine, paths)
    if result.status != 0:
        return None
    text = result.text.strip()
    return text or None


def _command(args: list[str], cwd: Path, paths: Paths) -> CommandResult:
    environment = os.environ.copy()
    environment["GIT_TERMINAL_PROMPT"] = "0"
    home = str(Path.home())
    environment["PATH"] = f"{home}/.local/bin:/opt/homebrew/bin:" + environment.get("PATH", "/usr/bin:/bin")
    environment["VIRTUAL_ENV"] = str(paths.venv)
    completed = subprocess.run(
        args,
        cwd=str(cwd),
        env=environment,
        text=True,
        capture_output=True,
        check=False,
    )
    return CommandResult(completed.returncode, (completed.stdout or "") + (completed.stderr or ""))


def _safe_id(value: str) -> bool:
    return len(value) == 32 and all(character in "0123456789abcdef" for character in value)


def _contained(path: Path, root: Path) -> bool:
    try:
        path.resolve().relative_to(root.resolve())
    except ValueError:
        return False
    return True
