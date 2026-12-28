# RapidLeech on GitHub Actions

A temporary RapidLeech download server hosted on GitHub Actions and exposed via Cloudflare Tunnel or Tailscale.

## Overview

This project provides an ephemeral RapidLeech download server running on GitHub-hosted Ubuntu runners. The server is exposed to the internet either through Cloudflare Tunnel (public hostname) or Tailscale (private tailnet). The server is temporary and automatically rotates before reaching the GitHub Actions runner execution limit.

**Important:** This is an experimental, ephemeral download server, not a production VPS.

## Architecture

### Cloudflare Tunnel mode

```
User
  |
  v
Cloudflare Network
  |
  v
Cloudflare Tunnel
  |
  v
GitHub Actions Runner
  |
  v
RapidLeech
  |
  v
Temporary Storage
```

### Tailscale mode

```
User (in tailnet)
  |
  v
Tailscale Network
  |
  v
GitHub Actions Runner
  |
  v
RapidLeech
  |
  v
Temporary Storage
```

## Repository Structure

```
rapidleech-runner/
├── .circleci/
│   └── config.yml        # CircleCI pipeline configuration
├── .github/
│   └── workflows/
│       └── server.yml    # Main GitHub Actions workflow
├── scripts/
│   ├── install.sh        # Install PHP, cloudflared, tailscale, RapidLeech
│   ├── start.sh          # Start PHP server + Cloudflare Tunnel and/or Tailscale
│   ├── stop.sh           # Stop services gracefully
│   └── rotate-session.sh # Dispatch next workflow run
├── .gitignore
├── README.md
└── implementation.md
```

## Required GitHub Secrets

Store the following secrets in your GitHub repository (Settings > Secrets and variables > Actions):

| Secret | Description | Required |
|--------|-------------|----------|
| `RAPIDLEECH_URL` | Public RapidLeech URL (tunnel hostname) | Yes |
| `RAPIDLEECH_USERNAME` | Administrative username | Yes |
| `RAPIDLEECH_PASSWORD` | Administrative password | Yes |
| `GH_DISPATCH_TOKEN` | GitHub token for workflow dispatch | Yes |
| `CF_TUNNEL_TOKEN` | Cloudflare Named Tunnel token | No* |
| `TAILSCALE_AUTH_KEY` | Tailscale auth key for joining the tailnet | No* |

\* At least one of `CF_TUNNEL_TOKEN` or `TAILSCALE_AUTH_KEY` should be set to expose the server externally. If neither is set, the server runs on localhost only.

### GH_DISPATCH_TOKEN Permissions

Create a fine-grained personal access token with the following repository permissions:
- **Contents: Read**
- **Workflow: Write**

Scope the token to this repository only. Set an expiration date.

## Cloudflare Tunnel Setup

1. Create a Cloudflare Named Tunnel in the Cloudflare dashboard (Zero Trust > Networks > Tunnels).
2. Configure the tunnel to route your public hostname to `http://127.0.0.1:8000`.
3. Copy the tunnel token from the tunnel configuration.
4. Add the token as the `CF_TUNNEL_TOKEN` secret in GitHub.

The tunnel token allows `cloudflared` to connect to an existing tunnel without creating a new one. No Cloudflare account credentials are stored in the repository.

## Tailscale Setup

1. Generate a Tailscale auth key in the Tailscale admin console (https://login.tailscale.com/admin/settings/keys).
   - Use an ephemeral key for single-use runners, or a reusable key with appropriate ACLs.
2. Add the key as the `TAILSCALE_AUTH_KEY` secret in GitHub.
3. Ensure your tailnet ACLs allow the runner node to access desired resources.

When `TAILSCALE_AUTH_KEY` is set, the runner joins your tailnet and RapidLeech is reachable at the Tailscale-assigned IP address (e.g., `100.x.y.z:8000`).

## Usage

### Launch the workflow

1. Go to the **Actions** tab in your GitHub repository.
2. Select the **RapidLeech Server** workflow.
3. Click **Run workflow** and choose the `main` branch.
4. The workflow will install RapidLeech, start the server, and expose it via Cloudflare Tunnel and/or Tailscale (whichever secrets are configured).

### Session Rotation

The workflow runs for approximately 290 minutes (4 hours 50 minutes), then:
1. Dispatches the next workflow run via the GitHub REST API.
2. Stops the current services gracefully.
3. Exits.

A short downtime during session rotation is acceptable. Active downloads may be interrupted.

## Security

- All credentials are stored in GitHub Secrets and never hardcoded.
- The PHP web server binds to `127.0.0.1` only (localhost).
- No inbound ports are opened; Cloudflare Tunnel and Tailscale use outbound-only connections.
- Secrets are never printed in workflow logs.
- Shell tracing (`set -x`) is disabled in scripts handling secrets.
- RapidLeech admin login is enabled with credentials from secrets.
- PHP debug/info endpoints are disabled.

## PHP Compatibility

RapidLeech is a PHP 5.x-era application. This project uses **PHP 7.4** (installed via the ondrej/php PPA) for compatibility. Do not upgrade to PHP 8.x without testing, as RapidLeech may not be compatible.

## Acceptance Criteria

- [ ] Workflow can be manually started via the Actions tab.
- [ ] Ubuntu runner initializes successfully.
- [ ] RapidLeech installs successfully.
- [ ] RapidLeech starts and passes a local health check.
- [ ] Cloudflare Tunnel starts using the repository secret (if configured).
- [ ] Tailscale joins the tailnet using the repository secret (if configured).
- [ ] RapidLeech is reachable through the configured public hostname or Tailscale IP.
- [ ] No credential is hardcoded.
- [ ] No secret is exposed in workflow logs.
- [ ] Workflow automatically dispatches the next session after approximately 290 minutes.
- [ ] Current session shuts down gracefully.
- [ ] Failed dispatches are reported.
- [ ] Downloaded files are treated as temporary.
- [ ] No attempt is made to bypass GitHub Actions execution limits.
