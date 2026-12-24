# Irodori - fish shell
# Optional tools are guarded so a fresh install never prints errors.

set -g fish_greeting

if type -q starship
    # Point STARSHIP_CONFIG at your own prompt file, or delete this line.
    test -f ~/.config/starship.toml; and set -gx STARSHIP_CONFIG ~/.config/starship.toml
    starship init fish | source
end
fastfetch
# if status is-interactive
#     type -q pokemon-colorscripts; and pokemon-colorscripts -r
# end

fish_add_path $HOME/.local/bin
test -d $HOME/.spicetify; and fish_add_path $HOME/.spicetify

set -gx EDITOR nvim
set -gx VISUAL nvim

alias grep 'grep --color=auto'
alias vi nvim
alias vim nvim
type -q lsd; and alias ls lsd
