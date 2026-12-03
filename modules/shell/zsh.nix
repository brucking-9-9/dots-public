{
  config,
  pkgs,
  lib,
  ...
}:
let
  # ── starship follows the wallpaper accent ──────────────────────────────
  # The prompt below names its decorative colours (palette "accent"); the
  # HM-generated ~/.config/starship.toml carries the stock values. The
  # wallpaper-accent writer (end of this file) writes base + followed palette
  # to starshipState, and the shells point STARSHIP_CONFIG at it only while
  # its first line names the current base — after a switch that changed the
  # prompt, a stale file is ignored (stock prompt) until the next pick/toggle.
  # Starship reads its config on every prompt, so open shells follow live.
  starshipStock = {
    seg1 = "#563466"; # os/user pill bg            ← $dim (35)
    seg2 = "#6766B3"; # directory bg (white text)  ← $dim→$accent mix, white ≥ 4.5:1
    seg3 = "#C592FF"; # git bg (dark text)         ← $purple (70)
    seg4 = "#D57BFF"; # language bg (dark text)    ← $pinktext (70)
    seg5 = "#FF0055"; # end-cap wedge (no text)    ← $pink (60)
    ac_txt = "#00FFC8"; # os/user/host text, success ➤ ← $text (80)
    ac_side = "#C592FF"; # right side: duration, battery ok ← $purple (70)
  };
  # follow on: the wallpaper-accent variables (see the arrows above)
  starshipFollow = {
    seg1 = "$dim";
    seg2 = "$mid";
    seg3 = "$purple";
    seg4 = "$pinktext";
    seg5 = "$pink";
    ac_txt = "$text";
    ac_side = "$purple";
  };
  starshipNames = builtins.attrNames starshipStock;
  # the settings minus the palette table: the writer appends its own
  starshipBase = (pkgs.formats.toml { }).generate "starship-base.toml" (
    builtins.removeAttrs config.programs.starship.settings [ "palettes" ]
  );
  starshipState = "$HOME/.local/state/wallpaper/starship.toml";
  # point STARSHIP_CONFIG at the followed file while it is current, else
  # back at HM's file (hm-session-vars exports that one)
  starshipAccentHook = ''
    _starship_accent() {
      local f="${starshipState}" l=
      [[ -r $f ]] && read -r l < "$f"
      if [[ $l == "# base ${starshipBase}" ]]; then
        export STARSHIP_CONFIG=$f
      elif [[ ''${STARSHIP_CONFIG-} == "$f" ]]; then
        export STARSHIP_CONFIG="${config.programs.starship.configPath}"
      fi
    }
    _starship_accent
  '';
in
{
  # follow off → the stock values, so the file renders exactly like the HM one
  wallpaperAccent.writers.starship = ''
    if [ "$follow" = on ]; then
      # directory pill: halfway from $dim to $accent, pulled back toward $dim
      # until the white #EEFFFF path text has ≥ 4.5:1 (WCAG) on it
      mid=$(gawk -v a="$dim" -v b="$accent" '
        function ch(h, i) { return strtonum("0x" substr(h, 2 * i, 2)) }
        function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        BEGIN {
          for (t = 0.5; t > 0; t -= 0.05) {
            for (i = 1; i <= 3; i++) m[i] = int(ch(a, i) + t * (ch(b, i) - ch(a, i)) + 0.5)
            y = 0.2126 * lin(m[1]) + 0.7152 * lin(m[2]) + 0.0722 * lin(m[3])
            if ((0.9878 + 0.05) / (y + 0.05) >= 4.5) break
          }
          if (t <= 0) for (i = 1; i <= 3; i++) m[i] = ch(a, i)
          printf "#%02x%02x%02x\n", m[1], m[2], m[3]
        }')
      ${lib.concatMapStrings (n: "${n}=${starshipFollow.${n}}; ") starshipNames}
    else
      ${lib.concatMapStrings (n: "${n}='${starshipStock.${n}}'; ") starshipNames}
    fi
    {
      echo "# base ${starshipBase}"
      echo "# written by wallpaper-accent (follow $follow) — zsh.nix's starship settings + palette"
      cat ${starshipBase}
      printf '\n[palettes.accent]\n'
      ${lib.concatMapStrings (n: ''printf '${n} = "%s"\n' "''$${n}"; '') starshipNames}
    } > "$state/starship.toml.tmp"
    swap "$state/starship.toml" || true
  '';

  programs.zsh = {
    enable = true;
    dotDir = "${config.xdg.configHome}/zsh"; # new HM default: keep zsh dotfiles under ~/.config/zsh

    # Tab completion (compinit) + fish-style ghost-text suggestions from
    # history; → or End accepts. Suggestion colour = kitty cyberpunk color4.
    enableCompletion = true;
    autosuggestion = {
      enable = true;
      highlight = "fg=#6766B3";
      strategy = [
        "history"
        "completion"
      ];
    };
    history = {
      size = 50000;
      save = 50000;
      ignoreDups = true;
      share = true;
    };

    completionInit = ''
      autoload -U compinit && compinit
      zmodload zsh/complist
      zstyle ':completion:*' menu select                         # arrow-key menu on Tab
      zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'     # case-insensitive
      zstyle ':completion:*' list-colors "''${(s.:.)LS_COLORS}"
      _comp_options+=(globdots)                                  # complete dotfiles
    '';

    initContent = ''
      command -v pfetch >/dev/null && pfetch

      # kiosk-agent ["task"]: Claude's kiosk specialist (agents/kiosk.md) on
      # mbp13, interactive in tmux session "kiosk" (re-running attaches; detach
      # with C-b d and it keeps working). Interactive on purpose: you approve
      # the nixos-rebuild switch it deploys with.
      kiosk-agent() {
        local cmd="cd ~/nixos && tmux new -A -s kiosk claude --agent kiosk"
        (( $# )) && cmd+=" ''${(qq)*}"
        ssh -t mbp13 "$cmd"
      }

      # cpucap [pct]: cap intel_pstate at pct % of the max clock (default 85,
      # which stops TF2's heat lag after ~an hour of play); cpuuncap lifts it.
      # Opt-in by hand only, nothing re-applies it at boot or resume. While
      # `quiet on` is active its guard overrides this cap; `quiet off` puts
      # back whatever was set before.
      cpucap() {
        local pct=''${1:-85}
        [[ $pct == <10-100> ]] || { print -u2 "cpucap: percentage must be 10-100"; return 1; }
        echo "$pct" | sudo tee /sys/devices/system/cpu/intel_pstate/max_perf_pct
      }

      # starship colours follow the wallpaper (top of this file); checked
      # before every prompt, starship's $(starship prompt) runs after precmd
      ${starshipAccentHook}
      precmd_functions+=(_starship_accent)
    '';

    sessionVariables = {
      TODO_DIR = "$HOME/Documents/todo";
      TODO_FILE = "$TODO_DIR/todo.txt";
      DONE_FILE = "$HOME/Documents/todo/done.txt";

    };
    shellAliases = {
      switch = "sudo -H nixos-rebuild switch --flake /etc/nixos";
      update = "sudo -H nix flake update --flake /etc/nixos";
      build = "sudo -H nixos-rebuild build --flake /etc/nixos";
      # mbp13's btop, short + wide: cpu (with a GPU line) over net | procs,
      # 24 rows min, 26 to show all 8 cores. Config lives unmanaged on mbp13
      # at ~/.config/btop/thin.conf; LD_LIBRARY_PATH lets btop find NVML.
      mbtop = "ssh -t mbp13 LD_LIBRARY_PATH=/run/opengl-driver/lib btop -c .config/btop/thin.conf";
      cpuuncap = "echo 100 | sudo tee /sys/devices/system/cpu/intel_pstate/max_perf_pct"; # undoes cpucap
      edit = "sudo hx /etc/nixos";
      ls = "ls --color=auto";
      ll = "ls -lh --color=auto";
      la = "ls -lah --color=auto";
      gs = "git status";
      tux = "tuxedo";
    };
  };

  # `ssh mbp13` → the 2014 MacBook Pro (NixOS 25.11, user master, key-only), over Tailscale.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings.mbp13 = {
      HostName = "<mbp13-tailnet-ip>"; # Tailscale IP (stable)
      User = "master";
    };
  };

  # ── Prompt — starship ────────────────────────────────────────────────
  # Co-located here instead of its own module file because /etc/nixos/.git
  # is root-owned and new files need a sudo git add before the flake sees
  # them.
  # Look (chosen 2026-09-06 from live previews): every part is lifted from
  # published prior art, nothing hand-drawn —
  #   * module set, icons, layout, ➤ prompt: SilkCircuit Neon starship theme
  #     (github.com/hyperb1iss/silkcircuit, MIT), whose purple/pink/cyan
  #     family is the closest published match to the kitty theme;
  #   * separators: "ice waveform" glyphs U+E0CA / U+E0C8 as used by the
  #     tr3ss "viking" starship theme (github.com/tr3ss/starship-themes, MIT);
  #   * colours: SilkCircuit's hexes mapped role-for-role onto kitty's
  #     built-in "cyberpunk" theme (bg #120B10, selection #563466, color4
  #     #6766B3, color13 #C592FF, color5 #D57BFF, fg #FF0055, cursor #00FFC8).
  # right_format (duration / RAM / battery) is carried over from the previous
  # config as info-only additions.
  # Generated from the preview TOML; the settings block below IS the theme.
  programs.starship = {
    enable = true;
    settings = {
      # decorative colours are palette names: stock values here, followed
      # ones in wallpaper-accent's copy (starshipStock at the top)
      palette = "accent";
      palettes.accent = starshipStock;
      format = "[](bg:#120B10 fg:seg1)$os$username[ ](bold bg:seg1)[](bg:seg2 fg:seg1)$directory[](bg:seg3 fg:seg2)$git_branch$git_status[](bg:seg4 fg:seg3)$nodejs$python$rust$golang$java$kotlin$gradle$c$lua$kubernetes[](bg:seg5 fg:seg4)[](bg:#120B10 fg:seg5)$character";
      add_newline = false;
      command_timeout = 1000;
      character = {
        success_symbol = "[➤](bold fg:ac_txt) ";
        error_symbol = "[➤](bold fg:#FF0055) ";
      };
      os = {
        format = "[ $symbol]($style)";
        style = "bold fg:ac_txt bg:seg1";
        disabled = false;
        symbols = {
          Alpine = "";
          Amazon = "";
          Android = "";
          Arch = "";
          CachyOS = "";
          CentOS = "";
          Debian = "";
          DragonFly = "🐉";
          Emscripten = "🔗";
          EndeavourOS = "";
          Fedora = "";
          FreeBSD = "";
          Garuda = "";
          Gentoo = "";
          HardenedBSD = "聯";
          Illumos = "🐦";
          Linux = "";
          Macos = "";
          Manjaro = "";
          Mariner = "";
          MidnightBSD = "🌘";
          Mint = "";
          NetBSD = "";
          NixOS = "";
          OpenBSD = "";
          OpenCloudOS = "☁️";
          openEuler = "";
          openSUSE = "";
          OracleLinux = "⊂⊃";
          Pop = "";
          Raspbian = "";
          Redhat = "";
          RedHatEnterprise = "";
          Redox = "🧪";
          Solus = "";
          SUSE = "";
          Ubuntu = "";
          Unknown = "";
          Windows = "";
        };
      };
      username = {
        style_user = "bold fg:ac_txt bg:seg1";
        style_root = "bold fg:#FF0055 bg:#563466"; # fixed: red on a followed pill can drop to 2:1
        format = "[ $user]($style)";
        disabled = false;
        show_always = true;
      };
      hostname = {
        style = "bold fg:ac_txt bg:seg1";
        ssh_only = true;
        format = "[@$hostname]($style)";
        trim_at = ".";
        disabled = false;
      };
      directory = {
        truncation_length = 3;
        truncation_symbol = "…/";
        style = "bold fg:#EEFFFF bg:seg2";
        format = "[ $path ]($style)";
      };
      git_branch = {
        symbol = " ";
        style = "bold fg:#120B10 bg:seg3";
        format = "[ $symbol$branch ]($style)";
      };
      git_status = {
        ignore_submodules = true;
        style = "bold fg:#120B10 bg:seg3";
        format = "[$all_status]($style)";
      };
      nodejs = {
        symbol = " ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      python = {
        symbol = " ";
        style = "bold fg:#120B10 bg:seg4";
        format = "([ $symbol(\${virtualenv}) ]($style))";
        detect_extensions = [
          "py"
        ];
        detect_files = [
          "requirements.txt"
          "pyproject.toml"
          "Pipfile"
          "tox.ini"
          "setup.py"
        ];
        disabled = false;
      };
      rust = {
        symbol = "󱘗 ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      golang = {
        symbol = "󰟓 ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      java = {
        symbol = "󰬷 ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      kotlin = {
        symbol = "󱈙 ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      gradle = {
        symbol = "󱎐 ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      c = {
        symbol = "󰙱 ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      lua = {
        symbol = "󰢱 ";
        style = "bold fg:#120B10 bg:seg4";
        format = "[ $symbol($version) ]($style)";
        disabled = false;
      };
      kubernetes = {
        symbol = "󱃾 ";
        format = "[ $symbol$context ]($style)";
        style = "bold fg:#120B10 bg:seg4";
        disabled = false;
        contexts = [
          {
            context_pattern = ".*[Pp][Rr][Oo][Dd].*";
            context_alias = "PROD";
            style = "bold fg:#120B10 bg:#F4EF00";
            symbol = " ";
          }
          {
            context_pattern = "eks-[a-z]+-[a-z]+-\\d+-(?P<env>.*)";
            context_alias = "eks-$env";
            style = "bold fg:#120B10 bg:seg4";
          }
          {
            context_pattern = ".*";
            style = "bold fg:#120B10 bg:seg4";
          }
        ];
      };
      time = {
        disabled = true;
        format = "󱑍 [\\[ $time \\]]($style) ";
        time_format = "%T";
      };
      cmd_duration = {
        min_time = 2000;
        format = "took [$duration]($style) ";
        style = "bold fg:ac_side";
      };
      battery = {
        full_symbol = "󰁹 ";
        charging_symbol = "󰂄 ";
        discharging_symbol = "󰂃 ";
        unknown_symbol = "󰁽 ";
        empty_symbol = "󰂎 ";
        disabled = false;
        display = [
          {
            threshold = 20;
            style = "bold fg:#FF0055";
          }
          {
            threshold = 100;
            style = "fg:ac_side";
          }
        ];
      };
      package = {
        symbol = "󰏗 ";
        style = "bold fg:ac_side";
        disabled = false;
      };
      shell = {
        fish_indicator = "󰈺 ";
        powershell_indicator = "󰨊 ";
        bash_indicator = "󱆃 ";
        zsh_indicator = "󱐋 ";
        unknown_indicator = "󰀣 ";
        style = "cyan bold";
        disabled = true;
      };
      right_format = "$cmd_duration$memory_usage$battery";
      memory_usage = {
        disabled = false;
        threshold = 75;
        symbol = "󰍛";
        format = "[$symbol $ram_pct ](fg:#FF0055)";
      };
    };
  };

  # Bash managed too so nix-shell — which spawns bash and sources
  # ~/.bashrc — gets the starship prompt instead of stock [nix-shell:..]$.
  programs.bash.enable = true;
  # Same accent hook. Starship's bash init moves an existing PROMPT_COMMAND
  # into STARSHIP_PROMPT_COMMAND and evals that inside starship_precmd, right
  # before it renders PS1. HM emits this block before starship's init today;
  # handle either order so the hook always runs before PS1 is drawn.
  programs.bash.initExtra = lib.mkAfter ''
    ${starshipAccentHook}
    if [[ ''${PROMPT_COMMAND-} == *starship_precmd* ]]; then
      STARSHIP_PROMPT_COMMAND="_starship_accent''${STARSHIP_PROMPT_COMMAND:+;$STARSHIP_PROMPT_COMMAND}"
    else
      PROMPT_COMMAND="_starship_accent''${PROMPT_COMMAND:+;$PROMPT_COMMAND}"
    fi
  '';

  programs.zoxide.enable = true;
}
