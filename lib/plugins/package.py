"""Validate a local package without executing its contents."""

import hashlib
import io
import json
import os
import re
import stat
import zipfile
from pathlib import Path

LIMIT = 8 * 1024 * 1024
ID = re.compile(r"[a-z0-9][a-z0-9._-]{0,79}\Z")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def local_id(value):
    return (
        isinstance(value, str)
        and ID.fullmatch(value)
        and value not in {"constructor", "prototype", "__proto__"}
    )


def file_hashes(directory):
    hashes = {}
    for path in directory.rglob("*"):
        require(not path.is_symlink(), f"Staged link: {path.name}")
        if path.is_file():
            require(path.stat().st_size <= LIMIT, f"Staged file grew: {path.name}")
            hashes[str(path.relative_to(directory))] = hashlib.sha256(
                path.read_bytes()
            ).hexdigest()
    return hashes


def object_fields(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"Duplicate manifest field: {key}")
        result[key] = value
    return result


def inspect_package(path, destination):
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NONBLOCK), "rb") as stream:
        require(
            stat.S_ISREG(os.fstat(stream.fileno()).st_mode),
            "Choose a regular package file",
        )
        data = stream.read(LIMIT + 1)
    require(len(data) <= LIMIT, "Package exceeds 8 MiB")
    if Path(path).suffix.lower() == ".zip":
        files = {}
        seen = set()
        size = 0
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            require(len(archive.infolist()) <= 128, "Archive exceeds 128 entries")
            for item in archive.infolist():
                name = item.filename.removesuffix("/")
                require(
                    not any(p in ("", ".", "..") for p in name.split("/"))
                    and "\\" not in name
                    and ":" not in name
                    and len(name) <= 240,
                    f"Invalid archive path: {name}",
                )
                require(name not in seen, f"Duplicate path: {name}")
                seen.add(name)
                kind = stat.S_IFMT(item.external_attr >> 16)
                require(
                    kind in (0, stat.S_IFREG, stat.S_IFDIR), f"Unsupported file: {name}"
                )
                if item.is_dir():
                    continue
                require(item.file_size <= LIMIT - size, f"Expanded size limit: {name}")
                with archive.open(item) as stream:
                    content = stream.read(LIMIT - size + 1)
                size += len(content)
                require(size <= LIMIT, f"Expanded size limit: {name}")
                files[name] = content
    else:
        require(Path(path).suffix.lower() == ".json", "Choose a JSON manifest or ZIP")
        files = {"plugin.json": data}
    require(
        "plugin.json" in files and len(files["plugin.json"]) <= 65536,
        "Missing or oversized plugin.json",
    )
    m = json.loads(files["plugin.json"], object_pairs_hook=object_fields)
    require(isinstance(m, dict) and local_id(m.get("id")), "Invalid plugin.json id")
    require(type(m.get("api")) is int and m["api"] == 1, "Unsupported api version")
    for key in ("name", "version"):
        require(
            isinstance(m.get(key), str) and 0 < len(m[key].strip()) <= 160,
            f"Invalid {key}",
        )
    if "entrypoint" in m:
        require(
            m["entrypoint"] in files and m["entrypoint"].endswith(".lua"),
            "Missing Lua entrypoint",
        )
    require(
        set(m)
        <= {
            "api",
            "id",
            "name",
            "version",
            "entrypoint",
            "rules",
            "commands",
            "settings",
            "views",
        },
        "Unknown manifest field",
    )
    for key in ("rules", "commands", "settings", "views"):
        rows = m.setdefault(key, [])
        require(isinstance(rows, list) and len(rows) <= 64, f"Invalid {key}")
        ids = set()
        for row in rows:
            require(isinstance(row, dict), f"Invalid {key} record")
            if key == "rules":
                require(set(row) == {"match", "decide"}, "Unknown rule field")
                match, decide = row.get("match"), row.get("decide")
                require(
                    isinstance(match, dict) and isinstance(decide, dict) and decide,
                    "Invalid rule",
                )
                for field, value in match.items():
                    ok = (
                        field in ("appKey", "source", "category")
                        and isinstance(value, str)
                        or field == "urgency"
                        and type(value) is int
                        and value in (0, 1, 2)
                        or field == "isMedia"
                        and type(value) is bool
                    )
                    require(ok, f"Invalid match.{field}")
                for field, value in decide.items():
                    require(
                        field in ("banner", "sound")
                        and type(value) is bool
                        or field == "coalesce"
                        and value in ("latest", "stack"),
                        f"Invalid decide.{field}",
                    )
                continue
            allowed = {"id", "label"}
            if key == "views":
                allowed.update(("command", "type", "asset"))
            if key == "settings":
                allowed.update(("type", "default"))
            require(set(row) <= allowed, f"Unknown {key} field")
            ident = row.get("id")
            require(
                local_id(ident) and ident not in ids, f"Invalid or duplicate {key} id"
            )
            ids.add(ident)
            require(
                isinstance(row.get("label"), str) and 0 < len(row["label"]) <= 160,
                f"Missing {key}.{ident}.label",
            )
            if key == "settings":
                require(
                    row.get("type") in ("text", "toggle"), f"Invalid setting {ident}"
                )
                default = "" if row["type"] == "text" else False
                require(
                    type(row.setdefault("default", default)) is type(default),
                    f"Invalid default for {ident}",
                )
            if key == "views":
                require(
                    row.get("type") in ("card", "button", "panel", "settings"),
                    f"Invalid view {ident}",
                )
                require(
                    "asset" not in row or row["asset"] in files,
                    f"Missing asset for {ident}",
                )
                require(
                    "command" not in row
                    or any(c["id"] == row["command"] for c in m["commands"]),
                    f"Unknown command for {ident}",
                )
    require(not m["commands"] or "entrypoint" in m, "Commands require a Lua entrypoint")
    for name, content in files.items():
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
    return m, hashlib.sha256(data).hexdigest()
