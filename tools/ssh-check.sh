#!/bin/sh
# Verify that SSH is reachable and password authentication succeeds.
# Usage: JP_PASSWORD=... sh ssh-check.sh [host] [user]
set -eu
HOST="${1:-10.0.0.2}"
USER_NAME="${2:-root}"
if [ -z "${JP_PASSWORD:-}" ]; then
	echo "JP_PASSWORD not set" >&2
	exit 2
fi
ASK="$(mktemp)"
trap 'rm -f "$ASK"' EXIT
cat > "$ASK" <<'EOF'
#!/bin/sh
printf '%s\n' "$JP_PASSWORD"
EOF
chmod 700 "$ASK"
SSH_ASKPASS="$ASK" SSH_ASKPASS_REQUIRE=force DISPLAY=:0 setsid -w ssh \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o PreferredAuthentications=password -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 -o ConnectTimeout=5 \
  "$USER_NAME@$HOST" 'echo SSH_AUTH_OK'
