#!/usr/bin/env python3
"""
On-demand ComfyUI server lifecycle manager (stdlib only).

Starts a local ComfyUI instance only when generation or --check actually needs it,
and reliably shuts it down when the context exits (including on errors or Ctrl+C).
If a ComfyUI server is already listening at server_url, it is reused without being
stopped on exit so user-managed sessions are left untouched.
"""
from __future__ import annotations

import atexit
import json
import os
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent.parent
DEFAULT_LOG_PATH = ROOT_DIR / ".qa_logs" / "comfyui_ondemand.log"
DEFAULT_MAIN_PY = Path.home() / "Documents" / "comfy" / "ComfyUI" / "main.py"
LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1"}


def is_server_ready(server_url: str, timeout: float = 2.0) -> bool:
    """Return True if GET /system_stats returns HTTP 200."""
    url = f"{server_url.rstrip('/')}/system_stats"
    try:
        req = urllib.request.Request(url, method="GET")
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return 200 <= resp.status < 300
    except Exception:
        return False


def load_lifecycle_settings(config_path: Path | None = None) -> dict[str, Any]:
    """Read optional lifecycle settings safely from tools/comfyui/config.json."""
    cfg_file = config_path or (ROOT_DIR / "tools" / "comfyui" / "config.json")
    data: dict[str, Any] = {}
    if cfg_file.is_file():
        try:
            loaded = json.loads(cfg_file.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                data = loaded
        except Exception:
            data = {}
    raw_launch = data.get("launch_args")
    launch_args = [str(a) for a in raw_launch] if isinstance(raw_launch, list) else ["--fp16-vae"]
    return {
        "comfy_main_py": str(data.get("comfy_main_py", "")).strip(),
        "launch_args": launch_args,
        "startup_timeout_secs": float(data.get("startup_timeout_secs", 120.0)),
    }


def resolve_comfy_main_py(explicit: str | Path | None = None, config_value: str | None = None) -> Path:
    """Resolve ComfyUI/main.py: explicit -> COMFYUI_MAIN_PY -> config.json -> default."""
    if explicit:
        return Path(explicit).expanduser()
    env_val = os.environ.get("COMFYUI_MAIN_PY", "").strip()
    if env_val:
        return Path(env_val).expanduser()
    if config_value and str(config_value).strip():
        return Path(str(config_value).strip()).expanduser()
    return DEFAULT_MAIN_PY


def _parse_local_endpoint(server_url: str) -> tuple[str, int]:
    parsed = urllib.parse.urlparse(server_url)
    host = parsed.hostname or "127.0.0.1"
    port = parsed.port or (443 if parsed.scheme == "https" else 8188)
    if host not in LOCAL_HOSTS:
        raise RuntimeError(
            f"Refusing to auto-start non-local ComfyUI URL '{server_url}'. "
            "Pass --no-autostart for remote servers."
        )
    return host, port


def _tail_log(log_path: Path, lines: int = 25) -> str:
    if not log_path.is_file():
        return "(no log file)"
    try:
        content = log_path.read_text(encoding="utf-8", errors="replace").splitlines()
        return "\n".join(content[-lines:])
    except Exception as exc:
        return f"(failed to read log: {exc})"


class OnDemandComfyUI:
    """Context manager that launches ComfyUI only when needed and closes it on exit."""

    def __init__(
        self,
        server_url: str,
        comfy_main_py: str | Path | None = None,
        config_main_py: str | None = None,
        python_exe: str | None = None,
        launch_args: list[str] | None = None,
        startup_timeout_secs: float = 120.0,
        auto_start: bool = True,
        keep_alive: bool = False,
        log_path: Path | None = None,
    ) -> None:
        self.server_url = server_url.rstrip("/")
        self.comfy_main_py = resolve_comfy_main_py(comfy_main_py, config_main_py)
        self.python_exe = python_exe or sys.executable
        self.launch_args = list(launch_args) if launch_args is not None else ["--fp16-vae"]
        self.startup_timeout_secs = float(startup_timeout_secs)
        self.auto_start = bool(auto_start)
        self.keep_alive = bool(keep_alive)
        self.log_path = log_path or DEFAULT_LOG_PATH

        self._proc: subprocess.Popen[bytes] | None = None
        self._log_handle: Any = None
        self._started_by_us: bool = False
        self._stopped: bool = False

    @property
    def started_by_us(self) -> bool:
        return self._started_by_us

    def __enter__(self) -> "OnDemandComfyUI":
        if is_server_ready(self.server_url):
            print(f"[COMFY] Using already-running ComfyUI at {self.server_url}", flush=True)
            self._started_by_us = False
            return self

        if not self.auto_start:
            raise RuntimeError(
                f"ComfyUI is not running at {self.server_url} and --no-autostart was specified."
            )

        host, port = _parse_local_endpoint(self.server_url)
        if not self.comfy_main_py.is_file():
            raise RuntimeError(
                f"ComfyUI main.py not found at '{self.comfy_main_py}'. "
                "Set COMFYUI_MAIN_PY or pass --comfy-main <path>."
            )

        self.log_path.parent.mkdir(parents=True, exist_ok=True)
        self._log_handle = self.log_path.open("wb")

        env = os.environ.copy()
        if sys.platform == "win32":
            git_cmd = r"C:\Program Files\Git\cmd"
            if Path(git_cmd).is_dir() and git_cmd.lower() not in env.get("PATH", "").lower():
                env["PATH"] = f"{git_cmd};{env.get('PATH', '')}"

        cmd = [
            self.python_exe,
            str(self.comfy_main_py),
            "--listen",
            host,
            "--port",
            str(port),
            *self.launch_args,
        ]
        popen_kwargs: dict[str, Any] = {
            "cwd": str(self.comfy_main_py.parent),
            "stdout": self._log_handle,
            "stderr": subprocess.STDOUT,
            "stdin": subprocess.DEVNULL,
            "env": env,
        }
        if sys.platform == "win32":
            popen_kwargs["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP

        print(f"[COMFY] Starting ComfyUI on demand at {self.server_url} ...", flush=True)
        self._proc = subprocess.Popen(cmd, **popen_kwargs)
        self._started_by_us = True
        self._stopped = False
        atexit.register(self.stop)

        deadline = time.monotonic() + self.startup_timeout_secs
        while time.monotonic() < deadline:
            if self._proc.poll() is not None:
                code = self._proc.returncode
                tail = _tail_log(self.log_path)
                self.stop()
                raise RuntimeError(
                    f"ComfyUI exited early with code {code} before becoming ready.\n"
                    f"Log ({self.log_path}):\n{tail}"
                )
            if is_server_ready(self.server_url, timeout=1.5):
                print(
                    f"[COMFY] ComfyUI ready (PID {self._proc.pid}) — log: {self.log_path}",
                    flush=True,
                )
                return self
            time.sleep(1.0)

        tail = _tail_log(self.log_path)
        self.stop()
        raise TimeoutError(
            f"ComfyUI did not become ready at {self.server_url} within "
            f"{self.startup_timeout_secs:.0f}s.\nLog ({self.log_path}):\n{tail}"
        )

    def __exit__(self, exc_type: Any, exc: Any, tb: Any) -> None:
        if self.keep_alive and self._started_by_us and self._proc is not None:
            print(
                f"[COMFY] --keep-alive set: leaving ComfyUI running (PID {self._proc.pid})",
                flush=True,
            )
            self._close_log()
            try:
                atexit.unregister(self.stop)
            except Exception:
                pass
            return
        self.stop()

    def stop(self) -> None:
        if self._stopped:
            return
        self._stopped = True
        try:
            atexit.unregister(self.stop)
        except Exception:
            pass

        if self._started_by_us and self._proc is not None:
            pid = self._proc.pid
            try:
                if self._proc.poll() is None:
                    self._proc.terminate()
                    try:
                        self._proc.wait(timeout=8.0)
                    except subprocess.TimeoutExpired:
                        pass
                if sys.platform == "win32":
                    # Ensure any child worker processes spawned by ComfyUI are cleaned up too.
                    subprocess.run(
                        ["taskkill", "/F", "/T", "/PID", str(pid)],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        check=False,
                    )
                elif self._proc.poll() is None:
                    self._proc.kill()
                    self._proc.wait(timeout=5.0)
            except Exception:
                pass

            # Briefly wait for the socket to release so subsequent runs see a clean port.
            wait_deadline = time.monotonic() + 5.0
            while time.monotonic() < wait_deadline and is_server_ready(self.server_url, timeout=0.5):
                time.sleep(0.25)

            print(f"[COMFY] Shut down on-demand ComfyUI (PID {pid})", flush=True)

        self._close_log()

    def _close_log(self) -> None:
        if self._log_handle is not None:
            try:
                self._log_handle.close()
            except Exception:
                pass
            self._log_handle = None
