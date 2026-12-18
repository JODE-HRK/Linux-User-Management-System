#!/usr/bin/env bash
# Install usermgr.
#
#   curl -fsSL https://raw.githubusercontent.com/JODE-HRK/Linux-User-Management-System/main/install.sh | sudo bash
#   curl -fsSL .../install.sh | sudo bash -s -- --service       # also start it at boot (systemd)
#   curl -fsSL .../install.sh | sudo bash -s -- --service --public --address 203.0.113.7
#                                                               # ...reachable from other computers over HTTPS
# Options:
#   --prefix DIR     where to put the command (default: /usr/local/bin as root, ~/.local/bin otherwise)
#   --service        run it as a systemd service that starts at boot (needs root)
#   --public         with --service: reachable from other computers over HTTPS (self-signed certificate)
#   --address IP     with --public: the server's public IP or name, for the link (cloud servers)
#   --allow-ip IPs   with --public: only these addresses/networks may connect, e.g. 198.51.100.7,10.0.0.0/8
#   --port N         port for the service (default 8787)
#   --uninstall      remove the command and the service (the audit log is kept)
set -euo pipefail

RAW="https://raw.githubusercontent.com/JODE-HRK/Linux-User-Management-System/main/usermgr"
UNIT=/etc/systemd/system/usermgr.service
CONF=/etc/usermgr
prefix=""; service=0; uninstall=0; port=8787; public=0; extra=""

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) prefix="$2"; shift 2 ;;
    --prefix=*) prefix="${1#*=}"; shift ;;
    --service) service=1; shift ;;
    --public) public=1; shift ;;
    --address|--allow-ip)
      [[ "${2:-}" =~ ^[A-Za-z0-9.:/,-]+$ ]] || { echo "$1 needs a value like 203.0.113.7" >&2; exit 2; }
      extra="$extra $1 $2"; shift 2 ;;
    --port) port="$2"; shift 2 ;;
    --port=*) port="${1#*=}"; shift ;;
    --uninstall) uninstall=1; shift ;;
    -h|--help) sed -n '2,17p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
done

is_root=0; [ "$(id -u)" -eq 0 ] && is_root=1
if [ -z "$prefix" ]; then
  if [ $is_root = 1 ]; then prefix=/usr/local/bin; else prefix="$HOME/.local/bin"; fi
fi
case "$port" in ''|*[!0-9]*) echo "--port needs a number" >&2; exit 2 ;; esac

if [ $uninstall = 1 ]; then
  if [ -f "$UNIT" ]; then
    [ $is_root = 1 ] || { echo "Removing the service needs root: run with sudo." >&2; exit 1; }
    systemctl disable --now usermgr.service >/dev/null 2>&1 || true
    rm -f "$UNIT"; systemctl daemon-reload
    rm -rf "$CONF"
    echo "Removed the usermgr service."
  fi
  rm -f "$prefix/usermgr"
  echo "Removed $prefix/usermgr. The audit log /var/log/usermgr.log and backups in /var/backups/usermgr were kept."
  exit 0
fi

if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))' 2>/dev/null; then
  echo "usermgr needs Python 3.8 or newer (python3)." >&2; exit 1
fi
for c in useradd usermod chpasswd gpasswd; do
  PATH="$PATH:/usr/sbin:/sbin" command -v "$c" >/dev/null || echo "Note: $c is missing; install the 'shadow' / 'passwd' package to make changes." >&2
done

mkdir -p "$prefix"
here="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" 2>/dev/null && pwd || echo .)"
if [ -f "$here/usermgr" ] && [ -f "$here/install.sh" ]; then
  install -m 755 "$here/usermgr" "$prefix/usermgr"            # running from a clone
else
  tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
  if command -v curl >/dev/null; then curl -fsSL "$RAW" -o "$tmp"; else wget -qO "$tmp" "$RAW"; fi
  python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$tmp" || { echo "Download looks broken, try again." >&2; exit 1; }
  install -m 755 "$tmp" "$prefix/usermgr"
fi
echo "Installed $prefix/usermgr ($("$prefix/usermgr" --version | cut -d' ' -f1,2))."
case ":$PATH:" in *":$prefix:"*) ;; *) echo "Note: $prefix is not in your PATH. Add it, or run $prefix/usermgr" ;; esac

if [ $service = 0 ]; then
  echo
  echo "Start it with:   sudo usermgr        (then open the link it prints)"
  echo "Or always on:    re-run this installer with --service"
  exit 0
fi

[ $is_root = 1 ] || { echo "--service needs root: run with sudo." >&2; exit 1; }
command -v systemctl >/dev/null && [ -d /run/systemd/system ] || { echo "--service needs systemd." >&2; exit 1; }
protect=""
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then protect=" --protect $SUDO_USER"; fi
install -d -m 700 "$CONF"
rm -f "$CONF/server.json"
[ -s "$CONF/token" ] || { python3 -c 'import secrets; print(secrets.token_urlsafe(24))' > "$CONF/token"; chmod 600 "$CONF/token"; }
cat > "$UNIT" <<EOF
[Unit]
Description=usermgr: web page to manage Linux users
Documentation=https://github.com/JODE-HRK/Linux-User-Management-System
After=network.target

[Service]
ExecStart=$prefix/usermgr serve --port $port --token-file $CONF/token$protect$( [ $public = 1 ] && echo " --public")$extra
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable usermgr.service >/dev/null 2>&1
systemctl restart usermgr.service
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$CONF/server.json" ] && break; sleep 0.5; done
if systemctl is-active --quiet usermgr.service; then
  echo
  echo "usermgr is running as a service and starts at boot. Open (keep this link private):"
  echo
  "$prefix/usermgr" url | sed 's/^/  /'
  echo
  if [ $public = 1 ]; then
    echo "The certificate is self-made: the browser warns once. Click Advanced, then Proceed."
    [[ "$extra" == *--address* ]] || echo "On a cloud server, use its public IP in the link (or re-run with --address PUBLIC-IP)."
    echo "Allow TCP port $port in the firewall; on a cloud server also in the provider's web console (firewall / security group)."
    [[ "$extra" == *--allow-ip* ]] || echo "Tip: re-run with --allow-ip YOUR.IP so only you can reach the page."
  else
    echo "From your computer, tunnel first:  ssh -L $port:127.0.0.1:$port ${SUDO_USER:-you}@$(hostname)"
    echo "(or re-run with --public to open it directly over HTTPS)"
  fi
  echo "Show the link again:  sudo usermgr url"
  echo "New key (old links stop working):  sudo rm $CONF/token && sudo systemctl restart usermgr"
  [ -n "$protect" ] && echo "Your account ($SUDO_USER) is protected: the page can't lock or delete it."
else
  echo "The service didn't start. See: journalctl -u usermgr -n 30" >&2; exit 1
fi
