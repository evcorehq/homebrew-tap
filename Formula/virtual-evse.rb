class VirtualEvse < Formula
  desc "Virtual charging stations for testing OCPP central systems"
  homepage "https://evcorehq.github.io/virtual-evse/"
  # A clone, because vevse reads its version from the tag, and starts the image
  # of the same release.
  url "https://github.com/evcorehq/virtual-evse.git",
      tag:      "v0.6.0",
      revision: "19f1d3d5059aee594489c6c06beedc0e5b6e843f"
  license "MIT"

  depends_on "go" => :build

  def install
    system "go", "build", "-buildvcs=true", *std_go_args(output: bin/"vevse"), "./cmd/vevse"
    generate_completions_from_executable(bin/"vevse", "completion")
    pkgshare.install "examples"
  end

  def caveats
    <<~EOS
      Each station is a container, so vevse needs Docker, such as Docker Desktop.
      The examples are in
        #{opt_pkgshare}/examples
    EOS
  end

  test do
    assert_match "v#{version}", shell_output("#{bin}/vevse --version")
  end
end
