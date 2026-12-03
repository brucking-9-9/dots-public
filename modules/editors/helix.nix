# ── Editor — helix ────────────────────────────────────────────────────────
# helix is also in environment.systemPackages; home-manager's copy shadows it
# cleanly and owns the config.  Remove from systemPackages when convenient.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # mdexport FILE [pdf|docx|html] — pandoc export into ~/Documents/exports
  # (override with $MDEXPORT_DIR).  PDF goes through typst, no LaTeX.
  # Obsidian [[wikilinks]] / [[note|alias]] are read as links.
  mdexport = pkgs.writeShellScriptBin "mdexport" ''
    set -euo pipefail
    export PATH=${
      lib.makeBinPath [
        pkgs.pandoc
        pkgs.typst
        pkgs.coreutils
      ]
    }:$PATH
    if [ $# -lt 1 ] || [ ! -f "$1" ]; then
      echo "usage: mdexport FILE.md [pdf|docx|html]" >&2; exit 2
    fi
    src=$(realpath -- "$1"); fmt=''${2:-pdf}
    case $fmt in pdf|docx|html) ;; *) echo "mdexport: unknown format '$fmt'" >&2; exit 2;; esac
    outdir=''${MDEXPORT_DIR:-$HOME/Documents/exports}
    mkdir -p -- "$outdir"
    base=$(basename -- "$src"); base=''${base%.*}
    out="$outdir/$base.$fmt"
    args=(--from=markdown+wikilinks_title_after_pipe --standalone
          --resource-path="$(dirname -- "$src")" --output="$out")
    case $fmt in
      # pandoc 3.7's typst template emits `font: ()` when unset, which
      # typst 0.15 rejects ("font fallback list must not be empty").
      pdf)  args+=(--pdf-engine=typst --variable=mainfont="Libertinus Serif") ;;
      html) args+=(--embed-resources --metadata=pagetitle="$base") ;;
    esac
    pandoc "''${args[@]}" -- "$src"
    echo "exported: $out"
  '';

  # mdpreview FILE — glow in its own kitty window (hx :sh can't host a TUI,
  # and kitty remote control is off so no overlay).  q closes it.
  mdpreview = pkgs.writeShellScriptBin "mdpreview" ''
    set -eu
    [ -f "''${1:-}" ] || { echo "usage: mdpreview FILE.md" >&2; exit 2; }
    src=$(realpath -- "$1")
    kitty --detach --title "preview: $(basename -- "$src")" \
      env PAGER="less -R" ${lib.getExe pkgs.glow} --pager -- "$src" >/dev/null 2>&1
    echo "preview: $src"
  '';

  # written by wallpaper-accent (the helix writer below); the script's $state
  accentFile = "${config.home.homeDirectory}/.local/state/wallpaper/helix-accent.toml";
  # follow off / before the first pick: no overrides, i.e. exactly cyberpunk
  accentStock = ''
    # written by wallpaper-accent: helix UI accents over cyberpunk
    inherits = "cyberpunk"
  '';
in
{
  home.packages = [
    pkgs.markdown-oxide # Markdown LSP (Obsidian-style vault: wikilinks, tags, daily notes)
    pkgs.harper # harper-ls: spelling/grammar, wired to Markdown only
    pkgs.pandoc
    pkgs.typst
    pkgs.glow
    mdexport
    mdpreview
  ];

  programs.helix = {
    enable = true;
    defaultEditor = true;
    settings = {
      # "accent" = cyberpunk + the wallpaper's accent colours on the UI only
      # (see the accent section at the end); follow off = plain cyberpunk.
      theme = "accent";
      editor = {
        "line-number" = "relative";
        "color-modes" = true; # statusbar tints per mode (normal/insert/select)
        "indent-guides" = {
          render = true;
        };
        "cursor-shape" = {
          insert = "bar";
          normal = "block";
          select = "underline";
        };
        statusline = {
          left = [
            "mode"
            "spinner"
            "file-name"
            "file-modification-indicator"
          ];
          center = [ ];
          right = [
            "diagnostics"
            "selections"
            "position"
            "file-encoding"
            "file-type"
          ];
        };
        lsp = {
          display-messages = true;
          display-inlay-hints = true;
        };
        end-of-line-diagnostics = "hint";
      };

      # Space-e = documents.  Takes over the default space-e (file explorer),
      # which moves to space-e-e; space-E (explorer in buffer dir) is untouched.
      # Each export/preview writes the buffer first, so it uses what you see.
      keys.normal.space.e = {
        e = "file_explorer";
        p = [
          ":write"
          ":sh mdexport \"%{buffer_name}\" pdf"
        ];
        d = [
          ":write"
          ":sh mdexport \"%{buffer_name}\" docx"
        ];
        h = [
          ":write"
          ":sh mdexport \"%{buffer_name}\" html"
        ];
        v = [
          ":write"
          ":sh mdpreview \"%{buffer_name}\""
        ];
      };
    };

    languages = {
      language-server = {
        nixd = {
          command = "nixd";
          args = [ "--semantic-tokens=true" ];
          config.nixd = {
            # nixpkgs.expr = "import ${flakeExpr}.${nixpkgsInput} { }";
            formatting.command = [ "${lib.getExe pkgs.nixfmt}" ];
          };
        };
        harper-ls = {
          command = "harper-ls";
          args = [ "--stdio" ];
          config.harper-ls = {
            dialect = "American";
            diagnosticSeverity = "hint";
          };
        };
      };

      # All .md files: markdown-oxide only (not marksman) + harper-ls.
      # .obsidian / .moxide.toml mark a vault as the workspace root.
      # No formatter / auto-format: it would mangle wikilinks and reflow text.
      language = [
        {
          name = "markdown";
          language-servers = [
            "markdown-oxide"
            "harper-ls"
          ];
          roots = [
            ".moxide.toml"
            ".obsidian"
          ];
          auto-format = false;
          # prose: wrap long lines at the window edge (display only, the file
          # keeps its lines)
          soft-wrap.enable = true;
        }
      ];
    };
  };

  # Theme file lives at ../../themes/helix/cyberpunk.toml
  xdg.configFile."helix/themes/cyberpunk.toml".source = ../../themes/helix/cyberpunk.toml;

  # ── accent: the UI follows the wallpaper ─────────────────────────────────
  # themes/accent.toml links to a file `wallpaper-accent`
  # (bar/quickshell-bottom.nix) rewrites on every wallpaper pick and ◐ toggle.
  # It `inherits = "cyberpunk"` and overrides decoration only: cursors,
  # selection, the statusline and its mode colours, the selected line number
  # and menu entry, the picker focus and jump labels. Syntax, markup, diff and
  # diagnostics stay cyberpunk's, so code reads the same on every wallpaper.
  # Follow off writes no overrides at all = exactly cyberpunk.
  # Open helixes reload it on SIGUSR1 (what `:config-reload` does), sent only
  # to this user's hx processes and only when the file actually changed.
  xdg.configFile."helix/themes/accent.toml".source = config.lib.file.mkOutOfStoreSymlink accentFile;

  # helix on a missing theme falls back to its built-in default (not
  # cyberpunk), so the file must exist before the first wallpaper pick.
  # Only when missing or empty: never overwrites a written one.
  home.activation.helixAccentTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -s ${lib.escapeShellArg accentFile} ]; then
      run mkdir -p ${lib.escapeShellArg (dirOf accentFile)}
      run install -m644 ${pkgs.writeText "helix-accent-stock.toml" accentStock} ${lib.escapeShellArg accentFile}
    fi
  '';

  wallpaperAccent.writers.helix = ''
    printf '%s' ${lib.escapeShellArg accentStock} > "$state/helix-accent.toml.tmp"
    if [ "$follow" = on ]; then
      # bright accents sit under the dark bg #120b10 (cursors, mode blocks,
      # menu entry); $dim only ever sits under the theme's light text and
      # syntax colours (selection, highlight), never under #120b10.
      # Selection = 40 % $dim over the bg: raw $dim is too bright on some
      # wallpapers (red: #a90100 leaves pink keywords and comments at 2:1);
      # the mix keeps the worst syntax colour at ~4:1 like stock, and stock
      # dim #563466 gives #2d1b32 ≈ cyberpunk's own #2a1c33.
      sel=$(gawk -v c="$dim" 'function ch(i) { return strtonum("0x" substr(c, i, 2)) }
        BEGIN { split("18 11 16", bg, " ")
                for (k = 1; k <= 3; k++) printf "%02x", int(ch(2 * k) * 0.4 + bg[k] * 0.6 + 0.5) }')
      sel="#$sel"
      {
        echo "\"ui.cursor\"              = { fg = \"#120b10\", bg = \"$text\" }"
        echo "\"ui.cursor.insert\"       = { fg = \"#120b10\", bg = \"$purple\" }"
        echo "\"ui.cursor.select\"       = { fg = \"#120b10\", bg = \"$pinktext\" }"
        echo "\"ui.cursor.match\"        = { fg = \"#120b10\", bg = \"$hi\" }"
        echo "\"ui.selection\"           = { bg = \"$sel\" }"
        echo "\"ui.selection.primary\"   = { bg = \"$sel\" }"
        echo "\"ui.highlight\"           = { bg = \"$sel\" }"
        echo "\"ui.linenr.selected\"     = { fg = \"$text\" }"
        echo "\"ui.text.focus\"          = { fg = \"$hi\" }"
        echo "\"ui.statusline\"          = { fg = \"$text\", bg = \"#0a060c\" }"
        echo "\"ui.statusline.normal\"   = { fg = \"#120b10\", bg = \"$text\", modifiers = [\"bold\"] }"
        echo "\"ui.statusline.insert\"   = { fg = \"#120b10\", bg = \"$purple\", modifiers = [\"bold\"] }"
        echo "\"ui.statusline.select\"   = { fg = \"#120b10\", bg = \"$pinktext\", modifiers = [\"bold\"] }"
        echo "\"ui.menu.selected\"       = { fg = \"#120b10\", bg = \"$text\" }"
        echo "\"ui.virtual.jump-label\"  = { fg = \"$pinktext\", modifiers = [\"bold\"] }"
      } >> "$state/helix-accent.toml.tmp"
    fi
    if swap "$state/helix-accent.toml"; then
      # live reload, but only when this HOME's helix really reads this file
      # (a sandboxed run with another HOME must not touch real editors).
      # Matched by executable: SIGUSR1's default action kills anything else.
      conf=''${XDG_CONFIG_HOME:-$HOME/.config}/helix/themes/accent.toml
      if [ "$(readlink -f "$conf")" = "$(readlink -f "$state/helix-accent.toml")" ]; then
        for p in /proc/[0-9]*; do
          [ -O "$p" ] || continue
          case $(readlink "$p/exe" 2>/dev/null) in
            /nix/store/*-helix-*/bin/hx | /nix/store/*-helix-*/bin/.hx-wrapped)
              kill -USR1 "''${p#/proc/}" 2>/dev/null ;;
          esac
        done
      fi
    fi
    true
  '';
}
