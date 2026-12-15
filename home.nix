{
  config,
  username,
  ...
}:

{
  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = username;
  home.homeDirectory = "/Users/${config.home.username}";

  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "25.11"; # Please read the comment before changing.

  # Home Manager can also manage your environment variables through
  # 'home.sessionVariables'. These will be explicitly sourced when using a
  # shell provided by Home Manager. If you don't want to manage your shell
  # through Home Manager then you have to manually source 'hm-session-vars.sh'
  # located at either
  #
  #  ~/.nix-profile/etc/profile.d/hm-session-vars.sh
  #
  # or
  #
  #  ~/.local/state/nix/profiles/profile/etc/profile.d/hm-session-vars.sh
  #
  # or
  #
  #  /etc/profiles/per-user/kitagawa_zempei/etc/profile.d/hm-session-vars.sh
  #
  home.sessionVariables = {
    EDITOR = "hx";
    # granted が ~/.aws/config を自動書き換えするのを防ぐ
    GRANTED_DISABLE_CONFIG_UPDATE = "true";
  };

  # GUI アプリ発の非インタラクティブシェル(zsh -lc)でも
  # claude 等が見つかるよう、ログインシェルの PATH に含める
  home.sessionPath = [ "${config.home.homeDirectory}/.local/bin" ];

  imports = [
    ./modules/home/packages.nix
    ./modules/home/files.nix
    ./modules/home/helix-opener.nix
    ./modules/home/clip-annotate.nix
    ./modules/programs/shell.nix
    ./modules/programs/helix.nix
    ./modules/programs/cli.nix
    ./modules/programs/git.nix
  ];
  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;
}
