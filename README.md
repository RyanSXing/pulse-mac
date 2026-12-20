# Pulse

Pulse puts live CPU and memory usage in the Mac menu bar. Click the waveform to see recent activity, disk usage, network speeds, battery status, thermal pressure and uptime.

<p>
  <img src="Docs/light.png" width="350" alt="Pulse in light mode with CPU and memory graphs and system readings">
  <img src="Docs/dark.png" width="350" alt="Pulse in dark mode with the same example data">
</p>

The previews use sample data. Pulse reads your Mac's counters locally and keeps up to five minutes of history in memory. It has no analytics, server or third-party dependencies.

## Build and run

Use macOS 14 or later with Xcode or the Xcode Command Line Tools installed.

```sh
git clone https://github.com/RyanSXing/pulse-mac.git
cd pulse-mac
make -j4
open Pulse.app
```

The build creates a locally signed app for your Mac. You can move `Pulse.app` to Applications before opening it. Pulse runs in the menu bar without a Dock icon. Quit the running copy before rebuilding.

## Using Pulse

- **CPU** shows the share of all logical CPU time spent working. Click it for per-core bars. Hover to see the graph scale, which adjusts in 25-point increments to keep small changes visible.
- **Memory** shows estimated RAM in use. Click it for wired memory, compressed memory and swap. The graph uses a fixed 0–100% scale.
- **Pin** keeps the dashboard open while you work. Click the menu bar item again to dismiss it.
- **Settings** lets you show CPU, memory, both, or the icon alone. Choose a refresh interval of 1, 2 or 5 seconds and a history window of 1 or 5 minutes. Open at Login is opt-in.
- **Activity Monitor** opens Apple's per-process view.

## How the readings work

Pulse uses C++20 for the sampling calculations and history, with Objective-C++ for AppKit and macOS services. One background queue reads counters. The dashboard draws only while open. The app starts with a two-second refresh interval.

| Reading | Source and interpretation |
| --- | --- |
| CPU | Changes in Mach processor ticks since the previous sample. The graph expands as data arrives and the average is weighted by elapsed time. |
| Memory | Non-purgeable anonymous pages, wired pages and the compressor's physical footprint. File-backed caches are excluded. Figures can differ from Activity Monitor. |
| Storage | The volume containing your home directory. Available space includes reclaimable capacity when macOS reports it. Rechecked every 30 seconds. |
| Network | Byte counter changes on active Wi-Fi and Ethernet interfaces. Loopback, virtual bridges and VPN tunnels are excluded to avoid duplicate traffic. |
| Battery | The internal battery, when present. Checked at most every five seconds. |
| Thermal pressure | macOS reports nominal, fair, serious or critical. Pulse does not read individual temperature sensors or change fan settings. |
| Uptime | Time since the last boot, including sleep when boot time is available. |

## Tests

```sh
make test
make test-ui
```

The first command checks sampler calculations, live counters and history. The second needs a logged-in Mac desktop. It exercises the dashboard offscreen and writes light and dark previews to `.build/`. The optional Swift script in `Scripts/` regenerates the icon artwork. Building and running Pulse only requires the checked-in icons.
