class Ocpp < Formula
  desc "Engine for the CSMS side of OCPP: core and gateway"
  homepage "https://github.com/evcorehq/ocpp"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/evcorehq/ocpp/releases/download/v0.11.1/ocpp_0.11.1_darwin_arm64.tar.gz"
      sha256 "5e7cbfe94db853e9c2fe8d66cc6e64e696cb222380252361f15099dbd011e377"
    end
    on_intel do
      url "https://github.com/evcorehq/ocpp/releases/download/v0.11.1/ocpp_0.11.1_darwin_amd64.tar.gz"
      sha256 "171627ce3a8bbdfa2812750718abb882e88f4903ccce0c26b886fb4813b31a5d"
    end
  end
  on_linux do
    on_arm do
      url "https://github.com/evcorehq/ocpp/releases/download/v0.11.1/ocpp_0.11.1_linux_arm64.tar.gz"
      sha256 "4f19fdf55ec01ccc1160371bae04918964e92a811cf131f11df1e7f9a43cf1fa"
    end
    on_intel do
      url "https://github.com/evcorehq/ocpp/releases/download/v0.11.1/ocpp_0.11.1_linux_amd64.tar.gz"
      sha256 "a3d122207082d097b0fed01d2f8466d0d661f08d7de748f0a194c2350b4cc403"
    end
  end

  def install
    bin.install "ocpp", "ocpp-gateway"

    (buildpath/"ocpp.env").write <<~SHELL
      # Settings of the OCPP engine, for the core and the gateway. After a change,
      # restart the service. Every setting:
      # https://github.com/evcorehq/ocpp/blob/main/docs/design.md#settings

      # The database, on PostgreSQL 16 or later, and the queue, on Valkey or Redis.
      # The service ocpp-server sets both to servers on this computer.
      #OCPP_DATABASE_URL="postgres://<user>:<password>@<host>:5432/ocpp"
      #OCPP_QUEUE_URL="rediss://<user>:<password>@<host>:6379/0"

      # The secret that the CSMS sends with each request to the API. Without it, the
      # first start makes one in the file "token" of this folder.
      #OCPP_API_TOKEN=""

      # Where the CSMS connects, and where the stations connect.
      OCPP_API_LISTEN_ADDRESS="127.0.0.1:8080"
      OCPP_STATION_LISTEN_ADDRESS=":9000"

      # The Decider service of your CSMS. Without one, the engine gives the
      # fallback answers of the spec: a BootNotification gets "Pending".
      #OCPP_DECIDER_ADDRESS="127.0.0.1:8081"
    SHELL
    # It can hold passwords.
    chmod 0600, "ocpp.env"
    (etc/"ocpp").install "ocpp.env"

    (libexec/"ocpp-engine").write <<~SHELL
      #!/bin/sh
      # Runs the core and the gateway, and ends when one of them ends.
      set -eu

      # ocpp-server reads the settings itself, and completes the empty ones.
      if [ -z "${OCPP_SETTINGS_READ:-}" ]; then
        set -a
        . "#{etc}/ocpp/ocpp.env"
        set +a
      fi

      if [ -z "${OCPP_API_TOKEN:-}" ]; then
        token="#{etc}/ocpp/token"
        if [ ! -s "${token}" ]; then
          (umask 077 && od -An -N32 -tx1 /dev/urandom | tr -d ' \\n' >"${token}")
        fi
        OCPP_API_TOKEN="$(cat "${token}")"
        export OCPP_API_TOKEN
      fi

      "#{opt_bin}/ocpp" &
      core=$!
      # The token and the database are for the core only.
      env -u OCPP_API_TOKEN -u OCPP_DATABASE_URL "#{opt_bin}/ocpp-gateway" &
      gateway=$!
      trap 'kill "${core}" "${gateway}" 2>/dev/null || true; wait' EXIT
      trap 'exit 0' INT TERM

      while kill -0 "${core}" 2>/dev/null && kill -0 "${gateway}" 2>/dev/null; do
        sleep 1
      done
      exit 1
    SHELL
    chmod 0755, libexec/"ocpp-engine"
  end

  def caveats
    <<~EOS
      The engine needs a database and a queue. To run both on this computer:
        brew install ocpp-server

      For servers on other hosts, set OCPP_DATABASE_URL and OCPP_QUEUE_URL in
        #{etc}/ocpp/ocpp.env
      Then start the service ocpp.
    EOS
  end

  service do
    run opt_libexec/"ocpp-engine"
    keep_alive true
    log_path var/"log/ocpp.log"
    error_log_path var/"log/ocpp.log"
  end

  test do
    # Without its settings, the core names the first one that is missing.
    assert_match "OCPP_", shell_output("#{bin}/ocpp 2>&1", 1)
  end
end
