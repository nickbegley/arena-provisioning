# Repo 1: `arena-orchestrator` (monorepo)

```text
arena-orchestrator/
├─ README.md
├─ pyproject.toml
├─ .gitignore
├─ LICENSE
├─ deploy/
│  ├─ compose.yaml
│  └─ env.example
├─ docker/
│  ├─ orchestrator.Dockerfile
│  └─ agent.Dockerfile
├─ scripts/
│  ├─ dev_run_orchestrator.sh
│  ├─ dev_run_agent.sh
│  └─ gen_example_artifacts.sh
├─ orchestrator/
│  ├─ __init__.py
│  ├─ main.py
│  ├─ config.py
│  ├─ models.py           # pydantic models for Jobs, Gates, Artifacts
│  ├─ storage.py          # filesystem/object-store abstraction
│  ├─ registry_client.py  # talks to registry service (local lib for MVP)
│  ├─ routers/
│  │  ├─ jobs.py          # /queue/submit, /queue/{id}, /artifacts
│  │  ├─ gates.py         # /gates/request, /gates/{id}/approve
│  │  └─ devices.py       # /devices, /devices/{id}
│  ├─ db/
│  │  ├─ __init__.py
│  │  └─ sqlite.py        # very small sqlite wrapper (MVP)
│  ├─ queue/
│  │  ├─ __init__.py
│  │  └─ local_queue.py   # in-process queue for MVP
│  └─ templates/
│     ├─ base.html
│     ├─ index.html       # minimal HTMX dashboard
│     └─ job_detail.html
├─ runner/
│  ├─ __init__.py
│  ├─ pipeline.py         # orchestrates steps based on TestDescriptor
│  ├─ steps/
│  │  ├─ build.py
│  │  ├─ flash.py
│  │  ├─ wait_serial.py
│  │  ├─ capture.py
│  │  └─ analyze.py
│  ├─ schemas/
│  │  ├─ test_descriptor.schema.json
│  │  └─ job_result.schema.json
│  └─ cli.py              # `arena-runner` CLI entrypoint
├─ drivers/
│  ├─ __init__.py
│  ├─ base.py             # plugin protocol/ABC
│  ├─ saleae_stub/
│  │  ├─ __init__.py
│  │  └─ driver.py
│  ├─ rigol_stub/
│  │  ├─ __init__.py
│  │  └─ driver.py
│  ├─ flasher/
│  │  ├─ __init__.py
│  │  └─ openocd.py
│  └─ emu/
│     ├─ __init__.py
│     └─ renode.py
├─ registry/
│  ├─ __init__.py
│  ├─ registry.py         # logical→physical map
│  ├─ locks.py            # file/OS locks
│  ├─ device_map.example.yaml
│  └─ udev/
│     ├─ 99-arena-ids.rules.example
│     └─ README.md
├─ ui/
│  ├─ static/
│  │  ├─ styles.css
│  │  └─ htmx.min.js
│  └─ views.py
├─ agent/
│  ├─ __init__.py
│  ├─ main.py             # LangGraph loop calling orchestrator API
│  ├─ plan.py             # planning/decomposition
│  ├─ actions.py          # build/unit/emu/flash/report calls via HTTP
│  └─ policies.py         # when to ask for gates; stuck detection
├─ specs/
│  ├─ hello_uart.json     # TestDescriptor example
│  └─ uart_loopback_capture.json
├─ examples/
│  ├─ firmware/
│  │  ├─ hello_uart/
│  │  │  ├─ CMakeLists.txt
│  │  │  └─ main.c
│  │  └─ README.md
│  └─ descriptors/
│     └─ README.md
└─ tests/
   ├─ test_descriptor_validation.py
   ├─ test_runner_smoke.py
   └─ test_plugin_contract.py
```

### Key starter files (minimal but runnable)

\`\`

```toml
[project]
name = "arena-orchestrator"
version = "0.1.0"
requires-python = ">=3.11"
dependencies = [
  "fastapi",
  "uvicorn[standard]",
  "pydantic>=2",
  "jinja2",
  "python-multipart",
]

[project.scripts]
arena-runner = "runner.cli:main"
```

\`\`

```python
from fastapi import FastAPI
from fastapi.responses import HTMLResponse
from .routers import jobs, gates, devices
from .templates import jinja_env

app = FastAPI(title="Arena Orchestrator")
app.include_router(jobs.router, prefix="/queue", tags=["queue"])
app.include_router(gates.router, prefix="/gates", tags=["gates"])
app.include_router(devices.router, prefix="/devices", tags=["devices"])

@app.get("/", response_class=HTMLResponse)
def index():
    template = jinja_env.get_template("index.html")
    return template.render()
```

\`\` (sketch)

```python
from fastapi import APIRouter
from pydantic import BaseModel
from uuid import uuid4

router = APIRouter()

class SubmitJob(BaseModel):
    descriptor: dict

class JobStatus(BaseModel):
    id: str
    state: str

_JOBS: dict[str, JobStatus] = {}

@router.post("/submit", response_model=JobStatus)
def submit(job: SubmitJob):
    jid = str(uuid4())
    _JOBS[jid] = JobStatus(id=jid, state="queued")
    # TODO: enqueue to local runner
    return _JOBS[jid]

@router.get("/{jid}", response_model=JobStatus)
def get_status(jid: str):
    return _JOBS.get(jid, JobStatus(id=jid, state="unknown"))
```

\`\` (skeleton)

```python
from pathlib import Path
from .schemas.validate import validate_descriptor  # optional helper

class Pipeline:
    def __init__(self, workdir: Path):
        self.workdir = workdir

    def run(self, descriptor: dict) -> dict:
        # validate
        # execute minimal steps: flash → wait_serial
        # write artifacts into workdir
        return {"result": "PASS", "artifacts": []}
```

\`\` (plugin interface)

```python
from typing import Protocol, Any

class Driver(Protocol):
    name: str
    def prepare(self, **kwargs) -> None: ...
    def run(self, **kwargs) -> Any: ...
    def collect(self, **kwargs) -> dict: ...
    def health(self) -> dict: ...
    def capabilities(self) -> dict: ...
```

\`\`

```python
from ..base import Driver

class SaleaeStub(Driver):
    name = "saleae_stub"
    def __init__(self):
        self._last_capture = None
    def prepare(self, **kwargs):
        return None
    def run(self, channels=(0,), duration_s=0.5, **kwargs):
        # Simulate a capture
        self._last_capture = {
            "channels": list(channels),
            "duration_s": duration_s,
            "samples": [0,1,1,0,0,1],
        }
        return True
    def collect(self, **kwargs):
        return {"capture": self._last_capture}
    def health(self):
        return {"ok": True}
    def capabilities(self):
        return {"digital": True, "analog": False}
```

\`\` (v0.1)

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://arena.dev/schemas/test_descriptor-0.1.json",
  "type": "object",
  "required": ["name", "board", "steps"],
  "properties": {
    "name": {"type": "string"},
    "board": {"type": "string"},
    "env": {"type": "object", "additionalProperties": {"type": "string"}},
    "steps": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["id", "action"],
        "properties": {
          "id": {"type": "string"},
          "action": {"enum": ["build", "flash", "wait_serial", "capture", "analyze"]},
          "params": {"type": "object"}
        }
      }
    }
  }
}
```

\`\`

```yaml
services:
  orchestrator:
    build:
      context: ..
      dockerfile: docker/orchestrator.Dockerfile
    ports: ["8000:8000"]
    environment:
      - ARENA_DB_URL=sqlite:////data/arena.db
    volumes:
      - orchestrator_data:/data
  agent:
    build:
      context: ..
      dockerfile: docker/agent.Dockerfile
    environment:
      - ORCHESTRATOR_URL=http://orchestrator:8000
    depends_on: [orchestrator]
volumes:
  orchestrator_data: {}
```

\`\`

```Dockerfile
FROM python:3.11-slim
WORKDIR /app
COPY pyproject.toml /app/
RUN pip install --no-cache-dir -e .
COPY orchestrator /app/orchestrator
COPY runner /app/runner
COPY drivers /app/drivers
COPY ui /app/ui
CMD ["uvicorn", "orchestrator.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

\`\` (HTTP client loop placeholder)

```python
import time, os, requests
BASE = os.getenv("ORCHESTRATOR_URL", "http://localhost:8000")

def tick():
    # naive polling for MVP; later subscribe to events
    # pull queued jobs, request gates if needed, post results
    pass

if __name__ == "__main__":
    while True:
        tick()
        time.sleep(2)
```

---

# Repo 2: `arena-provisioning`

```text
arena-provisioning/
├─ README.md
├─ .gitignore
├─ ansible/
│  ├─ playbooks/
│  │  └─ arena_pi.yml
│  ├─ inventory/
│  │  └─ hosts.example
│  └─ roles/
│     ├─ base/
│     │  ├─ tasks/main.yml
│     │  └─ files/motd
│     ├─ docker/
│     │  └─ tasks/main.yml
│     ├─ toolchains/
│     │  ├─ tasks/main.yml
│     │  └─ files/
│     │     └─ README.txt
│     └─ udev/
│        ├─ tasks/main.yml
│        └─ files/99-arena-ids.rules
├─ image_factory/
│  ├─ build_pi_image.sh
│  ├─ manifest.example.json
│  └─ hash_image.sh
├─ system_images/
│  ├─ README.md
│  └─ (store .img.xz + .sha256 + manifest.json here)
└─ docs/
   └─ provisioning_checklist.md
```

\`\`

```yaml
- hosts: arena
  become: yes
  roles:
    - base
    - docker
    - toolchains
    - udev
```

\`\` (sketch)

```bash
#!/usr/bin/env bash
set -euo pipefail
# 1) pull base image  2) chroot customize  3) pack + hash  4) write manifest
# (Implement with pi-gen or your preferred base)
```

\`\`

```md
Place released images here:
- arena-pi-YYYYMMDD.img.xz
- arena-pi-YYYYMMDD.img.xz.sha256
- arena-pi-YYYYMMDD.manifest.json
```

---

## Quickstart notes

- Build/start services: `docker compose -f deploy/compose.yaml up --build`
- Open orchestrator at `http://localhost:8000`.
- Submit an example descriptor from `specs/hello_uart.json` via a simple `curl` to `/queue/submit`.
- Extend the runner by adding steps in `runner/steps/` and mapping actions in `pipeline.py`.
- Add real drivers under `drivers/` using the `Driver` Protocol.

## Next steps to make it “click”

1. Wire `jobs.submit` to actually call `Pipeline.run()` and persist `result.json` to `orchestrator/storage.py`.
2. Implement `registry/registry.py` to resolve a single board and guard access with `locks.py`.
3. Replace `local_queue.py` with a background worker (Celery/Arq) if/when needed.
4. Give `agent/` two concrete actions: run emulation-only jobs; request a **gate token** and call `flash` when approved.

```
```
