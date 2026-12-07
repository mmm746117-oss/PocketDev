# PocketDev security model

## Scope and protected data

Workspace files and unsaved edits, provider credentials, session tokens, local transcripts, terminal output, build artifacts, and account identity have separate lifecycles. Repository content, AI responses, network replies, logs and build artifacts are untrusted inputs. Project files can contain secrets under ordinary names. An extension or filename allowlist reduces exposure and cannot classify arbitrary source content.

| Boundary | Control | Remaining risk |
|---|---|---|
| Project open → execution | Restricted Mode is the default for each open workspace. It gates direct Run, terminal operations, preview, project tasks and agent actions. Workspace trust does not authorize uploads or cost by itself. | Embedded runtimes share the app sandbox. Returning to Restricted Mode blocks new runs and does not terminate already-running side effects. Host and child-process isolation need separate qualification. |
| Project → AI provider or external host | Restricted Mode suppresses chat attachments and prior context, rejects new automatic source sends, and requires explicit review in trusted mode. Provider/worker clients use ephemeral sessions with TLS validation and reject redirects. User-authored plain chat and explicit Git networking remain available. | Secret-content classification, connected host credentials, and malicious code already executing inside the app are outside this control. |
| AI proposal → editor or disk | Exact UTF-8 snapshots, selected destinations, syntax-only preflight and per-file atomic application. Ordinary batch failures use best-effort rollback. | Multi-file writes are not crash-atomic. Existing path preflight does not prove immunity to concurrent filesystem replacement. |
| Credentials → storage and UI | Provider keys are session-only by default. Optional Keychain saving uses device-only availability. GitHub and trusted-run credentials remain session scoped. Structured redacted diagnostics are the default export. | Credential inventory, remote session revocation, platform privacy review and screen-capture handling remain open. |
| GitHub → downloaded artifact | Server metadata, bounded download, digest verification and archive signature checks. The user controls export. | General archive extraction and ZIP import need independent path, expansion, and symlink tests before implementation. |

## Verified source findings addressed in this batch

- Reviewed AI replacements could pass the size and snapshot check with invalid Python or malformed JSON. The approved apply path now checks Python syntax with the CPython compiler when bundled, JSON with Foundation, and CommonJS with JavaScriptCore. Syntax failure leaves the selected edit unapplied. Actual semantics still need tests.
- Earlier folder-context creation placed the folder in an editable text prefix. The immutable parent from the latest baseline is preserved. This batch adds case-only collision rejection at the filesystem boundary.
- Opening a project did not establish a separate execution boundary. Restricted Mode gates project execution, automatic project attachments, and Actions dispatch through the workspace. The user needs a separate decision to invoke external actions.

Internal source review used [OWASP MASVS](https://mas.owasp.org/MASVS/) as a reference. Pending work includes end-to-end device verification, runtime/network isolation, TOCTOU-resistant file operations, rollback journaling, credential lifecycle and supply chain inventory. Report security issues privately to the repository owner and omit real credentials from reports.


### Codex host client trust boundary
The candidate requires a user-selected private wss endpoint with system TLS validation, no URL credentials/query, no redirects, ephemeral transport and separate session-only capability token; no ChatGPT token is accepted as an authentication mechanism by the client. It trusts the user-selected host's implementation and sandbox; a malicious host can lie. Use an isolated account/VM and workspace, no secrets. Restricted Mode gates connection and revokes client session. Each turn is explicitly approved, defaults read-only, and rejects unexpected account/provider/workspace/sandbox responses and unsupported server requests. Host commands and writes can persist even after disconnect; no guaranteed interruption or rollback. The local workspace is not synchronized or transmitted automatically. Host-side network and filesystem isolation and authenticated real turns are not yet independently qualified.
