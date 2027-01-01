class Evcore < Formula
  desc "Charging Station Management System with its OCPP engine"
  homepage "https://evcore.co/"
  # In development: a commit of main that passed its tests, before the release.
  url "https://github.com/evcorehq/evcore.git",
      revision: "c3203518fe4d3f2242ac044a33adb9d6d5177d6e"
  version "0.4.0-pre.1798823046"
  license "MIT"

  depends_on "go" => :build
  depends_on "node" => :build
  depends_on "postgresql@18"
  depends_on "valkey"

  def install
    system "npm", "--prefix", "frontend", "ci", *std_npm_args(prefix: false)
    system "npm", "--prefix", "frontend", "run", "build"
    (pkgshare/"web").install Dir["frontend/build/*"]

    cd "backend" do
      {
        "ocpp"         => "github.com/evcorehq/ocpp/cmd/ocpp",
        "ocpp-gateway" => "github.com/evcorehq/ocppgateway/cmd/ocpp-gateway",
        "csms"         => "./cmd/csms",
      }.each do |program, package|
        system "go", "build", *std_go_args(output: libexec/program), package
      end
    end

    (pkgshare/"queue.conf").write <<~EOS
      # The queue between the engine and the gateway: a Valkey server for them only.
      # No network. Each message goes to the disk.
      port 0
      unixsocket #{var}/run/evcore/queue.sock
      unixsocketperm 700
      dir #{var}/lib/evcore/queue
      appendonly yes
      save ""
      maxmemory-policy noeviction
    EOS

    (buildpath/"evcore.env").write <<~SHELL
      # Settings of EVcore: the OCPP engine, the gateway and the CSMS. After a
      # change, run "brew services restart evcore". Every setting of the CSMS:
      # https://github.com/evcorehq/evcore/blob/main/backend/cmd/csms/main.go
      # Every setting of the engine:
      # https://github.com/evcorehq/ocpp/blob/main/docs/design.md#settings

      # The database, on PostgreSQL 16 or later. This one is the postgresql@18 of
      # Homebrew.
      OCPP_DATABASE_URL="postgres://localhost:5432/evcore"

      # The queue, on Valkey or Redis. The service starts this one itself.
      OCPP_QUEUE_URL="unix://#{var}/run/evcore/queue.sock"

      # The secret of the engine API. Without it, the first start makes one in the
      # file "token" of this folder.
      #OCPP_API_TOKEN=""

      # The engine API, and what it asks: may this token charge?
      OCPP_API_LISTEN_ADDRESS="127.0.0.1:8080"
      OCPP_DECIDER_ADDRESS="127.0.0.1:8082"
      OCPP_DECIDER_LISTEN_ADDRESS="127.0.0.1:8082"

      # The web site, and its address in the browser.
      EVCORE_WEB_LISTEN_ADDRESS="127.0.0.1:8081"
      EVCORE_PUBLIC_URL="http://localhost:8081"

      # Who signs the users in. Without these lines, the formula evcore-zitadel
      # does. What another OpenID Connect provider needs:
      # https://github.com/evcorehq/evcore/blob/main/docs/design.md#a-provider-of-your-own
      #EVCORE_OIDC_ISSUER="https://<provider>"
      #EVCORE_OIDC_CLIENT_ID="csms"
      #EVCORE_OIDC_CLIENT_SECRET=""

      # Where the stations connect: ws://<this computer>:9000/<station id>.
      OCPP_STATION_LISTEN_ADDRESS=":9000"
    SHELL
    # It can hold passwords.
    chmod 0600, "evcore.env"
    (etc/"evcore").install "evcore.env"

    (bin/"evcore-csms").write <<~SHELL
      #!/bin/sh
      # Runs a command of the CSMS, such as "evcore-csms token list".
      set -eu
      [ "$#" -gt 0 ] || set -- help
      set -a
      . "#{etc}/evcore/evcore.env"
      set +a
      exec "#{opt_libexec}/csms" "$@"
    SHELL

    (libexec/"evcore").write <<~SHELL
      #!/bin/sh
      # Starts the queue, creates the database, and runs the engine, the gateway,
      # the sign-in and the CSMS. It ends when one of them ends, but for the
      # sign-in: charging does not need it.
      set -eu

      settings="#{etc}/evcore"
      run="#{var}/run/evcore"
      set -a
      . "${settings}/evcore.env"
      EVCORE_WEB_DIR="#{opt_pkgshare}/web"
      set +a

      programs=
      sign_in=
      trap 'kill ${programs} ${sign_in} 2>/dev/null || true; wait' EXIT
      trap 'exit 0' INT TERM

      mkdir -p "${run}" "#{var}/lib/evcore/queue"
      chmod 0700 "${run}" "#{var}/lib/evcore"
      rm -f "${run}/signed-in"

      if [ "${OCPP_QUEUE_URL}" = "unix://${run}/queue.sock" ]; then
        "#{formula_opt_bin("valkey")}/valkey-server" "#{opt_pkgshare}/queue.conf" &
        programs="$!"
      fi

      if [ "${OCPP_DATABASE_URL}" = postgres://localhost:5432/evcore ]; then
        postgres="#{formula_opt_bin("postgresql@18")}"
        until "${postgres}/pg_isready" -q -h localhost -d postgres; do
          echo "evcore: waiting for PostgreSQL. Run: brew services start postgresql@18"
          sleep 5
        done
        if [ -z "$("${postgres}/psql" -w -h localhost -d postgres -XtAc \\
          "SELECT 1 FROM pg_database WHERE datname = 'evcore'")" ]; then
          "${postgres}/createdb" -w -h localhost evcore
        fi
      fi

      if [ -z "${OCPP_API_TOKEN:-}" ]; then
        if [ ! -s "${settings}/token" ]; then
          (umask 077 && od -An -N32 -tx1 /dev/urandom | tr -d ' \\n' >"${settings}/token")
        fi
        OCPP_API_TOKEN="$(cat "${settings}/token")"
        export OCPP_API_TOKEN
      fi

      env -u EVCORE_OIDC_CLIENT_SECRET "#{opt_libexec}/ocpp" &
      programs="${programs} $!"
      # The token and the database are not for the gateway.
      env -u OCPP_API_TOKEN -u OCPP_DATABASE_URL -u EVCORE_OIDC_CLIENT_SECRET \\
        "#{opt_libexec}/ocpp-gateway" &
      programs="${programs} $!"

      zitadel="#{HOMEBREW_PREFIX}/opt/evcore-zitadel/bin/evcore-zitadel"
      if [ -n "${EVCORE_OIDC_ISSUER:-}" ] || [ ! -x "${zitadel}" ]; then
        zitadel=
      fi
      if [ -n "${zitadel}" ]; then
        "${zitadel}" run &
        sign_in="$!"
        while [ ! -e "${run}/signed-in" ] && kill -0 "${sign_in}" 2>/dev/null; do
          sleep 1
        done
        if [ -s "${settings}/sign-in.env" ]; then
          set -a
          . "${settings}/sign-in.env"
          set +a
        fi
      fi
      "#{opt_libexec}/csms" &
      programs="${programs} $!"

      while :; do
        for program in ${programs}; do
          kill -0 "${program}" 2>/dev/null || exit 1
        done
        if [ -n "${zitadel}" ] && ! kill -0 "${sign_in}" 2>/dev/null; then
          # Without its settings, the CSMS has to start again too.
          [ -s "${settings}/sign-in.env" ] || exit 1
          "${zitadel}" run &
          sign_in="$!"
          sleep 5
        fi
        sleep 1
      done
    SHELL
    chmod 0755, [bin/"evcore-csms", libexec/"evcore"]
  end

  def caveats
    <<~EOS
      EVcore is in development, and not ready for production.

      The formula evcore-zitadel signs the users in. Install it before the first
      start:
        brew install evcore-zitadel
        brew services start postgresql@18
        brew services start evcore

      Then open http://localhost:8081. The user is admin, and the first password is
      in the file
        #{etc}/evcore/first-password

      Do not run it next to ocpp or ocpp-server: they use the same ports.
    EOS
  end

  service do
    run opt_libexec/"evcore"
    keep_alive true
    log_path var/"log/evcore.log"
    error_log_path var/"log/evcore.log"
  end

  test do
    system "sh", "-n", libexec/"evcore"
    assert_path_exists pkgshare/"web/index.html"
    # It makes a certificate authority, which needs no database.
    system bin/"evcore-csms", "authority", "create", testpath, "localhost"
    assert_path_exists testpath/"authority.crt"
  end
end
