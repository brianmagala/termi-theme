# fish completion for termi-theme
set -l cmds list apply install preview random reset export create import splash prompt auto snake doctor completion help
complete -c termi-theme -f
complete -c termi-theme -n "not __fish_seen_subcommand_from $cmds" -a "$cmds"
complete -c termi-theme -n "__fish_seen_subcommand_from apply install preview export auto create" -a "(termi-theme names 2>/dev/null)"
complete -c termi-theme -n "__fish_seen_subcommand_from export" -a "kitty alacritty konsole xfce4 windows-terminal wezterm iterm2 vscode xresources termux"
complete -c termi-theme -n "__fish_seen_subcommand_from splash" -a "on off --quick"
complete -c termi-theme -n "__fish_seen_subcommand_from prompt" -a "on off"
complete -c termi-theme -n "__fish_seen_subcommand_from auto" -a "off"
complete -c termi-theme -n "__fish_seen_subcommand_from completion" -a "bash zsh fish"
complete -c termi-theme -n "__fish_seen_subcommand_from import" -F
