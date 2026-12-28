#!/usr/bin/env bash
set -euo pipefail
umask 077
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
unset HYPERLEVEL_IMAGE COMPOSE_PROFILES
exec 9>.ops.lock
flock -n 9 || { echo "Outra operação do MVP está em andamento." >&2; exit 1; }

die() { echo "$*" >&2; exit 1; }
compose() { docker compose --project-name hyperlevel-mvp --env-file state/image.env -f compose.yaml "$@"; }
valid_image() {
  [[ "$1" =~ ^ghcr\.io/vinnyscrouth182/gohyperlevel@sha256:[a-f0-9]{64}$ ]]
}
set_image() {
  valid_image "$1" || die "Informe o digest do GHCR do fork."
  printf 'HYPERLEVEL_IMAGE=%s\n' "$1" > state/image.env.new
  mv -T state/image.env.new state/image.env
}
capacity() {
  local sample
  for sample in 1 2 3; do
    awk '/^MemAvailable:/ {exit !($2 >= 2097152)}' /proc/meminfo ||
      die "Memória disponível abaixo de 2 GiB."
    awk '/^some / {split($2, pressure, "="); exit !(pressure[2] < 1)}' /proc/pressure/memory ||
      die "Pressão de memória acima do limite operacional."
    [[ "$sample" == 3 ]] || sleep 5
  done
  df -Pk . "$(docker info --format '{{.DockerRootDir}}')" | awk 'NR > 1 && $4 < 10485760 {bad=1} END {exit bad}' ||
    die "Espaço disponível abaixo de 10 GiB."
}
health() {
  local cid limits
  cid="$(compose ps -q app)"
  [[ -n "$cid" ]] || return 1
  limits="$(docker inspect --format '{{.State.Health.Status}} {{.HostConfig.Memory}} {{.HostConfig.MemorySwap}} {{.HostConfig.NanoCpus}} {{.HostConfig.PidsLimit}}' "$cid")" || return 1
  [[ "$limits" == 'healthy 1073741824 1073741824 1000000000 128' ]] || return 1
  curl -fsS --max-time 5 http://127.0.0.1:24700/healthz >/dev/null || return 1
  curl -fsS --max-time 5 http://127.0.0.1:24700/api/version
  echo
}
start() {
  if ! compose up -d --no-build --pull never --wait --wait-timeout 120 || ! health; then
    compose stop app
    die "O MVP falhou na validação e foi parado. Consulte os logs locais."
  fi
}
snapshot_stopped() {
  local archive
  mkdir -p -m 0700 backups || return 1
  archive="$(mktemp backups/hyperlevel-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX.tar)" || return 1
  if ! tar -C state --numeric-owner -cf "$archive" image.env app.env data; then
    rm -f -- "$archive"
    return 1
  fi
  printf '%s\n' "$archive"
}

case "${1:-}" in
  install)
    [[ ! -e state ]] || die "Já existe um estado. Use update ou resume."
    valid_image "${2:-}" || die "Uso: ops.sh install IMAGEM@sha256:DIGEST"
    capacity
    [[ -z "$(ss -H -ltn 'sport = :24700')" ]] || die "Porta local 24700 ocupada."
    mkdir -m 0700 state
    install -m 0600 app.env.example state/app.env
    install -d -m 0700 -o 1000 -g 1000 state/data
    set_image "$2"
    compose pull app
    start
    ;;
  resume)
    capacity
    compose pull app
    start
    ;;
  health)
    health
    ;;
  monitor)
    compose ps
    cid="$(compose ps -q app)"
    [[ -n "$cid" ]] || die "MVP parado."
    docker stats --no-stream "$cid"
    docker inspect --format 'OOM={{.State.OOMKilled}} reinícios={{.RestartCount}}' "$cid"
    du -sh state/data
    free -m
    df -h . "$(docker info --format '{{.DockerRootDir}}')"
    ;;
  backup)
    running="$(compose ps --status running -q app)"
    compose stop app
    if ! snapshot_stopped; then
      [[ -z "$running" ]] || start
      die "O backup falhou."
    fi
    [[ -z "$running" ]] || start
    ;;
  update)
    valid_image "${2:-}" || die "Uso: ops.sh update IMAGEM@sha256:DIGEST"
    capacity
    docker pull "$2"
    compose stop app
    if ! snapshot_stopped; then
      start
      die "O backup falhou. A atualização foi cancelada."
    fi
    set_image "$2"
    start
    ;;
  restore|rollback)
    [[ "${3:-}" == --confirm ]] || die "Uso: ops.sh rollback backups/ARQUIVO.tar --confirm"
    [[ "${2:-}" =~ ^backups/hyperlevel-[A-Za-z0-9-]+\.tar$ && -f "$2" && ! -L "$2" ]] ||
      die "Use um arquivo privado criado pelo script."
    capacity
    staged="$(mktemp -d .restore.XXXXXX)"
    tar --numeric-owner -xf "$2" -C "$staged"
    [[ -f "$staged/app.env" && -d "$staged/data" && -f "$staged/data/pghl.db" ]] ||
      die "Backup incompleto em $staged."
    ref="$(sed -n 's/^HYPERLEVEL_IMAGE=//p' "$staged/image.env")"
    valid_image "$ref" || die "Imagem inválida no backup."
    docker image inspect "$ref" >/dev/null 2>&1 || docker pull "$ref"
    compose stop app
    previous="state.before-$(date -u +%Y%m%dT%H%M%SZ)-${staged##*.}"
    mv -T state "$previous"
    if ! mv -T "$staged" state; then
      mv -T "$previous" state
      die "Falha ao ativar restauração."
    fi
    printf 'Estado anterior preservado em %s\n' "$previous"
    start
    ;;
  *)
    die "Uso: ops.sh {install|resume|health|monitor|backup|update|restore|rollback}"
    ;;
esac
