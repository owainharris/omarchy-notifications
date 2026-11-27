"""One Lua process and FIFO per active code generation."""

import asyncio
import json
import os
import signal
from pathlib import Path

from package import require, local_id

HERE = Path(__file__).resolve().parent
SHORTCUT_BUDGET_SECONDS = 30
STORAGE_LIMIT_BYTES = 256 * 1024
WORKER_FRAME_LIMIT_BYTES = STORAGE_LIMIT_BYTES + 65536


class Worker:
    def __init__(self, host, row):
        self.host = host
        self.row = row
        self.manifest = row["manifest"]
        self.queue = asyncio.Queue(64)
        self.handlers = set()
        self.subscriptions = set()
        self.task = self.proc = None
        self.active = False
        self.approval_epoch = None
        self.pending = {}
        self.seq = 0

    async def start(self):
        self.proc = await asyncio.create_subprocess_exec(
            "setpriv",
            "--pdeathsig",
            "KILL",
            "--",
            "lua",
            str(HERE / "worker.lua"),
            str(HERE / "json.lua"),
            self.manifest["entrypoint"],
            cwd=self.host.directory(self.row),
            start_new_session=True,
            stdin=asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
            limit=WORKER_FRAME_LIMIT_BYTES,
        )
        self.log = bytearray()
        self.logger = asyncio.create_task(self.capture_log())
        require(await self.read() == {"api": 1}, "Lua handshake failed")
        await self.send({"api": 1})
        await self.receive("ready", True)
        missing = [
            c["id"] for c in self.manifest["commands"] if c["id"] not in self.handlers
        ]
        require(not missing, "Missing command handlers: " + ", ".join(missing))

    async def capture_log(self):
        while chunk := await self.proc.stderr.read(4096):
            self.log.extend(chunk)
            del self.log[:-2048]

    async def read(self):
        try:
            line = await self.proc.stdout.readline()
        except ValueError as exc:
            raise ValueError("Lua frame exceeds size limit") from exc
        if not line:
            await self.logger
            raise ValueError(self.log.decode(errors="replace") or "Lua worker exited")
        return json.loads(line)

    async def send(self, value):
        self.proc.stdin.write(json.dumps(value).encode() + b"\n")
        await self.proc.stdin.drain()

    async def receive(self, key, expected, deadline=None):
        shortcut_budget = SHORTCUT_BUDGET_SECONDS
        while True:
            msg = await self.read()
            if msg.get(key) == expected:
                return
            require(
                "method" in msg and isinstance(msg.get("args"), (list, dict)),
                "Invalid Lua frame",
            )
            response = {"id": msg["id"]}
            try:
                if deadline and msg["method"] == "shortcuts.register":
                    loop = asyncio.get_running_loop()
                    require(shortcut_budget > 0, "Shortcut registration budget exhausted")
                    started = loop.time()
                    remaining = deadline.when() - started
                    deadline.reschedule(None)
                    try:
                        async with asyncio.timeout(shortcut_budget):
                            response["value"] = await self.call(msg["method"], *msg["args"])
                    except TimeoutError:
                        response["error"] = "Shortcut registration timed out"
                    finally:
                        finished = loop.time()
                        shortcut_budget -= finished - started
                        deadline.reschedule(finished + remaining)
                else:
                    response["value"] = await self.call(msg["method"], *msg["args"])
            except (TypeError, ValueError, KeyError) as exc:
                response["error"] = str(exc) or "invalid"
            await self.send(response)

    async def call(self, method, key=None, value=None, extra=None):
        row = self.row
        if method.startswith("storage."):
            require(local_id(key), "invalid")
            data = row["storage"]
            if method == "storage.get":
                return data.get(key)
            if self.active:
                require(self.host.is_active_row(self), "stale")
            if method == "storage.set":
                copy = dict(data)
                copy[key] = value
                require(
                    len(json.dumps(copy)) < STORAGE_LIMIT_BYTES,
                    "Storage limit exceeded",
                )
                row["storage"] = copy
            elif method == "storage.delete":
                data.pop(key, None)
            else:
                raise ValueError("invalid")
            if self.active:
                self.host.mark_storage_write(row)
        elif method == "settings.get":
            require(local_id(key) and key in row["values"], "invalid")
            return row["values"][key]
        elif method == "events.subscribe":
            require(key in ("settings.changed", "notification.created", "notification.updated") and type(value) is bool, "invalid subscription")
            if value:
                self.subscriptions.add(key)
            else:
                self.subscriptions.discard(key)
            return True
        elif method == "commands.handle":
            require(any(c["id"] == key for c in self.manifest["commands"]), "invalid")
            self.handlers.add(key)
            return True
        elif method == "ui.update":
            if self.active:
                require(self.host.is_active_row(self), "stale")
            require(
                any(v["id"] == key for v in self.manifest["views"])
                and isinstance(value, dict)
                and set(value) <= {"text"}
                and isinstance(value.get("text"), str)
                and len(value["text"]) <= 4096,
                "invalid",
            )
            row["models"][key] = value
            if self.active:
                self.host.emit(
                    modelUpdate={"session": row["session"], "id": key, "value": value}
                )
            return True
        elif method == "shortcuts.register":
            require(
                local_id(key)
                and any(c["id"] == extra for c in self.manifest["commands"]),
                "invalid",
            )
            await self.host.bind(row, key, value, extra)
            return True
        elif method in ("notifications.post", "approvals.resolve"):
            require(self.active, "unavailable")
            require(self.host.is_active_row(self), "stale")
            if method == "notifications.post":
                require(
                    isinstance(key, dict)
                    and all(
                        isinstance(key.get(k, ""), str) for k in ("summary", "body")
                    )
                    and key.get("summary"),
                    "invalid",
                )
            else:
                require(
                    row["approval"] and self.approval_epoch == row.get("approvalEpoch"),
                    "denied",
                )
            self.seq += 1
            future = asyncio.get_running_loop().create_future()
            self.pending[self.seq] = future
            try:
                self.host.emit(
                    effect=method,
                    owner=self.manifest["id"],
                    generation=row["session"],
                    request=self.seq,
                    approvalEpoch=self.approval_epoch,
                    args=[key, value, extra],
                )
                result = await future
                require(not result.get("error"), result.get("error"))
                return result.get("value")
            finally:
                self.pending.pop(self.seq, None)
        else:
            raise ValueError("invalid")
        if self.active:
            self.host.save()
            if method != "storage.set" and method != "storage.delete":
                self.host.snapshot()
        return True

    async def run(self):
        self.active = True
        try:
            while True:
                # Detect idle exits as well as callback failures.
                try:
                    message, self.approval_epoch = await asyncio.wait_for(
                        self.queue.get(), 0.5
                    )
                except asyncio.TimeoutError:
                    require(self.proc.returncode is None, "Lua worker exited")
                    continue
                self.seq += 1
                serial = self.seq
                await self.send(dict(message, id=serial))
                async with asyncio.timeout(4) as deadline:
                    await self.receive("done", serial, deadline)
        except Exception as exc:
            self.host.failed(self, str(exc) or "Lua callback timed out")

    def stop(self):
        self.active = False
        if self.task and self.task != asyncio.current_task():
            self.task.cancel()
        if self.proc:
            try:
                os.killpg(self.proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
