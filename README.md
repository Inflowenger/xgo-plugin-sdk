# Inflowenger XGo plugins

Event-style plugin authoring with [XGo](https://github.com/goplus/xgo), on top of
the Go plugin SDK ([`inflow-plugin-sdk`](../inflow-plugin-sdk) / `sdkv1`).

This repo does **not** reimplement inflowv1. `xgosdk` is a thin facade so you can
write:

```coffee
p.onAction "echo", job => {
    job.progress 20, sdkv1.Frame{Title: "echo", Content: "ok"}
    job.done {"ok": true, "from": "xgo"}
}

p.onAction "ping", job => {
    job.done {"pong": true}
}
```

Under the hood that is still `sdkv1.AddAction` + NATS.

## Quick start (easiest path)

### 1. Install Go + XGo

**Linux / macOS**

```bash
./scripts/install.sh
# or non-interactive:
ASSUME_YES=1 ./scripts/install.sh
```

**Windows (PowerShell)**

```powershell
.\scripts\install.ps1
# or:
.\scripts\install.ps1 -Yes
```

The installer skips tools that are already present (use `--force` / `-Force` to
reinstall). It targets **Go ≥ 1.27** and **XGo ≥ 1.7** (pins Go 1.27.5 / XGo 1.8.0
by default via `GO_VERSION` / `XGO_VERSION`).

### 2. Scaffold a plugin

**Inside this repo** (inherits the parent module — like `examples/echo`):

```bash
./scripts/new-plugin.sh my-plugin
# Windows: .\scripts\new-plugin.ps1 my-plugin
```

Creates `plugins/my-plugin/` with `main.xgo` + `.env.inflow`.

Optional:

```bash
./scripts/new-plugin.sh my-plugin --author "you"
# own go.mod + go.work (local SDK replace, still under this checkout):
./scripts/new-plugin.sh my-plugin --standalone --module github.com/you/my-plugin
```

**Anywhere else** (own directory, published module on the proxy — no `go.work`):

Use [FloMorphic `ipd`](https://github.com/FloMorphic/plugin-dev-cli):

```bash
ipd init --sdk xgo --name my-plugin --action echo -y
cd my-plugin && ipd run
```

That writes `go.mod` / `go.sum` pinning `github.com/inflowenger/xgo-plugin-sdk` and only `main.xgo` — do not add a second Go package in the plugin dir or `xgo run` fails.

### 3. Provision + run

1. Define the plugin in a FloMorphic / Infra space and copy `PLUGIN_ID`,
   `INFRA_CRED`, `INFRA_URL` into `plugins/my-plugin/.env.inflow`.
2. From the repo root:

```bash
xgo run ./plugins/my-plugin
```

## Layout

```
xgo/
├── xgosdk/              OnAction / form helpers wrapping sdkv1
├── examples/echo/       minimal sample (main.xgo)
├── examples/http/       HTTP.CALL + formkit form sample
├── plugins/             your scaffolds (gitignored)
├── templates/plugin/    scaffold used by new-plugin
├── scripts/
│   ├── install.sh       Linux/macOS: install Go + XGo
│   ├── install.ps1      Windows: install Go + XGo
│   ├── new-plugin.sh    scaffold a plugin (Unix)
│   └── new-plugin.ps1   scaffold a plugin (Windows)
├── go.mod
└── README.md
```

## Requirements

- Go 1.27+
- [XGo](https://xgo.dev/download) (`xgo version` ≥ 1.7)
- A provisioned plugin + `.env.inflow` (`PLUGIN_ID`, `INFRA_CRED`, `INFRA_URL`)

## Run the examples

```bash
# minimal
xgo run ./examples/echo

# HTTP.CALL + formkit form (same shape as go-plugin-sdk TestInit)
xgo run ./examples/http
```

Copy `.env.inflow` into the example directory (or the cwd you run from) first.

## Authoring

```coffee
import (
    "log"
    "github.com/Inflowenger/go-plugin-sdk/sdkv1"
    "github.com/inflowenger/xgo-plugin-sdk/xgosdk"
)

p, err := xgosdk.New(sdkv1.WithDotEnv(".env.inflow"))
if err != nil {
    log.Fatal(err)
}

p.intro sdkv1.PluginIntro{
    Name: "MY.PLUGIN", Author: "you", Version: "v0.0.1",
}

p.onAction "do.thing", job => {
    job.done {"ok": true}
}

err = p.start()
if err != nil {
    log.Fatal(err)
}
select {}
```

For title/description on an action:

```coffee
p.onActionWithMeta "echo", "Echo", "Echo the body", job => {
    job.done {"ok": true}
}
```

### Action forms (`formkit` + `onActionWithForm`)

Same as the Go SDK: attach a `FormBuilder` so the host fetches
`inflow.v1.<PLUGIN_ID>.<method>.@form` and the filled fields arrive as `body`.

```coffee
import "github.com/Inflowenger/go-plugin-sdk/formkit"

form := formkit.New("HTTP Call").Add(
    formkit.Text("url", "URL").Required().Format("uri"),
    formkit.Enum("method", "Method", "GET", "POST", "PUT", "DELETE").Default("GET").Required(),
).Build()

p.onActionWithForm "http.call", "HTTP Call", "Outbound request", form, job => {
    req, err := sdkv1.CastRequestTo[struct {
        Url    string `json:"url"`
        Method string `json:"method"`
    }](job.Req.Data)
    if err != nil {
        job.doneWithError err.Error()
        return
    }
    job.done {"url": req.Body.Url, "method": req.Body.Method}
}
```

Use `onActionWithFormIcon` when the palette needs an mdi icon, and `onSettings`
for the onboarding form (`sdkv1.RequiredParams`).

### Rules that keep plugins alive

1. **Block after `p.start()`** — it only wires NATS and returns; end with `select {}`.
2. **Every handler finishes exactly once** — `job.done` or `job.doneWithError` on every path.
3. **Decode input** with `sdkv1.CastRequestTo[T](job.Req.Data)` when you need typed bodies.
4. **Middleware / jobstop / signals / context commands** stay on `sdkv1` — import it and call through.

## Relation to the Go SDK

| Piece | Role |
|-------|------|
| `inflow-plugin-sdk` / `sdkv1` | Protocol + NATS + Job API (source of truth) |
| `formkit` | Declarative JSON Schema + UI Schema builders |
| this repo / `xgosdk` | XGo-friendly `onAction` / form registration |

Prefer plain Go + `sdkv1` for production plugins until this path is proven.
