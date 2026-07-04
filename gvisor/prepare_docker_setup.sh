#!/usr/bin/env bash
sudo docker build --no-cache -t opencode-local .

mkdir -p ~/bin
cp opencode.sh ~/bin/opencode
chmod +x ~/bin/opencode

# Ensure ~/bin is in your PATH (add to ~/.bashrc if not already there)
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc

