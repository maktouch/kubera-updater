# Kubera Updater Worker

Daily [Blood](https://blood-lang.org/) worker that:
1. Logs into platforms with no API (starting with MICA)
2. Reads balances from the UI
3. Updates values in Kubera

It drives an installed Chrome directly over the Chrome DevTools Protocol. There is no Node.js, npm or Playwright involved.

> Blood is pre-alpha, and its TLS and cryptography are unaudited. The Kubera API key and request signatures travel over that TLS stack. See [Risks](#risks).

## Setup

Install Blood 0.0.25 (macOS on Apple Silicon needs the Xcode Command Line Tools; Linux needs Clang 16 or later):

```bash
curl -fsSLO https://raw.githubusercontent.com/anomalyco/blood/v0.0.25/tools/install/install.sh
sh install.sh --version 0.0.25
export PATH="$HOME/.blood/bin:$PATH"
```

Install Chrome, Chromium, Edge or Brave if none is present, then:

```bash
cp .env.example .env
```

Fill `.env` with real endpoints and credentials. Variables already set in the environment win over `.env`.

## Run

```bash
blood run --release
```

Current behavior:
- Logs into MICA with `MICA_USERNAME` and `MICA_PASSWORD`
- Automatically extracts `CELI` and `REER` from the MICA account summary table
- Derives a cost basis for each MICA account from the full transaction history (see below)
- Logs into Gopeer with `GOPEER_USERNAME` and `GOPEER_PASSWORD`
- Extracts Gopeer `Total Account Value` and derives net deposits as `Total Account Value - Net Income`
- Updates Kubera assets named `MICA - TFSA`, `MICA - RRSP`, and `Gopeer` through Data API v3, sending `cost` alongside `value` so Kubera shows gain/loss and IRR
- Uses `KUBERA_PORTFOLIO_ID` if provided, otherwise defaults to the first portfolio returned by Kubera

The worker exits with status 0 when Kubera was updated, and 1 with a `Worker failed:` line on stderr otherwise.

## MICA cost basis

MICA does not display a book cost, so the worker derives net deposits per account from the Transactions page:

```
deposits = buys - sells - cash distributions + current cash balance
```

Fees and reinvested distributions are settled in units and never touch cash, so they are ignored.

As a safety check the worker reconciles units for every fund (bought - sold + reinvested + fee redemptions must equal the units currently held). If that check fails, for example because MICA starts truncating history, the worker logs a warning and leaves the Kubera cost untouched for that account.

## Gopeer cost basis

Gopeer shows `Net Income` on the dashboard and defines its Simple Return relative to net deposits (deposits minus withdrawals), so the worker uses `Total Account Value - Net Income` as the cost basis. If Net Income cannot be read, the Kubera cost is left untouched.

## Browser

| Variable | Default | Meaning |
| --- | --- | --- |
| `BROWSER_PATH` | searched | The browser executable, as a path or a name on `PATH`. Unset, the worker looks for Chrome, Chromium, Edge and Brave in `/Applications`, then for `google-chrome`, `google-chrome-stable`, `chromium`, `chromium-browser`, `chrome`, `microsoft-edge` and `brave-browser` on `PATH`. |
| `BROWSER_HEADLESS` | `true` | Set to `false` to watch the browser work. |
| `BROWSER_NO_SANDBOX` | `false` | Set to `true` on hosts where Chrome's sandbox cannot start, such as containers. The Docker image sets it. |
| `BROWSER_TIMEOUT_MS` | `45000` | How long each browser step may take. `PLAYWRIGHT_TIMEOUT_MS` is still read when this is unset. |

Each run starts Chrome with an empty profile in the system temp directory and removes it afterwards. If the worker is killed, or stops on a runtime trap, that Chrome and its profile directory (`kubera-updater-chrome-*`) can be left behind.

## Development

```bash
blood check                       # types and ownership
blood test                        # every test
blood test --skip-tag browser     # only the tests that need no Chrome
blood build --release -o dist/kubera-updater
```

The `browser` tests start a real headless Chrome and drive the stand-in pages under `tests/fixtures`, so run them from the repository root. They read `BROWSER_PATH` and `BROWSER_NO_SANDBOX` from the environment (not from `.env`), so in a container run `BROWSER_NO_SANDBOX=true blood test`.

| File | Holds |
| --- | --- |
| `src/worker.blood` | The entry point: the order of the job and what it prints |
| `src/config.blood` | Environment and `.env` settings |
| `src/browser.blood` | The Chrome driver: launch, navigate, locate, fill, click, read |
| `src/platforms/` | The MICA and Gopeer scrapers, and the MICA cost basis |
| `src/kubera.blood` | The signed Kubera API calls |
| `src/currency.blood`, `src/text.blood`, `src/pattern.blood` | Amount parsing, text clean-up and regular-expression helpers |

## Deployment (homelab)

The worker runs as a Docker container on the homelab docker host, started every day at 6 PM Montreal time by a systemd timer.

```bash
./deploy/deploy.sh              # build the image on the host, install/refresh the timer
./deploy/deploy.sh --run        # same, then run the updater once and print its log
./deploy/deploy.sh --push-env   # same, and overwrite the host's .env from the local one
```

The script sends the source over ssh and builds `kubera-updater:latest` on the host itself, so there is no registry. Re-run it after every change to the worker; the host keeps running the last image it built. The image it replaces stays as `kubera-updater:previous`; to go back, run `docker tag kubera-updater:previous kubera-updater:latest` on the host. The ssh target is read from `DEPLOY_HOST`, set in the environment or in the local `.env` (for example `DEPLOY_HOST=root@docker-host`).

The image (see `Dockerfile`) compiles the worker with the Blood toolchain in a build stage and ships only the binary and Debian's Chromium. It runs as an unprivileged user with `BROWSER_NO_SANDBOX=true`.

Credentials live in `/opt/kubera-updater/.env` on the host (root-only), seeded from the local `.env` on the first deploy. It is passed with `docker --env-file`, so values must not be quoted.

On the host:

```bash
systemctl list-timers kubera-updater.timer    # next and last run
systemctl start kubera-updater.service        # run now
journalctl -u kubera-updater.service -n 50    # logs
systemctl is-failed kubera-updater.service    # "failed" if the last run failed
```

Nothing alerts when a run fails; stale values in Kubera are the only symptom.

## Debugging

You can run headed mode for troubleshooting:

```dotenv
BROWSER_HEADLESS=false
```

## Risks

- **Unaudited TLS.** Blood's own TLS 1.3 and HMAC code carry the Kubera requests. Blood's maintainers say not to use them in production. The MICA and Gopeer logins go through Chrome's TLS, not Blood's.
- **Pre-alpha toolchain.** Blood promises no compatibility before 1.0. `package.blood` pins the compiler to 0.0.25 and `package.lock` pins the packages; moving either may need code changes.
- **Accent handling.** Names are compared without accents for Latin letters only. An asset or label written with other accented scripts must match exactly.
