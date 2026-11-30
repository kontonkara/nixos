# The TUI turns away accounts whose backend profile it does not recognise:
# a login gate and a backend-profile gate, plus a hub flag in the same
# binary. gates.py NOPs those branches after install; it fails the build
# when the byte patterns move, so a version bump cannot silently ship the
# gates again.
{
  antigravity-cli,
  python3,
}:

antigravity-cli.overrideAttrs (old: {
  nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ python3 ];
  postInstall = (old.postInstall or "") + ''
    python3 ${./gates.py} agy $out/bin/agy
  '';
})
