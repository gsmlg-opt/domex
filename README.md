# Domex

Domex is a local smart home management and control platform built with Elixir/OTP and Phoenix LiveView. Its LAN device protocols use pure binary pattern matching and Sans-I/O codecs with zero external protocol dependencies, alongside dynamic per-device supervision, real-time shadow synchronization over `Phoenix.PubSub`, and an interactive LiveView dashboard. Standalone system sensors use Tortoise311 to report to the hub's embedded MqttX broker.

---

## Architecture

This repository contains two independently built and deployed applications. The
hub is a Phoenix umbrella at the repository root. The sensor is a separate Mix
project in `sensors/domex_sensor`. Each owns its configuration, lockfile, build
directory and OTP release. Both use the MQTT message contract in `domex_protocol`.

```text
domex/
├── apps/
│   ├── domex_protocol/       # Pure Sans-I/O binary codecs (zero side-effects)
│   │   ├── Yeelight LAN (CRLF framing, JSON-RPC, SSDP advertisement parsing)
│   │   ├── Xiaomi miIO / MIoT (32-byte header, MD5 keys, AES-128-CBC PKCS#7, SIID/PIID)
│   │   └── Midea AC (0x5A5A / 0x8370 frames, 0xAA appliance payloads, CRC-8 / checksum)
│   │
│   ├── domex_core/           # OTP core, session management & network discovery
│   │   ├── Domex facade API (`Domex.list_devices/0`, `Domex.set_power/2`, etc.)
│   │   ├── Domex.Device.Session (Per-device GenServer state machine & RPC queue)
│   │   ├── Domex.Device.Shadow (Pure immutable shadow state reducer)
│   │   ├── Domex.Device.DynamicSupervisor & Registry
│   │   ├── Domex.Discovery (SSDP 1982, miIO UDP 54321, Midea UDP 6445)
│   │   ├── Domex.ConfigStore (DETS device persistence)
│   │   └── Domex.PubSub (Topic broadcast for shadow events)
│   │
│   └── domex_web/            # Phoenix 1.8 & LiveView 1.2 Web interface
│       ├── Gaoxy HTTP server & WebSocket endpoint
│       ├── UI system: phoenix_duskmoon & @duskmoon-dev/* custom elements
│       ├── Bundler: duskmoon_bundler (native Rust NIFs; no Node.js/esbuild/tailwind CLI required)
│       ├── DashboardLive (Real-time device grid & manual device modal)
│       ├── DeviceLive (Detailed diagnostics & interactive controls)
│       └── Live components (LightControl, AcControl, GenericSwitch)
└── sensors/
    └── domex_sensor/         # Independent Mix project and OTP release for macOS/Linux
        ├── macOS native CPU, memory, disk, network and GPU collectors
        ├── Linux procfs collector
        └── MQTT telemetry and retained availability
```

Domex uses the `brand:domex` mark by Duskmoon design / OpenAI from `duskmoon_icons`. The navigation uses the monochrome and reversed variants, and the favicon uses the small variant. [Domex brand assets](https://github.com/duskmoon-dev/design/tree/8c4504acdd5dad9253b16e47ac16112e4639e4ba/icons/brands/domex) · [Brand policy](https://github.com/duskmoon-dev/design/blob/8c4504acdd5dad9253b16e47ac16112e4639e4ba/icons/POLICY-DRAFT.md#product-identities)

The interface controls use original DuskMoon UI icons by Duskmoon design / OpenAI. [Icon catalog](https://github.com/duskmoon-dev/design/tree/main/icons/ui) · [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/)

---

## Getting Started

### Prerequisites

- Elixir 1.18+
- Erlang/OTP 28+

### Setup and Running

1. Install dependencies:
   ```bash
   mix deps.get
   ```

2. Build assets:
   ```bash
   mix assets.build
   ```

3. Run the Phoenix server:
   ```bash
   mix phx.server
   ```
   Or inside IEx:
   ```bash
   iex -S mix phx.server
   ```

4. Open [http://localhost:4066](http://localhost:4066) in your browser.

---

## OTP releases

`bin/release` runs `mix release` in the selected project with `MIX_ENV=prod` by
default. Each project writes its archive under its own `_build/prod/` directory.

| Release | Mix project | Build from the repository root |
| --- | --- | --- |
| Hub | `.` | `./bin/release domex` |
| Sensor | `sensors/domex_sensor` | `./bin/release domex_sensor` |

Build the hub from the repository root on a host compatible with the target OS
and architecture. On GNU/Linux ARM64, use Ubuntu 26.04 or another build
environment with glibc 2.43 or newer.

```sh
export MIX_ENV=prod
mix deps.get --only prod
mix assets.setup
mix assets.deploy
./bin/release domex
```

This bundles `domex_protocol`, `domex_core`, `domex_web` and the Erlang runtime
in `_build/prod/rel/domex`, and creates `_build/prod/domex-0.1.0.tar.gz`.
The target does not need Elixir, Erlang, Mix or the project source installed.
Generate a secret once with `mix phx.gen.secret` and provide it when starting
the release:

```sh
export SECRET_KEY_BASE='<generated secret>'
export PHX_HOST=domex.example.com
export DOMEX_DATA_DIR=/var/lib/domex
_build/prod/rel/domex/bin/server
```

After extracting the archive on the target, run `bin/server` from the extracted
release. It enables the Phoenix server. The release also starts Hologram in
production mode. `PHX_SERVER=true bin/domex start` is equivalent.
`PORT` defaults to `4066`. Production expects a TLS reverse proxy forwarding
`X-Forwarded-Proto: https`; the public URL uses HTTPS port 443.

Set `DOMEX_DATA_DIR` to a writable absolute path outside the release directory.
It defaults to `~/.domex`.
Device configuration is stored there as `devices.dets` and survives replacing
the release. Existing development data under `apps/domex_core/priv/data` is
excluded from release artifacts. To migrate an existing installation, stop it
and copy its `devices.dets` into `DOMEX_DATA_DIR` before starting the release.
Keep this directory private because it contains device credentials. The MQTT
environment variables documented below also apply to the release.

For a running release, use `bin/domex remote` for IEx and `bin/domex stop` for a
graceful shutdown. A foreground process started with `bin/server` also shuts
down gracefully on SIGTERM.

---

## System Sensors

The standalone [sensor app](sensors/domex_sensor/README.md) runs on macOS
(Apple Silicon and Intel) and Linux. It shares only the pure protocol app with
the hub and does not include Phoenix in its release.

The hub starts an embedded MqttX broker on TCP port 1883 by default. Start
Domex, point sensors at the hub's hostname or LAN IP, then open
[http://localhost:4066/sensors](http://localhost:4066/sensors):

```sh
# From the repository root
mix phx.server

# From sensors/domex_sensor in a separate terminal
mix deps.get
DOMEX_MQTT_HOST=domex.local DOMEX_SENSOR_ID=desk-mac mix run --no-halt
```

No external broker or manual sensor registration is required. Use `localhost`
instead of `domex.local` when the sensor runs on the same machine as the hub.
Set `DOMEX_MQTT_PORT` on both sides to use another port.

Hub MQTT configuration:

| Environment variable | Default | Purpose |
| --- | --- | --- |
| `DOMEX_MQTT_MODE` | `embedded`, or `external` when `DOMEX_MQTT_HOST` is set | `embedded`, `external` or `disabled`; tests default to `disabled` |
| `DOMEX_MQTT_BIND` | `0.0.0.0` | Embedded broker's listening IP |
| `DOMEX_MQTT_PORT` | `1883` | Embedded listening port or external broker port |
| `DOMEX_MQTT_PREFIX` | `domex/sensors` | Topic prefix shared with sensors |
| `DOMEX_MQTT_USERNAME` / `DOMEX_MQTT_PASSWORD` | Unset | Set both to require credentials on the embedded broker; also used in external mode |
| `DOMEX_MQTT_TLS` | `false` | Enable TLS; set the port explicitly, usually `8883` |
| `DOMEX_MQTT_CERT_FILE` / `DOMEX_MQTT_KEY_FILE` | Unset | Server certificate and private key paths, required for embedded TLS |
| `DOMEX_MQTT_HOST` | Unset | External broker hostname; enables external mode unless mode is explicitly set |
| `DOMEX_MQTT_CA_CERT` | OS trust store | CA path for the hub's external broker connection |
| `DOMEX_MQTT_CLIENT_ID` | `domex-hub` | Hub client ID in external mode |

The embedded broker accepts validated sensor messages in the configured topic
namespace. Retained messages and sessions are kept in memory and do not survive
a BEAM restart; connected sensors reconnect and republish their latest status.
For an existing external broker, keep using
`DOMEX_MQTT_HOST=broker.local mix phx.server` and point sensors at that broker.

During TLS verification, MqttX 0.12.0 logged a `KeyError` for `:connected` when
cleaning up a connection rejected before the TLS handshake completed. TCP and
TLS connections with a CA-signed server certificate both passed end-to-end
sensor checks; the failed-handshake cleanup remains an upstream limitation.

To build the device release from the repository root, install the sensor's
dependencies and select its project:

```sh
(cd sensors/domex_sensor && mix deps.get --only prod)
./bin/release domex_sensor
```

This produces `sensors/domex_sensor/_build/prod/domex_sensor-0.1.0.tar.gz`.
The [sensor README](sensors/domex_sensor/README.md) covers startup and service installation.

## Code Quality & Testing

Run all test suites across the umbrella:
```bash
mix test
```

Run precommit verification (formatting, unused deps check, compilation with warnings-as-errors, and tests):
```bash
mix precommit
```

Run the sensor's own suite and checks separately with `(cd sensors/domex_sensor && mix precommit)`.

The Linux ARM64 binary for the locked version of DuskMoon Vize requires glibc 2.43.
Upstream specifies Ubuntu 26.04 as its supported native build environment
([platform decision](https://github.com/duskmoon-dev/duskmoon-bundler/issues/9#issuecomment-6396025627)).
Use a compatible build host or container for `mix assets.build` and
`MIX_ENV=prod mix assets.deploy`. The sensor release and both projects'
`mix precommit` checks run independently of that asset build.

