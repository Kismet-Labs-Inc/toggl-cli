# toggl-cli

A lightweight Toggl Track CLI wrapper with local caching, optimized for free plan rate limits (30 requests/hour).

## Setup

1. Clone this repo:
   ```bash
   git clone https://github.com/Kismet-Labs-Inc/toggl-cli.git
   cd toggl-cli
   ```

2. Copy the example env file and add your API token:
   ```bash
   cp .env.example .env
   ```
   Edit `.env` and set your token (find it at https://track.toggl.com/profile → API Token).

3. Set your workspace ID in `.env` (find it in your Toggl URL: `track.toggl.com/<workspace_id>/...`).

## Usage

```bash
./toggl.sh current                           # Show running timer
./toggl.sh start "task name" -p Project      # Start a timer
./toggl.sh stop                              # Stop current timer
./toggl.sh today                             # Today's entries
./toggl.sh week                              # This week's summary
./toggl.sh recent 5                          # Last 5 entries
./toggl.sh projects                          # List all projects (cached)
./toggl.sh log "task" 2h30m -p Kii -d 2025-01-30   # Log a past entry
```

### Options

| Flag | Description |
|------|-------------|
| `-p`, `--project` | Project name (fuzzy-matched, case-insensitive) |
| `-t`, `--tags` | Comma-separated tags |
| `-d`, `--date` | Date for `log` command (YYYY-MM-DD) |

### Duration Format

For the `log` command: `1h30m`, `2h`, `45m`, or plain number (treated as minutes).

## Rate Limits

Toggl free plan allows **30 org-scoped requests per hour** per user. This tool helps by:

- **Caching projects** locally for 1 hour (in `.cache/`)
- Each command uses only 1-2 API calls

## Requirements

- `bash`, `curl`, `python3`
- A Toggl Track account with an API token

## License

MIT
