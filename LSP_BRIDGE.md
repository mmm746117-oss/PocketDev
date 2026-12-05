# Optional live language intelligence (Batch F)

PocketDev remains fully offline by default. This optional bridge sends a **single explicit file snapshot**, including unsaved edits, to a trusted host that runs a real language server. It is not an AI service, automatic background completion, a persistent language server session, or a remote file synchronization tool.

## Host setup (Python 3.10+)
Create a dedicated virtual environment on your trusted PC (Linux/macOS or Windows with Python and OpenSSL available). Install the reproducible interoperability fixture:
    
    python -m pip install python-lsp-server==1.12.2 jedi==0.19.2

The pinned versions are a CI interoperability baseline, not a claim of latest security releases. Use a supported, reviewed server version in deployment. Run a dedicated low-privilege account, with only the intended host project accessible. The language server itself is trusted software and may read host files or run installed plugins; the bridge is not a server sandbox. Do not expose the bridge directly to the public internet.

Set POCKETDEV_LSP_TOKEN to a randomly generated 32–256-character printable ASCII secret (e.g. generate with Python secrets.token_urlsafe(32)). Set it in your local environment; do not commit it. Provide a TLS certificate and private key for a hostname the iPad can reach. The certificate must be trusted by iOS and match the hostname; self-signed certificates are not automatically trusted. Do not disable TLS verification. Default binding is loopback; explicitly select a trusted private LAN/VPN interface if accessing from iPad.

    python Scripts/lsp_bridge.py --root /path/to/host/project --cert cert.pem --key key.pem --bind 192.168.1.10 --port 8765 -- python -m pylsp

Replace the address with your actual private interface. The host root is operator-configured and should mirror the PocketDev workspace if cross-file resolution is desired. Snapshot contents are sent using LSP didOpen; no file is written by the bridge. No automatic workspace transfer or synchronization. Other servers can be supplied as a trusted stdio command, but only Python/Jedi is the interoperability fixture. Windows deployment and other servers need separate verification.

## iPad
Open a file, place the cursor, then Editor → Live language intelligence. Enter the HTTPS URL ending in /lsp and the session-only token. Select Completion, Type/documentation, Definition or References; enable the per-request source consent and press Request. The server response is read-only except for explicit insertion of a safe prefix-compatible identifier. Snippets, text edits, additional edits and commands are never applied. Definition/reference results currently display server coordinates, not automatic remote-file navigation.

The bridge uses one fresh language-server process per request, standard JSON-RPC framing, initialize, didOpen, one operation and didClose, then terminates the process. This makes the initial implementation simple and bounded, not a low-latency persistent autocomplete system. Requests time out, use normal TLS verification and reject redirects. No token is persisted. Do not use with confidential source unless the endpoint is trusted and authorized.

## Tests
Run python Scripts/test_lsp_bridge.py in the environment above. It checks traversal, UTF-16 validation, bearer rejection, real Jedi completion and definition over HTTPS with a disposable certificate, and confirms no snapshot file is created. CI uses synthetic source only.
