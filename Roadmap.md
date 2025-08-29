# Embedded Test Arena Development Roadmap

## Phase 0 Preparation (½ day)

1. **Select core tooling**
   \* Python ≥ 3.11, Poetry for packaging, pre‑commit, and conventional‑commit messages.
   \* FastAPI (+ Uvicorn) for the orchestrator API and dashboard back‑end; React/Vite or plain HTMX for the front‑end (simpler than Flask templating).
   \* Poetry `extras = ["saleae", "rigol", "nxp"]` lets users install only the drivers they need.

2. **Create two repos**
   \* `embedded-test-arena/` (application code – the tree you sketched).
   \* `provisioning_repo/` (binary artefacts: Pi images, toolchains, installers).

3. **Stand‑up a private Git server or GitHub org**; enable branch protection + PR reviews.

---

## Phase 1 Repository Bootstrap (1 day)

1. `git init embedded-test-arena && cd` → drop in the directory tree you wrote.
2. Add a **Poetry** `pyproject.toml`, `requirements.txt` is generated automatically.
3. Write *minimal* `README.md` with: purpose, high‑level architecture diagram, quick‑start.
4. Set up pre‑commit hooks: black, isort, flake8, mypy.

**Deliverable:** Lint‑clean repo that imports and starts (`main.py` prints “Hello Arena”).

---

## Phase 2 System‑Image Factory (1–2 days)

1. On a fresh Pi:
   \* Flash Raspberry Pi OS Lite 64‑bit; run `raspi-config` (SSH, locale, GPU=16 MB).
   \* Install core packages (`git`, `python3-venv`, `poetry`, `screen`, `udev`).
2. Capture the image with the **Image Creation** procedure you documented.
3. Drop the `.img.xz`, hash, and manifest into `/provisioning_repo/system_images/`.
4. Script the whole thing with Ansible (local connection) so you can re‑roll images unattended.

**Deliverable:** `pi4_image_v1.0.img.xz` and an Ansible playbook that regenerates it.

---

## Phase 3 Tool‑Installer Skeletons (½ day)

1. For each directory in `tools/*/install.sh` write a stub that:
   \* Installs prerequisites (e.g., `apt install libusb-1.0-0`).
   \* Downloads binaries from `provisioning_repo/tools/<tool>/`.
   \* Creates `/usr/local/bin/<tool>` wrapper or udev rules.
2. `verify.py` just prints “✅ <tool> detected/working”.  (Real checks come later.)

**Deliverable:** Running `bash tools/saleae/install.sh --dry-run` on the Pi succeeds.

---

## Phase 4 Device Registry & udev Rules (1 day)

1. Define a YAML schema `configs/boards.yaml` and `configs/tools.yaml` with *logical\_id*, *usb\_vid/pid*, *serial*, *interface*, *driver* fields.
2. Write `utils/device_registry.py` that:
   \* Loads YAML, walks `/dev/serial/by-id`, `/sys/bus/usb/devices`, etc.
   \* Returns a stable mapping `{logical_id: physical_path}`.
3. Add `udev` rule templates into `system/udev/` and install them in Phase 2’s image.

**Deliverable:** `python -m orchestrator.utils.device_registry list` prints consistent IDs after re‑plugging devices.

---

## Phase 5 Core Orchestrator Service (2 days)

1. **API Layer (FastAPI)**

   * `/queue/submit`, `/queue/status`, `/devices`, `/logs`, `/metrics`.
2. **Job Queue** – simple SQLite + BackgroundTask runner for now.
3. CLI: `orchestratorctl enqueue tests/uart_loopback.yaml`.
4. Unit‑test with pytest + pytest‑asyncio.

**Deliverable:** Submitting a dummy test shows up in `GET /queue` and moves to “done”.

---

## Phase 6 Dashboard MVP (1 day)

1. Add a *very* thin front‑end: Tailwind + HTMX → calls the API and renders:
   \* Device online/offline (ping every 5 s).
   \* Job queue list with status badges.
2. Use Redis pub/sub or server‑sent events for real‑time updates (simplest with Uvicorn).

**Deliverable:** Open `/` in a browser and watch jobs complete live.

---

## Phase 7 Test‑Runner & Descriptor Schema (2 days)

1. **Schema**: create `schemas/test_descriptor.schema.json`; enforce with `jsonschema` or Pydantic.
2. **Runner** (`utils/test_runner.py`) pipeline:
   \* `prepare` → `flash` → `wait_serial` → `trigger_tool` → `analysis` → `report`.
   \* Each step is a Python `@plugin` (entry‑points) so new tools integrate cleanly.
3. Store raw logs in `logs/<timestamp>/<job_id>/`; summarised results into SQLite for the dashboard.

**Deliverable:** Running the provided `UART Loopback Test` toggles pins and stores a pass/fail JSON.

---

## Phase 8 Driver Integrations (3 days)

1. **Saleae**: use Saleae Python API; create `saleae_driver.py` plugin.
2. **Rigol**: PyVISA or python‑scpi.  Auto‑detect USBTMC vs LAN.
3. **NXP K64F**:
   \* Flash with pyOCD or NXP’s `blhost`.
   \* Serial via `/dev/serial/by-id/...`.

Write realistic `verify.py` scripts (e.g., Saleae captures a 1 kHz square wave from Pi GPIO).

**Deliverable:** `pytest tests/test_suites/` executes against real hardware and passes.

---

## Phase 9 Continuous Integration Pipeline (1 day)

1. **GitHub Actions** (or GitLab CI):
   \* Matrix‑build orchestrator on Linux/arm and x86 (typing + unit tests).
   \* Pack nightly Docker image: `arena-orchestrator:nightly`.
2. On‑prem Pi runner: listens for tag `on_pi_tests` → flashes image, runs smoke suite.

**Deliverable:** A PR must pass CI before merge; merging to `main` triggers hardware smoke.

---

## Phase 10 System‑Image Auto‑Publish (1 day)

1. Add a workflow `ci/build_pi_image.yml`:
   \* Boot a QEMU‑aarch64 Docker container, run the Ansible playbook (Phase 2).
   \* Upload compressed image + manifest as a GitHub Release artifact.
2. `arenactl upgrade-image v1.2` uses rsync to pull the newest image from `provisioning_repo`.

**Deliverable:** Tagging `image-v1.2` creates a ready‑to‑flash `.img.xz` automatically.

---

## Phase 11 LLM Agent (2 days)

1. Minimal agent in `agents/summarize_logs.py`:
   \* Loads OpenAI key from `env.json`; prompts GPT‑4o with last 1 kB of serial/output.
   \* Returns a markdown summary stored with the logs.
2. Add a “Request AI summary” button in the dashboard.
3. **Guardrails**: prompt includes *“You may only answer in this JSON schema {title,summary}”.*
4. Write unit tests with `pytest‑vcr` to record responses and keep CI deterministic.

**Deliverable:** Clicking the button produces a short bullet‑list of failure causes.

---

## Phase 12 Back‑Ups & Verification Tasks (½ day)

1. Nightly cron on NAS:
   \* `rsync -a logs/ /backups/arena_logs/$(date +%F)`
   \* `borg create … --exclude-caches` for both repos.
2. Add dashboard banner if Pi hash ≠ manifest hash (prevent drift).

---

## Phase 13 Acceptance & Hardening (ongoing, but 3 days for v1.0)

* **Stress‑test** USB bandwidth: simultaneous Saleae + PyOCD trace.
* Inject failures (SIGKILL `test_runner`, pull USB cable) – make sure the job aborts gracefully.
* Write “How to recover a bricked board” runbook in `docs/`.
* Tag `v1.0`, create a changelog, and circulate for user feedback.

---

### At this point you have the full **Alpha MVP** you outlined.

---

## Beyond MVP (road‑mapped but not critical path)

| Feature                                                | When to start                    | Notes                                               |
| ------------------------------------------------------ | -------------------------------- | --------------------------------------------------- |
| **Renode / QEMU emulation layer**                      | After Phase 7                    | Enables offline CI; stub test‑runner steps.         |
| **Multi‑board power control (PoE hats or USB relays)** | After Phase 8                    | Add “power‑cycle” step for flaky boards.            |
| **GitOps sync (Ansible Pull or NixOS)**                | Post‑image factory               | Replace ad‑hoc scripts with declarative config.     |
| **Delta image updates / overlay FS**                   | When image size slows iterations | Speeds minor patches; requires boot‑loader tweaks.  |
| **Agentic test‑case generation**                       | Once guardrails proven           | Feed failing logs back to GPT to propose new tests. |

---

### Time & Effort Snapshot (single engineer)

| Phase | Effort  | Cumulative |
| ----- | ------- | ---------- |
| 0–3   | 4 days  | 4          |
| 4–7   | 6 days  | 10         |
| 8     | 3 days  | 13         |
| 9–12  | 3½ days | 16½        |
| 13    | 3 days  | 19½        |

A focused three‑week sprint yields a usable platform; subsequent iterations add depth.

---

### Final Advice

* **Automate everything early.**  The Pi may be “just a build box,” but its configuration drifts fastest.
* **Keep artefacts immutable.**  Every test should record the *exact* image + commit hash it ran under.
* **Surface failures quickly.**  A red job in the dashboard that links straight to logs keeps trust high.
* **Iterate in thin slices.**  Resist bolting on more hardware until the orchestrator handles one board flawlessly.

