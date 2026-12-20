# Pulse

Pulse puts CPU usage, memory, CPU temperature or fan speed in the Mac menu bar. Click the menu bar item to see live graphs, disk usage, network speeds, battery status, thermal pressure and uptime.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/menu-dark.png">
  <img src="Docs/menu-light.png" width="154" alt="Processor icon with 12% usage, memory chip with 70% usage and CPU temperature of 62°C">
</picture>

<p>
  <img src="Docs/light.png" width="350" alt="Pulse in light mode with CPU, memory, temperature and fan speed graphs">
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
- **CPU temp** shows the current CPU die temperature in degrees Celsius. **CPU peak** appears if Pulse uses the hottest sensor instead of the average.
- **Fan speed** shows both RPM readings on a two-fan Mac. Hover for individual fan numbers. The graph and menu bar track the fastest reported fan. **Off** means every detected fan reported zero RPM. A missing reading is never treated as zero.
- **Pin** keeps the dashboard open while you work. Click the menu bar item again to dismiss it.
- **Settings → Menu Bar Display → CPU, RAM & Temp** shows a processor icon with CPU usage, a memory chip with RAM usage, and CPU temperature in °C. Hover over the menu bar item for the full labels. You can also choose CPU and memory together, a single reading including fan speed, or just the processor icon.
- **Refresh Interval** sets updates to every 1, 2 or 5 seconds. **Graph History** lets you choose 1 or 5 minutes. Open at Login is opt-in.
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
| CPU temperature | The controller's [CPU die average](https://github.com/oshi/oshi/pull/3535) (`TCMb`), then the hottest CPU sensor (`TCMz`) or the CPU diode (`TC0D`) if needed. |
| Fan speed | The [fan count and actual speed sensors](https://github.com/sebhildebrandt/macos-smc/blob/main/docs/smc-keys.md#fan-keys) (`FNum`, `F0Ac`, `F1Ac`, etc.). |
| Thermal pressure | The separate macOS assessment of thermal conditions, ranging from nominal to critical. |
| Uptime | Time since the last boot, including sleep when boot time is available. |

Pulse reads the AppleSMC service through IOKit without an administrator helper. These sensor keys are undocumented and availability varies by model and macOS version. Pulse shows **Unavailable** for an unreadable sensor and **Fanless** when the controller reports no fans. It never changes fan settings.

## Tests

```sh
make test
make test-ui
```

The first command checks sampler calculations, live counters and history. The second needs a logged-in Mac desktop. It exercises the menu bar and dashboard offscreen and writes light and dark previews to `.build/`. The optional Swift script in `Scripts/` regenerates the Finder icon. The build uses the checked-in icon.
