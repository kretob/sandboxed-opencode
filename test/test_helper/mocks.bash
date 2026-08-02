#!/usr/bin/env bash
# Shared mock helpers for stubbing external commands in bats tests.

mock_docker() {
  mkdir -p "$BATS_FILE_TMPDIR/bin"
  cat > "$BATS_FILE_TMPDIR/bin/docker" <<'INNER_EOF'
#!/usr/bin/env bash
echo "docker called with: $@"
exit 0
INNER_EOF
  chmod +x "$BATS_FILE_TMPDIR/bin/docker"
  export PATH="$BATS_FILE_TMPDIR/bin:$PATH"
}

mock_sudo() {
  # Pass-through mock: just exec the command that was passed to sudo,
  # ignoring any sudo-specific flags (-n, -E, -u, etc.) since real
  # privilege escalation isn't needed/available in tests.
  mkdir -p "$BATS_FILE_TMPDIR/bin"
  cat > "$BATS_FILE_TMPDIR/bin/sudo" <<'INNER_EOF'
#!/usr/bin/env bash
exec "$@"
INNER_EOF
  chmod +x "$BATS_FILE_TMPDIR/bin/sudo"
  export PATH="$BATS_FILE_TMPDIR/bin:$PATH"
}
