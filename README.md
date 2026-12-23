# Claudebox

One of the creepiest things about the push toward agents like Claude Code
is that allowing an autonomous, nonhuman, pseudointelligent agent to
_pretend to be you_ on your machine is supposed to be OK. That's a scary
proposition, given that I basically don't let _other humans_ do that.

There are alternatives, of course, with the safest one being "run the
agent on a dedicated machine" and a close second being "run the agent in
a container as a sandbox". These both come with logistical issues, but
those issues tend to be tedious rather than hard: you have to set up the
machine or the image, copy in tools, get your source code mounted, etc.

## `claudebox`

So. `claudebox` is how I've been running coding agents on my Mac recently:

- The base `claudebox` Docker image is built from a debian-slim base with
  a curated toolbox -- basically toolchains for Rust and Go (including
  `gcc`), plus Python, `kubectl`, `helm`, `git`, etc., plus notification
  scripts I use (`success`, `failure`, and `question`) which can play a
  sound or send a message using [Pushover](https://https://pushover.net/).

- There's a separate image for each coding agent which adds just that
  agent over the base image. The currently supported agents are:

  - `claude`
  - `copilot`
  - `opencode`
  - `pi`

- The `claudebox` script fires up the matching image in a container with
  your source code mounted (and various bits of environment set up), then
  runs the coding agent you ask for. Where possible, the agent is forced
  to _fully permissive_ mode: the point of `claudebox` is that the
  container provides the safety you want.

Inside the `claudebox` container, `$HOME` is `/home/code`, and your
source directory appears as `/work`.

## Installation

Copy this repo's `claudebox` script to somewhere on your `$PATH` and make
sure it's executable. You'll also need at least one of `smolvm`,
`container`, or `docker` in your PATH: `claudebox` looks for them in that
order (based on how well each isolates itself from your host), and uses
the first one it finds. (You can force this by setting `CONTAINERCMD` in
your environment.)

## Usage

Run `claudebox --help` to see the usage statement, but:

- `claudebox` starts running Claude Code for your current directory
- `claudebox /path/to/other/dir` starts running Claude Code for
  `/path/to/other/dir` (as if you'd `cd`'d there first)
- `claudebox --copilot`, `--opencode`, or `--pi` runs one of the other
  agents instead (each from its own image variant)
- `claudebox --shell` (or `--bash`) drops you into a shell rather than
  into Claude Code
  - You can combine this with an agent flag; e.g. `claudebox --pi --bash`
    will launch a shell in the Pi image (so Pi will be installed already)
    rather than using the base toolbox image.
- Set `CLAUDEBOX_REGISTRY` or `CLAUDEBOX_IMAGE` to run a different set of
  images (e.g. to use locally-built images, you can set
  `CLAUDEBOX_REGISTRY=claudebox`).
  - Under `smolvm`, you can also use local tarballs containing images.
    The simplest way to use `smolvm` with locally-built images is to use
    `docker save`, then set `CLAUDEBOX_IMAGE` to the full path to the
    saved file.

## Other Setup

Your `$HOME/.claudebox` directory can also contain things to customize
Claudebox.

### Environment

`$HOME/.claudebox/environment`, if present, must have lines of the form
`NAME=VALUE`:

```text
MY_AUTHORIZATION_TOKEN=my-auth-token-value
MY_REAL_NAME=Flynn
```

Each of these will be added to the environment of the running
`claudebox`, so they'll be available to anything in the container.
The script reads the files itself, pulls the values into its own
environment, and hands each variable into the box by name, exactly as it
does for the secret-env files below -- so no value ever appears on the
`docker`, `container`, or `smolvm` command line, under any runtime.
(Variables the script itself uses, like `WORKDIR` and `PATH`, are
refused with a warning.)

### Secret Environment

`$HOME/.claudebox/secret-env`, if present, must contain nothing but
environment variable names, one per line:

```text
PUSHOVER_TOKEN
PUSHOVER_USER
```

These variables are handed into the container by inheriting them from the
local environment, so their values never appear on the command line for
any container engine.

If present, `$HOME/.claudebox/secret-env-<agent>` will be read as well
(e.g. `$HOME/.claudebox/secret-env-pi` if you're using Pi).

### Additional Mountpoints

`$HOME/.claudebox/mounts`, if present, must have lines that look like
Docker volume mounts:

```text
-v /tmp/my-yaml-files:/home/code/yaml
-v /Users/flynn/auth-tokens:/home/code/.auth-tokens
```

These will be passed through when starting the `claudebox` container
(the leading `-v` is optional). As with environment files, an
agent-specific `$HOME/.claudebox/mounts-<agent>` file is read when that
agent's image is in use. Note that, at present, shell-variable interpolation is
_not_ supported.

### Additional Scripts

`$HOME/.claudebox/scripts`, if present, must contain executable scripts.
Each will be linked into `/home/code/bin`.
