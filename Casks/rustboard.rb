cask "rustboard" do
  version "0.2.1"
  on_macos do
    sha256 arm: "e5f8067fac52c745d5629a076dfd8efb98a6763c3b198098c2f4c65b97ae9271", intel: "7f12db3ad222bc25806350c3b5aed16c496b38fabdbccac9356a11d3d3670b59"
    arch arm: "arm64", intel: "x86_64"
    url "https://github.com/myhades/rustboard/releases/download/v0.2.1/rustboard-#{version}-macos-#{arch}.tar.gz"
    name "Rustboard"
    desc "Native clipboard sync with lazy file transfer"
    homepage "https://github.com/myhades/rustboard"
    depends_on macos: :ventura
    depends_on formula: "python@3.13"
  
    installer script: {
      executable: "/bin/bash",
      args: ["#{staged_path}/platforms/macos/scripts/install.sh", "--no-path"],
      sudo: false,
    }
    binary "#{Dir.home}/Library/Application Support/Rustboard/bin/rustboard"
    postflight_steps do
      remove "bin/rustboard"
    end
    uninstall script: {
      executable: "/bin/bash",
      args: ["#{staged_path}/platforms/macos/scripts/uninstall.sh"],
      sudo: false,
    }
    zap script: {
      executable: "/bin/bash",
      args: ["#{staged_path}/platforms/macos/scripts/purge.sh"],
      sudo: false,
    }
  end
  on_linux do
    sha256 "88fa697e01e2c2453833a70f7b86bb9d0ad79cb855f02a4272d073ca706e6082"
    url "https://github.com/myhades/rustboard/releases/download/v0.2.1/rustboard-0.2.1-linux-x86_64.tar.gz"
    name "Rustboard"
    desc "Native clipboard sync with lazy file transfer"
    homepage "https://github.com/myhades/rustboard"
    depends_on :linux
    depends_on arch: :intel
    depends_on formula: ["libsecret", "glib", "dbus", "patchelf"]
  
    installer script: {
      executable: "/bin/sh",
      args: ["#{staged_path}/platforms/linux/scripts/install.sh", "#{staged_path}/bin", "--no-path", "#{HOMEBREW_PREFIX}"],
      sudo: false,
    }
    binary "#{Dir.home}/.local/lib/rustboard/rustboard"
    uninstall script: {
      executable: "/bin/sh",
      args: ["#{staged_path}/platforms/linux/scripts/uninstall.sh"],
      sudo: false,
    }
    zap script: {
      executable: "/bin/sh",
      args: ["#{staged_path}/platforms/linux/scripts/purge.sh", "#{HOMEBREW_PREFIX}/bin/secret-tool"],
      sudo: false,
    }
  end
end
