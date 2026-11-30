#!/usr/bin/env python3
"""Vérifie que Nettoyer retire les signaux d'IA lisibles dans le fichier.

Le script fabrique une image PNG et une image JPEG avec des métadonnées
d'IA, lance le même enchaînement que l'application, puis relit les fichiers
avec identify. Il contrôle aussi que la commande invisible refuse de
tourner sans les dépendances CUDA. Ce refus est le résultat attendu sur
un Mac sans GPU NVIDIA : le SynthID dans les pixels n'est ni retiré ni
vérifiable ici.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

SUPPORT = Path(os.environ.get("RAIW_SUPPORT", Path.home() / "Library/Application Support/RAIW"))
CLI = SUPPORT / "venv/bin/remove-ai-watermarks"
ENGINE = SUPPORT / "engine"
MARKERS = ("Stable Diffusion", "AIGC-RAIW-VERIFY", "imagen-raiw-verify")


def run(args: list[str]) -> subprocess.CompletedProcess[str]:
    environment = os.environ.copy()
    environment["HF_HOME"] = str(SUPPORT / "huggingface")
    environment["HUGGINGFACE_HUB_CACHE"] = str(SUPPORT / "huggingface" / "hub")
    environment["PATH"] = f"{Path.home()}/.local/bin:/opt/homebrew/bin:" + environment.get("PATH", "")
    return subprocess.run(
        [str(CLI), *args],
        cwd=str(ENGINE),
        env=environment,
        text=True,
        capture_output=True,
        check=False,
    )


def first_object(text: str) -> dict:
    start = text.find("{")
    if start < 0:
        raise RuntimeError(text[-500:] or "réponse sans JSON")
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
                value = json.loads(text[start : index + 1])
                if not isinstance(value, dict):
                    break
                return value
    raise RuntimeError(text[-500:])


def identify(path: Path) -> dict:
    result = run(["identify", str(path), "--json"])
    if result.returncode != 0:
        raise RuntimeError(result.stdout + result.stderr)
    return first_object(result.stdout + result.stderr)


def clean(source: Path, output: Path) -> None:
    visible = run([
        "visible", str(source), "-o", str(output.with_suffix(output.suffix + ".part")),
        "--backend", "cv2", "--mark", "auto", "--strip-metadata",
    ])
    part = output.with_suffix(output.suffix + ".part")
    if visible.returncode == 0 and part.is_file():
        metadata_source = part
    elif visible.returncode == 2:
        metadata_source = source
    else:
        raise RuntimeError(visible.stdout + visible.stderr)
    metadata = run(["metadata", str(metadata_source), "--remove", "-o", str(output), "--remove-all"])
    part.unlink(missing_ok=True)
    if metadata.returncode != 0 or not output.is_file():
        raise RuntimeError(metadata.stdout + metadata.stderr)


def write_png(path: Path) -> None:
    from PIL import Image, PngImagePlugin

    info = PngImagePlugin.PngInfo()
    info.add_text("parameters", "a cat, Steps: 20, Sampler: Euler a, CFG scale: 7, Stable Diffusion")
    info.add_text("Software", "Stable Diffusion")
    info.add_text("AIGC", '{"Label":"1","ContentProducer":"AIGC-RAIW-VERIFY"}')
    Image.new("RGB", (64, 48), (18, 64, 120)).save(path, pnginfo=info)


def write_jpeg(path: Path) -> None:
    import piexif
    from PIL import Image

    image = Image.new("RGB", (64, 48), (120, 40, 20))
    exif = piexif.dump({
        "0th": {
            piexif.ImageIFD.Software: b"Stable Diffusion",
            piexif.ImageIFD.ImageDescription: b"imagen-raiw-verify",
        }
    })
    image.save(path, "JPEG", exif=exif, quality=95)


def signal_names(report: dict) -> list[str]:
    names = []
    for signal in report.get("signals") or []:
        if isinstance(signal, dict) and signal.get("name"):
            names.append(str(signal["name"]))
    return names


def expect_marked(label: str, report: dict) -> None:
    if report.get("is_ai_generated") is not True:
        raise SystemExit(f"ÉCHEC {label} : l'image de test n'est pas lue comme une image d'IA ({signal_names(report)})")
    print(f"OK  {label} avant : {', '.join(signal_names(report)) or report.get('platform')}")


def expect_quiet(label: str, source: Path, output: Path) -> None:
    report = identify(output)
    names = signal_names(report)
    if report.get("is_ai_generated") is True or report.get("watermarks") or names:
        raise SystemExit(
            f"ÉCHEC {label} : signal encore lu après nettoyage "
            f"({report.get('is_ai_generated')}, {report.get('watermarks')}, {names})"
        )
    blob = output.read_bytes()
    left = [marker for marker in MARKERS if marker.encode("utf-8") in blob]
    if left:
        raise SystemExit(f"ÉCHEC {label} : texte encore présent dans le fichier : {', '.join(left)}")
    if output.stat().st_size < 32:
        raise SystemExit(f"ÉCHEC {label} : fichier de sortie vide")
    print(f"OK  {label} après : provenance {report.get('is_ai_generated')}, aucun signal, marqueurs absents")
    print(f"    source {source.stat().st_size} octets, résultat {output.stat().st_size} octets")


def expect_invisible_refused(sample: Path) -> None:
    destination = sample.with_name("invisible-interdit.png")
    result = run(["invisible", str(sample), "-o", str(destination)])
    if result.returncode == 0 or destination.is_file():
        raise SystemExit("ÉCHEC SynthID : la commande invisible a produit un fichier sans CUDA")
    text = (result.stdout + result.stderr).strip().splitlines()
    last = text[-1] if text else "refus sans message"
    print(f"LIMITE  SynthID pixels : invisible s'arrête (code {result.returncode}). {last}")
    print("        Ce Mac ne retire pas le filigrane dans les pixels, et le moteur n'a pas de décodeur local pour le vérifier.")


def main() -> None:
    if not CLI.is_file():
        raise SystemExit(f"Moteur absent : {CLI}")
    with tempfile.TemporaryDirectory(prefix="raiw-verify-") as folder:
        root = Path(folder)
        png = root / "marque.png"
        jpeg = root / "marque.jpg"
        write_png(png)
        write_jpeg(jpeg)
        expect_marked("PNG", identify(png))
        expect_marked("JPEG", identify(jpeg))
        clean_png = root / "propre.png"
        clean_jpeg = root / "propre.jpg"
        clean(png, clean_png)
        clean(jpeg, clean_jpeg)
        expect_quiet("PNG", png, clean_png)
        expect_quiet("JPEG", jpeg, clean_jpeg)
        expect_invisible_refused(png)
    print("Contrôle local terminé. Les métadonnées plantées ont disparu. Le SynthID des pixels n'est pas couvert.")


if __name__ == "__main__":
    main()
