# how to run

- First run (or new OPENCODE_VERSION): ! podman image exists "$IMG" evaluates to true, script automatically builds the image without needing REBUILD=1
- Subsequent runs with the same OPENCODE_VERSION: The image localhost/opencode-sandbox:2.6.1 already exists locally, so your script skips the build and launches the container immediately:

```bash 
OPENCODE_VERSION=2.6.1 ./run-agent.sh /path/to/repo
```

- Only pass REBUILD=1 if you edit the Containerfile while keeping the same OPENCODE_VERSION (such as switching from bookworm-slim to testing-slim for 2.6.1), or if you want --pull=always to grab fresh Debian Testing security updates.

- Set a default OPENCODE_VERSION inside run-agent.sh (e.g., OPENCODE_VERSION=${OPENCODE_VERSION:-2.6.1}) so you don't have to type it every time.

- Add port 4096 forwarding to run-agent.sh so you can open the Rune Web UI in your browser?
For Rune Web UI mode (auto-binds 127.0.0.1:4096)

OPENCODE_PASSWORD="your-password" ./run-agent.sh /path/to/repo opencode serve --hostname 0.0.0.0 --port 4096


Then open http://0.0.0.0:4096 in your browser on the host. Binding to 127.0.0.1 ensures the container's web server is only reachable from your local machine, not your external network.


- Connect from remote ssh:

- SSH Local Port Forwarding: Connect server in lab from outside:

Keep Podman container running with -p 127.0.0.1:4096:4096 on the lab machine, then run this from your home terminal: 

```bash 
ssh -N -L 4096:127.0.0.1:4096 user@<lab-ip-or-hostname>
```

Open in your home browser: Go to http://localhost:4096 and log in with opencode / your password. (Your browser still treats localhost as a secure context, so WebGPU for Rune continues working without HTTPS issues).

- Connect opencode-desktop from home: Point it to http://127.0.0.1:4096 just like you did locally.

Keep the server alive on the lab machine: Start your container inside tmux or screen on the lab machine (e.g., tmux new -s opencode) so it stays running after you disconnect your interactive SSH session.


