# Codex integration

Protocol reference is the official [Codex 0.174.0 release](https://github.com/openai/codex/releases/tag/rust-v0.174.0), tagged commit `2d42293d1d32079068f1e4ed8aa70fdbf146ec01`, Apache-2.0. No source modifications or embedded Codex dependency in PocketDev. The standalone Linux app-server archive was checked against the release SHA-256 `1f8702461148f74f01727441902e15e7901ff105b14b271205bc01ccec341c19`.

| Capability | Evidence and gate |
|---|---|
| Official app-server host protocol | `Scripts/probe_codex_app_server.py` ran the verified 0.174.0 Linux app-server over pipes in an empty directory. `initialize`, `initialized` and `model/list` returned ten catalog entries in 0.12 s. This run used no account or project. |
| Embedded iOS engine | Unqualified. Run the iOS Cargo check separately on macOS with the upstream checkout and SDK. This does not establish runtime launch, embedded tools or agent inference. |
| Mobile client and authorized host | Unimplemented. Prefer a private authenticated host transport to the official stdio protocol. Require host identity, replay and permission checks before adding network-facing agent execution. |
| Inference and approvals | Real authenticated turns, streaming, cancellation, tool approvals, diff reconciliation and session resume remain unqualified. A catalog response gives no model entitlement evidence. |
| Sign in with ChatGPT | Official plan usage via Responses is documented for eligible clients. Open-source registration uses loopback, PKCE, state, nonce and a user-specific issued client ID. The native-mobile standard sign-in path documents a registered app/HTTPS Universal Link. Neither callback flow has been qualified for PocketDev on iOS. Verify project distribution and product/workspace eligibility, then test the chosen callback and renewal on device. |
| Remote credentials | Independently authenticate an official installation on the authorized host, subject to its account and workspace policy. Keep local OAuth tokens on their originating device unless the documented hosting arrangement permits a transfer. |

References are the [app-server plan integration](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server), [open-source registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [native sign-in](https://developers.openai.com/siwc/native-mobile) and [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations). The existing PocketDev API-provider UI is independent of subscription authentication.

The pinned release exports [`codex_app_server::in_process`](https://github.com/openai/codex/blob/2d42293d1d32079068f1e4ed8aa70fdbf146ec01/codex-rs/app-server/src/in_process.rs). Its bounded Tokio channels preserve the app-server protocol without a child process for transport. Its bootstrap still takes host configuration, executable dispatch paths, an execution environment manager, and network policy. Start native qualification with the upstream library target and an adapter that supplies those boundaries rather than replacing Codex.

The optional `thread/start` probe sent a temporary, read-only request. The genuine server rejected it while loading the empty workspace's instructions because Bubblewrap could not open a NETLINK_ROUTE socket. Continue that test on a host that supports the required sandbox. No sandbox was disabled and no `turn/start` was sent.
