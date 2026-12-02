# Tool paths and fnm
$env.GOPATH = ($nu.home-dir | path join 'go')
$env.BUN_INSTALL = ($nu.home-dir | path join '.bun')
$env.HELIX_RUNTIME = ($nu.home-dir | path join '.config' 'helix' 'runtime')

let deno_home = ($nu.home-dir | path join '.deno')
let deno_paths = if ($deno_home | path type) == 'dir' {
    $env.DENO_INSTALL = $deno_home
    [($deno_home | path join 'bin')]
} else {
    []
}
let preferred_paths = [
    ($nu.home-dir | path join '.local' 'bin')
    ...$deno_paths
    ($env.BUN_INSTALL | path join 'bin')
    ($nu.home-dir | path join '.local' 'share' 'fnm')
    ($nu.home-dir | path join '.cargo' 'bin')
    '/usr/local/bin'
]
let extra_paths = [
    '/opt/nvim-linux-x86_64/bin'
    '/usr/local/go/bin'
    ($env.GOPATH | path join 'bin')
    '/opt/zig'
    ($nu.home-dir | path join '.local' 'share' 'nvim' 'mason' 'bin')
    '/usr/local/helix'
]
$env.PATH = ($preferred_paths | append $env.PATH | append $extra_paths | uniq)

if (which fnm | is-not-empty) {
    let fnm_env = (^fnm env --json | complete)
    if $fnm_env.exit_code == 0 {
        let old_fnm_bin = ($env.FNM_MULTISHELL_PATH? | default '' | path join 'bin')
        load-env ($fnm_env.stdout | from json)
        let fnm_bin = ($env.FNM_MULTISHELL_PATH | path join 'bin')
        let inherited_paths = ($env.PATH | where {|dir| $dir != $old_fnm_bin })
        $env.PATH = ($inherited_paths | prepend $fnm_bin | uniq)
    } else {
        print --stderr 'fnm could not initialize this pane. See fnm env --json for details.'
    }
}

# Reuse the literal API and project exports from Zsh. Keep credentials in one place.
let zshrc = ($nu.home-dir | path join '.zshrc')
if ($zshrc | path exists) {
    let shared_env = (
        open --raw $zshrc
        | lines
        | parse --regex '^export (?<name>gEM|GIT_TOKEN|META_API_KEY|GOOGLE_GENAI_USE_VERTEXAI|GOOGLE_CLOUD_PROJECT|GOOGLE_CLOUD_LOCATION)=(?:"(?<quoted>[^"]*)"|(?<bare>[^ \t;#]+))[ \t]*$'
        | reduce --fold {} {|entry, vars|
            let value = if ($entry.quoted | is-empty) { $entry.bare } else { $entry.quoted }
            $vars | upsert $entry.name $value
        }
    )
    load-env $shared_env
}

# Prompt, completions, and local history
$env.config.show_banner = false
$env.config.buffer_editor = 'nvim'
$env.config.history.file_format = 'sqlite'
$env.config.completions.case_sensitive = false

$env.PROMPT_COMMAND = {||
    let cwd = $env.PWD
    let display_path = if $cwd == $nu.home-dir {
        '~'
    } else if ($cwd | str starts-with $"($nu.home-dir)/") {
        $cwd | str replace $nu.home-dir '~'
    } else {
        $cwd
    }
    let git = (^git symbolic-ref --quiet --short HEAD | complete)
    let branch = if $git.exit_code == 0 {
        $" on (ansi cyan)($git.stdout | str trim)(ansi reset)"
    } else {
        ''
    }
    let username = ($env.USER? | default ($nu.home-dir | path basename))
    $"(ansi purple)($username)(ansi reset) in (ansi green_bold)($display_path)(ansi reset)($branch)"
}
$env.PROMPT_COMMAND_RIGHT = ''
$env.PROMPT_INDICATOR = $" (ansi yellow)λ(ansi reset) "

if (which carapace | is-not-empty) {
    $env.config.completions.external.completer = {|place|
        let command = $place.command
        try {
            let candidates = (^carapace $command.0 nushell ...$command | from json)
            if ($candidates | is-empty) { null } else { $candidates }
        } catch {
            null
        }
    }
}

# Keep familiar listings and give Nushell's structured ls its own shortcut.
alias nls = ls
alias ls = ^eza --icons=auto
alias ll = ^eza -la --icons=auto --git
alias la = ^eza -a --icons=auto
alias l = ^/usr/bin/ls -CF
alias lt = ^eza --tree --icons=auto
alias grep = ^grep --color=auto
alias fgrep = ^fgrep --color=auto
alias egrep = ^egrep --color=auto
alias bat = ^batcat
alias cat = ^batcat
alias fd = ^fdfind
alias sudoc = ^sudo docker
alias dt = ^date '+%Y-%m-%d %H:%M:%S'
alias hstop = ^herdr server stop
alias fixshift = ^sudo systemctl start keyd
alias resetshift = ^sudo systemctl stop keyd
alias clear = ^clear -x
alias gemini = ^agy

def project-types [] { ['rs' 'py' 'zig' 'c' 'cpp' 'go' 'jsts' 'mult'] }

def --env P [kind?: string@project-types] {
    let base = ($nu.home-dir | path join 'Projects')
    if $kind == null {
        cd $base
    } else if $kind in (project-types) {
        cd ($base | path join $kind)
    } else {
        error make {msg: $"Unknown project type '($kind)'. Use P --help to see the choices."}
    }
}

const file_preview = 'batcat --style=numbers --color=always --line-range :500 -- {}'

def --wrapped f [...options: string] {
    ^rg --files --hidden --follow --glob '!.git/*' | ^fzf --preview $file_preview ...$options
}

def --wrapped ff [...options: string] {
    ^fzf --preview $file_preview ...$options
}

def --wrapped fdf [...options: string] {
    ^find . -type d | ^fzf ...$options
}

def --wrapped fh [...options: string] {
    history | get command | each {|command| $command | str replace --all (char nl) ' ↵ ' }
    | str join (char nl) | ^fzf --tac ...$options
}

def --wrapped frg [...options: string] {
    let match = (
        ^rg --no-heading --line-number --color=never --field-match-separator '\t' .
        | ^fzf --delimiter '\t' --preview 'batcat --style=numbers --color=always --highlight-line {2} -- {1}' ...$options
        | complete
    )
    if $match.exit_code == 0 {
        let selected = ($match.stdout | parse --regex '(?m)^(?<file>[^\t\n]+)\t(?<line>\d+)\t' | first)
        ^nvim $"+($selected.line)" -- $selected.file
    }
}

def alert [] {
    let recent = (history --long | last 2)
    if ($recent | length) == 2 {
        let previous = ($recent | first)
        let icon = if $previous.exit_status == 0 { 'terminal' } else { 'error' }
        ^notify-send --urgency=low -i $icon -- $previous.command
    }
}

def clip [] {
    ^bash -c 'nohup "$HOME/clip.sh" </dev/null >/dev/null 2>&1 &'
}

# Stop processes bound to a local TCP or UDP port.
def killp [port: int, --sudo] {
    if $port < 1 or $port > 65535 {
        error make {msg: 'Choose a port from 1 to 65535.'}
    }

    let run = {|command: string, args: list<string>|
        let result = if $sudo {
            ^sudo -- $command ...$args | complete
        } else {
            ^$command ...$args | complete
        }
        let diagnostic = ($result.stderr | default '' | str trim)
        if $result.exit_code != 0 and ($result.exit_code != 1 or ($diagnostic | is-not-empty)) {
            error make {msg: $"($command) failed with status ($result.exit_code). ($diagnostic)"}
        }
        $result.stdout | default ''
    }
    let find_pids = {||
        ['tcp' 'udp'] | each {|protocol|
            do $run 'fuser' ['-n' $protocol ($port | into string)]
            | split row --regex '\s+' | where {|pid| $pid =~ '^[1-9]\d*$' }
        } | flatten | uniq
    }
    let pids = (do $find_pids)
    if ($pids | is-empty) {
        print $"No process found on local port ($port)."
        return
    }

    print $"Sending SIGTERM to PIDs on port ($port): ($pids | str join ', ')"
    if $sudo { ^sudo -- /usr/bin/kill -TERM -- ...$pids } else { ^/usr/bin/kill -TERM -- ...$pids }
    sleep 2sec
    let still_bound = (do $find_pids | where {|pid| $pid in $pids })
    if ($still_bound | is-not-empty) {
        print $"Still holding the port, sending SIGKILL: ($still_bound | str join ', ')"
        if $sudo { ^sudo -- /usr/bin/kill -KILL -- ...$still_bound } else { ^/usr/bin/kill -KILL -- ...$still_bound }
    }
}

def nuke [name: string, path: path = '.', --directory(-d)] {
    let options = if $directory { ['--type' 'd' '--exact-depth' '1'] } else { ['--type' 'f'] }
    let matches = (
        ^fdfind ...$options --print0 -- . $path
        | into string | split row (char nul)
        | where {|entry| ($entry | is-not-empty) and (($entry | path basename) == $name) }
    )
    if ($matches | is-not-empty) {
        let flag = if $directory { '-rf' } else { '-f' }
        ^rm $flag -- ...$matches
    }
}

def nuke_modules [] {
    ^fdfind --no-ignore --prune --case-sensitive --type d --glob node_modules -x rm -rf -- '{}'
}

