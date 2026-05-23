---------------------
Strategy
---------------------
GitHub repo
   ↓ clone
~/.dotfiles
   ↓ stow
~/.zshrc, ~/.gitconfig, ~/.config/nvim, etc.
   ↓ brew bundle
Homebrew formulae, casks, taps

---------------------
New Machine Setup
---------------------
echo "Installing Command Line Tools (CLT) for Xcode..."
xcode-select --install

git clone https://github.com/YOUR_USERNAME/dotfiles.git ~/dotfiles
cd ~/dotfiles

./install.sh

---------------------
Python
---------------------
mise manages global/default Python versions.
uv manages project environments and standalone Python CLI tools.

---------------------

---------------------
Use mise for Node/Python/Go.
Use rustup for Rust.
Use uv for Python tools.