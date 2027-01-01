class EvcoreZitadel < Formula
  desc "Sign-in of EVcore: Zitadel with the settings that EVcore needs"
  homepage "https://github.com/evcorehq/evcore-zitadel"
  # In development: a commit of main that passed its tests, before the release.
  url "https://github.com/evcorehq/evcore-zitadel.git",
      revision: "e714fb3ec68021b9edb4370b4789198ffb9d4dd0"
  version "4.23.2-1-pre.1798818502"
  # Zitadel has the first licence, and the files around it the other.
  license all_of: ["AGPL-3.0-only", "MIT"]

  depends_on "evcorehq/tap/evcore"
  depends_on "jq"
  depends_on "postgresql@18"

  # The official program, without changes.
  resource "zitadel" do
    on_macos do
      on_arm do
        url "https://github.com/zitadel/zitadel/releases/download/v4.23.2/zitadel-darwin-arm64.tar.gz"
        sha256 "ae58ad96fe1ddc4532cfad4724a7c84cacd5b66c8e7a1cc11ebac29b6e60eceb"
      end
      on_intel do
        url "https://github.com/zitadel/zitadel/releases/download/v4.23.2/zitadel-darwin-amd64.tar.gz"
        sha256 "0e2bd38bb2f0aa6bbd21fcebb6620b1dc7233507b7e36b8e1dd9fedaec4052d8"
      end
    end
    on_linux do
      on_arm do
        url "https://github.com/zitadel/zitadel/releases/download/v4.23.2/zitadel-linux-arm64.tar.gz"
        sha256 "d11fe800d549ac5186807969f4262b186ed97b908a96c7a7fb036c9588adccd6"
      end
      on_intel do
        url "https://github.com/zitadel/zitadel/releases/download/v4.23.2/zitadel-linux-amd64.tar.gz"
        sha256 "ef8845f856a2b02d934db0c9a48586db9a600dab71d2f620e4aa145a5a8a577b"
      end
    end
  end

  def install
    resource("zitadel").stage do
      libexec.install "zitadel"
      (share/"licenses/evcore-zitadel").install "LICENSE" => "LICENSE-zitadel"
    end

    inreplace "packaging/first-start.yaml", "/var/lib/evcore-zitadel/first-start/token",
              "#{var}/lib/evcore/zitadel/first-token"
    pkgshare.install "packaging/first-start.yaml", "packaging/zitadel.yaml"
    libexec.install "packaging/scripts/api.sh"

    (bin/"evcore-zitadel").write <<~SHELL
      #!/bin/sh
      # Runs the Zitadel of EVcore. The service evcore starts it.
      #
      #   evcore-zitadel run                  prepare Zitadel, and run it
      #   evcore-zitadel new-admin-password   give the user admin a new password
      set -eu

      settings="#{etc}/evcore"
      evcore_settings="${settings}/evcore.env"
      sign_in="${settings}/sign-in.env"
      # The key of the secrets in the database, and the token of this script.
      keys="#{var}/lib/evcore/zitadel"
      address=127.0.0.1:8083
      see_log="#{var}/log/evcore.log"
      . "#{opt_libexec}/api.sh"

      command="${1:-}"
      case "${command}" in
        run | new-admin-password) ;;
        *) echo "usage: evcore-zitadel run | new-admin-password" >&2; exit 2 ;;
      esac

      answer="$(mktemp)"
      zitadel=
      trap 'rm -f "${answer}"; kill ${zitadel} 2>/dev/null || true; wait' EXIT
      trap 'exit 0' INT TERM
      read_address

      if [ "${command}" = new-admin-password ]; then
        [ -s "${keys}/setup-token" ] || fail "start the service evcore first"
        new_admin_password
        exit
      fi

      umask 077
      mkdir -p "${keys}"
      if [ ! -s "${keys}/masterkey" ]; then
        random 16 >"${keys}/masterkey.new"
        mv "${keys}/masterkey.new" "${keys}/masterkey"
      fi

      if [ -z "${ZITADEL_DATABASE_POSTGRES_DSN:-}" ]; then
        postgres="#{formula_opt_bin("postgresql@18")}"
        if [ -z "$("${postgres}/psql" -w -h localhost -d postgres -XtAc \\
          "SELECT 1 FROM pg_database WHERE datname = 'evcore-zitadel'")" ]; then
          "${postgres}/createdb" -w -h localhost evcore-zitadel
        fi
        ZITADEL_DATABASE_POSTGRES_DSN="postgres://$(id -un)@localhost:5432/evcore-zitadel?sslmode=disable"
        export ZITADEL_DATABASE_POSTGRES_DSN
      fi
      export ZITADEL_EXTERNALDOMAIN="${host}" ZITADEL_EXTERNALPORT="${port}"
      export ZITADEL_EXTERNALSECURE="${secure}"

      # The password is there until admin has a name and a role, so a start that
      # stops halfway can go on.
      if [ ! -e "${keys}/setup-token" ] && [ ! -e "${keys}/first-token" ]; then
        echo "evcore-zitadel: preparing Zitadel. This takes up to a minute."
        [ -s "${keys}/first-password" ] || random 10 >"${keys}/first-password"
        ZITADEL_FIRSTINSTANCE_ORG_HUMAN_PASSWORD="$(cat "${keys}/first-password")"
        export ZITADEL_FIRSTINSTANCE_ORG_HUMAN_PASSWORD
      fi

      "#{opt_libexec}/zitadel" init zitadel --config "#{opt_pkgshare}/zitadel.yaml"
      "#{opt_libexec}/zitadel" start-from-setup --config "#{opt_pkgshare}/zitadel.yaml" \\
        --steps "#{opt_pkgshare}/first-start.yaml" --masterkeyFile "${keys}/masterkey" &
      zitadel=$!
      wait_until_ready

      if [ -s "${keys}/first-token" ]; then
        mv "${keys}/first-token" "${keys}/setup-token"
      fi
      prepare_project
      if [ -s "${keys}/first-password" ]; then
        prepare_admin
        mv "${keys}/first-password" "${settings}/first-password"
      fi
      sign_in_settings >"${sign_in}.new"
      mv "${sign_in}.new" "${sign_in}"
      : >"#{var}/run/evcore/signed-in"

      wait "${zitadel}"
    SHELL
    chmod 0755, bin/"evcore-zitadel"
  end

  def caveats
    <<~EOS
      The service evcore runs Zitadel, so it has no service of its own. After the
      first start, the password of the user admin is in the file
        #{etc}/evcore/first-password
      For a new one, run: evcore-zitadel new-admin-password

      Zitadel listens on port 8083 of every address of this computer, and has no
      setting for it. Turn on the firewall of macOS in a network that you do not
      trust.
    EOS
  end

  test do
    system "sh", "-n", bin/"evcore-zitadel"
    assert_match "4.23.2", shell_output("#{libexec}/zitadel --version")
  end
end
