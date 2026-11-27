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

        async def noop_sync():
            return None

        self.host.sync = noop_sync

    async def asyncTearDown(self):
        for task in list(self.host.background_tasks):
            task.cancel()
        if self.host.background_tasks:
            await asyncio.gather(*self.host.background_tasks, return_exceptions=True)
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

    def package(self, script, version="2", plugin_id=None, name=None):
        filename = (plugin_id or "candidate").replace(".", "-") + ".zip"
        path = self.root / filename
        with (
            zipfile.ZipFile(EXAMPLES / "build-desk.zip") as source,
            zipfile.ZipFile(path, "w") as out,
        ):
            for entry in source.namelist():
                content = source.read(entry)
                if entry == "main.lua":
                    content = script
                if entry == "plugin.json":
                    manifest = dict(json.loads(content), version=version)
                    if plugin_id:
                        manifest["id"] = plugin_id
                    if name:
                        manifest["name"] = name
                    content = json.dumps(manifest)
                out.writestr(entry, content)
        return path

    async def test_shortcut_rpc_can_outlast_lua_deadline(self):
        await self.install(self.package("""
        commands.handle("last", function()
          assert(shortcuts.register("last","SUPER + ALT + B","last"))
          assert(storage.set("finished", true))
        end)
        """))
        self.host.sync = lambda: asyncio.sleep(4.2)
        await self.host.dispatch(dict(op="command", owner="example.build-desk", command="last"))
        async with asyncio.timeout(7):
            while not self.host.rows[0]["storage"].get("finished"):
                await asyncio.sleep(.05)

    async def test_repeated_shortcuts_share_callback_budget(self):
        await self.install(self.package("""
        commands.handle("last", function()
          local successes = 0
          for i = 1, 8 do
            if shortcuts.register("last","SUPER + ALT + B","last") then
              successes = successes + 1
            end
          end
          assert(storage.set("successes", successes))
        end)
        """))
        self.host.sync = lambda: asyncio.sleep(.12)
        with patch("runtime.SHORTCUT_BUDGET_SECONDS", .32):
            await self.host.dispatch(dict(op="command", owner="example.build-desk", command="last"))
            async with asyncio.timeout(4):
                while "successes" not in self.host.rows[0]["storage"]:
                    await asyncio.sleep(.02)
        self.assertIn(self.host.rows[0]["storage"]["successes"], (1, 2))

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
            if (
                row["storage"].get("count") == 2
                and row["models"].get("build", {}).get("text") == "2 revisions · OK"
            ):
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

        async def fail():
            raise ValueError("adapter unavailable")

        async def ok():
            return None

        self.host.sync = fail
        with self.assertRaisesRegex(ValueError, "adapter unavailable"):
            await self.host.dispatch(dict(op="install", digest=digest))
        self.assertIs(self.host.rows[0], row)
        self.assertEqual(
            json.loads(self.host.registry.read_text())[0]["generation"],
            row["generation"],
        )
        self.assertEqual(json.loads(self.host.journal.read_text()), {"retry": True})
        self.host.sync = ok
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

    async def test_startup_shortcut_collision_isolates_affected_plugin(self):
        good_pkg = self.package(
            'commands.handle("last", function() end)\n'
            'assert(shortcuts.register("last", "SUPER + ALT + G", "last"))\n'
            'assert(ui.update("build", {text = "good-ready"}))',
            plugin_id="example.good-desk",
            name="Good Desk",
        )
        bad_pkg = self.package(
            'commands.handle("last", function() end)\n'
            'assert(shortcuts.register("last", "SUPER + ALT + B", "last"))\n'
            'assert(ui.update("build", {text = "bad-ready"}))',
            plugin_id="example.bad-desk",
            name="Bad Desk",
        )
        await self.install(good_pkg)
        await self.install(bad_pkg)
        for owner in list(self.host.workers):
            self.host.stop(owner)
        self.host.lock.close()

        restarted = broker.Host()
        self.addCleanup(restarted.lock.close)
        restarted.emit = lambda **msg: self.messages.append(copy.deepcopy(msg))

        async def collision_sync():
            saved = json.loads(restarted.registry.read_text())
            for r in saved:
                if r["enabled"] and not r["error"]:
                    for b in r["bindings"].values():
                        if b["combo"] == "SUPER + ALT + B":
                            raise ValueError("Shortcut collision: SUPER + ALT + B")

        restarted.sync = collision_sync
        try:
            await restarted.startup()
            good = restarted.find("example.good-desk")
            bad = restarted.find("example.bad-desk")
            self.assertEqual(good["error"], "")
            self.assertEqual(good["bindings"]["last"]["combo"], "SUPER + ALT + G")
            self.assertEqual(good["models"]["build"]["text"], "good-ready")
            self.assertIn("example.good-desk", restarted.workers)
            self.assertIn("Shortcut collision: SUPER + ALT + B", bad["error"])
            self.assertEqual(bad["bindings"], {})
            self.assertEqual(bad["models"], {})
            self.assertNotIn("example.bad-desk", restarted.workers)
            self.assertEqual(restarted.recovery_error, "")
            self.assertFalse(restarted.journal.exists())
        finally:
            procs = [w.proc for w in restarted.workers.values()]
            for owner in list(restarted.workers):
                restarted.stop(owner)
            for proc in procs:
                await proc.wait()

        # Verify reverse order (bad plugin first, good plugin second) also isolates only bad.
        saved = json.loads(restarted.registry.read_text())
        for r in saved:
            r["error"] = ""
        saved.reverse()
        restarted.registry.write_text(json.dumps(saved))
        restarted.lock.close()

        restarted_rev = broker.Host()
        self.addCleanup(restarted_rev.lock.close)
        restarted_rev.emit = lambda **msg: self.messages.append(copy.deepcopy(msg))

        async def collision_sync_rev():
            disk = json.loads(restarted_rev.registry.read_text())
            for r in disk:
                if r["enabled"] and not r["error"]:
                    for b in r["bindings"].values():
                        if b["combo"] == "SUPER + ALT + B":
                            raise ValueError("Shortcut collision: SUPER + ALT + B")

        restarted_rev.sync = collision_sync_rev
        try:
            await restarted_rev.startup()
            self.assertEqual(restarted_rev.find("example.good-desk")["error"], "")
            self.assertIn("example.good-desk", restarted_rev.workers)
            self.assertIn("Shortcut collision", restarted_rev.find("example.bad-desk")["error"])
            self.assertNotIn("example.bad-desk", restarted_rev.workers)
            self.assertEqual(restarted_rev.recovery_error, "")
        finally:
            procs = [w.proc for w in restarted_rev.workers.values()]
            for owner in list(restarted_rev.workers):
                restarted_rev.stop(owner)
            for proc in procs:
                await proc.wait()

        # Verify global adapter outage short-circuits instead of probing every bound plugin.
        disk = json.loads(restarted_rev.registry.read_text())
        for r in disk:
            r["error"] = ""
        restarted_rev.registry.write_text(json.dumps(disk))
        restarted_rev.lock.close()

        outage = broker.Host()
        self.addCleanup(outage.lock.close)
        outage.emit = lambda **msg: self.messages.append(copy.deepcopy(msg))
        sync_calls = 0

        async def broken_sync():
            nonlocal sync_calls
            sync_calls += 1
            raise ValueError("compositor offline")

        outage.sync = broken_sync
        try:
            await outage.startup()
            self.assertLessEqual(sync_calls, 4)
            self.assertIn("compositor offline", outage.recovery_error)
            self.assertTrue(outage.journal.exists())
            self.assertFalse(outage.workers)
        finally:
            procs = [w.proc for w in outage.workers.values()]
            for owner in list(outage.workers):
                outage.stop(owner)
            for proc in procs:
                await proc.wait()

    async def test_oversized_input_frame_recovers_without_killing_broker(self):
        await self.install(EXAMPLES / "quiet-player.json")
        row = self.host.find("example.quiet-player")
        stream = asyncio.StreamReader(limit=broker.MAX_FRAME_BYTES)
        oversized = (
            b'{"op":"event","name":"notification.created","data":{"body":"'
            + (b"X" * (broker.MAX_FRAME_BYTES + 200_000))
            + b'"}}\n'
        )
        valid = (
            json.dumps(
                dict(
                    op="toggle",
                    owner="example.quiet-player",
                    session=row["session"],
                    ticket=42,
                )
            ).encode()
            + b"\n"
        )
        second_oversized = b'{"pad":"' + (b"Y" * (broker.MAX_FRAME_BYTES * 2 + 50)) + b'"}\n'
        trailing_valid = (
            json.dumps(
                dict(
                    op="approval",
                    owner="example.quiet-player",
                    enabled=True,
                    ticket=43,
                )
            ).encode()
            + b"\n"
        )
        server = asyncio.create_task(self.host.serve(stream))
        try:
            # Feed in chunks to exercise multi-chunk draining.
            payload = oversized + valid + second_oversized + trailing_valid
            for offset in range(0, len(payload), 65536):
                stream.feed_data(payload[offset : offset + 65536])
                await asyncio.sleep(0)
            for _ in range(100):
                if any(m.get("acknowledged") == 43 for m in self.messages):
                    break
                await asyncio.sleep(0.01)
            stream.feed_eof()
            await server
        finally:
            if not server.done():
                server.cancel()
                await asyncio.gather(server, return_exceptions=True)

        limit_errors = [
            m
            for m in self.messages
            if "Input frame exceeds size limit" in str(m.get("status", ""))
        ]
        self.assertEqual(len(limit_errors), 2)
        self.assertTrue(any(m.get("acknowledged") == 42 for m in self.messages))
        self.assertTrue(any(m.get("acknowledged") == 43 for m in self.messages))
        updated = self.host.find("example.quiet-player")
        self.assertFalse(updated["enabled"])
        self.assertTrue(updated["approval"])

    async def test_async_sync_does_not_block_unrelated_worker_and_preserves_transactions(self):
        worker_pkg = self.package(
            'commands.handle("last", function() end)\n'
            'events.on("notification.created", function(e)\n'
            '  storage.set("seen", e.summary)\n'
            '  ui.update("build", {text = "seen:" .. e.summary})\n'
            'end)',
            plugin_id="example.alpha",
            name="Alpha",
        )
        await self.install(worker_pkg)
        await self.install(EXAMPLES / "build-desk.zip")

        sync_entered = asyncio.Event()
        release_sync = asyncio.Event()
        fail_first = True

        async def gated_sync():
            nonlocal fail_first
            if fail_first:
                sync_entered.set()
                await release_sync.wait()
                fail_first = False
                raise ValueError("simulated collision")

        digest = await self.stage(EXAMPLES / "build-desk.zip")
        self.host.sync = gated_sync
        install_task = asyncio.create_task(
            self.host.dispatch(dict(op="install", digest=digest))
        )
        await asyncio.wait_for(sync_entered.wait(), 2)

        # While sync-shortcuts is paused mid-flight, unrelated worker must keep running.
        await self.host.dispatch(
            dict(
                op="event",
                name="notification.created",
                data=dict(appKey="fixture-build", summary="while-syncing"),
            )
        )
        alpha = self.host.find("example.alpha")
        for _ in range(100):
            if alpha["models"].get("build", {}).get("text") == "seen:while-syncing":
                break
            await asyncio.sleep(0.01)
        self.assertEqual(alpha["storage"].get("seen"), "while-syncing")
        self.assertEqual(alpha["models"]["build"]["text"], "seen:while-syncing")

        # Simulate a broker restart from exactly these durable files.
        import shutil
        restart_state = self.root / "restart-state"
        shutil.copytree(self.host.state, restart_state / "watchout")
        with patch.dict(os.environ, XDG_STATE_HOME=str(restart_state)):
            recovered = broker.Host()
            try:
                self.assertEqual(recovered.find("example.alpha")["storage"]["seen"], "while-syncing")
            finally:
                recovered.lock.close()

        # Release sync to fail and verify transactional rollback preserves alpha's update.
        release_sync.set()
        with self.assertRaisesRegex(ValueError, "simulated collision"):
            await install_task
        self.assertEqual(self.host.find("example.alpha")["storage"].get("seen"), "while-syncing")
        self.assertFalse(self.host.journal.exists())
        self.assertIn("example.build-desk", self.host.workers)

        # Verify worker failure while an unrelated sync holds tx_lock does not clobber journal.
        bound_worker_pkg = self.package(
            'commands.handle("last", function() os.exit(1) end)\n'
            'assert(shortcuts.register("last", "SUPER + ALT + K", "last"))',
            plugin_id="example.beta",
            name="Beta",
        )
        async def noop_sync():
            return None
        self.host.sync = noop_sync
        await self.install(bound_worker_pkg)

        sync_entered2 = asyncio.Event()
        release_sync2 = asyncio.Event()
        sync_calls = 0

        async def gated_sync2():
            nonlocal sync_calls
            sync_calls += 1
            if sync_calls == 1:
                sync_entered2.set()
                await release_sync2.wait()

        self.host.sync = gated_sync2
        toggle_task = asyncio.create_task(
            self.host.dispatch(
                dict(
                    op="toggle",
                    owner="example.build-desk",
                    session=self.host.find("example.build-desk")["session"],
                )
            )
        )
        await asyncio.wait_for(sync_entered2.wait(), 2)
        await self.host.dispatch(dict(op="command", owner="example.beta", command="last"))
        for _ in range(100):
            if "example.beta" not in self.host.workers:
                break
            await asyncio.sleep(0.01)
        self.assertNotIn("example.beta", self.host.workers)
        self.assertTrue(self.host.find("example.beta")["error"])
        self.assertEqual(self.host.find("example.beta")["bindings"], {})
        release_sync2.set()
        await toggle_task
        for _ in range(100):
            if not self.host.background_tasks:
                break
            await asyncio.sleep(0.01)
        self.assertGreaterEqual(sync_calls, 2)
        self.assertFalse(self.host.journal.exists())
        disk_beta = next(
            r for r in json.loads(self.host.registry.read_text()) if r["manifest"]["id"] == "example.beta"
        )
        self.assertTrue(disk_beta["error"])
        self.assertEqual(disk_beta["bindings"], {})

    async def test_sync_runs_subprocess_asynchronously(self):
        stub_dir = self.root / "stub-bin"
        stub_dir.mkdir()
        stub = stub_dir / "sync-shortcuts"
        stub.write_text("#!/usr/bin/env python3\nimport time\ntime.sleep(0.15)\n")
        stub.chmod(0o755)

        host = broker.Host() if False else self.host
        ticks = 0

        async def ticker():
            nonlocal ticks
            for _ in range(5):
                await asyncio.sleep(0.02)
                ticks += 1

        with patch.object(broker, "BASE", stub_dir):
            sync_task = asyncio.create_task(broker.Host.sync(host))
            tick_task = asyncio.create_task(ticker())
            await asyncio.gather(sync_task, tick_task)
        self.assertEqual(ticks, 5)

    async def test_stale_session_controls_rejected_against_replacement(self):
        await self.install(EXAMPLES / "quiet-player.json")
        await self.install(EXAMPLES / "build-desk.zip")
        owner = "example.build-desk"
        original_row = self.host.find(owner)
        old_session = original_row["session"]

        # Replace session via an update install.
        await self.install(self.package('commands.handle("last", function() end)', version="2.0.0"))
        replacement = self.host.find(owner)
        new_session = replacement["session"]
        self.assertNotEqual(old_session, new_session)

        stale_controls = [
            dict(op="toggle", owner=owner, session=old_session),
            dict(op="restart", owner=owner, session=old_session),
            dict(op="approval", owner=owner, enabled=True, session=old_session),
            dict(op="setting", owner=owner, key="title", value="Hacked", session=old_session),
            dict(op="move", owner=owner, delta=-1, session=old_session),
            dict(op="remove", owner=owner, session=old_session),
        ]
        for msg in stale_controls:
            with self.assertRaisesRegex(ValueError, "Stale plugin session"):
                await self.host.dispatch(msg)

        # Replacement state must remain completely untouched.
        current = self.host.find(owner)
        self.assertIsNotNone(current)
        self.assertEqual(current["session"], new_session)
        self.assertTrue(current["enabled"])
        self.assertFalse(current["approval"])
        self.assertEqual(current["values"]["title"], "Build result")
        self.assertIs(self.host.rows[1], current)
        self.assertIn(owner, self.host.workers)

        # Matching session succeeds.
        await self.host.dispatch(
            dict(op="approval", owner=owner, enabled=True, session=new_session)
        )
        self.assertTrue(self.host.find(owner)["approval"])

        # Double-clicked toggle carrying the previous session is also rejected.
        before_toggle = self.host.find(owner)["session"]
        await self.host.dispatch(dict(op="toggle", owner=owner, session=before_toggle))
        self.assertFalse(self.host.find(owner)["enabled"])
        with self.assertRaisesRegex(ValueError, "Stale plugin session"):
            await self.host.dispatch(dict(op="toggle", owner=owner, session=before_toggle))
        self.assertFalse(self.host.find(owner)["enabled"])

        # Startup refreshes sessions even for errored plugins so pre-restart controls are rejected.
        errored = self.host.find(owner)
        errored["error"] = "previous crash"
        pre_restart_session = errored["session"]
        self.host.save()
        for w_owner in list(self.host.workers):
            self.host.stop(w_owner)
        self.host.lock.close()

        rebooted = broker.Host()
        self.addCleanup(rebooted.lock.close)
        rebooted.emit = lambda **msg: self.messages.append(copy.deepcopy(msg))

        async def noop():
            return None

        rebooted.sync = noop
        try:
            await rebooted.startup()
            self.assertNotEqual(rebooted.find(owner)["session"], pre_restart_session)
            with self.assertRaisesRegex(ValueError, "Stale plugin session"):
                await rebooted.dispatch(
                    dict(op="restart", owner=owner, session=pre_restart_session)
                )
        finally:
            procs = [w.proc for w in rebooted.workers.values()]
            for w_owner in list(rebooted.workers):
                rebooted.stop(w_owner)
            for proc in procs:
                await proc.wait()

    async def test_update_and_restart_preserve_storage_writes_during_reconcile(self):
        script = (
            'commands.handle("last", function() end)\n'
            'assert(shortcuts.register("last", "SUPER + ALT + R", "last"))\n'
            'events.on("notification.created", function(e)\n'
            '  local ok, err = storage.set("reconcile_seen", e.summary)\n'
            '  assert(ok, tostring(err))\n'
            'end)\n'
        )
        await self.install(self.package(script, version="1.0.0"))
        owner = "example.build-desk"
        row = self.host.find(owner)

        # Case 1: update (install) runs await self.reconcile() inside tx_lock before row swap.
        # Create a journal during prepare() so install enters tx_lock's reconcile branch.
        candidate = self.package(script, version="2.0.0")
        digest = await self.stage(candidate)
        original_prepare = self.host.prepare

        async def prepare_with_journal(cand, validate_disabled=False):
            w = await original_prepare(cand, validate_disabled=validate_disabled)
            broker.atomic_json(self.host.journal, {"retry": True})
            return w

        reconcile_written = False

        async def sync_that_triggers_lua_write():
            nonlocal reconcile_written
            if not reconcile_written:
                reconcile_written = True
                await self.host.dispatch(
                    dict(
                        op="event",
                        name="notification.created",
                        data=dict(summary="during-install-reconcile"),
                    )
                )
                for _ in range(100):
                    if row["storage"].get("reconcile_seen") == "during-install-reconcile":
                        break
                    await asyncio.sleep(0.01)
                self.assertEqual(
                    row["storage"].get("reconcile_seen"), "during-install-reconcile"
                )

        self.host.prepare = prepare_with_journal
        self.host.sync = sync_that_triggers_lua_write
        with self.assertRaisesRegex(ValueError, "Private storage changed"):
            await self.host.dispatch(dict(op="install", digest=digest))
        self.host.prepare = original_prepare
        self.assertIs(self.host.find(owner), row)
        self.assertEqual(row["storage"].get("reconcile_seen"), "during-install-reconcile")
        disk_row = next(
            r for r in json.loads(self.host.registry.read_text()) if r["manifest"]["id"] == owner
        )
        self.assertEqual(disk_row["storage"].get("reconcile_seen"), "during-install-reconcile")
        self.assertTrue(self.host.workers[owner].active)

        # Case 2: restart runs await self.reconcile() inside tx_lock before row swap.
        reconcile_written2 = False

        async def sync_that_triggers_restart_write():
            nonlocal reconcile_written2
            if not reconcile_written2:
                reconcile_written2 = True
                await self.host.dispatch(
                    dict(
                        op="event",
                        name="notification.created",
                        data=dict(summary="during-restart-reconcile"),
                    )
                )
                for _ in range(100):
                    if row["storage"].get("reconcile_seen") == "during-restart-reconcile":
                        break
                    await asyncio.sleep(0.01)
                self.assertEqual(
                    row["storage"].get("reconcile_seen"), "during-restart-reconcile"
                )

        self.host.prepare = prepare_with_journal
        self.host.sync = sync_that_triggers_restart_write
        with self.assertRaisesRegex(ValueError, "Private storage changed"):
            await self.host.dispatch(
                dict(op="restart", owner=owner, session=row["session"])
            )
        self.host.prepare = original_prepare
        self.assertIs(self.host.find(owner), row)
        self.assertEqual(row["storage"].get("reconcile_seen"), "during-restart-reconcile")
        disk_row2 = next(
            r for r in json.loads(self.host.registry.read_text()) if r["manifest"]["id"] == owner
        )
        self.assertEqual(disk_row2["storage"].get("reconcile_seen"), "during-restart-reconcile")
        self.assertTrue(self.host.workers[owner].active)

    async def test_no_detached_row_storage_acks_during_post_swap_sync(self):
        gate = self.root / "gate"
        result_file = self.root / "detached-result.txt"
        started_file = self.root / "started"
        script = f"""
        commands.handle("last", function()
          local sf = io.open("{started_file}", "w"); sf:write("1"); sf:close()
          while true do
            local gf = io.open("{gate}", "r")
            if gf then gf:close(); break end
            os.execute("sleep 0.01")
          end
          local ok1, err1 = storage.set("after_swap", "should-fail")
          local ok2, err2 = storage.delete("initial")
          local rf = io.open("{result_file}", "w")
          rf:write(tostring(ok1) .. "|" .. tostring(err1) .. "|" .. tostring(ok2) .. "|" .. tostring(err2))
          rf:close()
        end)
        assert(shortcuts.register("last", "SUPER + ALT + D", "last"))
        if storage.get("initial") == nil then
          storage.set("initial", "kept")
        end
        """
        await self.install(self.package(script, version="1.0.0"))
        owner = "example.build-desk"
        old_row = self.host.find(owner)
        self.assertEqual(old_row["storage"].get("initial"), "kept")

        # Start an in-flight command in the old worker BEFORE row swap.
        await self.host.dispatch(
            dict(op="command", owner=owner, command="last", session=old_row["session"])
        )
        for _ in range(100):
            if started_file.exists():
                break
            await asyncio.sleep(0.01)
        self.assertTrue(started_file.exists())

        # Start an update install whose post-swap sync pauses while the old worker attempts storage writes.
        new_pkg = self.package(
            'commands.handle("last", function() end)\n'
            'assert(shortcuts.register("last", "SUPER + ALT + D", "last"))\n',
            version="2.0.0",
        )
        digest = await self.stage(new_pkg)

        async def sync_after_swap():
            # Row has already been swapped to candidate; old_row is now detached.
            self.assertIsNot(self.host.find(owner), old_row)
            gate.write_text("go")
            for _ in range(200):
                if result_file.exists():
                    break
                await asyncio.sleep(0.01)
            self.assertTrue(result_file.exists())

        self.host.sync = sync_after_swap
        await self.host.dispatch(dict(op="install", digest=digest))

        # Old worker must NEVER receive an ACK on a detached row.
        self.assertEqual(result_file.read_text(), "nil|stale|nil|stale")
        new_row = self.host.find(owner)
        self.assertEqual(new_row["manifest"]["version"], "2.0.0")
        self.assertEqual(new_row["storage"].get("initial"), "kept")
        self.assertNotIn("after_swap", new_row["storage"])
        self.assertNotIn("after_swap", old_row["storage"])
        self.assertEqual(old_row["storage"].get("initial"), "kept")

    async def test_large_storage_value_real_lua_worker(self):
        script = """
        commands.handle("last", function(data)
          if data.action == "write70k" then
            local blob = string.rep("A", 70 * 1024)
            local ok, err = storage.set("blob70k", blob)
            assert(ok, tostring(err))
            local got = storage.get("blob70k")
            assert(got == blob, "roundtrip mismatch")
            storage.set("len70k", #got)
          elseif data.action == "write200k" then
            local blob = string.rep("B", 200 * 1024)
            local ok, err = storage.set("blob200k", blob)
            assert(ok, tostring(err))
            storage.set("len200k", #storage.get("blob200k"))
          elseif data.action == "writeOverLimit" then
            local blob = string.rep("C", 270 * 1024)
            local ok, err = storage.set("too_big", blob)
            assert(ok == nil and err == "Storage limit exceeded", "expected limit error, got " .. tostring(err))
            assert(storage.set("limit_checked", true))
          elseif data.action == "verifyAfterRestart" then
            local got = storage.get("blob70k")
            assert(storage.set("restarted_len", got and #got or -1))
          end
        end)
        """
        await self.install(self.package(script))
        owner = "example.build-desk"
        row = self.host.find(owner)

        await self.host.dispatch(
            dict(op="command", owner=owner, command="last", data={"action": "write70k"})
        )
        for _ in range(150):
            if row["storage"].get("len70k") == 70 * 1024:
                break
            await asyncio.sleep(0.01)
        self.assertEqual(row["storage"].get("len70k"), 70 * 1024)
        self.assertEqual(row["storage"].get("blob70k"), "A" * (70 * 1024))

        # Verify >256 KiB value returns clean error without crashing the worker.
        await self.host.dispatch(
            dict(op="command", owner=owner, command="last", data={"action": "writeOverLimit"})
        )
        for _ in range(150):
            if row["storage"].get("limit_checked") is True:
                break
            await asyncio.sleep(0.01)
        self.assertTrue(row["storage"].get("limit_checked"))
        self.assertNotIn("too_big", row["storage"])
        self.assertTrue(self.host.workers[owner].active)

        # Verify 70 KiB value survives worker restart and reads back intact in Lua.
        await self.host.dispatch(dict(op="restart", owner=owner, session=row["session"]))
        restarted_row = self.host.find(owner)
        await self.host.dispatch(
            dict(
                op="command",
                owner=owner,
                command="last",
                data={"action": "verifyAfterRestart"},
            )
        )
        for _ in range(150):
            if restarted_row["storage"].get("restarted_len") == 70 * 1024:
                break
            await asyncio.sleep(0.01)
        self.assertEqual(restarted_row["storage"].get("restarted_len"), 70 * 1024)

    async def test_lua_event_delivery_snapshots_recipients_and_removes_disposed_slots(self):
        script = """
        commands.handle("last", function(data)
          if data.action == "churn" then
            for i = 1, 200 do
              local s = events.on("notification.updated", function() end)
              s.dispose()
              s.dispose() -- idempotent double dispose
            end
            assert(storage.set("churn_done", true))
          end
        end)

        local log = {}
        local subA, subB, subC
        subA = events.on("notification.created", function(e)
          table.insert(log, "A:" .. e.seq)
          -- Dispose self and another pending listener, then reregister a new listener during delivery.
          subA.dispose()
          subA.dispose()
          subB.dispose()
          events.on("notification.created", function(e2)
            table.insert(log, "D:" .. e2.seq)
            storage.set("log", table.concat(log, ","))
          end)
        end)
        subB = events.on("notification.created", function(e)
          table.insert(log, "B:" .. e.seq)
        end)
        subC = events.on("notification.created", function(e)
          table.insert(log, "C:" .. e.seq)
          storage.set("log", table.concat(log, ","))
        end)
        """
        await self.install(self.package(script))
        owner = "example.build-desk"
        row = self.host.find(owner)

        # Event 1: A runs, disposes A and B, registers D.
        # Expected for Event 1: A runs, B does NOT run, C DOES run (not skipped!), D does NOT run reentrantly!
        await self.host.dispatch(
            dict(op="event", name="notification.created", data={"seq": 1})
        )
        for _ in range(100):
            if row["storage"].get("log") == "A:1,C:1":
                break
            await asyncio.sleep(0.01)
        self.assertEqual(row["storage"].get("log"), "A:1,C:1")

        # Event 2: only C and D remain registered (A and B were removed).
        await self.host.dispatch(
            dict(op="event", name="notification.created", data={"seq": 2})
        )
        for _ in range(100):
            if row["storage"].get("log") == "A:1,C:1,C:2,D:2":
                break
            await asyncio.sleep(0.01)
        self.assertEqual(row["storage"].get("log"), "A:1,C:1,C:2,D:2")

        # Churn 200 subscribe/dispose cycles and verify host unsubscribed cleanly when empty.
        await self.host.dispatch(
            dict(op="command", owner=owner, command="last", data={"action": "churn"})
        )
        for _ in range(150):
            if row["storage"].get("churn_done") is True:
                break
            await asyncio.sleep(0.01)
        self.assertTrue(row["storage"].get("churn_done"))
        self.assertNotIn("notification.updated", self.host.workers[owner].subscriptions)
        self.assertIn("notification.created", self.host.workers[owner].subscriptions)


if __name__ == "__main__":
    unittest.main()
