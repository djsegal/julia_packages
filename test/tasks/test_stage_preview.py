"""Offline checks for preview staging. Never starts the preview."""
from hashlib import sha256
import json
from pathlib import Path
import tempfile
import unittest
import stage_preview


class PreviewTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.revision = "a" * 40
        self.release = self.root / "preview-releases" / self.revision
        (self.release / "public/assets").mkdir(parents=True)
        (self.root / "maintenance").mkdir()
        self.pin = "b" * 64
        self.pointer = self.root / "maintenance/catalog-refresh.json"
        importer = self.release / "app/services/catalog_import.rb"
        importer.parent.mkdir(parents=True)
        importer.write_bytes(b"candidate")
        self.receipt = {"catalog_sha256": self.pin, "rails_projection_sha256": sha256(b"candidate").hexdigest()}
        self.pointer.write_text(json.dumps(self.receipt))
        self.assets = {"catalog.js": "catalog-123.js", "tailwind.css": "tailwind-456.css"}
        folder = self.release / "public/assets"
        (folder / ".sprockets-manifest-a.json").write_text(json.dumps({"assets": self.assets}))
        self.pages = {"/api/v1/catalog.sha256": (self.pin + "  catalog.jsonl.gz\n").encode(),
                      "/": " ".join("/assets/" + name for name in self.assets.values()).encode()}
        for name in self.assets.values():
            (folder / name).write_bytes(name.encode())
            self.pages["/assets/" + name] = name.encode()
        self.requests = []

    def run_stage(self):
        def read(path):
            self.requests.append(path)
            return self.pages.get(path, b"page")

        checksum = self.pages["/api/v1/catalog.sha256"].decode()
        return stage_preview.verify_preview(read, checksum, self.pointer, self.release, self.assets)

    def test_catalog_changes_during_check(self):
        def read(path):
            if path == "/coverage":
                self.pointer.write_text(json.dumps({"catalog_sha256": "d" * 64}))
            return self.pages.get(path, b"page")

        with self.assertRaisesRegex(RuntimeError, "catalog changed"):
            stage_preview.verify_preview(read, self.pages["/api/v1/catalog.sha256"].decode(),
                                         self.pointer, self.release, self.assets)

    def test_wrong_or_missing_importer_receipt(self):
        for value in (None, "0" * 64):
            with self.subTest(value=value):
                self.pointer.write_text(json.dumps(dict(self.receipt, rails_projection_sha256=value)))
                with self.assertRaisesRegex(RuntimeError, "importer"):
                    self.run_stage()
                self.assertEqual(self.requests, [])

    def test_projection_changes_during_check(self):
        def read(path):
            if path == "/coverage":
                self.pointer.write_text(json.dumps(dict(self.receipt, rails_projection_sha256="0" * 64)))
            return self.pages.get(path, b"page")

        with self.assertRaisesRegex(RuntimeError, "importer"):
            stage_preview.verify_preview(read, self.pages["/api/v1/catalog.sha256"].decode(),
                                         self.pointer, self.release, self.assets)

    def test_republication_with_identical_catalog_and_importer(self):
        for field in ("loaded_at", "inputs_sha256"):
            with self.subTest(field=field):
                self.pointer.write_text(json.dumps(self.receipt))

                def read(path):
                    if path == "/coverage":
                        self.pointer.write_text(json.dumps(dict(self.receipt, **{field: "changed"})))
                    return self.pages.get(path, b"page")

                with self.assertRaisesRegex(RuntimeError, "publication changed"):
                    stage_preview.verify_preview(read, self.pages["/api/v1/catalog.sha256"].decode(),
                                                 self.pointer, self.release, self.assets)

    def test_republication_before_first_route(self):
        before = dict(self.receipt, loaded_at="previous")
        with self.assertRaisesRegex(RuntimeError, "publication changed during the build"):
            stage_preview.verify_preview(self.requests.append, self.pages["/api/v1/catalog.sha256"].decode(),
                                         self.pointer, self.release, self.assets, expected=before)
        self.assertEqual(self.requests, [])

    def test_serving_identity_rejects_another_process_revision_database_or_unknown_setting(self):
        headers = {"X-Preview-Stage": "launch", "X-Preview-Revision": self.revision,
                   "X-Preview-Database": self.pin, "X-Preview-Task-Ranking": "1"}
        verify = stage_preview.verify_serving_identity
        self.assertEqual("1", verify(headers, "launch", self.revision, self.pin))
        for field in headers:
            with self.subTest(field=field):
                changed = dict(headers)
                del changed[field]
                with self.assertRaises(RuntimeError):
                    verify(changed, "launch", self.revision, self.pin)
                changed[field] = "other"
                with self.assertRaises(RuntimeError):
                    verify(changed, "launch", self.revision, self.pin)

    def test_exact_release(self):
        self.run_stage()
        self.assertIn("/coverage", self.requests)
        self.assertIn("/assets/catalog-123.js", self.requests)

    def test_stale_catalog(self):
        self.pages["/api/v1/catalog.sha256"] = b"c" * 64 + b"  catalog.jsonl.gz\n"
        with self.assertRaisesRegex(RuntimeError, "catalog"):
            self.run_stage()

    def test_wrong_asset(self):
        self.pages["/assets/catalog-123.js"] = b"wrong bytes"
        with self.assertRaisesRegex(RuntimeError, "catalog-123.js"):
            self.run_stage()

    def test_empty_coverage(self):
        self.pages["/coverage"] = b""
        with self.assertRaisesRegex(RuntimeError, "/coverage"):
            self.run_stage()
