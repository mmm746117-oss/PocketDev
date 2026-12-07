---
name: pocketdev-ux-evaluator
description: Evaluate and improve PocketDev usability, accessibility, performance, reliability and adoption at major milestones. Use for release UX reviews, first-run and IDE workflow audits, competitor research, mobile UI regression, redacted feedback, or triaging usability reports.
---

# PocketDev UX evaluation

1. Read the latest section of `UX_EVALUATION.md`, `COMPLETION_MATRIX.md` and the relevant repository instructions. Choose the workflows changed since the last milestone and adjacent high-risk workflows. Preserve the reduced-CI policy and use one agent.
2. Select affected personas, configurations and fixture data using [evaluation protocol](references/evaluation-protocol.md). Record revision, build, OS/device, input method, assistive settings, connectivity and starting state. Label source inspections, simulated persona walkthroughs, executed automation and consented human feedback separately. A simulator result qualifies that simulator only.
3. Use the actual app build on the available iOS simulator or device. Follow the repo's `UXTests/README.md` for executable flows. Capture accessibility and screenshot evidence on synthetic projects. If a required platform, runtime or account is unavailable, record the unmet prerequisite, its effect and any substitute evidence. Use `blocked` or `not run`; leave measured fields blank.
4. Compare products at the workflow level. Read dated vendor docs, test directly where feasible and use linked public reports as anecdotal evidence. Distinguish published design, observed behavior and complaints. Translate useful patterns into touch-first PocketDev changes using original UI and wording.
5. Record completion, actions, elapsed time, navigation errors, unaided discovery, and recovery. Rank observed problems by severity, frequency, and affected personas. Mark frequency unknown until observed. Fix the highest-impact actionable issues through the normal entry points. Preserve authentication, upload, destructive-operation, and privacy boundaries.
6. Re-run the same tasks on the same configuration where possible. Record before/after data, test artifacts, uncertainty and regressions. Profile only with representative builds and real hardware for device claims. Read [performance and tools](references/performance-and-tools.md) when selecting a benchmark.
7. Update `UX_EVALUATION.md` and the completion matrix with results, remaining gaps and the next prioritized issue. Use the [study and beta forms](references/study-and-beta.md) in human tests. Keep feedback optional and local until the user explicitly initiates export. Avoid collecting source, file paths, credentials, logs, identifiers or project content.
8. Resume the existing completion roadmap after the milestone evaluation. Trigger UI automation on coherent batches and reuse available free tooling. Never require a paid service or install a second tool with the same job.
