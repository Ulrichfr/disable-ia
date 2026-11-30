import io
import json
import tempfile
import zipfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

import server
import service


class FakeRunner:
    def __init__(self, visible_status=0):
        self.visible_status = visible_status
        self.calls = []
        self.cancelled = False

    def run(self, args, timeout=1800):
        self.calls.append(list(args))
        if args[0] == "identify":
            payload = {
                "is_ai_generated": True,
                "platform": "Google Gemini",
                "confidence": "high",
                "ai_source_kind": "enhanced",
                "watermarks": [],
                "caveats": ["une phrase avec } dedans"],
                "integrity_clashes": [],
                "signals": [{"name": "C2PA", "detail": "manifeste"}],
            }
            return service.CommandResult(0, "note\n" + json.dumps(payload))
        if args[0] == "visible":
            output = Path(args[args.index("-o") + 1])
            if self.visible_status == 0:
                output.write_bytes(b"png")
            return service.CommandResult(self.visible_status, "pas de marque" if self.visible_status == 2 else "ok")
        if args[0] == "metadata":
            output = Path(args[args.index("-o") + 1])
            output.write_bytes(b"meta")
            return service.CommandResult(0, "stripped")
        return service.CommandResult(1, "inconnu")

    def cancel(self):
        self.cancelled = True


class CleanRunner(FakeRunner):
    def __init__(self, visible_status=2, still_marked=False):
        super().__init__(visible_status)
        self.still_marked = still_marked

    def run(self, args, timeout=1800):
        if args and args[0] == "identify" and not self.still_marked:
            self.calls.append(list(args))
            payload = {
                "is_ai_generated": None,
                "platform": None,
                "confidence": "none",
                "watermarks": [],
                "signals": [],
                "caveats": [],
                "integrity_clashes": [],
            }
            return service.CommandResult(0, json.dumps(payload))
        return super().run(args)


class SynthRunner(FakeRunner):
    def run(self, args, timeout=1800):
        if args and args[0] == "invisible":
            self.calls.append(list(args))
            output = Path(args[args.index("-o") + 1])
            if self.visible_status == 0:
                output.write_bytes(b"png")
                return service.CommandResult(0, "removed")
            return service.CommandResult(self.visible_status, "cuda absent")
        if args and args[0] == "identify":
            self.calls.append(list(args))
            payload = {
                "is_ai_generated": None,
                "platform": None,
                "confidence": "none",
                "watermarks": [],
                "signals": [],
                "caveats": [],
                "integrity_clashes": [],
            }
            return service.CommandResult(0, json.dumps(payload))
        return super().run(args)


class ServiceTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.jobs = Path(self.tmp.name)
        self.runner = FakeRunner()
        self.updated = []
        self.service = service.Service(
            jobs_dir=self.jobs,
            runner=self.runner,
            engine_info=lambda: {"ready": True, "version": "0.77.0", "commit": "abc", "subject": "test"},
            updater=lambda log: self.updated.append(log("essai")) or "Mis à jour.",
            ready_check=lambda: True,
        )

    def tearDown(self):
        self.service.close()
        self.tmp.cleanup()

    def test_a_zip_adds_its_images_and_skips_the_rest(self):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            archive.writestr("lot/photo.PNG", b"png")
            archive.writestr("note.txt", b"no")
            archive.writestr("__MACOSX/._photo.PNG", b"junk")
            archive.writestr("../escape.png", b"bad")
            archive.writestr("sous/deux.jpg", b"jpg")
        snapshot = self.service.submit(
            [("lot.zip", buffer.getvalue()), ("seul.webp", b"web")],
            mode="identify",
            backend="cv2",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        self.assertEqual(
            [item["name"] for item in finished["items"]],
            ["photo.PNG", "deux.jpg", "seul.webp"],
        )

    def test_an_empty_or_broken_zip_is_refused(self):
        empty = io.BytesIO()
        with zipfile.ZipFile(empty, "w") as archive:
            archive.writestr("note.txt", b"no")
        with self.assertRaises(service.ServiceError) as caught:
            self.service.submit(
                [("vide.zip", empty.getvalue())],
                mode="identify",
                backend="cv2",
                strip_metadata=True,
                keep_standard=True,
            )
        self.assertEqual(str(caught.exception), "Aucune image dans l'archive.")
        with self.assertRaises(service.ServiceError):
            self.service.submit(
                [("casse.zip", b"pas une archive")],
                mode="identify",
                backend="cv2",
                strip_metadata=True,
                keep_standard=True,
            )

    def test_names_and_report_parser(self):
        self.assertEqual(service.safe_filename("../a b.PNG"), "a b.PNG")
        self.assertTrue(service.is_image_name("photo.HEIC"))
        self.assertFalse(service.is_image_name("note.txt"))
        used = set()
        self.assertEqual(service.unique_name("a.png", used), "a.png")
        self.assertEqual(service.unique_name("a.png", used), "a-2.png")
        report = service.first_json_object('avant {"caveats": ["une } phrase"], "ok": true} après')
        self.assertEqual(report["ok"], True)
        self.assertEqual(service.verdict_text({"is_ai_generated": True, "ai_source_kind": "enhanced"}),
                         "Photo réelle avec une zone générée")

    def test_visible_batch_writes_an_output(self):
        snapshot = self.service.submit(
            [("photo.png", b"image"), ("note.txt", b"ignorer"), ("photo.png", b"deux")],
            mode="visible",
            backend="migan",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        self.assertEqual(finished["status"], "done")
        self.assertEqual(finished["total"], 2)
        self.assertEqual(finished["items"][0]["state"], "cleaned")
        self.assertTrue(finished["items"][0]["has_output"])
        self.assertEqual(finished["items"][1]["name"], "photo-2.png")
        self.assertEqual(self.runner.calls[0][0], "visible")
        self.assertIn("--strip-metadata", self.runner.calls[0])
        archive = self.service.archive(snapshot["id"])
        self.assertIsNotNone(archive)
        self.assertTrue(archive.is_file())

    def test_visible_without_a_mark_is_not_a_failure(self):
        self.runner.visible_status = 2
        snapshot = self.service.submit(
            [("vide.png", b"image")],
            mode="visible",
            backend="cv2",
            strip_metadata=False,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        self.assertEqual(finished["items"][0]["state"], "no_mark")
        self.assertIn("--keep-metadata", self.runner.calls[0])

    def test_identify_reads_the_json_report(self):
        snapshot = self.service.submit(
            [("a.png", b"image")],
            mode="identify",
            backend="migan",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        item = finished["items"][0]
        self.assertEqual(item["state"], "identified")
        self.assertEqual(item["report"]["verdict"], "Photo réelle avec une zone générée")
        self.assertEqual(item["report"]["watermarks"], ["C2PA — manifeste"])
        self.assertFalse(item["has_output"])

    def test_clean_removes_metadata_when_no_visible_mark_exists(self):
        self.service.runner = CleanRunner(visible_status=2)
        snapshot = self.service.submit(
            [("photo.png", b"image")],
            mode="clean",
            backend="cv2",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        item = finished["items"][0]
        self.assertEqual(item["state"], "cleaned")
        self.assertIn("ne lit plus de signal", item["detail"])
        self.assertTrue(item["has_output"])
        self.assertEqual(item["report"]["verdict"], "Provenance inconnue")
        calls = self.service.runner.calls
        self.assertEqual([call[0] for call in calls], ["visible", "metadata", "identify"])
        self.assertIn("--strip-metadata", calls[0])
        self.assertIn("--remove-all", calls[1])
        self.assertFalse(calls[1][1].endswith(".part"))
        self.assertEqual(list(self.jobs.rglob("*.part")), [])

    def test_clean_keeps_a_visible_result_before_stripping_metadata(self):
        self.service.runner = CleanRunner(visible_status=0)
        snapshot = self.service.submit(
            [("photo.png", b"image")],
            mode="clean",
            backend="migan",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        self.assertEqual(finished["items"][0]["state"], "cleaned")
        calls = self.service.runner.calls
        self.assertTrue(calls[1][1].endswith(".part"))
        self.assertEqual(list(self.jobs.rglob("*.part")), [])

    def test_clean_reports_a_signal_that_is_still_readable(self):
        self.service.runner = CleanRunner(visible_status=2, still_marked=True)
        snapshot = self.service.submit(
            [("photo.png", b"image")],
            mode="clean",
            backend="cv2",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        item = finished["items"][0]
        self.assertEqual(item["state"], "residual")
        self.assertIn("Signal encore lu", item["detail"])

    def test_synthid_regenerates_on_cuda_then_strips_metadata(self):
        self.service.runner = SynthRunner()
        snapshot = self.service.submit(
            [("photo.png", b"image")],
            mode="synthid",
            backend="cv2",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        item = finished["items"][0]
        self.assertEqual(item["state"], "cleaned")
        self.assertIn("Régénération CUDA terminée", item["detail"])
        self.assertIn("ne peut pas relire le SynthID", item["detail"])
        calls = self.service.runner.calls
        self.assertEqual([call[0] for call in calls], ["invisible", "metadata", "identify"])
        self.assertEqual(calls[0][calls[0].index("--vendor") + 1], "google")
        self.assertEqual(calls[0][calls[0].index("--pipeline") + 1], "auto")
        self.assertIn("--remove-all", calls[1])
        self.assertEqual(list(self.jobs.rglob("*.part")), [])

    def test_synthid_failure_does_not_write_a_success(self):
        self.service.runner = SynthRunner(visible_status=1)
        snapshot = self.service.submit(
            [("photo.png", b"image")],
            mode="synthid",
            backend="cv2",
            strip_metadata=True,
            keep_standard=True,
        )
        finished = self.wait(snapshot["id"])
        item = finished["items"][0]
        self.assertEqual(item["state"], "failed")
        self.assertFalse(item["has_output"])
        self.assertEqual([call[0] for call in self.service.runner.calls], ["invisible"])

    def test_update_waits_until_the_batch_finishes(self):
        gate = threading.Event()

        def run(args):
            gate.wait(1)
            return FakeRunner().run(args)

        self.runner.run = run
        snapshot = self.service.submit(
            [("a.png", b"image")],
            mode="metadata",
            backend="migan",
            strip_metadata=True,
            keep_standard=False,
        )
        with self.assertRaises(service.ServiceError) as caught:
            self.service.request_update()
        self.assertEqual(caught.exception.status, 409)
        gate.set()
        self.wait(snapshot["id"])

    def wait(self, job_id):
        for _ in range(50):
            snapshot = self.service.snapshot(job_id)
            if snapshot and snapshot["status"] in {"done", "cancelled"}:
                return snapshot
            time.sleep(0.02)
        self.fail("lot trop long")


class HttpTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.runner = FakeRunner()
        self.service = service.Service(
            jobs_dir=Path(self.tmp.name),
            runner=self.runner,
            engine_info=lambda: {"ready": True, "version": "0.77.0", "commit": "abc", "subject": "sujet"},
            updater=lambda log: "Déjà à jour.",
            ready_check=lambda: True,
        )
        handler = server.make_handler(self.service, token=None)
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()
        self.port = self.httpd.server_address[1]

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.service.close()
        self.tmp.cleanup()

    def test_page_and_job_roundtrip(self):
        page = urllib.request.urlopen(f"http://127.0.0.1:{self.port}/").read().decode()
        self.assertIn("Déposez vos photos", page)
        self.assertIn("Comment ça marche", page)
        self.assertIn('id="synthid-choice" hidden', page)
        script = urllib.request.urlopen(f"http://127.0.0.1:{self.port}/static/app.js").read()
        self.assertIn(b"api/jobs", script)
        health = json.loads(urllib.request.urlopen(f"http://127.0.0.1:{self.port}/api/health").read())
        self.assertEqual(health["service"], "raiw")

        boundary = "----raiwtest"
        body = (
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="mode"\r\n\r\n'
            "metadata\r\n"
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="backend"\r\n\r\n'
            "cv2\r\n"
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="keep_standard"\r\n\r\n'
            "0\r\n"
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="file"; filename="lot.png"\r\n'
            "Content-Type: image/png\r\n\r\n"
        ).encode() + b"\x89PNG" + f"\r\n--{boundary}--\r\n".encode()
        request = urllib.request.Request(
            f"http://127.0.0.1:{self.port}/api/jobs",
            data=body,
            headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
            method="POST",
        )
        payload = json.loads(urllib.request.urlopen(request).read())
        self.assertEqual(payload["items"][0]["name"], "lot.png")
        finished = self.wait(payload["id"])
        self.assertEqual(finished["items"][0]["state"], "cleaned")
        image = urllib.request.urlopen(
            f"http://127.0.0.1:{self.port}/api/jobs/{payload['id']}/items/0/output"
        ).read()
        self.assertEqual(image, b"meta")
        engine = json.loads(urllib.request.urlopen(f"http://127.0.0.1:{self.port}/api/engine").read())
        self.assertEqual(engine["version"], "0.77.0")

    def test_lan_token_rejects_an_anonymous_request(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        protected = server.make_handler(self.service, token="secret-token")
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), protected)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()
        port = self.httpd.server_address[1]
        with self.assertRaises(urllib.error.HTTPError) as caught:
            urllib.request.urlopen(f"http://127.0.0.1:{port}/")
        self.assertEqual(caught.exception.code, 401)

        class NoRedirect(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, req, fp, code, msg, headers, newurl):
                return None

        opener = urllib.request.build_opener(NoRedirect)
        with self.assertRaises(urllib.error.HTTPError) as redirected:
            opener.open(f"http://127.0.0.1:{port}/?token=secret-token")
        self.assertEqual(redirected.exception.code, 303)
        self.assertIn("raiw_token=secret-token", redirected.exception.headers["Set-Cookie"])

    def wait(self, job_id):
        for _ in range(50):
            payload = json.loads(urllib.request.urlopen(f"http://127.0.0.1:{self.port}/api/jobs/{job_id}").read())
            if payload["status"] in {"done", "cancelled"}:
                return payload
            time.sleep(0.02)
        self.fail("lot trop long")


class NvidiaPlanTests(unittest.TestCase):
    def test_x64_marker_uses_the_pytorch_index(self):
        plan = service.nvidia_plan("cu128")
        command = service.cuda_reinstall_command("uv", "python", plan)
        self.assertEqual(plan["kind"], "pytorch")
        self.assertIn("https://download.pytorch.org/whl/cu128", command)
        self.assertNotIn("--extra-index-url", command)

    def test_spark_marker_pins_the_arm_wheel(self):
        plan = service.nvidia_plan("nvtorch:2.14.0+cu134:0.29.0+cu134")
        command = service.cuda_reinstall_command("uv", "python", plan)
        self.assertEqual(plan["kind"], "nvtorch")
        self.assertIn("--extra-index-url", command)
        self.assertIn("https://pypi.nvidia.com/nvtorch_oot", command)
        self.assertIn("torch==2.14.0+cu134", command)
        self.assertIn("torchvision==0.29.0+cu134", command)
        self.assertNotIn("download.pytorch.org", " ".join(command))

    def test_spark_alias_uses_the_published_pair(self):
        plan = service.nvidia_plan("spark")
        self.assertEqual(plan["torch"], "2.14.0+cu134")
        self.assertEqual(plan["vision"], "0.29.0+cu134")

    def test_missing_marker_skips_cuda(self):
        self.assertIsNone(service.nvidia_plan(None))

    def test_blank_marker_stays_on_cu128(self):
        self.assertEqual(service.nvidia_plan(""), {"kind": "pytorch", "tag": "cu128"})

    def test_unknown_marker_is_rejected(self):
        with self.assertRaises(service.ServiceError):
            service.nvidia_plan("https://example.invalid/whl")

    def test_installer_selects_the_spark_wheel(self):
        text = Path(__file__).resolve().parents[1].joinpath(
            "packaging/windows-nvidia/installer.ps1"
        ).read_text(encoding="utf-8")
        self.assertIn("pypi.nvidia.com/nvtorch_oot", text)
        self.assertIn("2.14.0+cu134", text)
        self.assertIn("0.29.0+cu134", text)
        self.assertIn("nvtorch:", text)
        self.assertIn("ARM64", text)
        self.assertIn("download.pytorch.org/whl/$CudaTag", text)


if __name__ == "__main__":
    unittest.main()
