RapidLeech on GitHub Actions

1. Project Overview

Build a temporary RapidLeech download server using GitHub Actions and Cloudflare Tunnel.

The purpose is to provide an intermediate download server when the user's local internet connection is slow or unstable.

GitHub Actions will host the RapidLeech application on an Ubuntu runner. Cloudflare Tunnel will expose the local web server to the internet through a persistent hostname.

The server is temporary and will automatically restart its GitHub Actions session before reaching the maximum runner execution time.

Important: This is an experimental, ephemeral download server, not a production VPS.

2. Architecture

text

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


GitHub Actions is responsible for:

- Provisioning the Linux environment.
- Installing and configuring RapidLeech.
- Starting the web server.
- Starting Cloudflare Tunnel.
- Maintaining the server session.
- Triggering the next workflow session.
- Gracefully stopping the current session.

3. Technology Stack

- GitHub Actions
- Ubuntu GitHub-hosted runner
- PHP (use a version compatible with the selected RapidLeech release)
- RapidLeech
- Cloudflare Named Tunnel
- Bash
- GitHub REST API for workflow dispatch

Use stable and compatible dependency versions.

Do not assume that the latest RapidLeech version is compatible with the latest PHP version. Verify compatibility before selecting versions.

4. GitHub Repository Secrets

All credentials and sensitive configuration must be stored in GitHub Actions Secrets.

Never hardcode credentials, tokens, private URLs, or passwords in source code.

Required secrets:

Secret | Description
CF_TUNNEL_TOKEN | Cloudflare Named Tunnel token
RAPIDLEECH_URL | Public RapidLeech URL
RAPIDLEECH_USERNAME | Administrative username, if supported by the selected application
RAPIDLEECH_PASSWORD | Administrative password, if supported by the selected application
GH_DISPATCH_TOKEN | GitHub token used to trigger the next workflow run

The GitHub dispatch token must have the minimum required permissions to dispatch the workflow in the target repository.

Use GitHub Actions secrets context to inject credentials into environment variables.

Example:

yaml

env:
  CF_TUNNEL_TOKEN: ${{ secrets.CF_TUNNEL_TOKEN }}
  RAPIDLEECH_URL: ${{ secrets.RAPIDLEECH_URL }}


Never print secret values in logs.

Do not enable shell tracing (set -x) in scripts that handle secrets.

Do not put secrets in command-line arguments when environment-based configuration is available.

5. Repository Structure

Implement the following structure:

text

rapidleech-runner/
├── .github/
│   └── workflows/
│       └── server.yml
├── scripts/
│   ├── install.sh
│   ├── start.sh
│   ├── stop.sh
│   └── rotate-session.sh
├── .gitignore
├── README.md
└── IMPLEMENTATION.md


Responsibilities:

install.sh

- Prepare the Ubuntu environment.
- Install required system packages.
- Install PHP and required PHP extensions.
- Download or clone the selected RapidLeech release.
- Configure the application.
- Verify that all required dependencies are available.
- Fail immediately if installation fails.

start.sh

- Start the RapidLeech web server.
- Bind the local web server to 127.0.0.1.
- Start Cloudflare Tunnel using CF_TUNNEL_TOKEN.
- Verify that the local web server is responding.
- Keep track of child processes for clean shutdown.

stop.sh

- Stop RapidLeech.
- Stop the Cloudflare Tunnel process.
- Clean up temporary process files.
- Exit gracefully.

rotate-session.sh

- Trigger the next GitHub Actions workflow run through GitHub REST API.
- Verify the dispatch request succeeded.
- Log the result without exposing the token.
- Coordinate shutdown of the current session.

6. Workflow Lifecycle

The main workflow must support manual execution through workflow_dispatch.

Expected lifecycle:

text

Workflow starts
      |
      v
Initialize Ubuntu runner
      |
      v
Install RapidLeech
      |
      v
Start RapidLeech
      |
      v
Start Cloudflare Tunnel
      |
      v
Verify server availability
      |
      v
Wait for approximately 290 minutes
      |
      v
Dispatch next workflow run
      |
      v
Stop current services
      |
      v
Workflow exits


Target session duration: approximately 4 hours and 50 minutes.

This provides a safety margin before GitHub-hosted runner's typical six-hour job execution limit.

Do not attempt to bypass GitHub Actions execution limits.

7. Session Rotation

Implement automatic session rotation.

Requirements:

1. The current session should trigger the next workflow before reaching its time limit.
2. The dispatch operation must use GH_DISPATCH_TOKEN.
3. The current session must exit cleanly after the dispatch operation.
4. Do not trigger unlimited parallel sessions.
5. Do not use cancel-in-progress: true in a way that cancels the current server before the next session is ready.
6. Handle API errors and failed dispatch requests.
7. Prevent accidental duplicate dispatches from the same session.

For the initial implementation, prioritize a simple sequential lifecycle.

Do not assume that dispatching a workflow means the next runner has already started.

A short downtime during session rotation is acceptable.

The system does not need to preserve active downloads between sessions.

8. Cloudflare Tunnel

Use an existing Cloudflare Named Tunnel.

Requirements:

- Tunnel token must come from CF_TUNNEL_TOKEN.
- Do not create a new tunnel on every workflow execution.
- Keep the public hostname stable.
- Configure Cloudflare to route the hostname to the local RapidLeech web server.
- Ensure the local origin is only exposed through the intended tunnel.
- Monitor the tunnel process.
- Treat tunnel startup failure as a service startup failure.

Cloudflare Tunnel should not require storing Cloudflare account credentials in the repository.

9. Storage and Download Behavior

Use the runner's temporary local storage.

Requirements:

- Store downloaded files in a designated temporary directory.
- Do not commit downloaded files to Git.
- Do not upload downloaded files as GitHub Actions artifacts by default.
- Do not assume files survive workflow termination.
- Do not implement download migration between sessions.
- Do not implement download resume across runner sessions.

Active downloads may be interrupted when a session terminates.

This behavior is explicitly accepted.

10. Security Requirements

Security is important because the server is publicly reachable.

Implement the following:

- Never hardcode credentials.
- Never expose GitHub tokens.
- Never expose Cloudflare Tunnel tokens.
- Never print secrets in workflow logs.
- Restrict GitHub token permissions.
- Do not expose unnecessary ports.
- Bind the local web server to localhost.
- Enable authentication for the RapidLeech administration interface where supported.
- Avoid exposing PHP development/debug information.
- Do not run unnecessary privileged services.
- Do not trust incoming requests without appropriate validation.
- Do not expose arbitrary shell execution through the web application.

Add appropriate .gitignore rules for environment files, temporary files, downloaded files, and runtime data.

11. Error Handling

The workflow must fail clearly when:

- Dependency installation fails.
- RapidLeech cannot start.
- The local web server fails its health check.
- Cloudflare Tunnel cannot start.
- GitHub workflow dispatch fails.

Use meaningful log messages without including sensitive values.

Do not silently ignore startup errors.

If rotation fails, avoid immediately terminating a functioning server unless the runner is approaching its hard execution limit. Report the failure clearly.

12. Logging and Monitoring

Provide readable logs for:

- Workflow initialization.
- Dependency installation.
- RapidLeech startup.
- Tunnel startup.
- Health checks.
- Session rotation.
- Shutdown.

Never include secret values in logs.

The workflow should make it easy to identify the active session and understand why a session stopped.

13. GitHub Actions Permissions

Use the principle of least privilege.

Do not grant unnecessary repository permissions.

The dispatch token should only have the permissions required for workflow dispatch.

Avoid using a broad personal access token when a narrowly scoped fine-grained token is sufficient.

14. Acceptance Criteria

The implementation is considered complete when:

- [ ]Workflow can be manually started.
- [ ]Ubuntu runner initializes successfully.
- [ ]RapidLeech installs successfully.
- [ ]RapidLeech starts and passes a local health check.
- [ ]Cloudflare Tunnel starts using the repository secret.
- [ ]RapidLeech is reachable through the configured public hostname.
- [ ]No credential is hardcoded.
- [ ]No secret is exposed in workflow logs.
- [ ]Workflow automatically dispatches the next session after approximately 290 minutes.
- [ ]Current session shuts down gracefully.
- [ ]Failed dispatches are reported.
- [ ]Downloaded files are treated as temporary.
- [ ]No attempt is made to bypass GitHub Actions execution limits.

15. Implementation Instructions for AI Agent

Before implementation:

1. Inspect the official RapidLeech repository and documentation.
2. Verify PHP compatibility and installation requirements.
3. Verify current GitHub Actions workflow dispatch API requirements.
4. Verify Cloudflare Tunnel token-based execution.
5. Select compatible dependency versions.

During implementation:

1. Build the project incrementally.
2. Keep scripts modular.
3. Use environment variables for all sensitive configuration.
4. Add meaningful error handling.
5. Validate shell scripts.
6. Validate the workflow YAML.
7. Avoid unnecessary dependencies.

After implementation:

1. Review the complete repository.
2. Check for accidentally hardcoded credentials.
3. Check that secrets are not printed.
4. Verify workflow permissions.
5. Document all required GitHub Secrets.
6. Document Cloudflare Tunnel configuration.
7. Explain how to launch the initial workflow manually.

Do not claim that the server is operational until an actual GitHub Actions run and external connectivity test have succeeded.

16. Final Design Philosophy

Keep the implementation simple.

This project is intentionally designed as a temporary download relay:

- No persistent VPS.
- No external database.
- No persistent file storage requirement.
- No download migration.
- No complicated orchestration.
- No unnecessary infrastructure.

The priority is a lightweight, repeatable, secure-enough temporary RapidLeech server that can be launched through GitHub Actions and accessed through a stable Cloudflare Tunnel hostname.

Accept interrupted downloads during session rotation as a normal limitation.