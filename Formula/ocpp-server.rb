class OcppServer < Formula
  desc "Engine for OCPP with its database and queue on this computer"
  homepage "https://github.com/evcorehq/ocpp"
  # The formula has no files of its own, and Homebrew needs a download.
  url "https://github.com/evcorehq/ocpp/releases/download/v0.11.1/checksums.txt"
  sha256 "12fabf0b002d5cf184bbea2b00d9ad29a5b59da051c83ac979b9a582e45295bf"
  license "MIT"

  depends_on "evcorehq/tap/ocpp"
  depends_on "postgresql@18"
  depends_on "valkey"

  def install
    (pkgshare/"queue.conf").write <<~EOS
      # The queue between the core and the gateway: a Valkey server for them only.
      # No network. Each message goes to the disk.
      port 0
      unixsocket #{var}/run/ocpp/queue.sock
      unixsocketperm 700
      dir #{var}/lib/ocpp-queue
      appendonly yes
      save ""
      maxmemory-policy noeviction
    EOS

    (libexec/"ocpp-server").write <<~SHELL
      #!/bin/sh
      # Starts the queue, creates the database, and runs the engine.
      set -eu

      set -a
      . "#{etc}/ocpp/ocpp.env"
      OCPP_SETTINGS_READ=1
      set +a

      trap 'kill ${engine:-} ${queue:-} 2>/dev/null || true; wait' EXIT
      trap 'exit 0' INT TERM

      if [ -z "${OCPP_QUEUE_URL:-}" ]; then
        mkdir -p "#{var}/run/ocpp" "#{var}/lib/ocpp-queue"
        chmod 0700 "#{var}/run/ocpp" "#{var}/lib/ocpp-queue"
        "#{formula_opt_bin("valkey")}/valkey-server" "#{opt_pkgshare}/queue.conf" &
        queue=$!
        export OCPP_QUEUE_URL="unix://#{var}/run/ocpp/queue.sock"
      fi

      if [ -z "${OCPP_DATABASE_URL:-}" ]; then
        postgres="#{formula_opt_bin("postgresql@18")}"
        until "${postgres}/pg_isready" -q -h localhost -d postgres; do
          echo "ocpp-server: waiting for PostgreSQL. Run: brew services start postgresql@18"
          sleep 5
        done
        if [ -z "$("${postgres}/psql" -w -h localhost -d postgres -XtAc \\
          "SELECT 1 FROM pg_database WHERE datname = 'ocpp'")" ]; then
          "${postgres}/createdb" -w -h localhost ocpp
        fi
        export OCPP_DATABASE_URL="postgres://localhost:5432/ocpp"
      fi

      "#{formula_opt_libexec("evcorehq/tap/ocpp")}/ocpp-engine" &
      engine=$!
      while kill -0 "${engine}" 2>/dev/null \\
        && { [ -z "${queue:-}" ] || kill -0 "${queue}" 2>/dev/null; }; do
        sleep 1
      done
      exit 1
    SHELL
    chmod 0755, libexec/"ocpp-server"
  end

  def caveats
    <<~EOS
      Start the database, then the engine:
        brew services start postgresql@18
        brew services start ocpp-server

      Stations connect to ws://<this computer>:9000/<station id>. The API is on
      http://localhost:8080, and its token is in
        #{etc}/ocpp/token

      Do not start the service ocpp too: ocpp-server runs the same engine.
    EOS
  end

  service do
    run opt_libexec/"ocpp-server"
    keep_alive true
    log_path var/"log/ocpp.log"
    error_log_path var/"log/ocpp.log"
  end

  test do
    system "sh", "-n", libexec/"ocpp-server"
    assert_match "appendonly yes", (pkgshare/"queue.conf").read
  end
end
