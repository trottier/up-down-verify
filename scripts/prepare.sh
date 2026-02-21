#!/usr/bin/env bash
set -euo pipefail

# Usage: prepare.sh /path/to/original/codebase [--max-file-kb N]
# Creates an isolated working copy for up-down analysis.
# Copies source code only — excludes binaries, data, media, models, caches.
# Prints WORKDIR= path on success.
#
# Prerequisites: bash 4+, git, rsync, find

# =========================================================================
# Validate bash version and required commands
# =========================================================================
if [[ -z "${BASH_VERSION:-}" ]] || [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
  echo "ERROR: This script requires bash >= 4.0" >&2
  exit 1
fi

for cmd in git rsync find; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: Required command not found: $cmd" >&2
    echo "Please install it and try again." >&2
    exit 1
  fi
done

# =========================================================================
# Parse arguments
# =========================================================================
SOURCE=""
MAX_FILE_KB=512

while [[ $# -gt 0 ]]; do
  case "$1" in
    --max-file-kb)
      if [[ -z "${2:-}" ]]; then
        echo "ERROR: --max-file-kb requires a value" >&2
        exit 1
      fi
      MAX_FILE_KB="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: prepare.sh /path/to/codebase [--max-file-kb N]" >&2
      echo "" >&2
      echo "Creates an isolated working copy for up-down-verify analysis." >&2
      echo "" >&2
      echo "Options:" >&2
      echo "  --max-file-kb N   Remove files larger than N KB (default: 512)" >&2
      echo "  -h, --help        Show this help" >&2
      exit 0
      ;;
    -*)
      echo "ERROR: Unknown option: $1" >&2
      echo "Usage: prepare.sh /path/to/codebase [--max-file-kb N]" >&2
      exit 1
      ;;
    *)
      if [[ -z "$SOURCE" ]]; then
        SOURCE="$1"
      else
        echo "ERROR: Unexpected argument: $1" >&2
        echo "Usage: prepare.sh /path/to/codebase [--max-file-kb N]" >&2
        exit 1
      fi
      shift
      ;;
  esac
done

if [[ -z "$SOURCE" ]]; then
  echo "ERROR: Source path required." >&2
  echo "Usage: prepare.sh /path/to/codebase [--max-file-kb N]" >&2
  exit 1
fi

# =========================================================================
# Validate source path
# =========================================================================
if [[ ! -d "$SOURCE" ]]; then
  echo "ERROR: Source directory does not exist: $SOURCE" >&2
  exit 1
fi
if [[ ! -r "$SOURCE" ]]; then
  echo "ERROR: Source directory is not readable: $SOURCE" >&2
  exit 1
fi
SOURCE="$(cd "$SOURCE" && pwd)"

# =========================================================================
# Validate git config (set defaults for temp repo if needed)
# =========================================================================
if ! git config user.name >/dev/null 2>&1; then
  export GIT_AUTHOR_NAME="up-down-verify"
  export GIT_COMMITTER_NAME="up-down-verify"
fi
if ! git config user.email >/dev/null 2>&1; then
  export GIT_AUTHOR_EMAIL="updown@localhost"
  export GIT_COMMITTER_EMAIL="updown@localhost"
fi

HASH=$(echo "$SOURCE" | md5sum | cut -c1-8)
WORKDIR="/tmp/updown-${HASH}"

if [[ -d "$WORKDIR" ]]; then
  echo "WARN: $WORKDIR already exists, removing..." >&2
  rm -rf "$WORKDIR"
fi
mkdir -p "$WORKDIR"

echo "Copying source code from $(basename "$SOURCE")..." >&2
echo "Max file size: ${MAX_FILE_KB}KB" >&2

# =========================================================================
# Strategy: rsync with broad exclusions, then size-filter, then strip docs.
# Exclude by: extension, directory name, filename pattern.
#
# NOTE: Symlinks are preserved as-is (-a includes -l). If symlinks point
# outside the source tree, they may be broken in the temp copy. This is
# intentional — we want a self-contained snapshot of the source structure.
# =========================================================================

rsync -a \
  \
  `# === Directories to always exclude ===` \
  --exclude='.git/' \
  --exclude='node_modules/' \
  --exclude='__pycache__/' \
  --exclude='.venv/' \
  --exclude='venv/' \
  --exclude='.env/' \
  --exclude='env/' \
  --exclude='.tox/' \
  --exclude='.mypy_cache/' \
  --exclude='.pytest_cache/' \
  --exclude='.ruff_cache/' \
  --exclude='.cache/' \
  --exclude='.next/' \
  --exclude='.nuxt/' \
  --exclude='dist/' \
  --exclude='build/' \
  --exclude='target/' \
  --exclude='vendor/' \
  --exclude='.terraform/' \
  \
  `# === Data / model / cache directories (by name pattern) ===` \
  --exclude='models/' \
  --exclude='model/' \
  --exclude='weights/' \
  --exclude='checkpoints/' \
  --exclude='checkpoint/' \
  --exclude='versions/' \
  --exclude='backups/' \
  --exclude='auto-backups/' \
  --exclude='snapshots/' \
  --exclude='*-cache/' \
  --exclude='*_cache/' \
  --exclude='chunks-cache/' \
  --exclude='emb_checkpoints/' \
  --exclude='embeddings/' \
  \
  `# === Generated code (common patterns) ===` \
  --exclude='*_pb2.py' \
  --exclude='*_pb2_grpc.py' \
  --exclude='*.g.dart' \
  --exclude='*.generated.*' \
  --exclude='generated/' \
  --exclude='gen/' \
  --exclude='codegen/' \
  \
  `# === Binary model files ===` \
  --exclude='*.bin' \
  --exclude='*.pt' \
  --exclude='*.pth' \
  --exclude='*.onnx' \
  --exclude='*.onnx_data' \
  --exclude='*.safetensors' \
  --exclude='*.pkl' \
  --exclude='*.pickle' \
  --exclude='*.joblib' \
  --exclude='*.h5' \
  --exclude='*.hdf5' \
  --exclude='*.pb' \
  --exclude='*.tflite' \
  --exclude='*.mlmodel' \
  --exclude='*.mar' \
  --exclude='*.engine' \
  \
  `# === Vector indexes / databases ===` \
  --exclude='*.faiss' \
  --exclude='*.annoy' \
  --exclude='*.hnsw' \
  --exclude='*.usearch' \
  --exclude='*.lance' \
  --exclude='*.lancedb' \
  --exclude='*.db' \
  --exclude='*.sqlite' \
  --exclude='*.sqlite3' \
  --exclude='*.leveldb' \
  --exclude='*.lmdb' \
  --exclude='*.mdb' \
  \
  `# === Compiled / bytecode ===` \
  --exclude='*.pyc' \
  --exclude='*.pyo' \
  --exclude='*.pyd' \
  --exclude='*.so' \
  --exclude='*.dylib' \
  --exclude='*.dll' \
  --exclude='*.o' \
  --exclude='*.a' \
  --exclude='*.lib' \
  --exclude='*.exe' \
  --exclude='*.class' \
  --exclude='*.jar' \
  --exclude='*.war' \
  --exclude='*.wasm' \
  --exclude='*.map' \
  \
  `# === Media / images / audio / video ===` \
  --exclude='*.png' \
  --exclude='*.jpg' \
  --exclude='*.jpeg' \
  --exclude='*.gif' \
  --exclude='*.bmp' \
  --exclude='*.ico' \
  --exclude='*.svg' \
  --exclude='*.webp' \
  --exclude='*.avif' \
  --exclude='*.tiff' \
  --exclude='*.tif' \
  --exclude='*.mp3' \
  --exclude='*.mp4' \
  --exclude='*.wav' \
  --exclude='*.ogg' \
  --exclude='*.flac' \
  --exclude='*.aac' \
  --exclude='*.m4a' \
  --exclude='*.webm' \
  --exclude='*.avi' \
  --exclude='*.mov' \
  --exclude='*.mkv' \
  --exclude='*.ttf' \
  --exclude='*.otf' \
  --exclude='*.woff' \
  --exclude='*.woff2' \
  --exclude='*.eot' \
  \
  `# === Archives / compressed ===` \
  --exclude='*.zip' \
  --exclude='*.tar' \
  --exclude='*.tar.gz' \
  --exclude='*.tgz' \
  --exclude='*.tar.bz2' \
  --exclude='*.tar.xz' \
  --exclude='*.gz' \
  --exclude='*.bz2' \
  --exclude='*.xz' \
  --exclude='*.7z' \
  --exclude='*.rar' \
  --exclude='*.zst' \
  \
  `# === Data serialization (large) ===` \
  --exclude='*.parquet' \
  --exclude='*.arrow' \
  --exclude='*.feather' \
  --exclude='*.avro' \
  --exclude='*.orc' \
  --exclude='*.npy' \
  --exclude='*.npz' \
  --exclude='*.tfrecord' \
  --exclude='*.msgpack' \
  \
  `# === Logs / temp / backup ===` \
  --exclude='*.log' \
  --exclude='*.log.*' \
  --exclude='*.bak' \
  --exclude='*.bak.*' \
  --exclude='*.swp' \
  --exclude='*.swo' \
  --exclude='*~' \
  --exclude='*.tmp' \
  --exclude='*.pid' \
  --exclude='.DS_Store' \
  --exclude='Thumbs.db' \
  \
  `# === Lock files (not source) ===` \
  --exclude='*.lock' \
  --exclude='package-lock.json' \
  --exclude='pnpm-lock.yaml' \
  --exclude='yarn.lock' \
  --exclude='Cargo.lock' \
  --exclude='Gemfile.lock' \
  --exclude='poetry.lock' \
  --exclude='composer.lock' \
  \
  "$SOURCE/" "$WORKDIR/"

# =========================================================================
# Size filter: remove any file over the threshold.
# Source code is almost never > 512KB. Data files almost always are.
# =========================================================================
echo "Removing files larger than ${MAX_FILE_KB}KB..." >&2
LARGE_REMOVED=0
while IFS= read -r -d '' f; do
  rm -f "$f" || echo "WARN: Could not remove $f" >&2
  LARGE_REMOVED=$((LARGE_REMOVED + 1))
done < <(find "$WORKDIR" -type f -size +"${MAX_FILE_KB}k" -print0)
[[ $LARGE_REMOVED -gt 0 ]] && echo "  Removed $LARGE_REMOVED oversized files" >&2

# =========================================================================
# Strip design documents (the UP phase must infer design from code alone)
# =========================================================================
echo "Stripping design documents..." >&2
cd "$WORKDIR"

find . -type f -name '*.md' -delete 2>/dev/null || true
rm -rf docs/ doc/ design/ architecture/ 2>/dev/null || true
find . -type f \( \
  -iname 'DESIGN*' -o \
  -iname 'ARCHITECTURE*' -o \
  -iname 'SPEC*' -o \
  -iname 'RFC*' -o \
  -iname 'CHANGELOG*' -o \
  -iname 'CHANGES*' -o \
  -iname 'LICENSE*' \
\) -delete 2>/dev/null || true

# Clean up empty directories
find "$WORKDIR" -type d -empty -delete 2>/dev/null || true

# =========================================================================
# Set up analysis workspace and baseline git
# =========================================================================
mkdir -p _updown

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cp "$SKILL_DIR/templates/design-template.md" _updown/design-template.md 2>/dev/null || true
cp "$SKILL_DIR/references/categories.md" _updown/categories.md 2>/dev/null || true

# Record source path for cleanup.sh validation
echo "$SOURCE" > "$WORKDIR/.updown_source"

git init -q
git add -A
git commit -q -m "baseline: stripped copy of $(basename "$SOURCE")"
git tag baseline

# Report
FILE_COUNT=$(find . -type f -not -path './.git/*' -not -path './_updown/*' | wc -l)
TOTAL_SIZE=$(du -sh . --exclude=.git | cut -f1)
echo "" >&2
echo "=== Prepared ===" >&2
echo "Source files: $FILE_COUNT" >&2
echo "Total size:   $TOTAL_SIZE" >&2
echo "WORKDIR=$WORKDIR"
