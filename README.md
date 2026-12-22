# deployer

Sets up a host for a private deploy repository.

## Install

```bash
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/ShlomiPorush/deployer/main/bootstrap.sh)" bootstrap OWNER/NAME
```

Sign in with the code it shows, then answer the setup's questions. Needs `git`, `ssh`, `curl` and `jq`.

## Remove

```bash
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/ShlomiPorush/deployer/main/bootstrap.sh)" bootstrap uninstall
```

Containers, volumes and the projects file stay.

## Trust

This script runs as root. Read it before you run it.
