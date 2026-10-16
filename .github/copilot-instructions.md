# GitHub Copilot Instructions — PulseChat

You are working as an AI software engineering agent inside VS Code on **PulseChat**.

PulseChat is being developed through controlled, incremental phases. Reliability, test coverage, and adherence to established specifications take absolute priority over premature complexity.

---

## 1. Mandatory Reading Before Any Substantial Change

Before writing or editing code, you MUST inspect and reference:
1. [`AGENTS.md`](file:///d:/poc/infologia_Tech/PulseChat/AGENTS.md) — Authoritative repository-wide rules and constraints.
2. [`docs/specifications/master-spec/MASTER_SPEC.md`](file:///d:/poc/infologia_Tech/PulseChat/docs/specifications/master-spec/MASTER_SPEC.md) — Authoritative product and technical specification.
3. [`docs/handoff/PROJECT_HANDOFF.md`](file:///d:/poc/infologia_Tech/PulseChat/docs/handoff/PROJECT_HANDOFF.md) — System architecture, directory layout, and technology stack.
4. [`docs/handoff/IMPLEMENTATION_STATUS.md`](file:///d:/poc/infologia_Tech/PulseChat/docs/handoff/IMPLEMENTATION_STATUS.md) — Phase-by-phase implementation and verification status.
5. [`docs/handoff/KNOWN_ISSUES.md`](file:///d:/poc/infologia_Tech/PulseChat/docs/handoff/KNOWN_ISSUES.md) — Known bugs, emulator gotchas, and diagnostic pathways.
6. [`docs/handoff/DEVELOPMENT_SETUP.md`](file:///d:/poc/infologia_Tech/PulseChat/docs/handoff/DEVELOPMENT_SETUP.md) — Verified local paths, startup commands, and test scripts.
7. The specific Phase Prompt for your current task in [`docs/prompts/phases/`](file:///d:/poc/infologia_Tech/PulseChat/docs/prompts/phases/).

---

## 2. Required Copilot Agent Behaviors & Rules

1. **Inspect Actual Code First:** Always inspect existing implementation files, models, and tests before proposing changes. Never assume previous chat summaries accurately reflect the current state.
2. **Check Git State:** Establish the current branch, uncommitted working tree changes, and latest commits (`git status`, `git log -n 5`) before modifying files.
3. **Preserve Architecture & Product Constraints:**
   - **Modular Monolith Only:** Do not introduce microservices, Kafka, Kubernetes, or Redis.
   - **SQL Server is Authoritative:** Local Drift/SQLite persistence is a client cache, never the primary source of truth.
   - **No FastAPI Media Relay:** WebRTC media streams must flow peer-to-peer (or through STUN/TURN), never through FastAPI.
   - **144-Character Message Limit:** Strictly validated at API and database layers.
   - **Deactivated Accounts:** Soft-deactivate (`is_active = False`) and mask display name as "Fellow User". Never cascade-delete historical messages or conversations.
4. **Make Focused, Reviewable Changes:** Do not refactor unrelated files or make sweeping changes outside your immediate task scope.
5. **Never Invent APIs or Schemas:** All database schemas, endpoint paths, and model attributes must conform to `MASTER_SPEC.md` and approved Alembic migrations.
6. **Zero Secrets in Code:** Never hardcode credentials, OTPs, JWT secrets, or API keys. Never commit `.env` files.
7. **Migrations for All Schema Changes:** Any change to database models requires a new Alembic migration in `backend/alembic/versions/`. Test both `upgrade` and clean databases.
8. **Add & Update Tests:** Any behavior change must be accompanied by corresponding Pytest or Flutter unit/widget tests.
9. **Cumulative Quality Checks:** After modifying code, run:
   - Backend: `pytest -v`, `ruff check .`, `ruff format --check .`
   - Frontend: `flutter test`, `flutter analyze`, `dart format --set-exit-if-changed .`
10. **Report Issues Honestly:** Never mark a feature complete if tests fail, errors exist, or verification is incomplete. A successful build is not proof that a feature works.
11. **No Destructive Commands:** Never delete tables, wipe databases, or reset Git branches without explicit user instruction.
12. **Git Safety:** Do not commit, push, merge, tag, or rebase shared Git history unless explicitly requested by the user.
13. **Update Documentation:** Whenever implementation status changes, update the corresponding phase report in `docs/phases/` and `docs/handoff/IMPLEMENTATION_STATUS.md`.
14. **Follow the Established 14-Step Lifecycle:**
    $$\text{PLAN} \rightarrow \text{IMPLEMENT} \rightarrow \text{LOCAL RUN} \rightarrow \text{TEST} \rightarrow \text{STATIC ANALYSIS} \rightarrow \text{FORMAT} \rightarrow \text{BUILD} \rightarrow \text{INTEGRATION} \rightarrow \text{REGRESSION} \rightarrow \text{CI} \rightarrow \text{DOCUMENT} \rightarrow \text{GIT COMMIT} \rightarrow \text{TAG} \rightarrow \text{KNOWN-GOOD STATE}$$
