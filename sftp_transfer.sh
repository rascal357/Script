#!/bin/bash
# SFTP file transfer script (公開鍵認証)

# ---- 設定 ----
REMOTE_HOST="remote.example.com"
REMOTE_PORT=22
REMOTE_USER="username"
REMOTE_DIR="/path/to/remote/dir"
LOCAL_DIR="/path/to/local/dir"
SSH_KEY=""          # 秘密鍵パス (例: ~/.ssh/id_rsa)
LOG_FILE="/var/log/sftp_transfer.log"
DELETE_AFTER=false  # 転送後にローカルファイルを削除する場合は true

# ---- ここまで ----

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

die() {
    log "ERROR: $1"
    exit 1
}

# 引数で設定を上書き可能
while getopts "h:P:u:r:l:k:d" opt; do
    case $opt in
        h) REMOTE_HOST="$OPTARG" ;;
        P) REMOTE_PORT="$OPTARG" ;;
        u) REMOTE_USER="$OPTARG" ;;
        r) REMOTE_DIR="$OPTARG" ;;
        l) LOCAL_DIR="$OPTARG" ;;
        k) SSH_KEY="$OPTARG" ;;
        d) DELETE_AFTER=true ;;
        *) echo "Usage: $0 [-h host] [-P port] [-u user] [-r remote_dir] [-l local_dir] [-k ssh_key] [-d]"
           exit 1 ;;
    esac
done

# 検証
[[ -z "$REMOTE_HOST" ]] && die "REMOTE_HOST が未設定です"
[[ -z "$REMOTE_USER" ]] && die "REMOTE_USER が未設定です"
[[ -z "$REMOTE_DIR" ]] && die "REMOTE_DIR が未設定です"
[[ -d "$LOCAL_DIR" ]] || die "LOCAL_DIR が存在しません: $LOCAL_DIR"
[[ -n "$SSH_KEY" && ! -f "$SSH_KEY" ]] && die "秘密鍵が見つかりません: $SSH_KEY"

# スクリプト開始時点のファイル一覧を確定 (実行中に追加されたファイルは対象外)
FILES=()
while IFS= read -r -d '' f; do
    FILES+=("$f")
done < <(find "$LOCAL_DIR" -maxdepth 1 -type f -print0 | sort -z)

[[ ${#FILES[@]} -eq 0 ]] && die "転送するファイルが見つかりません: $LOCAL_DIR"

log "転送開始: $LOCAL_DIR -> $REMOTE_USER@$REMOTE_HOST:$REMOTE_DIR (${#FILES[@]}件)"

# SFTP オプション構築
SFTP_OPTS=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -P "$REMOTE_PORT")
[[ -n "$SSH_KEY" ]] && SFTP_OPTS+=(-i "$SSH_KEY")

# 一時ファイル
BATCH_FILE=$(mktemp)
trap 'rm -f "$BATCH_FILE"' EXIT

# リモートディレクトリを作成 (既存でもエラーにならない)
{ echo "mkdir $REMOTE_DIR"; echo "bye"; } > "$BATCH_FILE"
sftp "${SFTP_OPTS[@]}" -b "$BATCH_FILE" "$REMOTE_USER@$REMOTE_HOST" &>/dev/null

# ファイルを1件ずつ転送し、成功したものだけ削除
SUCCESS=0
FAIL=0

for f in "${FILES[@]}"; do
    fname=$(basename "$f")
    {
        echo "cd $REMOTE_DIR"
        echo "put $f"
        echo "bye"
    } > "$BATCH_FILE"

    if sftp "${SFTP_OPTS[@]}" -b "$BATCH_FILE" "$REMOTE_USER@$REMOTE_HOST" &>/dev/null; then
        log "転送成功: $fname"
        (( SUCCESS++ ))
        if $DELETE_AFTER; then
            rm -f "$f" && log "削除: $fname"
        fi
    else
        log "ERROR: 転送失敗: $fname"
        (( FAIL++ ))
    fi
done

log "完了 — 成功: ${SUCCESS}件 / 失敗: ${FAIL}件"
[[ $FAIL -gt 0 ]] && exit 1
exit 0
