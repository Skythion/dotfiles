#!/bin/bash
# Installe Neovim et branche la config nvim des dotfiles. Relançable sans risque.
DIR="$(cd "$(dirname "$0")" && pwd)"
NVIM_DIR="$HOME/.local/nvim"

# 1. Dépendances (elles demandent sudo : ignorées s'il n'est pas disponible)
if command -v sudo >/dev/null 2>&1 && id -nG | grep -qwE 'sudo|wheel' && sudo -v; then
    if command -v dnf >/dev/null 2>&1; then
        sudo dnf install -y git curl tar unzip gcc make ripgrep fd-find python3-pip wl-clipboard xclip
    elif command -v apt-get >/dev/null 2>&1; then
        sudo apt-get update
        sudo apt-get install -y git curl tar unzip gcc make ripgrep fd-find python3-pip python3-venv wl-clipboard xclip
    else
        echo "Gestionnaire de paquets inconnu : installe à la main git curl unzip gcc make ripgrep fd python3-pip."
    fi
else
    echo "Pas de sudo : dépendances ignorées (git, curl, tar, unzip, ripgrep, python3-pip doivent déjà être là)."
fi

# 2. Neovim >= 0.11 (archive officielle dans ~/.local, sans sudo)
if nvim --headless -c "if has('nvim-0.11') | quit | else | cquit | endif" >/dev/null 2>&1; then
    echo "Neovim est déjà installé et assez récent."
else
    case "$(uname -m)" in
        x86_64)        ARCHIVE="nvim-linux-x86_64" ;;
        aarch64|arm64) ARCHIVE="nvim-linux-arm64" ;;
        *) echo "Architecture non gérée : $(uname -m)"; exit 1 ;;
    esac
    TMP="$(mktemp -d)"
    curl -fL "https://github.com/neovim/neovim/releases/latest/download/$ARCHIVE.tar.gz" -o "$TMP/nvim.tar.gz" \
        || { echo "Téléchargement de Neovim impossible."; exit 1; }
    tar -xzf "$TMP/nvim.tar.gz" -C "$TMP"
    rm -rf "$NVIM_DIR"
    mv "$TMP/$ARCHIVE" "$NVIM_DIR"
    rm -rf "$TMP"
    mkdir -p "$HOME/.local/bin"
    ln -sf "$NVIM_DIR/bin/nvim" "$HOME/.local/bin/nvim"
    echo "Neovim installé dans $NVIM_DIR"
fi

# 3. Config Neovim (lien vers le dépôt, avec sauvegarde de l'existant)
mkdir -p "$HOME/.config"
if [ -e "$HOME/.config/nvim" ] && [ ! -L "$HOME/.config/nvim" ]; then
    mv "$HOME/.config/nvim" "$HOME/.config/nvim.bak.$(date +%s)"
fi
ln -sfn "$DIR/nvim" "$HOME/.config/nvim"
echo "Config nvim liée."

# 4. mypy
for tool in mypy flake8; do
  command -v "$tool" >/dev/null 2>&1 || python3 -m pip install --user "$tool" || echo "$tool non installé (voir pipx)"
done
