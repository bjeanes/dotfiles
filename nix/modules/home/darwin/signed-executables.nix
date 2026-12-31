# Because Nix signs binaries ad hoc, macOS ties privacy grants such as
# Accessibility to each build's cdhash. Signing a copy with a local certificate
# gives it an identity that survives rebuilds.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.signedExecutables;

  signOne = name: exe: ''
    signExecutable ${
      lib.escapeShellArgs [
        name
        exe.source
        exe.identifier
        exe.path
        (toString exe.launchdLabel)
      ]
    }
  '';
in
{
  options.signedExecutables = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule (
        { name, ... }:
        {
          options = {
            source = lib.mkOption {
              type = lib.types.str;
              description = "Executable in the Nix store to copy and sign";
            };
            identifier = lib.mkOption {
              type = lib.types.str;
              description = "Code signing identifier, e.g. the program's launchd label";
            };
            launchdLabel = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Agent to restart when the copy changes";
            };
            path = lib.mkOption {
              type = lib.types.str;
              readOnly = true;
              default = "${config.home.homeDirectory}/.local/libexec/signed/${name}";
            };
          };
        }
      )
    );
    default = { };
  };

  config = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && cfg != { }) {
    home.activation.signedExecutables = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      signingIdentity="Home Manager code signing"
      loginKeychain="$HOME/Library/Keychains/login.keychain-db"

      ensureSigningIdentity() {
        # Untrusted self-signed certificates only show up without `-v`.
        if /usr/bin/security find-identity -p codesigning "$loginKeychain" 2>/dev/null \
          | grep -Fq "\"$signingIdentity\""; then
          return
        fi
        [[ -f "$loginKeychain" ]] || return 1

        echo "Creating the \"$signingIdentity\" certificate in the login keychain" >&2
        local workDir password status=0
        workDir=$(umask 077 && mktemp -d)
        password=$(/usr/bin/openssl rand -hex 16)
        cat > "$workDir/req.cnf" <<EOF
      [req]
      distinguished_name = dn
      prompt = no
      x509_extensions = ext
      [dn]
      CN = $signingIdentity
      [ext]
      basicConstraints = critical,CA:false
      keyUsage = critical,digitalSignature
      extendedKeyUsage = critical,codeSigning
      EOF
        # Deliberately Apple's LibreSSL. `security import` and `codesign` may
        # make undocumented assumptions about the key and the PKCS#12 file,
        # which the system's own tools should meet.
        /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 36500 \
          -config "$workDir/req.cnf" -keyout "$workDir/key.pem" -out "$workDir/cert.pem" 2>/dev/null \
          && /usr/bin/openssl pkcs12 -export -inkey "$workDir/key.pem" -in "$workDir/cert.pem" \
            -out "$workDir/identity.p12" -passout "pass:$password" \
          && /usr/bin/security import "$workDir/identity.p12" -k "$loginKeychain" \
            -P "$password" -T /usr/bin/codesign >/dev/null \
          || status=$?
        rm -rf "$workDir"
        return $status
      }

      signExecutable() {
        local name=$1 source=$2 identifier=$3 target=$4 label=$5
        local marker="$target.source"
        if [[ -x "$target" && "$(cat "$marker" 2>/dev/null)" == "$source" ]]; then
          return
        fi
        if [[ -v DRY_RUN ]]; then
          echo "Would copy and sign $source to $target" >&2
          return
        fi

        mkdir -p "$(dirname "$target")"
        install -m 755 "$source" "$target.new"
        if ensureSigningIdentity \
          && /usr/bin/codesign --force --sign "$signingIdentity" --keychain "$loginKeychain" \
            --identifier "$identifier" "$target.new"; then
          mv -f "$target.new" "$target"
          printf '%s' "$source" > "$marker"
        elif [[ -x "$target" ]]; then
          echo "warning: couldn't sign $name; keeping the previous copy at $target" >&2
          rm -f "$target.new"
          return
        else
          echo "warning: couldn't sign $name; installing it unsigned, so grants won't survive rebuilds" >&2
          mv -f "$target.new" "$target"
        fi

        if [[ -n "$label" ]]; then
          /bin/launchctl kickstart -k "gui/$(id -u)/$label" 2>/dev/null || true
        fi
      }

      ${lib.concatStrings (lib.mapAttrsToList signOne cfg)}
    '';
  };
}
