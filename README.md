# Homebrew tap of evcorehq

For `apt` and `dnf`, use [packages](https://github.com/evcorehq/packages).

| Formula | What it is |
| --- | --- |
| `ocpp` | The [OCPP engine](https://github.com/evcorehq/ocpp): core, gateway, settings and a service. The database and the queue are on other hosts |
| `ocpp-server` | `ocpp` with PostgreSQL and Valkey on the same computer, ready for stations |
| `octane` | [Octane](https://github.com/evcorehq/octane): tests a CSMS against OCPP 1.6, 2.0.1 and 2.1 |
| `virtual-evse` | [Virtual charging stations](https://github.com/evcorehq/virtual-evse), with the command `vevse`. It needs Docker |
| `evcore` | [EVcore](https://github.com/evcorehq/evcore): a Charging Station Management System with its OCPP engine. In development |
| `evcore-zitadel` | The [sign-in of EVcore](https://github.com/evcorehq/evcore-zitadel). It installs `evcore` too |

Homebrew asks you to trust a tap that is not its own before it installs from it:

```sh
brew tap evcorehq/tap
brew trust evcorehq/tap
```

Then install a formula, for example `brew install octane`.

## The OCPP engine

```sh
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

## EVcore

EVcore is in development, and not ready for production. It has no release for
macOS yet, so Homebrew builds it from the branch `main`, which takes some minutes.

```sh
brew install evcore evcore-zitadel
brew services start postgresql@18
brew services start evcore
```

The first start takes about a minute. Then read the password of `admin`:

```sh
cat "$(brew --prefix)/etc/evcore/first-password"
```

Open <http://localhost:8081>, and sign in as `admin` with that password. Stations
connect to `ws://<this computer>:9000/<station id>`. It uses the ports of
`ocpp-server`, so run only one of them.

| To | Do |
| --- | --- |
| Change a setting, or use another sign-in provider | Edit `$(brew --prefix)/etc/evcore/evcore.env`, then `brew services restart evcore` |
| Give `admin` a new password | `evcore-zitadel new-admin-password` |
| Run a command of the CSMS | `evcore-csms token list` |
| Read the log | `tail -f "$(brew --prefix)/var/log/evcore.log"` |

Zitadel, which signs the users in, listens on port 8083 of every address of the
computer. It has no setting for that, so turn on the firewall of macOS in a network
that you do not trust.

## New versions

The workflow [Update](.github/workflows/update.yml) looks for new versions once a
day. It tests the formulae on macOS and pushes them to `main`.

| Formula | What it takes |
| --- | --- |
| `ocpp`, `ocpp-server`, `octane` | The files of the latest release, after a check of their cosign signature |
| `virtual-evse` | The tag of the latest release, built from source |
| `evcore`, `evcore-zitadel` | The latest commit of `main` that passed its tests, built from source |

To run it at once:

```sh
gh workflow run update.yml --repo evcorehq/homebrew-tap
```
