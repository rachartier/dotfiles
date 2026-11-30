source "$HOME/.profile"
source "$HOME/.dotfile_profile"

# WSL-appended /mnt/c dirs cost ~110 ms when zsh hashes $PATH; drop them and hash only the Windows commands used.
typeset -U path
path=(${path:#/mnt/*})
hash explorer.exe=/mnt/c/WINDOWS/explorer.exe
hash powershell.exe=/mnt/c/WINDOWS/System32/WindowsPowerShell/v1.0/powershell.exe
hash wsl.exe=/mnt/c/WINDOWS/System32/wsl.exe

ANTIDOTE_DIR="$HOME/.antidote"
[ ! -d $ANTIDOTE_DIR ] && git clone --depth=1 https://github.com/mattmc3/antidote.git $ANTIDOTE_DIR

zsh_plugins=${ZDOTDIR:-$HOME}/.zsh_plugins
[[ -f ${zsh_plugins}.txt ]] || touch ${zsh_plugins}.txt

fpath=($ANTIDOTE_DIR/functions $fpath)
autoload -Uz antidote

if [[ ! ${zsh_plugins}.zsh -nt ${zsh_plugins}.txt ]]; then
    antidote bundle <${zsh_plugins}.txt >|${zsh_plugins}.zsh
fi

# Regenerate uv completions only when the uv binary changes.
() {
    local dir=$HOME/.zsh/completions uv=$HOME/.local/bin/uv
    fpath=($dir $fpath)
    [[ ! -x $uv || $dir/_uv -nt $uv ]] && return
    mkdir -p $dir
    $uv generate-shell-completion zsh >| $dir/_uv || rm -f $dir/_uv
    ${uv}x --generate-shell-completion zsh >| $dir/_uvx || rm -f $dir/_uvx
}

source ${zsh_plugins}.zsh

autoload -Uz promptinit && promptinit
prompt pure

functions[prompt_pure_set_path_separator]=${functions[prompt_pure_set_path_separator]//'%~'/'%(4~|…/%2~|%~)'}

# Insert a Python segment (psvar[24]) after Pure's git block.
PROMPT=${PROMPT/'%(21V.'/'%(24V. %F{yellow}%24v%f.)%(21V.'}

# Python version from $VIRTUAL_ENV, nearest .venv, or nearest .python-version; no subprocesses.
_pure_python_detect() {
  psvar[24]=
  local dir=$PWD cfg ver line

  if [[ -r $VIRTUAL_ENV/pyvenv.cfg ]]; then
    cfg=$VIRTUAL_ENV/pyvenv.cfg
  else
    while :; do
      if [[ -r $dir/.venv/pyvenv.cfg ]]; then
        cfg=$dir/.venv/pyvenv.cfg; break
      elif [[ -r $dir/.python-version ]]; then
        read -r ver < $dir/.python-version; break
      fi
      [[ $dir == / || $dir == $HOME ]] && break
      dir=${dir:h}
    done
  fi

  if [[ -n $cfg ]]; then
    while IFS= read -r line; do
      # uv writes "version_info = 3.12.4", stdlib venv writes "version = 3.12.4"
      [[ $line == version*=* ]] && { ver=${line##*= }; break; }
    done < $cfg
  fi

  ver=${ver#cpython-}; ver=${ver%%-*}
  [[ -n $ver ]] && psvar[24]=$''" v${ver}"   # Nerd Font python icon
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd _pure_python_detect

function zsh_core_setup() {
    source $HOME/.aliases
    source $HOME/.zsh/style.zsh

    if command -v zoxide &> /dev/null; then
        eval "$(zoxide init zsh --cmd cd)"
    fi

    if command -v fzf &> /dev/null; then
        source <(fzf --zsh)
    fi
}

zsh-defer zsh_core_setup

(( ${+ZSH_HIGHLIGHT_STYLES} )) || typeset -A ZSH_HIGHLIGHT_STYLES
ZSH_HIGHLIGHT_STYLES[path]=none
ZSH_HIGHLIGHT_STYLES[path_prefix]=none
ZSH_HIGHLIGHT_STYLES[sudo]=none

setopt autocd                 # change directory just by typing its name
setopt auto_pushd             # make cd push old directory onto directory stack
setopt pushd_ignore_dups      # don't push duplicate directories onto the stack
setopt pushd_minus            # exchange meanings of '+' and '-' for directory stack
setopt pushd_silent           # do not print the directory stack after pushd or popd

setopt always_to_end          # cursor moved to the end in full completion
setopt complete_in_word       # allow completion from within a word/phrase
setopt listpacked             # make completion lists more densely packed
setopt nolisttypes            # disable showing completion types
setopt glob_dots              # include dotfiles in tab completion without leading dot

setopt extended_glob          # use extended globbing syntax
setopt no_case_glob           # case-insensitive globbing
setopt path_dirs              # perform path search even on commands with slashes
setopt interactivecomments    # allow comments in interactive shells

setopt long_list_jobs         # display PID when suspending processes

unsetopt BEEP                 # disable beep on error
unsetopt flow_control         # disable start/stop characters in shell editor

[ -z "$HISTFILE" ] && HISTFILE="$HOME/.zsh_history"
[ "$HISTSIZE" -lt 50000 ] && HISTSIZE=50000
[ "$SAVEHIST" -lt 50000 ] && SAVEHIST=50000

setopt hist_ignore_all_dups   # ignore duplicated commands in history list
setopt hist_save_no_dups      # do not save duplicated commands
setopt hist_find_no_dups      # do not display duplicates when searching history
setopt hist_reduce_blanks     # remove superfluous blanks from history
setopt hist_ignore_space      # ignore commands that start with space
setopt hist_verify            # show command with history expansion before running it
setopt share_history          # share command history across sessions

bindkey "^[[1;5A" history-substring-search-up
bindkey "^[[1;5B" history-substring-search-down

export MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA

# Report the current directory to the terminal (OSC 7) so Rex splits open here.
_rex_osc7() { printf '\e]7;file://%s%s\e\\' "$HOST" "${PWD// /%20}" }
autoload -Uz add-zsh-hook
add-zsh-hook chpwd _rex_osc7
_rex_osc7

# tmux popup keys, opening init.lua's floating panes until Rex reads keybindings.
# Rex sends Alt-Shift-<key> as Alt-<key>: Alt-Shift-P arrives as ^[p (the NVIDIA
# app takes the real Alt-p first), and dotfiles Neogit moves to Ctrl-Alt-g.
if [[ -n ${REX_BLOCK:-} ]]; then
    _rex_popup() {
        ~/.config/rex/rex-here do "${WIDGET#_rex_}" >/dev/null 2>&1 || zle -M "rex: ${WIDGET#_rex_} failed"
    }
    typeset -A _rex_popup_keys=(
        '^[p' projects_popup
        '^[i' ip_popup
        '^[g' neogit_popup
        '^[^G' neogit_dotfiles_popup
    )
    for key action in ${(kv)_rex_popup_keys}; do
        zle -N _rex_$action _rex_popup
        bindkey $key _rex_$action
    done
    unset _rex_popup_keys key action
fi
