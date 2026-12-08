# MacTool-X

> **Guide & Preview:** [amarnl.github.io/guides/mactool-x.html](https://amarnl.github.io/guides/mactool-x.html) · **Hub:** [amarnl.github.io](https://amarnl.github.io/)

> **Status:** v0.1.0 (Working)

The **macOS** counterpart to `WinTool-X`: a clean, modular shell toolbox for system status, Homebrew auditing, LaunchAgent inspection, and DNS/network diagnostics.

## Features (v0.1.0)

- `status`: OS, kernel, hardware, uptime, and root disk usage summary
- `brew-audit`: Homebrew version, outdated packages, installed formulae, and casks
- `launch-agents`: Scans `~/Library/LaunchAgents`, `/Library/LaunchAgents`, and `/Library/LaunchDaemons` and extracts `.plist` `Label` entries
- `net-info`: DNS configuration (`scutil --dns`) and active network interface summary
- `dns-flush`: Flushes macOS DNS cache (`dscacheutil -flushcache` + `killall -HUP mDNSResponder`), with `--dry-run` support
- `help`: Full CLI usage and options reference

## Usage

```bash
chmod +x src/mactool.sh

./src/mactool.sh help
./src/mactool.sh status
./src/mactool.sh brew-audit
./src/mactool.sh launch-agents
./src/mactool.sh net-info
./src/mactool.sh dns-flush --dry-run
```

## Testing

```bash
python -m unittest discover -s tests -v
```
