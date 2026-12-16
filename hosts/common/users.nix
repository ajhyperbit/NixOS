# Login shell (zsh) configuration.
# The user account itself is defined in common-cats/user-config.nix.
{ pkgs, ... }: {
  users.defaultUserShell = pkgs.zsh;

  environment.shells = with pkgs; [ zsh ];
  environment.systemPackages = with pkgs; [ fzf ];

  programs = {
    # Zsh configuration
    zsh = {
      enable = true;
      enableCompletion = true;
      ohMyZsh = {
        enable = true;
        #plugins = [ "git" ];
        theme = "xiong-chiamiov-plus";
      };

      autosuggestions.enable = true;
      syntaxHighlighting.enable = true;

      promptInit = ''
        if [[ -n "$SSH_TTY" ]]; then
          fastfetch -c "$HOME/.config/fastfetch/config-compact-ssh.jsonc"
        else
          fastfetch -c "$HOME/.config/fastfetch/config-compact.jsonc"
        fi

        source <(fzf --zsh);
        HISTFILE=~/.zsh_history;
        HISTSIZE=10000;
        SAVEHIST=10000;
        setopt appendhistory;
      '';
    };
  };
}
