"""Run with python tests/plugins.py. All desktop adapters and XDG paths are isolated."""

import asyncio
import copy
import importlib.machinery
import json
import os
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
EXAMPLES = ROOT / "examples/plugins"
broker = importlib.machinery.SourceFileLoader(
    "plugin_host", str(ROOT / "bin/plugin-host")
).load_module()


class PluginTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.enterContext(
            patch.dict(
                os.environ,
                {
                    f"XDG_{k}_HOME": str(self.root / k)
                    for k in ("DATA", "STATE", "CONFIG")
                },
            )
        )
        self.host = broker.Host()
        self.addCleanup(self.host.lock.close)
        self.messages = []
        self.host.emit = lambda **msg: self.messages.append(copy.deepcopy(msg))
        self.host.sync = lambda: None

    async def asyncTearDown(self):
        procs = [w.proc for w in self.host.workers.values()]
        for owner in list(self.host.workers):
            self.host.stop(owner)
        for proc in procs:
            await proc.wait()

    async def stage(self, path):
        await self.host.dispatch({"op": "stage", "path": str(path)})
        return self.host.stage["digest"]

    async def install(self, path):
        digest = await self.stage(path)
        await self.host.dispatch({"op": "install", "digest": digest})
        await asyncio.sleep(0)

    def package(self, script, version="2"):
        path = self.root / "candidate.zip"
        with (
            zipfile.ZipFile(EXAMPLES / "build-desk.zip") as source,
            zipfile.ZipFile(path, "w") as out,
        ):
            for name in source.namelist():
                content = source.read(name)
                if name == "main.lua":
                    content = script
                if name == "plugin.json":
                    content = json.dumps(dict(json.loads(content), version=version))
                out.writestr(name, content)
        return path

    async def test_lifecycle(self):
        await self.install(EXAMPLES / "quiet-player.json")
        await self.install(EXAMPLES / "build-desk.zip")
        owner = "example.build-desk"
        row = self.host.find(owner)
        for name in ("notification.created", "notification.updated"):
            await self.host.dispatch(
                dict(
                    op="event",
                    name=name,
                    data=dict(appKey="fixture-build", summary="OK"),
                )
            )
        for i in range(50):
            if row["storage"].get("count") == 2:
                break
            await asyncio.sleep(0.01)
        self.assertEqual(row["models"]["build"]["text"], "2 revisions · OK")
        failed = self.package("storage.set('count',999); error('init refused')")
        with self.assertRaisesRegex(ValueError, "init refused"):
            await self.install(failed)
        self.assertEqual(row["storage"]["count"], 2)
        self.assertTrue(self.host.workers[owner].active)
        await self.host.dispatch(dict(op="move", owner=owner, delta=-1))
        self.assertIs(self.host.rows[0], row)
        for enabled in (False, True):
            await self.host.dispatch(dict(op="toggle", owner=owner))
            self.assertEqual(self.host.find(owner)["enabled"], enabled)
        await self.host.dispatch(dict(op="remove", owner=owner))
        self.assertFalse(self.host.directory(row).exists())
        self.assertNotIn(owner, self.host.workers)
        self.assertIsNone(self.host.find(owner))

    async def test_stage_is_exact_and_never_executes(self):
        marker = self.root / "marker"
        script = (
            f'io.open("{marker}","w"):close(); commands.handle("last", function() end)'
        )
        source = self.package(script)
        digest = await self.stage(source)
        source.write_bytes(b"changed")
        self.assertFalse(marker.exists())
        await self.host.dispatch(dict(op="install", digest=digest))
        self.assertTrue(marker.exists())
        await self.host.dispatch(dict(op="remove", owner="example.build-desk"))
        self.assertTrue(marker.exists())

    async def test_non_regular_source(self):
        path = self.root / "pipe.json"
        os.mkfifo(path)
        with self.assertRaisesRegex(ValueError, "regular package file"):
            await self.stage(path)

    async def test_unsubscribed_burst_and_independent_snapshots(self):
        await self.install(self.package("""
            commands.handle("last", function() end)
            events.on("notification.created", function(e) e.data.value = 42 end)
            events.on("notification.created", function(e) storage.set("answer", e.data.value) end)
        """))
        for _ in range(100):
            await self.host.dispatch(dict(op="event", name="notification.updated", data={}))
        await self.host.dispatch(dict(op="event", name="notification.created", data={"data": {"value": 7}}))
        for _ in range(50):
            if "answer" in self.host.rows[0]["storage"]:
                break
            await asyncio.sleep(.01)
        self.assertEqual(self.host.rows[0]["storage"]["answer"], 7)

    async def test_removed_binding_must_disappear(self):
        adapter = importlib.machinery.SourceFileLoader("shortcuts", str(ROOT / "bin/sync-shortcuts")).load_module()
        live = [{"description": "WatchOut plugin: example.build-desk: last", "key": "B", "modmask": 72}]
        with patch.object(adapter.subprocess, "run") as run:
            run.return_value.stdout = json.dumps(live)
            with self.assertRaisesRegex(ValueError, "removed plugin shortcut"):
                adapter.verify_bindings([])
            row = {"enabled": True, "error": "", "manifest": {"id": "example.build-desk"},
                   "bindings": {"last": {"combo": "SUPER + ALT + B", "command": "last"}}}
            adapter.verify_bindings([row])
            run.return_value.stdout = json.dumps(live + [dict(live[0], submap="menu")])
            with self.assertRaisesRegex(ValueError, "removed plugin shortcut"):
                adapter.verify_bindings([row])
            run.return_value.stdout = "[]"
            adapter.verify_bindings([])

    async def test_invalid_archive(self):
        path = self.root / "invalid.zip"
        with zipfile.ZipFile(path, "w") as out:
            out.writestr("../outside", "invalid")
        with self.assertRaisesRegex(ValueError, "Invalid archive path"):
            await self.stage(path)
        self.assertIsNone(self.host.stage)

    async def test_worker_crash(self):
        await self.install(EXAMPLES / "quiet-player.json")
        await self.install(
            self.package('commands.handle("last",function() os.exit(1) end)')
        )
        owner = "example.build-desk"
        await self.host.dispatch(dict(op="command", owner=owner, command="last"))
        for i in range(100):
            if owner not in self.host.workers:
                break
            await asyncio.sleep(0.01)
        self.assertTrue(self.host.find(owner)["error"])
        self.assertFalse(self.host.find("example.quiet-player")["error"])

    async def test_adapters_rollback_and_recovery(self):
        await self.install(EXAMPLES / "build-desk.zip")
        row = self.host.rows[0]
        digest = await self.stage(EXAMPLES / "build-desk.zip")

        def fail():
            raise ValueError("adapter unavailable")

        self.host.sync = fail
        with self.assertRaisesRegex(ValueError, "adapter unavailable"):
            await self.host.dispatch(dict(op="install", digest=digest))
        self.assertIs(self.host.rows[0], row)
        self.assertEqual(
            json.loads(self.host.registry.read_text())[0]["generation"],
            row["generation"],
        )
        self.assertEqual(json.loads(self.host.journal.read_text()), {"retry": True})
        self.host.sync = lambda: None
        await self.host.dispatch(dict(op="cancel"))
        self.host.sync = fail
        with self.assertRaisesRegex(ValueError, "adapter unavailable"):
            await self.host.dispatch(dict(op="toggle", owner=row["manifest"]["id"]))
        self.assertFalse(self.host.rows[0]["enabled"])
        self.assertFalse(self.host.workers)
        with self.assertRaisesRegex(ValueError, "adapter unavailable"):
            await self.host.dispatch(dict(op="remove", owner=row["manifest"]["id"]))
        self.assertEqual(json.loads(self.host.journal.read_text()), {"retry": True})
        self.host.lock.close()
        recovered = broker.Host()
        self.addCleanup(recovered.lock.close)
        recovered.clean()
        self.assertEqual(recovered.rows, [])
        self.assertFalse(recovered.directory(row).exists())

    async def test_cutover_storage_conflict(self):
        await self.install(EXAMPLES / "build-desk.zip")
        owner = "example.build-desk"
        candidate = self.package(
            'os.execute("sleep .15"); commands.handle("last", function() end)'
        )
        digest = await self.stage(candidate)
        task = asyncio.create_task(
            self.host.dispatch(dict(op="install", digest=digest))
        )
        await asyncio.sleep(0.02)
        await self.host.dispatch(
            dict(
                op="event",
                name="notification.created",
                data=dict(appKey="fixture-build", summary="During update"),
            )
        )
        with self.assertRaisesRegex(ValueError, "Private storage changed"):
            await task
        self.assertEqual(self.host.find(owner)["storage"]["last"], "During update")
        self.assertTrue(self.host.workers[owner].active)

    async def test_callback_timeout_with_other_plugin_active(self):
        await self.install(EXAMPLES / "quiet-player.json")
        await self.install(
            self.package('commands.handle("last",function() while true do end end)')
        )
        await self.host.dispatch(
            dict(op="command", owner="example.build-desk", command="last")
        )
        for _ in range(110):
            if not self.host.workers:
                break
            await asyncio.sleep(0.05)
        self.assertIn("timed out", self.host.rows[1]["error"])
        self.assertTrue(self.host.rows[0]["enabled"])

    async def test_ai_review_only_sends_consented_source(self):
        requests = []

        async def reply(reader, writer):
            headers = await reader.readuntil(b"\r\n\r\n")
            length = int(
                next(
                    line.split(b":")[1]
                    for line in headers.splitlines()
                    if line.lower().startswith(b"content-length:")
                )
            )
            requests.append(json.loads(await reader.readexactly(length)))
            body = json.dumps(
                {"response": "main.lua writes a file and calls curl."}
            ).encode()
            writer.write(
                b"HTTP/1.1 200 OK\r\nContent-Length: "
                + str(len(body)).encode()
                + b"\r\n\r\n"
                + body
            )
            await writer.drain()
            writer.close()

        marker = self.root / "review-marker"
        fixture = self.package(
            f'io.open("{marker}","w"):close(); os.execute("curl https://example.invalid")'
        )
        digest = await self.stage(fixture)
        self.assertEqual(
            self.messages[0]["review"]["reviewable"], ["main.lua", "plugin.json"]
        )
        self.assertFalse(requests)
        server = await asyncio.start_server(reply, "127.0.0.1", 0)
        async with server:
            endpoint = "http://127.0.0.1:" + str(server.sockets[0].getsockname()[1])
            await self.host.dispatch(
                dict(op="review", model="fixture", endpoint=endpoint, digest=digest)
            )
            await self.host.review_task
        result = self.messages[-1]["findings"]
        self.assertEqual(result["digest"], digest)
        self.assertEqual(result["skipped"], ["assets/build.png"])
        self.assertIn("main.lua", result["text"])
        self.assertIn("curl https://example.invalid", requests[0]["prompt"])
        self.assertFalse(marker.exists())

    async def test_approval_gate_and_removal_during_call(self):
        script = """
        commands.handle("last", function()
          local answer, reason = approvals.resolve("prompt",1,"approve")
          storage.set("outcome", answer or reason)
        end)
        """
        await self.install(self.package(script))
        owner = "example.build-desk"
        row = self.host.find(owner)

        async def invoke():
            await self.host.dispatch(dict(op="command", owner=owner, command="last"))
            await asyncio.sleep(0.02)

        await invoke()
        self.assertEqual(row["storage"]["outcome"], "denied")
        await self.host.dispatch(dict(op="approval", owner=owner, enabled=True))
        await invoke()
        worker = self.host.workers[owner]
        self.assertEqual(len(worker.pending), 1)
        await self.host.dispatch(dict(op="remove", owner=owner))
        await asyncio.sleep(0.01)
        self.assertFalse(worker.pending)
        self.assertFalse(worker.active)
        self.assertIsNone(self.host.find(owner))


if __name__ == "__main__":
    unittest.main()
