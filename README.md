# deployer

Sets up a host for a private deploy repository with one command.

On a new host, run:

```bash
curl -fsSL https://raw.githubusercontent.com/ShlomiPorush/deployer/main/bootstrap.sh | sudo bash -s -- OWNER/NAME
```

`OWNER/NAME` is the deploy repository. Without it, the script asks for it. To give the host name now instead of
answering the question, add `--host NAME` after the repository.

## What it does

1. Creates a read-only deploy key for the host, unless the host already has one.
2. Shows a GitHub one-time code. Enter it at https://github.com/login/device to let the deploy repository's GitHub
   App add the key to the repository, without write access.
3. Reads `server/install.sh` from the `main` branch of that repository with the key, checking GitHub's host keys, and
   runs it. The setup uses the same sign-in to register the host's runner, then asks a few questions, each with a
   default that Enter keeps.

The sign-in stays in memory only and expires within 8 hours. The host needs `git`, `ssh`, `curl` and `jq`.

The script holds no repository name and runs nothing that does not come from that `main` branch. A cut-off download
runs nothing.

To run one of the setup's maintenance options, put it after the repository, for example
`... | sudo bash -s -- OWNER/NAME --new-deploy-key`.

## Trust

Whoever can change this file can run code as root on a host while it is set up with it. Read it before you run it.
