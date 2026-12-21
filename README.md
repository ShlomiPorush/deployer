# deployer

Sets up a host for a private deploy repository with one command.

On a new host, run:

```bash
curl -fsSL https://raw.githubusercontent.com/ShlomiPorush/deployer/main/bootstrap.sh | sudo bash -s -- OWNER/NAME
```

`OWNER/NAME` is the deploy repository. Without it, the script asks for it.

## What it does

1. Creates a read-only deploy key for the host, unless the host already has one.
2. Shows the public key and the link to add it to the repository, then waits until the key can read the repository.
3. Reads `server/install.sh` from the `main` branch of that repository with the key, checking GitHub's host keys, and
   runs it.

The script holds no repository name and runs nothing that does not come from that `main` branch. A cut-off download
runs nothing.

To run one of the setup's maintenance options, put it after the repository, for example
`... | sudo bash -s -- OWNER/NAME --renew-ghcr-token`.

## Trust

Whoever can change this file can run code as root on a host while it is set up with it. Read it before you run it.
