# bash completion for termi-theme
_termi_theme() {
    local cur=${COMP_WORDS[COMP_CWORD]} cmd=${COMP_WORDS[1]-}
    if ((COMP_CWORD == 1)); then
        COMPREPLY=($(compgen -W "list apply install preview random reset export create import splash prompt auto snake doctor completion help --version" -- "$cur")); return
    fi
    case $cmd in
        apply | install | preview)
            ((COMP_CWORD == 2)) && COMPREPLY=($(compgen -W "$(termi-theme names 2>/dev/null)" -- "$cur")) ;;
        export)
            if ((COMP_CWORD == 2)); then COMPREPLY=($(compgen -W "$(termi-theme names 2>/dev/null)" -- "$cur"))
            elif ((COMP_CWORD == 3)); then COMPREPLY=($(compgen -W "kitty alacritty konsole xfce4 windows-terminal wezterm iterm2 vscode xresources termux" -- "$cur")); fi ;;
        create)
            if ((COMP_CWORD == 3)); then COMPREPLY=($(compgen -W "--from" -- "$cur"))
            elif ((COMP_CWORD == 4)); then COMPREPLY=($(compgen -W "$(termi-theme names 2>/dev/null)" -- "$cur")); fi ;;
        import) COMPREPLY=($(compgen -f -- "$cur")) ;;
        splash) COMPREPLY=($(compgen -W "on off --quick" -- "$cur")) ;;
        prompt) COMPREPLY=($(compgen -W "on off" -- "$cur")) ;;
        auto) COMPREPLY=($(compgen -W "off --day-start --night-start $(termi-theme names 2>/dev/null)" -- "$cur")) ;;
        completion) COMPREPLY=($(compgen -W "bash zsh fish" -- "$cur")) ;;
    esac
}
complete -F _termi_theme termi-theme
