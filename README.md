# toggl-cli

A lightweight Toggl Track CLI wrapper with local caching, optimized for free plan rate limits (30 requests/hour).

## Setup (standalone)

1. Clone this repo:
   ```bash
   git clone https://github.com/Kismet-Labs-Inc/toggl-cli.git
   cd toggl-cli
   ```

2. Copy the example env file and add your API token:
   ```bash
   cp .env.example .env
   ```
   Edit `.env` and set your token (find it at https://track.toggl.com/profile → API Token) and workspace ID (from your Toggl URL: `track.toggl.com/<workspace_id>/...`).

3. Run:
   ```bash
   ./toggl.sh current
   ```

## Setup (OpenClaw Agent Skill)

If you're running [OpenClaw](https://github.com/openclaw/openclaw), you can install this as an agent skill so your AI agent can track time for you.

### Option 1: Workspace install (per-agent)

Unzip the `.skill` file into your workspace's `skills/` directory:

```bash
cd ~/.openclaw/workspace
mkdir -p skills
unzip /path/to/toggl-track.skill -d skills/
```

This creates `skills/toggl-track/` with the `SKILL.md` and scripts.

### Option 2: Managed install (all agents)

Install into `~/.openclaw/skills/` to make it available to all agents on the machine:

```bash
mkdir -p ~/.openclaw/skills
unzip /path/to/toggl-track.skill -d ~/.openclaw/skills/
```

### Option 3: Clone directly into skills

```bash
cd ~/.openclaw/workspace
mkdir -p skills/toggl-track
cp /path/to/toggl-cli/toggl.sh skills/toggl-track/scripts/toggl.sh
cp /path/to/toggl-cli/toggl-track/SKILL.md skills/toggl-track/SKILL.md
```

### After installing

1. Add your credentials — create `scripts/.env` inside the skill folder:
   ```bash
   cp skills/toggl-track/scripts/.env.example skills/toggl-track/scripts/.env
   ```
   Edit the `.env` with your API token and workspace ID.

2. The skill loads on the next new session. Your agent can now respond to commands like:
   - "Start tracking a meeting for Kii"
   - "What am I tracking?"
   - "Log 2 hours on Infrastructure yesterday"
   - "How much time this week?"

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
