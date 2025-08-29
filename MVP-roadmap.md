# MVP roadmap (3 tight sprints)

Each sprint ends with a *demonstrable*, “no excuses” artifact. This collapses your phase plan into vertical slices that prove end-to-end value earlier.

**Sprint 1 – Single-board E2E without instruments (5–7 days)**

* Provision one image (manual is fine) + manifest.
* Device registry (IDs + locks) for one board.
* Runner executes: `build (local or provided .hex) → flash → wait_serial → pass/fail`.
* Orchestrator: `/queue/submit`, `/queue/status`, minimal dashboard list.
* Exit criteria: From the UI, enqueue a **UART “Hello”** job; it flashes, reads serial, and marks PASS; logs and artifacts downloadable. (This condenses your Phases 2, 4, 5, 6 just enough to be real.) &#x20;

**Sprint 2 – Add one instrument + schema (5 days)**

* Lock in **Test Descriptor Schema v0.1** (jsonschema + examples).
* Add **one** driver (Saleae *or* Rigol) and one real test (`uart_loopback_capture`).
* Artifacts: raw capture saved; `analysis` step outputs structured JSON.
* CI: lint + unit tests; container build for orchestrator.
* Exit criteria: A descriptor triggers instrument capture, analysis returns PASS/FAIL, and the dashboard shows result + link to the capture. (Maps to your Phases 7, 8, 9 in a single slice.) &#x20;

**Sprint 3 – Safety gates + basic agent assist (5 days)**

* Add **human gates** for flashing/PR; runner enforces a “privileged” flag.
* Add Renode/QEMU **emulation step** for at least one sample firmware path.
* Add **LLM log-summary** button (not auto-edit yet); store summaries in artifacts.
* Exit criteria: A failing job shows a 5-line LLM summary; agent can run *emulation* stage before flashing and requires approval to flash. (Aligns with your agent loop and stuck logic.) &#x20;

**Cutlines if time bites**

* Emulation before instruments? Acceptable.
* Skip dashboard polish; keep it HTMX list + detail.
* Only one board + one instrument until v0.2.

