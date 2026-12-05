# PocketDev private remote worker (Batch I)
Linux or WSL host only. Requires Rust compiler, Python 3, util-linux prlimit, OpenSSL-generated or provisioned TLS certificate trusted by iOS, and chosen C/C++/Rust/Python/Node toolchains. No mandatory cloud service. The Rust helper runs only fixed language operations; the Python stdlib TLS gateway supplies authentication and limits.

**Trusted source only. This is arbitrary code execution with the host account's privileges, NOT a security sandbox.** Use an isolated disposable VM/low privilege dedicated account, without host shares, credentials or sensitive files, and firewall the service to a private LAN/VPN. Do not expose to the public Internet. A malicious program can evade per-process limits and process-group cleanup, access files and network available to its account. Never run as root. Windows-native support is not implemented.

Build:
    rustc --edition=2021 -O RemoteWorker/main.rs -o pocketdev-worker

Set a strong random token in POCKETDEV_REMOTE_TOKEN (e.g. openssl rand -hex 32). Launch:
    python3 RemoteWorker/gateway.py --worker ./pocketdev-worker --cert /path/cert.pem --key /path/key.pem --trusted-code-only --enable c cpp rust python javascript

Default bind 127.0.0.1; to connect from iPad use a private interface address and matching trusted TLS certificate via --bind. Configure firewall/VPN explicitly. No certificate bypass. Open a supported source file in PocketDev, Editor → Remote execution, enter https://host:8444/run and token. Review exact snapshot, choose compile or run, authorize, submit. No other workspace files uploaded. Source and build output live in a temporary directory. Compile-only returns diagnostics, not executable downloads. No dependencies, Cargo projects, package installation, stdin, arbitrary flags or shell. One synchronous server job at a time; 128 KiB source, 64 KiB captured output, 20s job deadline, per-process address-space/CPU/file descriptor/file-size limits; no aggregate resource isolation. Socket timeout is inactivity based. Cancellation only cancels client request; host job continues until completion or limits. Credentials remain session-only; no automatic transmission.

Automated tests use disposable TLS trust, actual C/C++/Rust compiler and Python processes, wrong-token rejection, invalid job, output and time limits. No device or actual private deployment evidence until tested. Node is supported when installed, but initial CI does not exercise it.
