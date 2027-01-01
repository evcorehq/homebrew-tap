# Homebrew tap of evcorehq

For `apt` and `dnf`, use [packages](https://github.com/evcorehq/packages).

| Formula | What it is |
| --- | --- |
| `ocpp` | The [OCPP engine](https://github.com/evcorehq/ocpp): core, gateway, settings and a service. The database and the queue are on other hosts |
| `ocpp-server` | `ocpp` with PostgreSQL and Valkey on the same computer, ready for stations |

Homebrew asks you to trust a tap that is not its own before it installs from it:

```sh
brew tap evcorehq/tap
brew trust evcorehq/tap
brew install ocpp-server
brew services start postgresql@18
brew services start ocpp-server
```

The first start creates the database `ocpp` and an API token. Create a station,
and it can connect to `ws://<this computer>:9000/CP001`:

```sh
curl -X POST localhost:8080/v1/stations \
    -H "Authorization: Bearer $(cat "$(brew --prefix)/etc/ocpp/token")" \
    -d '{"stationId":"CP001"}'
```

| To | Do |
| --- | --- |
| Change a setting | Edit `$(brew --prefix)/etc/ocpp/ocpp.env`, then `brew services restart ocpp-server` |
| Read the log | `tail -f "$(brew --prefix)/var/log/ocpp.log"` |
| Upgrade | `brew upgrade ocpp ocpp-server`, then `brew services restart ocpp-server` |

## New releases

The workflow [Update](.github/workflows/update.yml) looks for a new release of
ocpp once a day. It checks the cosign signature, tests the formulae on macOS and
pushes them to `main`. To run it at once:

```sh
gh workflow run update.yml --repo evcorehq/homebrew-tap
```
