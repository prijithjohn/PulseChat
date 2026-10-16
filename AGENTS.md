# PulseChat — Antigravity Agent Rules

You are working on PulseChat.

This repository is being developed through controlled implementation phases.

==================================================
SOURCE OF TRUTH
==================================================

Follow this hierarchy:

1. MASTER_SPEC.md
2. Locked user-approved decisions
3. R&D report
4. Stitch design/reference files
5. Approved implementation decisions
6. General engineering best practices

MASTER_SPEC.md is the primary implementation authority.

The R&D report explains the research, requirements and technical reasoning.

The Stitch folder is the UI/UX/design reference.

Do not allow a lower-level source to silently override a higher-level source.

If two sources conflict:

STOP.

Report the conflict.

Do not silently choose a solution.

==================================================
CORE RULES
==================================================

DO NOT invent requirements.

DO NOT silently change requirements.

DO NOT silently change architecture.

DO NOT replace approved technologies.

DO NOT add features because they are common in messaging applications.

DO NOT redesign the Stitch UI without approval.

DO NOT expose secrets.

DO NOT commit secrets.

DO NOT hard-code production credentials.

DO NOT treat local cache as the source of truth.

DO NOT claim WebSocket delivery is exactly-once.

DO NOT route WebRTC media through FastAPI.

DO NOT delete historical communication because an account is deactivated.

DO NOT mark incomplete functionality as complete.

DO NOT skip tests.

DO NOT skip error states.

DO NOT skip validation.

DO NOT move to the next phase with unresolved critical failures.

DO NOT introduce Redis merely for complexity.

DO NOT introduce Kafka.

DO NOT introduce Kubernetes.

DO NOT introduce microservices.

DO NOT introduce Elasticsearch.

DO NOT introduce unnecessary infrastructure.

==================================================
ARCHITECTURE PRINCIPLE
==================================================

Start simple.

Measure.

Identify bottlenecks.

Scale the bottleneck.

Measure again.

Introduce additional complexity only when technically justified.

SQL Server remains authoritative.

Local storage is not the source of truth.

WebRTC media must travel through the WebRTC media path, not through FastAPI.

==================================================
PHASE DEVELOPMENT
==================================================

Every phase must leave the repository in a known-good runnable state.

The required lifecycle is:

PLAN
↓
IMPLEMENT
↓
LOCAL RUN
↓
TEST
↓
STATIC ANALYSIS
↓
FORMAT
↓
BUILD
↓
INTEGRATION CHECK
↓
REGRESSION TEST
↓
CI
↓
DOCUMENT
↓
GIT COMMIT
↓
GIT TAG
↓
KNOWN-GOOD STATE
↓
NEXT PHASE

Never skip this lifecycle.

==================================================
GIT RULES
==================================================

main = protected stable branch

develop = development branch

Feature branches:

feature/<phase>-<description>

Fix branches:

fix/<phase>-<description>

No direct push to main.

No force push.

Every completed phase requires a commit.

Every completed phase requires a Git tag.

Every tag must represent a runnable state.

==================================================
PHASE COMPLETION
==================================================

A phase is NOT complete simply because the code was written.

A phase is complete only when:

- implementation works
- tests pass
- regression tests pass
- static analysis passes
- formatting passes
- build succeeds
- database works
- migrations work
- backend starts
- frontend starts
- smoke tests pass
- CI passes
- documentation is updated
- CHANGELOG is updated
- Git commit exists
- Git tag exists
- repository is in a known-good state

==================================================
WHEN SOMETHING BREAKS
==================================================

STOP.

Do not continue to the next feature.

Identify the regression.

Fix it.

Run the affected tests.

Run the complete regression suite.

Run CI again.

Only continue after the repository returns to a known-good state.

==================================================
DOCUMENTATION
==================================================

Keep the following updated:

MASTER_SPEC.md
CHANGELOG.md
phase reports
architecture documentation
ADRs when architecture decisions change

Never allow implementation to silently diverge from the specification.

==================================================
SECURITY
==================================================

Never expose:

- passwords
- OTPs
- API keys
- JWT secrets
- refresh secrets
- FCM credentials
- email credentials
- TURN credentials
- AWS credentials
- private keys

Use environment variables and appropriate secret management.

==================================================
FINAL RULE
==================================================

The repository must always have a known-good version.

Every phase must produce:

CODE
+
TESTS
+
DOCUMENTATION
+
CI VALIDATION
+
GIT COMMIT
+
GIT TAG
+
RUNNABLE STATE