# Domex Sensor

A standalone Mix project for macOS and Linux system monitoring. Its `mix.exs`,
`mix.lock`, `config/` and `_build/` belong to the sensor. A local path dependency
on `../../apps/domex_protocol` supplies the shared MQTT message contract.

## Collectors

- **macOS Apple Silicon and Intel:** the native probes and metric calculations
  adapted from `hologram_demo`'s system monitor. Reports aggregate/per-core CPU
  usage, performance/efficiency core types when reported by the OS, memory,
  pressure, swap, disk throughput/IOPS, network traffic, process/thread counts,
  and GPU utilization when IOKit exposes it.
- **Linux:** reads `/proc` and `/sys` without root. Reports aggregate/per-core
  CPU, memory/swap, whole-disk I/O, network traffic and process/thread counts.
  macOS-only readings and GPU utilization remain unavailable.

Both collectors sample once per second and keep at most 60 samples locally.
CPU percentages and rates need two samples; unknown readings are JSON `null`.
Rates use elapsed monotonic time and rebaseline on counter resets, probe
restarts or changes in CPU, disk or interface topology.

## Run during development

From this directory, with Elixir 1.18+ and Erlang/OTP 27+ installed:

```sh
mix deps.get
DOMEX_MQTT_HOST=domex.local DOMEX_SENSOR_ID=desk-mac mix run --no-halt
```

Use a stable, unique sensor ID for each device. The default is derived from the
hostname. Start the hub from the repository root in a separate terminal:

```sh
mix phx.server
```

The hub starts its embedded MqttX broker on port 1883. Replace `domex.local`
with the hub's hostname or LAN IP; use `localhost` when running both applications
on the same machine. No separate broker is needed. Set `DOMEX_MQTT_PORT` and
`DOMEX_MQTT_PREFIX` identically on the hub and sensors if changing the defaults.

Open `http://localhost:4066/sensors` on the hub. Sensors appear automatically;
no manual device entry is required. The hub keeps 60 distinct received samples per sensor, marks
disconnected sensors offline, and expires availability after 60 seconds without
telemetry.

For an external MQTT 3.1.1 broker, start the hub with
`DOMEX_MQTT_HOST=broker.local mix phx.server` and use that same broker hostname
on sensors. Hub-only `DOMEX_MQTT_MODE=embedded|external|disabled` explicitly
selects the mode. The standalone sensor always runs as a client.

## Runtime configuration

| Environment variable | Default | Purpose |
| --- | --- | --- |
| `DOMEX_SENSOR_ID` | `sensor-<hostname>` | Stable topic identifier; 1-128 letters, digits, dots, underscores or hyphens, starting with a letter or digit |
| `DOMEX_SENSOR_NAME` | Hostname | Display name |
| `DOMEX_MQTT_HOST` | `localhost` | Domex hub hostname/IP, or external broker hostname |
| `DOMEX_MQTT_PORT` | `1883` | Broker port; set `8883` explicitly for the usual TLS port |
| `DOMEX_MQTT_USERNAME` | Unset | Optional broker username |
| `DOMEX_MQTT_PASSWORD` | Unset | Optional broker password |
| `DOMEX_MQTT_TLS` | `false` | `true` enables TLS with peer verification |
| `DOMEX_MQTT_CA_CERT` | OS trust store | Optional PEM CA certificate path |
| `DOMEX_MQTT_PREFIX` | `domex/sensors` | Topic namespace shared with the hub |
| `DOMEX_SENSOR_PUBLISH_INTERVAL_MS` | `1000` | Publish interval, 250-30000 ms; collection remains once per second |

Broker variables are also supported by the hub. When using embedded broker
authentication, set the same username/password on sensors. Embedded TLS also
requires `DOMEX_MQTT_CERT_FILE` and `DOMEX_MQTT_KEY_FILE` on the hub; sensors use
`DOMEX_MQTT_CA_CERT` for a private CA. Set `DOMEX_MQTT_CLIENT_ID` on the hub if
multiple hub instances connect to one external broker. Sensor client IDs are
derived from `DOMEX_SENSOR_ID`.

## Standalone release

Build on a machine matching the target OS, architecture and compatible system
libraries. Produce separate artifacts for macOS arm64, macOS x86_64 and each
Linux architecture/libc combination you deploy. This does not cross-compile
Erlang or the macOS probe.

```sh
# From sensors/domex_sensor
mix deps.get --only prod
MIX_ENV=prod mix release domex_sensor
```

After installing dependencies, `./bin/release domex_sensor` from the repository
root runs the same build in this project.

On macOS, the build machine needs Xcode Command Line Tools (`cc`). The release
step builds the correct Mach-O probe and includes it under the application's
`priv/native/bin` directory. Deployed devices need neither a C compiler nor
Elixir. Linux uses procfs and needs no native probe compilation.

The build creates `_build/prod/rel/domex_sensor` and a deployable archive at
`_build/prod/domex_sensor-0.1.0.tar.gz`, both relative to `sensors/domex_sensor`.
Copy the archive to the device and extract it into the installation directory:

```sh
mkdir -p /opt/domex_sensor
tar -xzf domex_sensor-0.1.0.tar.gz -C /opt/domex_sensor
cd /opt/domex_sensor
```

Choose an installation directory writable by your user, or create it with the
appropriate administrator permissions. You can also copy the unpacked release
directory directly. Start the sensor from its installation directory:

```sh
DOMEX_MQTT_HOST=domex.local DOMEX_SENSOR_ID=desk-mac ./bin/domex_sensor start
```

The release bundles ERTS, needs compatible OS libraries such as OpenSSL, and has
its own runtime configuration from `config/runtime.exs`. It does not
require `SECRET_KEY_BASE`, web assets, the source checkout, or a running hub to
collect readings. Erlang distribution is disabled by default. On broker loss,
only the newest snapshot is retained for reconnection rather than queuing a
telemetry backlog.

For Linux, adapt `deploy/domex-sensor.service`, install the release at
`/opt/domex_sensor`, create the `domex-sensor` service user, and put runtime
variables in `/etc/domex-sensor.env`. The service user must be able to write the
release's runtime directory. Install the unit and enable it with systemd.

For macOS, adapt the absolute paths and environment in
`deploy/dev.domex.sensor.plist`, place it in `~/Library/LaunchAgents`, and load it
with `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/dev.domex.sensor.plist`.
Run it as the logged-in user; sampling does not require administrator privileges.

## MQTT contract (version 1)

- `<prefix>/<sensor_id>/state`: retained QoS 0 JSON with `schema_version: 1`,
  `sensor_id`, `name`, `hostname`, `platform`, `status` (`warming`, `live`, `error`),
  `error`, and `sample`. Local history is not transmitted.
- `<prefix>/<sensor_id>/availability`: retained QoS 1 `online` or `offline`.
  The connection registers `offline` as its last will and also publishes it on
  graceful shutdown. Availability is tracked separately from collector errors.

The hub validates the topic identifier, payload identity/version and sample
shape, rejects messages larger than 1 MiB, and bounds the store at 1000 sensors.
Use broker authentication and topic ACLs to control which devices may publish.

## Verification

```sh
# From sensors/domex_sensor
mix precommit
```

Tests cover macOS metric semantics and platform selection, Linux procfs parsing,
port framing/restarts, bounded histories, configuration validation, publishing
while disconnected, graceful availability, and a real TCP MQTT reconnect.
Run `mix test` from this directory to execute the sensor suite on its own.
