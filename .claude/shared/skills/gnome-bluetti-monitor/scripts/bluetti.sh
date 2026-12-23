#!/usr/bin/env bash
# Bateria da estação de energia Bluetti na barra do GNOME (extensão Bluetti Monitor, via Bluetooth LE).
# Modelos com BLE criptografado (EB3A, AC180, AC70...) usam o daemon opcional da extensão.
# Idempotente, sem sudo. Uso: bluetti.sh [--dry-run] [--address MAC] [--model MODELO] [--no-daemon] [--src DIR]
set -euo pipefail

REPO_URL=https://github.com/boglab33/bluetti-gnome.git
UUID=bluetti-monitor@boglab33.github.io
SRC="$HOME/.local/src/bluetti-gnome"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}/bluetti-monitor/config.toml"
DRY_RUN=0
ADDRESS=""
MODEL=""
ENCRYPTED=""
USE_DAEMON=1

usage() {
  cat <<'EOF'
Uso: bluetti.sh [opções]
  --dry-run         só mostra o que seria feito (o scan Bluetooth roda mesmo assim: é só leitura)
  --address MAC     endereço BLE da estação (padrão: a primeira Bluetti achada no scan)
  --model MODELO    modelo (ex.: EB3A); obrigatório junto com --address
  --encrypted       com --address: a estação usa BLE criptografado
  --no-daemon       nunca instala o daemon (modelos sem criptografia não precisam)
  --src DIR         onde clonar a extensão (padrão: ~/.local/src/bluetti-gnome)
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --address) ADDRESS=${2:?}; shift ;;
    --model) MODEL=${2:?}; shift ;;
    --encrypted) ENCRYPTED=true ;;
    --no-daemon) USE_DAEMON=0 ;;
    --src) SRC=${2:?}; shift ;;
    -h | --help) usage; exit 0 ;;
    *) echo "opção desconhecida: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

run() {
  echo "+ $*"
  if [ "$DRY_RUN" = 0 ]; then "$@"; fi
}

for bin in gnome-shell gjs git python3 bluetoothctl; do
  command -v "$bin" >/dev/null || { echo "falta '$bin' (é GNOME com BlueZ?)" >&2; exit 1; }
done
if [ -n "$ADDRESS" ] && [ -z "$MODEL" ]; then
  echo "--address precisa de --model" >&2; exit 2
fi

# 1. Código da extensão (ainda em revisão no extensions.gnome.org: instala do GitHub).
echo "== Extensão: $SRC"
if [ -d "$SRC/.git" ]; then
  run git -C "$SRC" checkout -q -- .   # desfaz o ajuste de shell-version da rodada anterior
  run git -C "$SRC" pull -q --ff-only
else
  run mkdir -p "$(dirname "$SRC")"
  run git clone -q "$REPO_URL" "$SRC"
fi

# 2. Versão do GNOME. O metadata declara só as versões testadas pelo autor; fora delas o GNOME
#    marca a extensão como OUT OF DATE e não carrega. Acrescenta a versão atual (não testada).
SHELL_MAJOR=$(gnome-shell --version | grep -oE '[0-9]+' | head -1)
META="$SRC/extension/$UUID/metadata.json"
if [ -f "$META" ] && ! grep -q "\"$SHELL_MAJOR\"" "$META"; then
  echo "== GNOME $SHELL_MAJOR fora do shell-version do metadata: acrescentando (versão não testada pelo autor)"
  if [ "$DRY_RUN" = 0 ]; then
    python3 -I - "$META" "$SHELL_MAJOR" <<'EOF'
import json, sys
path, major = sys.argv[1], sys.argv[2]
with open(path) as f:
    meta = json.load(f)
meta["shell-version"] = sorted(set(meta["shell-version"]) | {major}, key=int)
with open(path, "w") as f:
    json.dump(meta, f, indent=2, ensure_ascii=False)
    f.write("\n")
EOF
  fi
fi

# 3. Achar a estação. A Bluetti aceita uma conexão BLE por vez: feche o app BLUETTI no celular.
if [ -z "$ADDRESS" ]; then
  echo "== Procurando a estação por Bluetooth (até 45 s)"
  if [ -d "$SRC" ]; then
    LINE=$( (cd "$SRC" && timeout 60 gjs -m tools/read-station.js scan 2>/dev/null) | grep -m1 -E '^([0-9A-F]{2}:){5}[0-9A-F]{2} ' || true)
  else
    echo "(dry-run sem o clone: o scan roda na execução de verdade)"
    exit 0
  fi
  if [ -z "$LINE" ]; then
    echo "Nenhuma Bluetti encontrada (desligada, longe ou conectada ao app). Pulando; rode de novo depois," >&2
    echo "ou passe --address MAC --model MODELO [--encrypted]." >&2
    exit 0
  fi
  echo "$LINE"
  ADDRESS=$(awk '{print $1}' <<<"$LINE")
  MODEL=$(grep -oE 'model=[^ ]+' <<<"$LINE" | cut -d= -f2)
  ENCRYPTED=$(grep -oE 'encrypted=[^ ]+' <<<"$LINE" | cut -d= -f2)
fi
ENCRYPTED=${ENCRYPTED:-false}
echo "== Estação: $MODEL em $ADDRESS (BLE criptografado: $ENCRYPTED)"

# 4. Instalar. Criptografado → daemon Python (bluetti-bt-lib) faz o handshake e publica no D-Bus.
if [ "$ENCRYPTED" = true ] && [ "$USE_DAEMON" = 1 ]; then
  if [ -f "$CFG" ]; then
    grep -q "\"$ADDRESS\"" "$CFG" || echo "AVISO: $CFG já existe com outro endereço; não mexi nele." >&2
  else
    echo "== Config do daemon: $CFG"
    if [ "$DRY_RUN" = 0 ]; then
      mkdir -p "$(dirname "$CFG")"
      cat >"$CFG" <<EOF
# Bluetti monitor daemon (gerado por gnome-bluetti-monitor/scripts/bluetti.sh)
address = "$ADDRESS"
model = "$MODEL"
interval = 5          # segundos entre leituras (uma leitura leva ~4 s)
encryption = true     # modelo criptografado: só leitura, sem os botões de saída
EOF
    fi
  fi
  run bash "$SRC/install.sh" --with-daemon
else
  [ "$ENCRYPTED" = true ] && echo "AVISO: estação criptografada com --no-daemon: a extensão sozinha não vai ler." >&2
  run bash "$SRC/install.sh"
fi

# 5. Conferir o daemon (a extensão em si só sobe no próximo login).
if [ "$DRY_RUN" = 0 ] && [ "$ENCRYPTED" = true ] && [ "$USE_DAEMON" = 1 ]; then
  echo "== Conferindo o daemon (a primeira leitura leva até ~40 s)"
  for _ in $(seq 12); do
    STATE=$(busctl --user call io.github.BluettiMonitor /io/github/BluettiMonitor \
      io.github.BluettiMonitor GetState 2>/dev/null || true)
    if grep -q '\\"connected\\": true' <<<"$STATE"; then
      echo "conectado, bateria em $(grep -oE 'soc[^0-9]*[0-9]+' <<<"$STATE" | grep -oE '[0-9]+$')%"
      break
    fi
    sleep 5
  done
  grep -q '\\"connected\\": true' <<<"${STATE:-}" ||
    echo "AVISO: o daemon ainda não conectou. Veja: journalctl --user -u bluetti-monitor.service" >&2
fi

echo
echo "Pronto. Faça logout/login (no Wayland a extensão só carrega numa sessão nova), depois"
echo "confira o ícone de bateria e o percentual na barra do topo."
