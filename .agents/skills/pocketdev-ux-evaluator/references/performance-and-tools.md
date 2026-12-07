# Performance and automation

Use release-like builds, fixed fixtures and paired baseline/candidate trials. Record model/RAM, OS, build, project size, free disk, power mode, brightness, thermal state, network, sampling tool and warm/cold conditions. Repeat at least five times for a directional median; report p95 only with a useful sample size and keep raw samples private. Use the same device, settings and fixtures for comparison.

| Metric | Event or measurement |
|---|---|
| Startup | Cold process launch to interactive workspace and warm reopen separately, using XCTApplicationLaunchMetric and Instruments App Launch |
| Editing and autocomplete | Keystroke to rendered edit and to visible usable suggestions; distinguish local, provider, debounce and network latency |
| Memory, scrolling and index | Idle/peak RSS, memory after closing a project, frame hitches during fixed scroll, cold/full vs one-file update time and files parsed |
| Terminal | Submit-to-first-output and duration for a deterministic local command and remote job separately |
| Local AI | Model/quantization/context, cold load, time to first token, tokens/s, peak RSS, thermal steady state; mark unavailable if no bundled runtime |
| Power/thermal | Same scripted workload and duration, stable brightness and charge state, Instruments Power Profiler where available and observed thermal state; real hardware only |

Prioritize iPad Air 5 (M1, 8 GB) and a declared low-spec Windows PC, then iPhone compact layouts. Use Apple Instruments for CPU, responsiveness, allocation and power. Use Maestro CLI for iOS simulator flow assertions and screenshot capture. Use its optional MCP when an existing compatible local CLI/server can already drive the simulator. Use XCUIAutomation and accessibility audit for deeper Apple integration and a fixed target; pair automation with real VoiceOver and keyboard checks. Store baseline screenshots by OS/device/theme/content size, block review on unexamined diffs, and retain exclusively synthetic UI.

Use Playwright for browser-served preview fixtures when there is a real web surface to drive. Browser rendering never qualifies WKWebView interaction. Use Windows UI Automation (for example Microsoft's winapp CLI and Accessibility Insights) once the native Windows app exists. Avoid installing third-party UI drivers until the milestone and app target justify it.
